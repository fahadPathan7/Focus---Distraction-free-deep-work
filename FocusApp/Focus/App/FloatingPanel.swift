import AppKit
import SwiftUI

/// A borderless, non-activating floating panel (like Spotlight) that can still take keys.
///
/// Panels appear while you may be typing somewhere else, and a rating panel reads 1–5. So one never takes
/// the keyboard by itself: moving the pointer over it, or clicking it, does.
final class FloatingPanel: NSPanel {
    /// Where the pointer was when the panel was shown.
    private var pointerWhenShown = NSPoint.zero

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
        acceptsMouseMovedEvents = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = PanelHostView(rootView: rootView)
        host.sizingOptions = [.intrinsicContentSize]
        contentView = host
        setContentSize(host.fittingSize)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    enum Placement { case topCenter, center, below(NSWindow) }

    func present(at placement: Placement, on targetScreen: NSScreen? = nil) {
        let screen = targetScreen
            ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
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
        pointerWhenShown = NSEvent.mouseLocation
        alphaValue = 0
        // Shown without the keyboard; `PanelHostView` hands it over when you go for the panel.
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.1 : 0.25
            animator().alphaValue = 1
        }
    }

    /// The pointer moved over the panel: from now on it has the keyboard.
    func pointerMovedOver() {
        if !isKeyWindow { makeKey() }
    }

    /// The pointer entered the panel, unless it was merely resting where the panel appeared.
    func pointerEntered() {
        let pointer = NSEvent.mouseLocation
        if abs(pointer.x - pointerWhenShown.x) < 1, abs(pointer.y - pointerWhenShown.y) < 1 { return }
        pointerMovedOver()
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

/// The panel's content. It tells the panel when the pointer moves over it, and lets a first click land
/// on a panel that doesn't have the keyboard yet.
private final class PanelHostView<Content: View>: NSHostingView<Content> {
    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard hoverArea == nil else { return }
        // Active while another app is in front, since the panel never activates its own.
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        (window as? FloatingPanel)?.pointerEntered()
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        (window as? FloatingPanel)?.pointerMovedOver()
    }

    override func acceptsFirstMouse(for sender: NSEvent?) -> Bool { true }
}

extension View {
    /// Soft shadow for content shown in a `FloatingPanel`, plus the clear margin it needs.
    func floatingPanelShadow() -> some View {
        shadow(color: .black.opacity(0.28), radius: 24, y: 10)
            .padding(Spacing.xxl) // room for the shadow
    }
}

/// Manages one `FloatingPanel` per connected display so alerts appear on every screen and dismiss together.
final class FloatingPanelGroup {
    private(set) var panels: [FloatingPanel] = []

    var isVisible: Bool { !panels.isEmpty }

    func show<Content: View>(
        placement: (NSScreen) -> FloatingPanel.Placement = { _ in .center },
        makeView: () -> Content
    ) {
        for panel in panels { panel.orderOut(nil) }
        let screens = NSScreen.screens.isEmpty ? [NSScreen.main].compactMap { $0 } : NSScreen.screens
        panels = screens.map { screen in
            let panel = FloatingPanel(rootView: makeView())
            panel.present(at: placement(screen), on: screen)
            return panel
        }
    }

    /// Returns the panel shown on `screen`, if any, so another panel can stack below it on the same display.
    func window(on screen: NSScreen) -> NSWindow? {
        panels.first { $0.screen == screen }
            ?? panels.first { screen.frame.contains(NSPoint(x: $0.frame.midX, y: $0.frame.midY)) }
    }

    func dismiss() {
        guard !panels.isEmpty else { return }
        let current = panels
        panels = []
        for panel in current { panel.dismiss() }
    }
}
