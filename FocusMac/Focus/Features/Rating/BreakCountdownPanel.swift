import AppKit
import SwiftUI

/// Urgency phase for the floating break countdown based on remaining time.
nonisolated enum BreakCountdownUrgency: Equatable, Sendable {
    /// More than 2 minutes left.
    case calm
    /// 2 minutes or less left (and more than 1 minute).
    case soon
    /// 1 minute or less left.
    case final

    init(remainingSeconds: Double) {
        if remainingSeconds <= 60 {
            self = .final
        } else if remainingSeconds <= 120 {
            self = .soon
        } else {
            self = .calm
        }
    }

    @MainActor var tint: Color {
        switch self {
        case .calm: .breakTint
        case .soon: .warningTint
        case .final: .targetMissed
        }
    }
}

/// Full-screen blurred panel covering one display, keeping keyboard non-activating until interacted with.
private final class BreakOverlayPanel: NSPanel {
    init(screen: NSScreen, rootView: some View) {
        super.init(contentRect: screen.frame,
                   styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: rootView)
        host.frame = NSRect(origin: .zero, size: screen.frame.size)
        contentView = host
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func fadeIn() {
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.1 : 0.28
            animator().alphaValue = 1
        }
    }

    func fadeOut() {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.1 : 0.2
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.orderOut(nil) }
        })
    }
}

/// Live behind-window blur filling the entire screen.
private struct ScreenBlurBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .fullScreenUI
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Floats a full-screen blurred break countdown centered on every connected display after the rating panel closes.
final class BreakCountdownPanelController {
    private var panels: [BreakOverlayPanel] = []

    var isVisible: Bool { !panels.isEmpty }

    func show(engine: SessionEngine) {
        guard engine.breakRun != nil else {
            dismiss()
            return
        }
        for panel in panels { panel.orderOut(nil) }
        let screens = NSScreen.screens.isEmpty ? [NSScreen.main].compactMap { $0 } : NSScreen.screens
        panels = screens.map { screen in
            let view = BreakCountdownOverlayView(engine: engine) { [weak self] in
                self?.dismiss()
            }
            let panel = BreakOverlayPanel(screen: screen, rootView: view)
            panel.fadeIn()
            return panel
        }
    }

    func dismiss() {
        guard !panels.isEmpty else { return }
        let current = panels
        panels = []
        for panel in current { panel.fadeOut() }
    }
}

private struct BreakCountdownOverlayView: View {
    var engine: SessionEngine
    var onHide: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if reduceTransparency {
                Color.black.opacity(0.82)
            } else {
                ScreenBlurBackdrop()
                Color.black.opacity(0.28)
            }

            BreakCountdownView(engine: engine, onHide: onHide)
        }
        .ignoresSafeArea()
    }
}

struct BreakCountdownView: View {
    var engine: SessionEngine
    var onHide: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let breakRun = engine.breakRun {
                let remaining = breakRun.remaining(at: context.date)
                let progress = breakRun.duration > 0 ? min(1, max(0, 1 - remaining / breakRun.duration)) : 1
                let urgency = BreakCountdownUrgency(remainingSeconds: remaining)
                let tint = urgency.tint

                VStack(spacing: Spacing.l) {
                    Label("Break", systemImage: "cup.and.saucer.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(tint)

                    VStack(spacing: Spacing.xs) {
                        Text(Fmt.timer(remaining))
                            .font(.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(tint)
                            .contentTransition(.numericText(countsDown: true))
                            .lineLimit(1)
                            .accessibilityLabel("\(Fmt.spoken(remaining)) left in break")
                        let past = floor(breakRun.totalElapsed(at: context.date))
                        Text("\(Fmt.timer(past)) past · Ends at \(breakRun.endsAt.formatted(date: .omitted, time: .shortened))")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(tint.opacity(0.18))
                            Capsule()
                                .fill(tint)
                                .frame(width: geo.size.width * progress)
                                .animation(reduceMotion ? nil : Motion.standard, value: progress)
                        }
                    }
                    .frame(height: 6)

                    Button("Hide", action: onHide)
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .handCursor()
                        .keyboardShortcut(.cancelAction)
                        .help("Hide countdown (Esc). Break keeps running in the menu bar.")
                }
                .padding(Spacing.xl)
                .frame(width: 340)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                        .strokeBorder(tint.opacity(urgency == .calm ? 0.22 : 0.48), lineWidth: 1)
                )
                .floatingPanelShadow()
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: urgency)
            }
        }
    }
}
