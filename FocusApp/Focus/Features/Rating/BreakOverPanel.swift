import AppKit
import SwiftUI

/// Floats on screen when a break ends, so you don't miss it (notifications are easy to miss).
final class BreakOverPanelController {
    private var panel: FloatingPanel?

    func show(subjectName: String, color: Color, minutes: Int, below other: NSWindow?, onStart: @escaping () -> Void) {
        panel?.orderOut(nil)
        let view = BreakOverView(subjectName: subjectName, color: color, minutes: minutes,
                                 onStart: { [weak self] in self?.dismiss(); onStart() },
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
    var minutes: Int
    var onStart: () -> Void
    var onLater: () -> Void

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
                Text("\(subjectName) · \(minutes) min")
                    .lineLimit(1)
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: Capsule())

            HStack(spacing: Spacing.s) {
                Button(action: onLater) {
                    Text("Not Now").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)
                .help("Close (Esc)")
                .handCursor()

                Button(action: onStart) {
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
