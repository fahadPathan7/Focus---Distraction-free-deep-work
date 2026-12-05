import AppKit
import SwiftUI

/// Opens the Stats, Settings and Welcome windows. The app shows in the Dock and ⌘-Tab
/// only while one of them is open.
final class WindowCoordinator: NSObject, NSWindowDelegate {
    private unowned let environment: AppEnvironment
    private var statsWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var settingsTabs: NSTabViewController?
    private var onboardingWindow: NSWindow?

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    // MARK: - Stats

    func showStats() {
        if statsWindow == nil {
            let host = NSHostingController(rootView: environment.inject(StatsView()))
            host.sceneBridgingOptions = [.toolbars, .title]
            let window = NSWindow(contentViewController: host)
            window.title = "Focus Stats"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 960, height: 680))
            window.contentMinSize = NSSize(width: 760, height: 560)
            window.setFrameAutosaveName("FocusStatsWindow")
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            statsWindow = window
        }
        present(statsWindow)
    }

    // MARK: - Settings

    func showSettings(tab: SettingsTab) {
        if settingsWindow == nil {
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
            let window = NSWindow(contentViewController: tabs)
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            settingsTabs = tabs
            settingsWindow = window
            tabs.selectedTabViewItemIndex = SettingsTab.allCases.firstIndex(of: tab) ?? 0
            tabs.fitWindow(animated: false)
            window.center()
        } else {
            settingsTabs?.selectedTabViewItemIndex = SettingsTab.allCases.firstIndex(of: tab) ?? 0
        }
        present(settingsWindow)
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
        if (notification.object as? NSWindow) === onboardingWindow {
            environment.prefs.hasCompletedOnboarding = true
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let anyOpen = [self.statsWindow, self.settingsWindow, self.onboardingWindow]
                .contains { $0?.isVisible == true }
            if !anyOpen { NSApp.setActivationPolicy(.accessory) }
        }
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
