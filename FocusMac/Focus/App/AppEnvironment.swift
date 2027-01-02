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

    @ObservationIgnored var confirmQuit: () -> Void = { NSApp.terminate(nil) }

    /// Asks before quitting (see `AppEnvironment.askBeforeQuitting`).
    func quit() { confirmQuit() }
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
    let ambient = AmbientSoundPlayer()
    let server: LocalServer
    let launchAtLogin = LaunchAtLogin()

    private var statusItem: StatusItemController?
    private let popoverClock = PopoverClock()
    private var popover: PopoverController?
    private var windows: WindowCoordinator?
    private let ratingPanel = RatingPanelController()
    private let breakCountdownPanel = BreakCountdownPanelController()
    private let breakOverPanel = BreakOverPanelController()
    private let warningPanel = WarningPanelController()
    private let idlePanel = IdleReturnPanelController()
    private var appWatcher: AppWatcher?
    private var idleMonitor: IdleMonitor?
    private var wakeObserver: NSObjectProtocol?
    private var dayObserver: NSObjectProtocol?
    private var rolloverItem: DispatchWorkItem?

    convenience init() throws {
        try self.init(container: Persistence.makeContainer(), prefs: Preferences(),
                      stateStore: DefaultsEngineStateStore())
    }

    /// Opens the app's data. When the store won't open, offers to put the newest weekly copy back first.
    /// Throws when there is still nothing to open; that message is shown before the app quits.
    static func open() throws -> AppEnvironment {
        let store = Persistence.storeURL
        let backups = Persistence.backupsDirectory
        do {
            return try opened(store: store, backups: backups, restoredFrom: nil)
        } catch let openingError {
            guard let backup = StoreRestore.newest(in: backups), askToRestore(backup.date) else { throw openingError }
            let kept = try StoreRestore.restore(backup.url, to: store, backups: backups)
            do {
                return try opened(store: store, backups: backups, restoredFrom: backup.url)
            } catch {
                // The copy is no better than what was there: put that back, so nothing is lost.
                StoreRestore.putBack(kept, to: store)
                throw openingError
            }
        }
    }

    /// Makes the weekly copy once the store is open: a damaged one must never take the place of a good copy.
    /// After a restore the goals and targets of that copy go back first, so the copy keeps them together.
    private static func opened(store: URL, backups: URL, restoredFrom backup: URL?) throws -> AppEnvironment {
        let environment = try AppEnvironment()
        if let backup { environment.prefs.restore(from: SettingsBackup.read(from: backup)) }
        AutoBackup.runIfDue(store: store, backups: backups, settings: environment.prefs.settingsForBackup)
        return environment
    }

    private static func askToRestore(_ date: Date) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Focus couldn't open its data"
        alert.informativeText = "The history file couldn't be opened. Focus has a copy from \(date.formatted(.dateTime.month().day().year()))."
            + " Restoring it puts the history back as it was then; the current file is kept, next to the copies."
            + " Sessions added since then will be missing."
            + " The daily goals saved with it are put back too, where none are kept on this Mac yet."
        alert.addButton(withTitle: "Restore Backup") // First button: Return.
        alert.addButton(withTitle: "Quit")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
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
        engine.distractionStrictness = { prefs.distractionStrictness }
        chimes.isEnabled = { prefs.soundsOn }
        notifier.subjectName = { store.subjectName($0) }
        notifier.hasBreak = { prefs.lastBreakMinutes != Preferences.noBreak }
        notifier.onOpenGoals = { [weak self] in self?.showPopover() }
        notifier.activate()

        let windows = WindowCoordinator(environment: self)
        self.windows = windows
        ExtensionInstaller.refreshIfInstalled(token: prefs.bridgeToken)
        router.openStats = { [weak self] in self?.popover?.close(); windows.showStats() }
        router.openSettings = { [weak self] tab in self?.popover?.close(); windows.showSettings(tab: tab) }
        router.closePopover = { [weak self] in self?.popover?.close() }
        router.confirmQuit = { [weak self] in self?.askBeforeQuitting() }
        router.revealExtension = { [weak self] in self?.revealExtension() }

        let popover = PopoverController(rootView: inject(PopoverRootView()), clock: popoverClock)
        self.popover = popover
        let statusItem = StatusItemController(engine: engine, prefs: prefs, store: store)
        statusItem.onClick = { [weak self] in self?.togglePopover() }
        statusItem.onOptionClick = { [weak self] in self?.handleOptionClick() }
        statusItem.makeContextMenu = { [weak self] in self?.buildQuickMenu() ?? NSMenu() }
        self.statusItem = statusItem

        engine.onTick = { [weak self] in
            guard let self else { return }
            self.statusItem?.update()
            self.ambient.update(mode: self.prefs.ambientSound, isActivelyFocusing: self.engine.isActivelyFocusing)
            if self.popover?.isShown == true { self.popoverClock.date = Date() }
            // Started another way (popover, hotkey) or extended break: the prompt is no longer needed.
            if engine.focusRun != nil || engine.breakRun != nil { breakOverPanel.dismiss() }
            if engine.breakRun == nil { breakCountdownPanel.dismiss() }
            self.appWatcher?.sessionChanged()
            self.idleMonitor?.sessionChanged()
        }
        engine.onEvent = { [weak self] event in self?.handle(event) }
        engine.onLinkedGoalCompleted = { [weak self] id, day in
            self?.prefs.habitBook.completeLinkedGoal(id, on: day)
        }

        appWatcher = AppWatcher(engine: engine, prefs: prefs, store: store, panel: warningPanel)
        idleMonitor = IdleMonitor(engine: engine, prefs: prefs, store: store) { [weak self] idleSeconds, subjectName in
            self?.idlePanel.show(
                idleSeconds: idleSeconds,
                subjectName: subjectName,
                onKeep: {},
                onTrim: { [weak self] in _ = self?.engine.trimIdle(seconds: idleSeconds) }
            )
        }
        trackMenuBarAndAmbient()
        configureServer()
        configureHotKey()

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.engine.tick()
                self?.updateGoalReminders()
            }
        }
        dayObserver = NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.updateGoalReminders() }
        }
        trackGoalReminders()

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
            guard index < tabs.count else {
                checkStats(StatsSection.allCases[...])
                return
            }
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

    #if DEBUG
    /// Opens Stats on each section and prints its size, window-button position and scroll areas.
    private func checkStats(_ sections: ArraySlice<StatsSection>) {
        guard let section = sections.first else { NSApp.terminate(nil); return }
        windows?.debugDiscardStatsWindow()
        windows?.showStats(section: section)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
            for window in NSApp.windows where window.isVisible && window.styleMask.contains(.miniaturizable) {
                guard let close = window.standardWindowButton(.closeButton) else { continue }
                let button = close.convert(close.bounds, to: nil)
                var bottoms: [Int] = []
                var queue = window.contentView.map { [$0] } ?? []
                while let view = queue.popLast() {
                    // A negative bottom means a scroll area is cut off by the window.
                    if view is NSScrollView { bottoms.append(Int(view.convert(view.bounds, to: nil).minY)) }
                    queue += view.subviews
                }
                print("CHECK Stats \(section.rawValue): size=\(Int(window.frame.width))x\(Int(window.frame.height)) "
                      + "closeButton=(\(Int(button.minX)), \(Int(window.frame.height - button.maxY)) from top) "
                      + "scrollBottoms=\(bottoms)")
            }
            checkStats(sections.dropFirst())
        }
    }
    #endif

    /// Applies every shared environment object to a SwiftUI view.
    func inject<V: View>(_ view: V) -> some View {
        view
            .environment(engine)
            .environment(popoverClock)
            .environment(store)
            .environment(prefs)
            .environment(router)
            .environment(server)
            .environment(launchAtLogin)
            .modelContainer(container)
    }

    // MARK: - Goal reminders

    /// Reschedules whenever the goals, ticks or reminder settings change. Days without goals get no reminder.
    private func trackGoalReminders() {
        withObservationTracking {
            updateGoalReminders()
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackGoalReminders() }
        }
    }

    private func updateGoalReminders() {
        let now = Date.now
        let day = StudyDay.of(now)
        let book = prefs.habitBook
        let list = book.habits(on: day)
        let left = list.filter { !book.isDone($0, on: day) }.map { book.name(of: $0, on: day) }
        let minutes = prefs.goalReminderMinutes
        let dates = prefs.goalReminderOn && !book.standing.isEmpty
            ? HabitBook.reminderDates(now: now, minutesAfterMidnight: minutes, todayComplete: left.isEmpty,
                                       hasGoals: { !book.habits(on: $0).isEmpty })
            : []
        notifier.scheduleGoalReminders(at: dates, todayLeft: left)
        scheduleDayRollover()
    }

    /// The study day changes at 4 AM, which no notification announces, so look again then.
    private func scheduleDayRollover() {
        rolloverItem?.cancel()
        guard let next = Calendar.current.nextDate(after: .now, matching: DateComponents(hour: StudyDay.resetHour),
                                                   matchingPolicy: .nextTime) else { return }
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.updateGoalReminders() }
        }
        rolloverItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + next.timeIntervalSinceNow + 1, execute: item)
    }

    private func trackMenuBarAndAmbient() {
        withObservationTracking {
            ambient.update(mode: prefs.ambientSound, isActivelyFocusing: engine.isActivelyFocusing)
            _ = prefs.showTopicInMenuBar
            _ = prefs.idleCheckEnabled
            statusItem?.update()
            idleMonitor?.sessionChanged()
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackMenuBarAndAmbient() }
        }
    }

    private func handleOptionClick() {
        if engine.focusRun != nil {
            engine.togglePause()
        } else if let subject = store.nextSubjectID(preferring: prefs.lastSubjectID) {
            let minutes = prefs.lastLengthIsCustom
                ? Preferences.clampSession(prefs.lastSessionMinutes)
                : Preferences.nearest(prefs.lastSessionMinutes, in: prefs.focusPresets)
            engine.startFocus(subjectID: subject, minutes: minutes)
        }
    }

    private func buildQuickMenu() -> NSMenu {
        let menu = NSMenu()
        switch engine.phase {
        case .idle:
            if let subject = store.nextSubjectID(preferring: prefs.lastSubjectID) {
                let minutes = prefs.lastLengthIsCustom
                    ? Preferences.clampSession(prefs.lastSessionMinutes)
                    : Preferences.nearest(prefs.lastSessionMinutes, in: prefs.focusPresets)
                menu.addItem(makeMenuItem("Start Focus · \(store.subjectName(subject)) (\(minutes)m)") { [weak self] in
                    self?.engine.startFocus(subjectID: subject, minutes: minutes)
                })
                menu.addItem(.separator())
            }
        case .focusing(let run):
            menu.addItem(makeMenuItem(run.isPaused ? "Resume Session" : "Pause Session") { [weak self] in
                self?.engine.togglePause()
            })
            menu.addItem(makeMenuItem("Stop Session") { [weak self] in
                self?.engine.stop()
            })
            let soundSub = NSMenu()
            for mode in AmbientSoundMode.allCases {
                let item = makeMenuItem(mode.label) { [weak self] in
                    self?.prefs.ambientSound = mode
                }
                item.state = prefs.ambientSound == mode ? .on : .off
                soundSub.addItem(item)
            }
            let soundItem = NSMenuItem(title: "Ambient Sound", action: nil, keyEquivalent: "")
            soundItem.submenu = soundSub
            menu.addItem(soundItem)
            menu.addItem(.separator())
        case .onBreak:
            for extra in engine.breakExtensionOptions {
                menu.addItem(makeMenuItem("Break +\(extra) min") { [weak self] in self?.extendBreakAndShow(extra) })
            }
            menu.addItem(makeMenuItem("Skip Break") { [weak self] in self?.engine.skipBreak() })
            if let subject = store.nextSubjectID(preferring: prefs.lastSubjectID) {
                menu.addItem(makeMenuItem("Start \(store.subjectName(subject))") { [weak self] in
                    guard let self else { return }
                    self.engine.startFocus(subjectID: subject, minutes: self.prefs.lastSessionMinutes)
                })
            }
            menu.addItem(.separator())
        }

        menu.addItem(makeMenuItem("Stats…") { [weak self] in self?.router.openStats() })
        menu.addItem(makeMenuItem("Settings…") { [weak self] in self?.router.openSettings(.general) })
        menu.addItem(.separator())
        menu.addItem(makeMenuItem("Quit Focus") { [weak self] in self?.router.quit() })
        return menu
    }

    private func makeMenuItem(_ title: String, action: @escaping () -> Void) -> NSMenuItem {
        let box = MenuActionBox(action)
        let item = NSMenuItem(title: title, action: #selector(MenuActionBox.invoke), keyEquivalent: "")
        item.target = box
        item.representedObject = box
        return item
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
            idlePanel.dismiss()
            breakCountdownPanel.dismiss()
            breakOverPanel.dismiss()
            showRating(pending)
        case .ratingRequested(let pending):
            showRating(pending)
        case .breakEnded(let overdue):
            breakCountdownPanel.dismiss()
            if !overdue { chimes.play(.breakEnd) }
            showBreakOver()
        case .stopped:
            warningPanel.dismiss()
            idlePanel.dismiss()
            breakCountdownPanel.dismiss()
        }
    }

    private func extendBreakAndShow(_ minutes: Int) {
        if engine.extendBreak(minutes: minutes), engine.pendingRating == nil {
            breakCountdownPanel.show(engine: engine)
        }
    }

    private func showRating(_ pending: PendingRating) {
        let engine = engine
        let breakMinutes = engine.breakRun.map { Int(($0.duration / 60).rounded()) }
        let topics = store.snapshots.first(where: { $0.id == pending.sessionID })?.topics
        let name = topics.map(store.topicNames) ?? store.subjectName(pending.subjectID)
        ratingPanel.show(engine: engine, pending: pending, subjectName: name,
                         breakMinutes: breakMinutes) { [weak self] rating, note in
            engine.rate(rating, note: note)
            if engine.breakRun != nil {
                self?.breakCountdownPanel.show(engine: engine)
            }
        }
    }

    /// Floating "Break's over" prompt. Repeats the subject and length you just used.
    private func showBreakOver() {
        guard let subjectID = store.nextSubjectID(preferring: prefs.lastSubjectID) else { return }
        let minutes = prefs.lastSessionMinutes
        let engine = engine
        let prefs = prefs
        breakOverPanel.show(store: store, engine: engine, subjectID: subjectID,
                            minutes: minutes, breakMinutes: prefs.lastBreakMinutes,
                            focusOptions: prefs.focusPresets, breakOptions: prefs.breakPresets,
                            below: { [weak self] screen in self?.ratingPanel.visibleWindow(on: screen) },
                            onExtendBreak: { [weak self] extra in self?.extendBreakAndShow(extra) }) { topic, minutes, breakMinutes in
            prefs.lastSubjectID = topic
            prefs.lastSessionMinutes = minutes
            prefs.lastLengthIsCustom = !prefs.focusPresets.contains(minutes)
            prefs.lastBreakMinutes = breakMinutes
            engine.startFocus(subjectID: topic, minutes: minutes)
        }
    }

    /// Quitting stops reminders and tracking, so a stray click shouldn't do it.
    private func askBeforeQuitting() {
        popover?.close()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Quit Focus?"
        alert.informativeText = engine.focusRun != nil
            ? "A session is in progress. Distraction warnings stop, and the timer doesn't count while Focus is closed. You can resume when you open it again."
            : "Reminders, distraction warnings and the menu bar timer stop until you open Focus again."
        alert.addButton(withTitle: "Cancel") // First button: Return keeps the app running.
        alert.addButton(withTitle: "Quit").hasDestructiveAction = true
        NSApp.activate()
        if alert.runModal() == .alertSecondButtonReturn { NSApp.terminate(nil) }
    }

    private func askAboutRecovery(_ info: RecoveryInfo) {
        let alert = NSAlert()
        alert.messageText = "You had a session in progress"
        // After a long gap (an overnight shutdown, say) the session is long over, so saving is the safe default.
        let gap = Date.now.timeIntervalSince(info.savedAt)
        let isStale = !info.isPaused && gap > 30 * 60
        var text = "\(store.subjectName(info.subjectID)), \(Fmt.duration(info.focusedSeconds)) of "
            + "\(Fmt.duration(info.plannedSeconds)) done."
        if isStale { text += " Focus was closed for \(Fmt.duration(gap))." }
        if info.isPaused {
            alert.messageText = "You had a paused session"
            text += " Restore it paused, or save it as incomplete?"
        } else {
            text += " Resume it, or save it as incomplete?"
        }
        let restoreTitle = info.isPaused ? "Restore Paused" : "Resume"
        alert.informativeText = text
        alert.addButton(withTitle: isStale ? "Save as Incomplete" : restoreTitle) // First button: Return.
        alert.addButton(withTitle: isStale ? restoreTitle : "Save as Incomplete")
        NSApp.activate()
        let response = alert.runModal()
        let firstChosen = response == .alertFirstButtonReturn
        engine.resolveRecovery(resume: isStale ? !firstChosen : firstChosen)
    }

    // MARK: - Bridge & hotkey

    /// Copies the extension where Edge can load it, with the token that lets it talk to the bridge.
    private func revealExtension() {
        ExtensionInstaller.revealInFinder(token: prefs.bridgeToken)
    }

    private func configureServer() {
        let engine = engine
        let prefs = prefs
        let store = store
        server.expectedToken = { prefs.bridgeToken }
        server.statusProvider = {
            let now = Date()
            let run = engine.focusRun
            let strictness = prefs.distractionStrictness
            let topicAllowed = run.map { prefs.allowedTargets(for: $0.currentSubjectID) } ?? []
            return BridgeStatus(
                inSession: run != nil,
                active: engine.isActivelyFocusing,
                remainingSeconds: run.map { Int($0.remaining(at: now).rounded(.up)) },
                subject: run.map { store.subjectName($0.currentSubjectID) },
                distractingSites: prefs.distractingSites,
                continuedTargets: run.map {
                    Array($0.activeAllowedTargets(at: now, strictness: strictness, topicAllowed: topicAllowed)).sorted()
                } ?? [],
                strictness: strictness,
                waitSeconds: strictness.waitSeconds,
                canUsePurposePass: engine.canUsePurposePass,
                continuePassMinutes: strictness.continuePassMinutes
            )
        }
        server.slipHandler = { slip in
            if slip.purpose == true {
                engine.allowTarget(slip.target, kind: slip.kind)
            } else {
                engine.recordSlip(kind: slip.kind, target: slip.target, continued: slip.continued)
            }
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

private final class MenuActionBox: NSObject {
    private let closure: () -> Void
    init(_ closure: @escaping () -> Void) { self.closure = closure }
    @objc func invoke() { closure() }
}
