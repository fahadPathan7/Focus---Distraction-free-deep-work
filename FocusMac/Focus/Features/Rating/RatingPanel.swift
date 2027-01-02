import AppKit
import SwiftUI

final class RatingPanelController {
    private let panels = FloatingPanelGroup()

    /// The visible rating panel on `screen`, if any (other panels stack below it on that display).
    func visibleWindow(on screen: NSScreen) -> NSWindow? { panels.window(on: screen) }

    func show(engine: SessionEngine, pending: PendingRating, subjectName: String, breakMinutes: Int?,
              defaultBreakMinutes: Int = Preferences.standardBreakMinutes,
              onRate: @escaping (Int?, String?) -> Void) {
        panels.show {
            RatingView(pending: pending, subjectName: subjectName, breakMinutes: breakMinutes,
                       defaultBreakMinutes: defaultBreakMinutes,
                       engine: engine, onExtend: { [weak self] minutes in
                guard let self, self.panels.isVisible else { return }
                if engine.extend(sessionID: pending.sessionID, minutes: minutes) { self.close() }
            }) { [weak self] rating, note in
                guard let self, self.panels.isVisible else { return }
                self.close()
                onRate(rating, note)
            }
        }
    }

    func close() {
        panels.dismiss()
    }
}

struct RatingView: View {
    var pending: PendingRating
    var subjectName: String
    /// Set when a break started as this session ended.
    var breakMinutes: Int? = nil
    /// Preferred break length offered alongside 5 min when stopped early without an automatic break.
    var defaultBreakMinutes: Int = Preferences.standardBreakMinutes
    var engine: SessionEngine
    var onExtend: (Int) -> Void = { _ in }
    var onRate: (Int?, String?) -> Void

    @State private var hovered: Int?
    @State private var hoveredExtend: Int?
    @State private var hoveredBreak: Int?
    @State private var note = ""
    @FocusState private var noteFocused: Bool

    private static let labels: [Int: String] = [
        1: "Scattered",
        2: "Drifting",
        3: "Steady",
        4: "Focused",
        5: "Deep focus"
    ]

    private var headerTint: Color {
        pending.completed ? .targetMet : .secondary
    }

    private var activeBreakMinutes: Int? {
        engine.breakRun.map { Int(($0.duration / 60).rounded()) } ?? breakMinutes
    }

    private var optionalBreakOptions: [Int] {
        let secondary = (defaultBreakMinutes > 0 && defaultBreakMinutes != 5) ? defaultBreakMinutes : 10
        return Array(Set([5, secondary])).sorted()
    }

    var body: some View {
        VStack(spacing: Spacing.l) {
            // Top badge + break status
            VStack(spacing: Spacing.m) {
                ZStack {
                    Circle()
                        .fill(headerTint.opacity(0.14))
                        .frame(width: 48, height: 48)
                    Image(systemName: pending.completed ? "checkmark" : "checkmark.circle")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(headerTint)
                }
                .accessibilityHidden(true)

                VStack(spacing: Spacing.s) {
                    Text(pending.completed ? "Session complete" : "Session wrapped up")
                        .font(.title3.weight(.semibold))

                    // Metadata recap chips
                    HStack(spacing: 6) {
                        metaChip(icon: "clock", text: Fmt.duration(pending.focusedSeconds), tint: .focusTint)
                        metaChip(icon: "book.closed", text: subjectName, tint: .primary)
                        slipChip
                    }

                    if let mins = activeBreakMinutes {
                        Label("\(mins)-min break started", systemImage: "cup.and.saucer.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.breakTint)
                            .padding(.horizontal, Spacing.m)
                            .padding(.vertical, 4)
                            .background(Color.breakTint.opacity(0.13), in: Capsule())
                            .padding(.top, 2)
                    }
                }
            }

            if let intention = pending.intention {
                HStack(spacing: Spacing.s) {
                    Image(systemName: "target")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(intention)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.s)
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                )
            }

            // Primary rating section
            VStack(spacing: Spacing.m) {
                HStack {
                    Text("How focused were you?")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(noteFocused ? "Click 1–5 to save" : "Press 1–5")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                HStack(spacing: Spacing.s) {
                    ForEach(1...5, id: \.self) { value in
                        option(value)
                    }
                }
            }

            // Optional 1-line "where I left off" note
            HStack(spacing: Spacing.s) {
                Image(systemName: "note.text")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Where did you leave off? (optional)", text: $note)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .focused($noteFocused)
                    .onChange(of: note) { _, newValue in
                        if newValue.count > SessionEngine.noteLimit {
                            note = String(newValue.prefix(SessionEngine.noteLimit))
                        }
                    }
                    .onSubmit { noteFocused = false }
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(noteFocused ? Color.focusTint.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1)
            )

            // Footer: extend options + skip
            footer
        }
        .padding(Spacing.xl)
        .frame(width: 440)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .floatingPanelShadow()
    }

    // MARK: - Subviews

    private func metaChip(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint == .primary ? Color.secondary : tint)
            Text(text)
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(tint == .primary ? Color.primary : tint)
                .lineLimit(1)
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, 4)
        .background(
            (tint == .primary ? Color.primary.opacity(0.06) : tint.opacity(0.12)),
            in: Capsule()
        )
    }

    private var slipChip: some View {
        let count = pending.continuedSlips
        let text = count == 0 ? "No slips" : (count == 1 ? "1 slip" : "\(count) slips")
        let tint: Color = count == 0 ? .targetMet : .warningTint
        let icon = count == 0 ? "checkmark.shield" : "arrow.uturn.right"
        return metaChip(icon: icon, text: text, tint: tint)
    }

    private func option(_ value: Int) -> some View {
        let isHovered = hovered == value
        let button = Button {
            onRate(value, note)
        } label: {
            VStack(spacing: 4) {
                Text("\(value)")
                    .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(isHovered ? Color.focusTint : Color.primary)
                Text(Self.labels[value] ?? "")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isHovered ? Color.focusTint.opacity(0.9) : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 68)
            .background(
                isHovered ? Color.focusTint.opacity(0.16) : Color.primary.opacity(0.045),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isHovered ? Color.focusTint.opacity(0.55) : Color.primary.opacity(0.09),
                        lineWidth: isHovered ? 1.5 : 1
                    )
            )
            .scaleEffect(isHovered ? 1.03 : 1)
            .animation(Motion.quick, value: isHovered)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .onHover { hovered = $0 ? value : (hovered == value ? nil : hovered) }
        .accessibilityLabel("\(value) out of 5\(Self.labels[value].map { ", \($0)" } ?? "")")
        .help("Rate \(value) (press \(value))")

        return Group {
            if noteFocused {
                button
            } else {
                button.keyboardShortcut(KeyEquivalent(Character("\(value)")), modifiers: [])
            }
        }
    }

    @ViewBuilder private var footer: some View {
        if let end = pending.resumable?.endsAt {
            TimelineView(.explicit([end, end.addingTimeInterval(SessionEngine.extensionWindow)])) { context in
                let options = engine.extensionOptions(for: pending.sessionID, at: max(context.date, Date.now))
                VStack(spacing: Spacing.m) {
                    Divider()
                    HStack(spacing: Spacing.s) {
                        if !options.isEmpty {
                            Text("Keep going")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                ForEach(options, id: \.self) { minutes in
                                    extendButton(minutes)
                                }
                            }
                        }
                        Spacer(minLength: Spacing.s)
                        skipButton
                    }
                }
            }
        } else if activeBreakMinutes == nil {
            VStack(spacing: Spacing.m) {
                Divider()
                HStack(spacing: Spacing.s) {
                    Label("Take a break", systemImage: "cup.and.saucer")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach(optionalBreakOptions, id: \.self) { mins in
                            startBreakButton(mins)
                        }
                    }
                    Spacer(minLength: Spacing.s)
                    skipButton
                }
            }
        } else {
            skipButton
        }
    }

    private func startBreakButton(_ minutes: Int) -> some View {
        let isHovered = hoveredBreak == minutes
        return Button {
            _ = engine.startBreak(minutes: minutes)
        } label: {
            Text("\(minutes)m")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.breakTint)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Color.breakTint.opacity(isHovered ? 0.22 : 0.13),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            Color.breakTint.opacity(isHovered ? 0.55 : 0.32),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
        .handCursor()
        .onHover { hoveredBreak = $0 ? minutes : (hoveredBreak == minutes ? nil : hoveredBreak) }
        .help("Start a \(minutes)-minute break")
    }

    private func extendButton(_ minutes: Int) -> some View {
        let isHovered = hoveredExtend == minutes
        return Button {
            onExtend(minutes)
        } label: {
            Text("+\(minutes)m")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(isHovered ? Color.focusTint : Color.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    isHovered ? Color.focusTint.opacity(0.14) : Color.primary.opacity(0.06),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isHovered ? Color.focusTint.opacity(0.45) : Color.primary.opacity(0.1),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
        .handCursor()
        .onHover { hoveredExtend = $0 ? minutes : (hoveredExtend == minutes ? nil : hoveredExtend) }
        .help("Extend session by \(minutes) minutes")
    }

    private var skipButton: some View {
        Button("Skip") { onRate(nil, note) }
            .buttonStyle(.plain)
            .handCursor()
            .font(.callout)
            .foregroundStyle(.secondary)
            .keyboardShortcut(.cancelAction)
            .help("Skip rating (Esc)")
    }
}
