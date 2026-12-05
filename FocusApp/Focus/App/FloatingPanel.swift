import AppKit
import SwiftUI

/// A borderless, non-activating floating panel (like Spotlight) that can still take keys.
final class FloatingPanel: NSPanel {
    init<Content: View>(rootView: Content) {
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        // The SwiftUI content draws its own soft shadow; the window shadow would trace the clear margin as a dark ring.
        hasShadow = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = [.intrinsicContentSize]
        contentView = host
        setContentSize(host.fittingSize)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    enum Placement { case topCenter, center, below(NSWindow) }

    func present(at placement: Placement) {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = frame.size
            let origin: NSPoint = switch placement {
            case .topCenter: NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 64)
            case .center: NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
            case .below(let other): NSPoint(x: other.frame.midX - size.width / 2,
                                            y: max(visible.minY, other.frame.minY - size.height + Spacing.xl))
            }
            setFrameOrigin(origin)
        }
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.1 : 0.25
            animator().alphaValue = 1
        }
    }

    func dismiss() {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.orderOut(nil) }
        })
    }
}

extension View {
    /// Soft shadow for content shown in a `FloatingPanel`, plus the clear margin it needs.
    func floatingPanelShadow() -> some View {
        shadow(color: .black.opacity(0.28), radius: 24, y: 10)
            .padding(Spacing.xxl) // room for the shadow
    }
}
