import AppKit
import SwiftUI

/// Floats on screen when a break ends, so you don't miss it (notifications are easy to miss).
final class BreakOverPanelController {
    private var panel: FloatingPanel?

    func show(store: HistoryStore, engine: SessionEngine, subjectID: UUID, minutes: Int, breakMinutes: Int,
              focusOptions: [Int], breakOptions: [Int], below other: NSWindow?,
              onStart: @escaping (_ topic: UUID, _ minutes: Int, _ breakMinutes: Int) -> Void) {
        panel?.orderOut(nil)
        let view = BreakOverView(store: store, subjectID: subjectID, focusOptions: focusOptions,
                                 breakOptions: breakOptions, minutes: minutes, breakMinutes: breakMinutes,
                                 onStart: { [weak self] topic, minutes, rest in
                                     self?.dismiss()
                                     onStart(topic, minutes, rest)
                                 },
                                 onLater: { [weak self] in self?.dismiss() })
        let panel = FloatingPanel(rootView: view.environment(engine))
        self.panel = panel
        panel.present(at: other.map { .below($0) } ?? .center)
    }

    func dismiss() {
        guard let panel else { return }
        panel.dismiss()
        self.panel = nil
    }
}

struct BreakOverView: View {
    var store: HistoryStore
    var focusOptions: [Int]
    var breakOptions: [Int]
    var onStart: (_ topic: UUID, _ minutes: Int, _ breakMinutes: Int) -> Void
    var onLater: () -> Void

    /// Both start as what you just used, so Return repeats the last session.
    @State private var topic: UUID?
    @State private var length: LengthSelection
    @State private var rest: LengthSelection
    private let lastMinutes: Int
    private let lastBreak: Int

    init(store: HistoryStore, subjectID: UUID, focusOptions: [Int], breakOptions: [Int],
         minutes: Int, breakMinutes: Int,
         onStart: @escaping (UUID, Int, Int) -> Void, onLater: @escaping () -> Void) {
        self.store = store
        _topic = State(initialValue: subjectID)
        // A custom length used last time gets its own button.
        self.focusOptions = Preferences.menuOptions(focusOptions + [minutes])
        self.breakOptions = breakMinutes == Preferences.noBreak
            ? breakOptions : Preferences.menuOptions(breakOptions + [breakMinutes])
        self.onStart = onStart
        self.onLater = onLater
        lastMinutes = minutes
        lastBreak = breakMinutes
        _length = State(initialValue: .preset(minutes))
        _rest = State(initialValue: .preset(breakMinutes))
    }

    private var selectedTopic: UUID? { store.nextSubjectID(preferring: topic) }
    private var minutes: Int { if case .preset(let value) = length { value } else { lastMinutes } }
    private var breakMinutes: Int { if case .preset(let value) = rest { value } else { lastBreak } }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content()
        }
    }

    private func start() {
        if let selectedTopic { onStart(selectedTopic, minutes, breakMinutes) }
    }

    var body: some View {
        VStack(spacing: Spacing.l) {
            Image(systemName: "bell.fill")
                .font(.title2)
                .foregroundStyle(Color.focusTint)
                .frame(width: 48, height: 48)
                .background(Color.focusTint.opacity(0.14), in: Circle())
                .accessibilityHidden(true)

            VStack(spacing: Spacing.xs) {
                Text("Break's over")
                    .font(.title3.weight(.semibold))
                Text("Ready for the next session?")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            TopicMenu(title: "Next topic", subjects: store.activeSubjects,
                      selection: Binding(get: { selectedTopic }, set: { topic = $0 }))

            IntentionField(onStart: start)

            row("Length") {
                LengthPicker(selection: $length, presets: focusOptions, showsCustom: false)
            }
            row("Break after") {
                LengthPicker(selection: $rest, presets: breakOptions, showsCustom: false, showsNone: true)
            }

            HStack(spacing: Spacing.s) {
                Button(action: onLater) {
                    Text("Not Now").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)
                .help("Close (Esc)")
                .handCursor()

                Button(action: start) {
                    Text("Start \(selectedTopic.map(store.subjectName) ?? "Focus")")
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                }
                .disabled(selectedTopic == nil)
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .help("Start a \(minutes)-minute session (Return)")
                .handCursor()
            }
            .controlSize(.large)
        }
        .padding(Spacing.xl)
        .frame(width: 360)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .floatingPanelShadow()
    }
}
