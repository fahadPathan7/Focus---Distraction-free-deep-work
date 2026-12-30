import AppKit
import SwiftUI

/// Floats on every connected screen when a break ends, so you don't miss it (notifications are easy to miss).
final class BreakOverPanelController {
    private let panels = FloatingPanelGroup()

    func show(store: HistoryStore, engine: SessionEngine, subjectID: UUID, minutes: Int, breakMinutes: Int,
              focusOptions: [Int], breakOptions: [Int], below other: (NSScreen) -> NSWindow?,
              onExtendBreak: @escaping (Int) -> Void = { _ in },
              onStart: @escaping (_ topic: UUID, _ minutes: Int, _ breakMinutes: Int) -> Void) {
        panels.show(placement: { screen in other(screen).map { .below($0) } ?? .center }) {
            BreakOverView(store: store, subjectID: subjectID, focusOptions: focusOptions,
                          breakOptions: breakOptions, minutes: minutes, breakMinutes: breakMinutes,
                          onStart: { [weak self] topic, minutes, rest in
                              guard let self, self.panels.isVisible else { return }
                              self.dismiss()
                              onStart(topic, minutes, rest)
                          },
                          onExtendBreak: { [weak self] extra in
                              guard let self, self.panels.isVisible else { return }
                              self.dismiss()
                              onExtendBreak(extra)
                          },
                          onLater: { [weak self] in self?.dismiss() })
                .environment(engine)
        }
    }

    func dismiss() {
        panels.dismiss()
    }
}

struct BreakOverView: View {
    @Environment(SessionEngine.self) private var engine
    var store: HistoryStore
    var focusOptions: [Int]
    var breakOptions: [Int]
    var onStart: (_ topic: UUID, _ minutes: Int, _ breakMinutes: Int) -> Void
    var onExtendBreak: (Int) -> Void
    var onLater: () -> Void

    /// Both start as what you just used, so Return repeats the last session.
    @State private var topic: UUID?
    @State private var length: LengthSelection
    @State private var rest: LengthSelection
    @State private var hoveredLater = false
    @State private var hoveredStart = false
    @State private var panelOpenedAt = Date.now
    private let lastMinutes: Int
    private let lastBreak: Int

    init(store: HistoryStore, subjectID: UUID, focusOptions: [Int], breakOptions: [Int],
         minutes: Int, breakMinutes: Int,
         onStart: @escaping (UUID, Int, Int) -> Void,
         onExtendBreak: @escaping (Int) -> Void = { _ in },
         onLater: @escaping () -> Void) {
        self.store = store
        _topic = State(initialValue: subjectID)
        // A custom length used last time gets its own button.
        self.focusOptions = Preferences.menuOptions(focusOptions + [minutes])
        self.breakOptions = breakMinutes == Preferences.noBreak
            ? breakOptions : Preferences.menuOptions(breakOptions + [breakMinutes])
        self.onStart = onStart
        self.onExtendBreak = onExtendBreak
        self.onLater = onLater
        lastMinutes = minutes
        lastBreak = breakMinutes
        _length = State(initialValue: .preset(minutes))
        _rest = State(initialValue: .preset(breakMinutes))
    }

    private var selectedTopic: UUID? { store.nextSubjectID(preferring: topic) }
    private var minutes: Int { if case .preset(let value) = length { value } else { lastMinutes } }
    private var breakMinutes: Int { if case .preset(let value) = rest { value } else { lastBreak } }

    private var selectedSubject: SubjectInfo? {
        selectedTopic.flatMap { store.subject($0) }
    }

    private func start() {
        if let selectedTopic { onStart(selectedTopic, minutes, breakMinutes) }
    }

    var body: some View {
        VStack(spacing: Spacing.l) {
            // Header
            VStack(spacing: Spacing.m) {
                ZStack {
                    Circle()
                        .fill(Color.focusTint.opacity(0.14))
                        .frame(width: 48, height: 48)
                    Image(systemName: "bell.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.focusTint)
                }
                .accessibilityHidden(true)

                VStack(spacing: Spacing.s) {
                    Text("Break's over")
                        .font(.title3.weight(.semibold))

                    // Past break duration + prominent live idle timer since break ended
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let endedBreak = engine.lastCompletedBreak
                        let breakDoneSeconds = endedBreak?.totalDuration ?? Double(max(5, lastBreak) * 60)
                        let idleSince = endedBreak?.endsAt ?? panelOpenedAt
                        let idleSeconds = max(0, floor(context.date.timeIntervalSince(idleSince)))
                        let idleTint: Color = idleSeconds >= 180 ? .targetMissed : .warningTint

                        HStack(spacing: Spacing.s) {
                            HStack(spacing: 5) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.caption.weight(.medium))
                                Text("\(Fmt.duration(breakDoneSeconds)) break past")
                                    .font(.caption.weight(.medium).monospacedDigit())
                            }
                            .foregroundStyle(.secondary)

                            Spacer(minLength: Spacing.s)

                            HStack(spacing: 6) {
                                Circle()
                                    .fill(idleTint)
                                    .frame(width: 6, height: 6)
                                Text("IDLE")
                                    .font(.caption2.weight(.bold))
                                    .tracking(0.5)
                                    .foregroundStyle(idleTint.opacity(0.9))
                                Text(Fmt.timer(idleSeconds))
                                    .font(.system(.callout, design: .rounded, weight: .bold).monospacedDigit())
                                    .foregroundStyle(idleTint)
                                    .contentTransition(.numericText())
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(idleTint.opacity(0.16), in: Capsule())
                            .overlay(Capsule().strokeBorder(idleTint.opacity(0.4), lineWidth: 1))
                        }
                        .padding(.horizontal, Spacing.m)
                        .padding(.vertical, 7)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(idleTint.opacity(0.25), lineWidth: 1)
                        )
                    }

                    // Live next-session summary pill
                    HStack(spacing: 6) {
                        if let subject = selectedSubject {
                            SubjectDot(color: subject.color.color, size: 7)
                            Text(subject.name)
                                .fontWeight(.medium)
                                .lineLimit(1)
                            Text("·").foregroundStyle(.tertiary)
                        }
                        Text("\(minutes)m focus")
                        Text("·").foregroundStyle(.tertiary)
                        Text(breakMinutes == Preferences.noBreak ? "No break" : "\(breakMinutes)m break")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Spacing.m)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.055), in: Capsule())
                }
            }

            // Grouped session setup card
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.s) {
                    Text("TOPIC")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    TopicMenu(title: "", subjects: store.activeSubjects,
                              selection: Binding(get: { selectedTopic }, set: { topic = $0 }))
                }

                Divider()

                IntentionField(onStart: start)

                Divider()

                sectionRow("Length", value: "\(minutes) min") {
                    LengthPicker(selection: $length, presets: focusOptions, showsCustom: false)
                }

                sectionRow("Break after", value: breakMinutes == Preferences.noBreak ? "None" : "\(breakMinutes) min") {
                    LengthPicker(selection: $rest, presets: breakOptions, showsCustom: false, showsNone: true)
                }
            }
            .padding(Spacing.m)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )

            // More break +5m / +10m row (capped at +10m total per break cycle)
            let extOptions = engine.breakExtensionOptions
            if !extOptions.isEmpty {
                HStack(spacing: Spacing.s) {
                    Label("More break", systemImage: "cup.and.saucer")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    ForEach(extOptions, id: \.self) { extra in
                        Button {
                            onExtendBreak(extra)
                        } label: {
                            Text("+\(extra)m")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Color.breakTint)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.breakTint.opacity(0.14), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.breakTint.opacity(0.35), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .handCursor()
                        .help("Extend break by \(extra) minutes")
                    }
                }
            }

            // Action buttons
            HStack(spacing: Spacing.s) {
                Button(action: onLater) {
                    Text("Not Now")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(
                            Color.primary.opacity(hoveredLater ? 0.11 : 0.06),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("Close (Esc)")
                .handCursor()
                .onHover { hoveredLater = $0 }

                Button(action: start) {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.caption.weight(.semibold))
                        Text("Start \(selectedSubject?.name ?? "Focus")")
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(
                        Color.focusTint.opacity(selectedTopic == nil ? 0.4 : (hoveredStart ? 0.88 : 1)),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(selectedTopic == nil)
                .keyboardShortcut(.defaultAction)
                .help("Start a \(minutes)-minute session (Return)")
                .handCursor()
                .onHover { hoveredStart = $0 }
            }
        }
        .padding(Spacing.xl)
        .frame(width: 380)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .floatingPanelShadow()
    }

    private func sectionRow<Content: View>(_ title: String, value: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                Text(value)
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            content()
        }
    }
}
