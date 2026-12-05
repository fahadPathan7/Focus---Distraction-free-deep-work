import AppKit
import SwiftUI

/// Floats on screen when a break ends, so you don't miss it (notifications are easy to miss).
final class BreakOverPanelController {
    private var panel: FloatingPanel?

    func show(subjectName: String, color: Color, minutes: Int, breakMinutes: Int,
              focusOptions: [Int], breakOptions: [Int], below other: NSWindow?,
              onStart: @escaping (_ minutes: Int, _ breakMinutes: Int) -> Void) {
        panel?.orderOut(nil)
        let view = BreakOverView(subjectName: subjectName, color: color, focusOptions: focusOptions,
                                 breakOptions: breakOptions, minutes: minutes, breakMinutes: breakMinutes,
                                 onStart: { [weak self] minutes, rest in self?.dismiss(); onStart(minutes, rest) },
                                 onLater: { [weak self] in self?.dismiss() })
        let panel = FloatingPanel(rootView: view)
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
    var subjectName: String
    var color: Color
    var focusOptions: [Int]
    var breakOptions: [Int]
    var onStart: (_ minutes: Int, _ breakMinutes: Int) -> Void
    var onLater: () -> Void

    /// Both start as what you just used, so Return repeats the last session.
    @State private var length: LengthSelection
    @State private var rest: LengthSelection
    private let lastMinutes: Int
    private let lastBreak: Int

    init(subjectName: String, color: Color, focusOptions: [Int], breakOptions: [Int],
         minutes: Int, breakMinutes: Int,
         onStart: @escaping (Int, Int) -> Void, onLater: @escaping () -> Void) {
        self.subjectName = subjectName
        self.color = color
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

            HStack(spacing: 6) {
                SubjectDot(color: color)
                Text(subjectName)
                    .lineLimit(1)
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: Capsule())

            row("Length") {
                LengthPicker(selection: $length, presets: focusOptions, defaultMinutes: lastMinutes,
                             showsCustom: false, defaultLabel: "last used")
            }
            row("Break after") {
                LengthPicker(selection: $rest, presets: breakOptions, defaultMinutes: lastBreak,
                             showsCustom: false, defaultLabel: "last used", showsNone: true)
            }

            HStack(spacing: Spacing.s) {
                Button(action: onLater) {
                    Text("Not Now").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)
                .help("Close (Esc)")
                .handCursor()

                Button { onStart(minutes, breakMinutes) } label: {
                    Text("Start Focus").frame(maxWidth: .infinity)
                }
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
