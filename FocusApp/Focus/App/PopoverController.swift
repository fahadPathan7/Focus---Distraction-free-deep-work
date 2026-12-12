import AppKit
import SwiftUI

/// The engine already wakes at each countdown boundary. Only publish ticks while visible.
@Observable
final class PopoverClock {
    var date = Date()
}

/// Hosts the SwiftUI popover under the menu bar item.
final class PopoverController: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()

    private let clock: PopoverClock

    init<Content: View>(rootView: Content, clock: PopoverClock) {
        self.clock = clock
        super.init()
        let host = NSHostingController(rootView: rootView)
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    var isShown: Bool { popover.isShown }

    func toggle(relativeTo button: NSStatusBarButton) {
        popover.isShown ? close() : show(relativeTo: button)
    }

    func show(relativeTo button: NSStatusBarButton) {
        guard !popover.isShown else { return }
        clock.date = Date()
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func close() {
        if popover.isShown { popover.performClose(nil) }
    }

    func popoverDidClose(_ notification: Notification) {
        NotificationCenter.default.post(name: .popoverDidClose, object: nil)
    }
}

extension Notification.Name {
    /// Posted after the menu closes. Its views stay alive in between, so anything half-finished resets itself.
    static let popoverDidClose = Notification.Name("Focus.popoverDidClose")
}
