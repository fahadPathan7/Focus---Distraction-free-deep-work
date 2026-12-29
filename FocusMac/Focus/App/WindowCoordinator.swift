import AppKit
import SwiftUI

/// Opens the Stats, Settings and Welcome windows. The app shows in the Dock and ⌘-Tab
/// only while one of them is open.
final class WindowCoordinator: NSObject, NSWindowDelegate {
    private unowned let environment: AppEnvironment
    private var statsWindow: NSWindow?
    private var statsModel: StatsModel?
    private var lastStats: (section: StatsSection, anchor: Date, tab: RecordsTab)?
    private var settingsWindow: NSWindow?
    private var settingsTabs: NSTabViewController?
    private var onboardingWindow: NSWindow?

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    // MARK: - Stats

    static let statsSize = NSSize(width: 980, height: 700)

    func showStats(section: StatsSection? = nil) {
        if statsModel == nil {
            let size = Self.statsSize
            // No SwiftUI frame here: under the toolbar it would be added to the safe area and push the
            // bottom of every page out of the window. The window's size alone fixes the layout.
            let model = StatsModel()
            model.section = section ?? lastStats?.section ?? .today
            if section == nil, let lastStats {
                model.anchor = lastStats.anchor
                model.recordsTab = lastStats.tab
            }
            statsModel = model
            let host = NSHostingController(rootView: environment.inject(StatsView(model: model)))
            host.sizingOptions = [] // Fixed size: switching sections must not resize the window.
            host.sceneBridgingOptions = [.toolbars, .title]
            let window = statsWindow ?? NSWindow(contentViewController: host)
            if statsWindow != nil { window.contentViewController = host }
            window.title = "Focus Stats"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.setContentSize(size)
            window.isReleasedWhenClosed = false
            window.delegate = self
            if statsWindow == nil { window.center() }
            statsWindow = window
        }
        present(statsWindow)
    }

    #if DEBUG
    /// Closes and forgets the stats window, so a check can reopen it on another section.
    func debugDiscardStatsWindow() {
        statsWindow?.close()
        statsWindow = nil
    }
    #endif

    // MARK: - Settings

    func showSettings(tab: SettingsTab) {
        if settingsTabs == nil {
            let tabs = SettingsTabViewController()
            tabs.tabStyle = .toolbar
            tabs.transitionOptions = [.crossfade, .allowUserInteraction]
            for item in SettingsTab.allCases {
                let host = NSHostingController(rootView: environment.inject(
                    item.view.frame(width: SettingsTabViewController.width, height: item.height)))
                host.sizingOptions = [] // The tab controller sizes the window itself (see below).
                host.title = item.title // The window shows the selected tab's title.
                let tabItem = NSTabViewItem(viewController: host)
                tabItem.label = item.title
                tabItem.image = NSImage(systemSymbolName: item.systemImage, accessibilityDescription: item.title)
                tabs.addTabViewItem(tabItem)
            }
            let window = settingsWindow ?? SettingsWindow(contentViewController: tabs)
            window.acceptsMouseMovedEvents = true
            let firstOpen = settingsWindow == nil
            if !firstOpen { window.contentViewController = tabs }
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            settingsTabs = tabs
            settingsWindow = window
            tabs.selectedTabViewItemIndex = SettingsTab.allCases.firstIndex(of: tab) ?? 0
            tabs.fitWindow(animated: false)
            if firstOpen { window.center() }
        } else {
            settingsTabs?.selectedTabViewItemIndex = SettingsTab.allCases.firstIndex(of: tab) ?? 0
        }
        present(settingsWindow)
        // AppKit otherwise picks the first editable name field when the window first becomes key.
        DispatchQueue.main.async { [weak window = settingsWindow] in
            window?.makeFirstResponder(nil)
        }
    }

    // MARK: - Onboarding

    func showOnboarding(onFinish: @escaping () -> Void) {
        let view = OnboardingView { [weak self] in
            self?.environment.prefs.hasCompletedOnboarding = true
            self?.onboardingWindow?.close()
            onFinish()
        }
        let host = NSHostingController(rootView: environment.inject(view))
        let window = NSWindow(contentViewController: host)
        window.title = "Welcome to Focus"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        onboardingWindow = window
        present(window)
    }

    // MARK: - Activation

    private func present(_ window: NSWindow?) {
        guard let window else { return }
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        // Keep navigation and placement without retaining closed SwiftUI view trees.
        if window === statsWindow {
            if let model = statsModel { lastStats = (model.section, model.anchor, model.recordsTab) }
            statsModel = nil
        } else if window === settingsWindow {
            settingsTabs = nil
        } else if window === onboardingWindow {
            onboardingWindow = nil
            environment.prefs.hasCompletedOnboarding = true
        }
        // AppKit can keep a closed window alive. Detach its hosting controller after close.
        DispatchQueue.main.async { [weak self, weak window] in
            if let window, !window.isVisible {
                window.contentViewController = nil
                window.contentView = nil
            }
            guard let self else { return }
            let anyOpen = [self.statsWindow, self.settingsWindow, self.onboardingWindow]
                .contains { $0?.isVisible == true }
            if !anyOpen { NSApp.setActivationPolicy(.accessory) }
        }
    }
}

/// Native toolbar buttons can reset cursor rectangles during tracking.
/// Apply the hand after AppKit has finished routing each pointer event.
final class SettingsWindow: NSWindow {
    private var overTab = false
    private let tabLabels = Set(SettingsTab.allCases.map(\.title))

    override func sendEvent(_ event: NSEvent) {
        super.sendEvent(event)
        guard event.type == .mouseMoved || event.type == .cursorUpdate ||
                event.type == .mouseEntered || event.type == .leftMouseUp else { return }
        let point = event.locationInWindow
        if point.y >= contentLayoutRect.maxY, let frame = contentView?.superview,
           isTab(at: point, in: frame) {
            NSCursor.pointingHand.set()
            overTab = true
        } else if overTab {
            overTab = false
            if NSCursor.current == .pointingHand { NSCursor.arrow.set() }
        }
    }

    private func isTab(at point: NSPoint, in view: NSView) -> Bool {
        guard view !== contentView, !view.isHidden,
              view.bounds.contains(view.convert(point, from: nil)) else { return false }
        if view.accessibilityRole() == .button, let label = view.accessibilityLabel(),
           tabLabels.contains(label) { return true }
        return view.subviews.contains { isTab(at: point, in: $0) }
    }
}

/// Settings tabs that smoothly animate the window to each tab's height as you switch,
/// keeping the top edge in place (instead of switching first and snapping later).
final class SettingsTabViewController: NSTabViewController {
    static let width: CGFloat = 560

    override func tabView(_ tabView: NSTabView, willSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, willSelect: tabViewItem)
        fitWindow(to: tabViewItem, animated: true)
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        // Run after the new SwiftUI form installs its controls.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.view.window?.makeFirstResponder(nil)
            if let selectedView = tabViewItem?.viewController?.view {
                Self.scrollToTop(in: selectedView)
            }
        }
    }

    private static func scrollToTop(in view: NSView) {
        if let scrollView = view as? NSScrollView, let document = scrollView.documentView {
            let clip = scrollView.contentView
            let y = document.isFlipped ? document.bounds.minY
                : max(document.bounds.minY, document.bounds.maxY - clip.bounds.height)
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
            scrollView.reflectScrolledClipView(clip)
        }
        for child in view.subviews { scrollToTop(in: child) }
    }

    func fitWindow(animated: Bool) {
        fitWindow(to: tabView.selectedTabViewItem, animated: animated)
    }

    private func fitWindow(to item: NSTabViewItem?, animated: Bool) {
        guard let window = view.window, let item, let index = tabViewItems.firstIndex(of: item) else { return }
        window.title = item.label
        let height = SettingsTab.allCases[index].height
        let contentRect = NSRect(x: 0, y: 0, width: Self.width, height: height)
        var frame = window.frameRect(forContentRect: contentRect)
        frame.origin.x = window.frame.minX
        frame.origin.y = window.frame.maxY - frame.height
        guard frame != window.frame else { return }
        let animate = animated && window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.setFrame(frame, display: true, animate: animate)
    }
}
