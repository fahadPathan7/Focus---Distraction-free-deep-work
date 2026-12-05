import AppKit
import SwiftData
import SwiftUI

/// Lets views ask for app-level navigation without knowing about AppKit.
@Observable
final class AppRouter {
    @ObservationIgnored var openStats: () -> Void = {}
    @ObservationIgnored var openSettings: (SettingsTab) -> Void = { _ in }
    @ObservationIgnored var closePopover: () -> Void = {}
    @ObservationIgnored var revealExtension: () -> Void = {}

    func quit() { NSApp.terminate(nil) }
}

/// Composition root: builds every service once and wires them together.
final class AppEnvironment {
    let container: ModelContainer
    let prefs: Preferences
    let store: HistoryStore
    let engine: SessionEngine
    let router = AppRouter()
    let notifier = NotificationScheduler()
    let chimes = ChimePlayer()
    let server: LocalServer
    let launchAtLogin = LaunchAtLogin()

    private var statusItem: StatusItemController?
    private var popover: PopoverController?
    private var windows: WindowCoordinator?
    private let ratingPanel = RatingPanelController()
    private let breakOverPanel = BreakOverPanelController()
    private let warningPanel = WarningPanelController()
    private var appWatcher: AppWatcher?
    private var wakeObserver: NSObjectProtocol?

    convenience init() throws {
        try self.init(container: Persistence.makeContainer(), prefs: Preferences(),
                      stateStore: DefaultsEngineStateStore())
    }

    init(container: ModelContainer, prefs: Preferences, stateStore: EngineStateStoring) {
        self.container = container
        self.prefs = prefs
        store = HistoryStore(context: container.mainContext)
        engine = SessionEngine(clock: SystemClock(), recorder: store, notifier: notifier, stateStore: stateStore)
        server = LocalServer()
    }

    func start() {
        let prefs = prefs
        let store = store
        engine.breakMinutes = { prefs.lastBreakMinutes }
        chimes.isEnabled = { prefs.soundsOn }
        notifier.subjectName = { store.subjectName($0) }
        notifier.activate()

        let windows = WindowCoordinator(environment: self)
        self.windows = windows
        router.openStats = { [weak self] in self?.popover?.close(); windows.showStats() }
        router.openSettings = { [weak self] tab in self?.popover?.close(); windows.showSettings(tab: tab) }
        router.closePopover = { [weak self] in self?.popover?.close() }
        router.revealExtension = { ExtensionInstaller.revealInFinder() }

        let popover = PopoverController(rootView: inject(PopoverRootView()))
        self.popover = popover
        let statusItem = StatusItemController(engine: engine)
        statusItem.onClick = { [weak self] in self?.togglePopover() }
        self.statusItem = statusItem

        engine.onTick = { [weak self] in
            guard let self else { return }
            self.statusItem?.update()
            // Started another way (popover, hotkey): the prompt is no longer needed.
            if engine.focusRun != nil { breakOverPanel.dismiss() }
        }
        engine.onEvent = { [weak self] event in self?.handle(event) }

        appWatcher = AppWatcher(engine: engine, prefs: prefs, store: store, panel: warningPanel)
        configureServer()
        configureHotKey()

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.tick() }
        }

        if let recovery = engine.restorePersistedState() {
            askAboutRecovery(recovery)
        }
        if let pending = engine.pendingRating { showRating(pending) }
        statusItem.update()

        if prefs.hasCompletedOnboarding {
            notifier.requestAuthorization() // Prompts only the first time.
        } else {
            windows.showOnboarding { [weak self] in
                self?.notifier.requestAuthorization()
                self?.showPopover()
            }
        }
    }

    #if DEBUG
    /// Opens Settings, visits every tab and prints the window size and title, then quits.
    func debugCheckSettingsWindow() {
        let tabs = SettingsTab.allCases + [.general]
        func visit(_ index: Int) {
            guard index < tabs.count else { NSApp.terminate(nil); return }
            windows?.showSettings(tab: tabs[index])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }) {
                    let content = window.contentLayoutRect.size
                    print("CHECK \(tabs[index].title): title=\"\(window.title)\" content=\(Int(content.width))x\(Int(content.height))")
                }
                visit(index + 1)
            }
        }
        visit(0)
    }
    #endif

    /// Applies every shared environment object to a SwiftUI view.
    func inject<V: View>(_ view: V) -> some View {
        view
            .environment(engine)
            .environment(store)
            .environment(prefs)
            .environment(router)
            .environment(server)
            .environment(launchAtLogin)
            .modelContainer(container)
    }

    // MARK: - Popover

    func togglePopover() {
        guard let button = statusItem?.button else { return }
        popover?.toggle(relativeTo: button)
    }

    func showPopover() {
        guard let button = statusItem?.button else { return }
        popover?.show(relativeTo: button)
    }

    // MARK: - Events

    private func handle(_ event: EngineEvent) {
        switch event {
        case .focusCompleted(let pending):
            chimes.play(.focusEnd)
            warningPanel.dismiss()
            breakOverPanel.dismiss()
            showRating(pending)
        case .ratingRequested(let pending):
            showRating(pending)
        case .breakEnded(let overdue):
            if !overdue { chimes.play(.breakEnd) }
            showBreakOver()
        case .stopped:
            warningPanel.dismiss()
        }
    }

    private func showRating(_ pending: PendingRating) {
        let engine = engine
        let breakMinutes = engine.breakRun.map { Int(($0.duration / 60).rounded()) }
        ratingPanel.show(pending: pending, subjectName: store.subjectName(pending.subjectID),
                         breakMinutes: breakMinutes) { rating in
            engine.rate(rating)
        }
    }

    /// Floating "Break's over" prompt. Repeats the subject and length you just used.
    private func showBreakOver() {
        guard let subjectID = store.nextSubjectID(preferring: prefs.lastSubjectID) else { return }
        let subject = store.subject(subjectID)
        let minutes = prefs.lastSessionMinutes
        let engine = engine
        breakOverPanel.show(subjectName: subject?.name ?? "Focus", color: subject?.color.color ?? .accentColor,
                            minutes: minutes, below: ratingPanel.visibleWindow) {
            engine.startFocus(subjectID: subjectID, minutes: minutes)
        }
    }

    private func askAboutRecovery(_ info: RecoveryInfo) {
        let alert = NSAlert()
        alert.messageText = "You had a session in progress"
        alert.informativeText = "\(store.subjectName(info.subjectID)), \(Fmt.duration(info.focusedSeconds)) of "
            + "\(Fmt.duration(info.plannedSeconds)) done. Resume it, or save it as incomplete?"
        alert.addButton(withTitle: "Resume")
        alert.addButton(withTitle: "Save as Incomplete")
        NSApp.activate()
        let response = alert.runModal()
        engine.resolveRecovery(resume: response == .alertFirstButtonReturn)
    }

    // MARK: - Bridge & hotkey

    private func configureServer() {
        let engine = engine
        let prefs = prefs
        let store = store
        server.statusProvider = {
            let now = Date()
            let run = engine.focusRun
            return BridgeStatus(
                inSession: run != nil,
                active: engine.isActivelyFocusing,
                remainingSeconds: run.map { Int($0.remaining(at: now).rounded(.up)) },
                subject: run.map { store.subjectName($0.subjectID) },
                distractingSites: prefs.distractingSites,
                continuedTargets: run.map { Array($0.continuedTargets).sorted() } ?? []
            )
        }
        server.slipHandler = { slip in
            engine.recordSlip(kind: slip.kind, target: slip.target, continued: slip.continued)
        }
        server.start()
    }

    func configureHotKey() {
        HotKeyCenter.shared.action = { [weak self] in self?.togglePopover() }
        if prefs.hotKeyEnabled {
            HotKeyCenter.shared.register(prefs.hotKey)
        } else {
            HotKeyCenter.shared.unregister()
        }
    }
}
