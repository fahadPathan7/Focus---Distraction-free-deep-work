import AppKit
import Observation

/// The single source of truth for session state.
///
/// `idle → focusing ⇄ (paused) → onBreak → idle`, plus a pending rating and a short undo
/// window after stopping early. Views only render this; every change goes through here.
@Observable
final class SessionEngine {
    static let minimumSavedSeconds: Double = 5 * 60
    static let earlyCompletionRatio: Double = 0.80
    static let undoWindow: TimeInterval = 5
    static let overdueThreshold: TimeInterval = 60
    static let maxBreakExtensionMinutes = 10

    static let intentionLimit = 30
    static let noteLimit = 80
    private var intentionDraft = ""
    var nextIntention: String {
        get { intentionDraft }
        set {
            intentionDraft = String(newValue.prefix(Self.intentionLimit))
                .replacingOccurrences(of: #"\R"#, with: " ", options: .regularExpression)
        }
    }

    /// One-off app bundleIDs / website domains allowed for the next session before it starts.
    var nextAllowedTargets: Set<String> = []

    private(set) var phase: EnginePhase = .idle
    private(set) var pendingRating: PendingRating?
    private(set) var undo: UndoInfo?
    /// Most recently finished break, kept while idle so "Break's over" can show elapsed/idle time and remaining +5/+10m allowance.
    private(set) var lastCompletedBreak: BreakRun?

    /// Break length in minutes, read when a break would start. 0 means no break.
    @ObservationIgnored var breakMinutes: () -> Int = { 10 }
    /// Current distraction strictness mode.
    @ObservationIgnored var distractionStrictness: () -> DistractionStrictness = { .gentle }
    @ObservationIgnored var onEvent: ((EngineEvent) -> Void)?
    @ObservationIgnored var onLinkedGoalCompleted: ((UUID, Date) -> Void)?
    /// Called after every state change and on every timer tick (drives the menu bar).
    @ObservationIgnored var onTick: (() -> Void)?

    @ObservationIgnored private let clock: AppClock
    @ObservationIgnored private let recorder: SessionRecorder
    @ObservationIgnored private let notifier: EngineNotifying
    @ObservationIgnored private let stateStore: EngineStateStoring
    @ObservationIgnored private let autoTick: Bool
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastPersist = Date.distantPast
    @ObservationIgnored private var recovering: (run: FocusRun, savedAt: Date)?

    init(clock: AppClock, recorder: SessionRecorder, notifier: EngineNotifying,
         stateStore: EngineStateStoring, autoTick: Bool = true) {
        self.clock = clock
        self.recorder = recorder
        self.notifier = notifier
        self.stateStore = stateStore
        self.autoTick = autoTick
    }

    // MARK: - Derived state

    var focusRun: FocusRun? {
        if case .focusing(let run) = phase { return run }
        return nil
    }

    var breakRun: BreakRun? {
        if case .onBreak(let run) = phase { return run }
        return nil
    }

    /// Focusing and not paused: the only state where distractions are warned about.
    var isActivelyFocusing: Bool { focusRun.map { !$0.isPaused } ?? false }

    func hasContinued(_ target: String) -> Bool {
        isTargetAllowed(target)
    }

    /// Whether `target` is currently allowed (via topic exceptions, pre-start exceptions, study pass, or active timed pass).
    func isTargetAllowed(_ target: String, topicAllowed: Set<String> = []) -> Bool {
        guard let run = focusRun else { return false }
        return run.activeAllowedTargets(at: clock.now, strictness: distractionStrictness(),
                                        topicAllowed: topicAllowed).contains(target)
    }

    /// Whether the user can still use an "I Need This" pass in the current session.
    var canUsePurposePass: Bool {
        guard let run = focusRun else { return true }
        return run.canUsePurposePass(strictness: distractionStrictness())
    }

    // MARK: - Actions

    func startFocus(subjectID: UUID, minutes: Int, goalID: UUID? = nil, preset: GoalFocusPreset? = nil) {
        finalizeUndo()
        pendingRating?.resumable = nil
        lastCompletedBreak = nil
        let now = clock.now
        let intention = (preset?.intention ?? nextIntention).trimmingCharacters(in: .whitespacesAndNewlines)
        if preset == nil { nextIntention = "" }
        var run = FocusRun(sessionID: UUID(), subjectID: subjectID,
                           plannedSeconds: Double(max(1, minutes) * 60),
                           startedAt: now, runningSince: now, accumulated: 0,
                           intention: intention.isEmpty ? nil : intention, gaps: [])
        run.originalBreak = preset?.breakMinutes
        run.linkedGoalID = goalID
        let preAllowed: Set<String>
        if let preset {
            preAllowed = Set(preset.allowedTargets ?? [])
        } else {
            preAllowed = nextAllowedTargets
            nextAllowedTargets.removeAll()
        }
        if !preAllowed.isEmpty {
            run.preAllowedTargets = Array(preAllowed).sorted()
        }
        notifier.cancelAll()
        phase = .focusing(run)
        if let end = run.endsAt { notifier.scheduleFocusEnd(at: end, run: run) }
        changed()
    }

    func correctTopic(sessionID: UUID, expectedTopics: TopicTimeline, segment: Int, subjectID: UUID) -> Bool {
        guard var run = focusRun, run.sessionID == sessionID, run.topics == expectedTopics,
              run.focused(at: clock.now) < run.plannedSeconds else { return false }
        var topics = run.topics
        guard topics.correct(segment: segment, subjectID: subjectID),
              let initial = topics.initialSubjectID else { return false }
        run.subjectID = initial
        run.topicChanges = topics.changes
        phase = .focusing(run)
        if let end = run.endsAt { notifier.scheduleFocusEnd(at: end, run: run) }
        changed()
        return true
    }

    func pause() {
        guard var run = focusRun, !run.isPaused else { return }
        run.accumulated = run.focused(at: clock.now)
        run.runningSince = nil
        run.pausedAt = clock.now
        phase = .focusing(run)
        notifier.cancelAll()
        changed()
    }

    func resume() {
        guard var run = focusRun, run.isPaused else { return }
        if let pausedAt = run.pausedAt { run.noteInterruption(from: pausedAt, to: clock.now, at: run.accumulated) }
        run.pausedAt = nil
        run.runningSince = clock.now
        phase = .focusing(run)
        if let end = run.endsAt { notifier.scheduleFocusEnd(at: end, run: run) }
        changed()
    }

    func togglePause() {
        guard let run = focusRun else { return }
        run.isPaused ? resume() : pause()
    }

    /// True when a manually stopped session reached at least 80% of its planned duration (and ≥ 5 min).
    static func isEarlyCompletion(focused: Double, planned: Double) -> Bool {
        focused >= minimumSavedSeconds && planned > 0 && (focused / planned) >= earlyCompletionRatio
    }

    /// Stops early. Reaching ≥ 80% of planned time counts as completed and starts the intended break
    /// once the 5-second undo window passes. Shorter sessions (≥ 5 min) are saved as wrapped-up early.
    func stop() {
        guard let run = focusRun else { return }
        finalizeUndo()
        let now = clock.now
        let focused = run.focused(at: now)
        notifier.cancelAll()
        let shouldRecord = focused >= Self.minimumSavedSeconds
        let completedEarly = Self.isEarlyCompletion(focused: focused, planned: run.plannedSeconds)
        if shouldRecord {
            var finished = run.finished(endedAt: now, focused: focused, completed: completedEarly)
            if completedEarly {
                finished.plannedMinutes = max(1, Int((focused / 60).rounded()))
            }
            recorder.record(finished)
        }
        undo = UndoInfo(run: run, recorded: shouldRecord, completedEarly: completedEarly,
                        focusedSeconds: focused,
                        expiresAt: now.addingTimeInterval(Self.undoWindow))
        phase = .idle
        onEvent?(.stopped)
        changed()
    }

    /// Restores the stopped session as if it had never been stopped.
    func undoStop() {
        guard let info = undo else { return }
        undo = nil
        if info.recorded { recorder.deleteSession(id: info.run.sessionID) }
        phase = .focusing(info.run)
        if let end = info.run.endsAt { notifier.scheduleFocusEnd(at: end, run: info.run) }
        changed()
        tick()
    }

    func skipBreak() {
        guard breakRun != nil else { return }
        notifier.cancelAll()
        lastCompletedBreak = nil
        phase = .idle
        changed()
    }

    /// Starts a fresh break of `minutes` when idle (e.g. optional 5m/10m break after a shorter stop).
    @discardableResult
    func startBreak(minutes: Int) -> Bool {
        guard minutes > 0, focusRun == nil, breakRun == nil else { return false }
        let now = clock.now
        let endsAt = now.addingTimeInterval(Double(minutes * 60))
        lastCompletedBreak = nil
        phase = .onBreak(BreakRun(startedAt: now, endsAt: endsAt))
        notifier.scheduleBreakEnd(at: endsAt)
        changed()
        return true
    }

    /// Remaining break extension choices (`[5, 10]`, `[5]`, or `[]`), capped at 10 minutes total per break cycle.
    var breakExtensionOptions: [Int] {
        guard focusRun == nil else { return [] }
        let used = breakRun?.extendedMinutes ?? lastCompletedBreak?.extendedMinutes ?? 0
        return [5, 10].filter { $0 + used <= Self.maxBreakExtensionMinutes }
    }

    /// Adds `minutes` to the current break, or starts a fresh break extension when a break just ended (up to +10m total).
    @discardableResult
    func extendBreak(minutes: Int) -> Bool {
        guard breakExtensionOptions.contains(minutes) else { return false }
        finalizeUndo()
        let now = clock.now
        let delta = Double(minutes * 60)
        let used = breakRun?.extendedMinutes ?? lastCompletedBreak?.extendedMinutes ?? 0
        if var running = breakRun, running.endsAt > now {
            running.endsAt = running.endsAt.addingTimeInterval(delta)
            running.extendedMinutes = used + minutes
            lastCompletedBreak = nil
            phase = .onBreak(running)
            notifier.scheduleBreakEnd(at: running.endsAt)
        } else {
            let prior = lastCompletedBreak?.totalDuration
            let endsAt = now.addingTimeInterval(delta)
            lastCompletedBreak = nil
            phase = .onBreak(BreakRun(startedAt: now, endsAt: endsAt,
                                      extendedMinutes: used + minutes,
                                      priorSeconds: prior))
            notifier.scheduleBreakEnd(at: endsAt)
        }
        changed()
        return true
    }

    /// Subtracts `seconds` of idle away-time from the active focus session and records the gap.
    @discardableResult
    func trimIdle(seconds: Double) -> Bool {
        guard seconds > 0, var run = focusRun else { return false }
        let now = clock.now
        let currentFocused = run.focused(at: now)
        let trimmed = min(currentFocused, seconds)
        guard trimmed > 0 else { return false }
        let newFocused = max(0, currentFocused - trimmed)
        run.accumulated = newFocused
        run.noteInterruption(from: now.addingTimeInterval(-trimmed), to: now, at: newFocused)
        if !run.isPaused { run.runningSince = now }
        phase = .focusing(run)
        notifier.cancelAll()
        if let end = run.endsAt { notifier.scheduleFocusEnd(at: end, run: run) }
        changed()
        return true
    }

    static let extensionWindow: TimeInterval = 60

    func extensionOptions(for id: UUID, at now: Date) -> [Int] {
        guard let pending = pendingRating, pending.completed, pending.sessionID == id,
              let run = pending.resumable, run.sessionID == id, let end = run.endsAt,
              focusRun == nil, undo == nil,
              (0..<Self.extensionWindow).contains(now.timeIntervalSince(end)) else { return [] }
        return [5, 10, 15].filter { $0 + (run.extendedMinutes ?? 0) <= 15 }
    }

    @discardableResult
    func extend(sessionID: UUID, minutes: Int) -> Bool {
        let now = clock.now
        guard extensionOptions(for: sessionID, at: now).contains(minutes),
              var run = pendingRating?.resumable, let end = run.endsAt,
              let topics = recorder.reopenSession(id: sessionID) else { return false }
        run.subjectID = topics.initialSubjectID ?? run.subjectID
        run.topicChanges = topics.changes
        run.accumulated = run.plannedSeconds
        run.noteInterruption(from: end, to: now, at: run.accumulated)
        run.extendedMinutes = (run.extendedMinutes ?? 0) + minutes
        run.plannedSeconds += Double(minutes * 60)
        run.runningSince = now
        pendingRating = nil
        phase = .focusing(run)
        changed()
        notifier.cancelAll()
        if let end = run.endsAt { notifier.scheduleFocusEnd(at: end, run: run) }
        return true
    }

    /// `nil` skips rating. An optional reflection `note` is stored even if rating is skipped.
    func rate(_ rating: Int?, note: String? = nil) {
        guard let pending = pendingRating else { return }
        if let rating { recorder.setRating(min(5, max(1, rating)), sessionID: pending.sessionID) }
        if let note {
            let cleaned = String(note.replacingOccurrences(of: #"\R"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(Self.noteLimit))
            if !cleaned.isEmpty {
                recorder.setNote(cleaned, sessionID: pending.sessionID)
            }
        }
        pendingRating = nil
        changed()
    }

    func recordSlip(kind: SlipKind, target: String, continued: Bool) {
        guard var run = focusRun else { return }
        let strictness = distractionStrictness()
        let effectiveContinued = continued && strictness.allowsContinue
        run.slips.append(SlipDraft(at: clock.now, kind: kind, target: target, continued: effectiveContinued))
        if effectiveContinued, let passDuration = strictness.continuePassSeconds {
            var passes = run.temporaryPasses ?? [:]
            passes[target] = clock.now.addingTimeInterval(passDuration)
            run.temporaryPasses = passes
        }
        phase = .focusing(run)
        changed()
    }

    /// "I need this": kept in the history as a note, never as a slip, and the target isn't warned about again this session.
    @discardableResult
    func allowTarget(_ target: String, kind: SlipKind) -> Bool {
        guard var run = focusRun, run.canUsePurposePass(strictness: distractionStrictness()) else { return false }
        run.slips.append(SlipDraft(at: clock.now, kind: kind, target: target, continued: false, needed: true))
        phase = .focusing(run)
        changed()
        return true
    }

    // MARK: - Time

    /// Checks for transitions. Driven by a timer, by wake-from-sleep, and directly by tests.
    func tick() {
        let now = clock.now
        if let info = undo, now >= info.expiresAt { finalizeUndo() }

        switch phase {
        case .focusing(let run):
            if !run.isPaused, run.remaining(at: now) <= 0 {
                completeFocus(run, now: now)
                return // changed() already refreshed the menu and scheduled the break.
            }
        case .onBreak(let breakRun):
            if now >= breakRun.endsAt {
                lastCompletedBreak = breakRun
                phase = .idle
                onEvent?(.breakEnded(overdue: now.timeIntervalSince(breakRun.endsAt) > Self.overdueThreshold))
                changed()
                return
            }
        case .idle:
            break
        }

        if isActivelyFocusing, now.timeIntervalSince(lastPersist) >= 15 { persistNow() }
        onTick?()
        updateTimer()
    }

    private func completeFocus(_ run: FocusRun, now: Date) {
        let endedAt = run.endsAt ?? now
        recorder.record(run.finished(endedAt: endedAt, focused: run.plannedSeconds, completed: true))
        if let goalID = run.linkedGoalID { onLinkedGoalCompleted?(goalID, StudyDay.of(run.startedAt)) }
        let minutes = run.originalBreak ?? max(0, breakMinutes())
        var candidate = run
        candidate.originalBreak = minutes
        let eligible = (run.extendedMinutes ?? 0) < 15 && now.timeIntervalSince(endedAt) < Self.extensionWindow
        let pending = PendingRating(sessionID: run.sessionID, subjectID: run.subjectID,
                                    focusedSeconds: run.plannedSeconds,
                                    continuedSlips: run.slips.filter(\.continued).count,
                                    completed: true, resumable: eligible ? candidate : nil, intention: run.intention)
        let breakEnd = endedAt.addingTimeInterval(Double(minutes * 60))
        if minutes > 0, breakEnd > now {
            lastCompletedBreak = nil
            phase = .onBreak(BreakRun(startedAt: endedAt, endsAt: breakEnd))
            notifier.scheduleBreakEnd(at: breakEnd)
        } else {
            lastCompletedBreak = nil
            phase = .idle
        }
        pendingRating = pending
        onEvent?(.focusCompleted(pending))
        changed()
    }

    private func finalizeUndo() {
        guard let info = undo else { return }
        undo = nil
        guard info.recorded else { return }
        let pending = PendingRating(sessionID: info.run.sessionID, subjectID: info.run.subjectID,
                                    focusedSeconds: info.focusedSeconds,
                                    continuedSlips: info.run.slips.filter(\.continued).count,
                                    completed: info.completedEarly, intention: info.run.intention)
        if info.completedEarly {
            if let goalID = info.run.linkedGoalID {
                onLinkedGoalCompleted?(goalID, StudyDay.of(info.run.startedAt))
            }
            let minutes = info.run.originalBreak ?? max(0, breakMinutes())
            let now = clock.now
            if minutes > 0 {
                let breakEnd = now.addingTimeInterval(Double(minutes * 60))
                lastCompletedBreak = nil
                phase = .onBreak(BreakRun(startedAt: now, endsAt: breakEnd))
                notifier.scheduleBreakEnd(at: breakEnd)
            }
            pendingRating = pending
            persistNow()
            onEvent?(.focusCompleted(pending))
            changed()
        } else {
            pendingRating = pending
            // Undo expiry leaves the engine idle, with no upcoming checkpoint.
            persistNow()
            onEvent?(.ratingRequested(pending))
        }
    }

    private func changed() {
        persistNow()
        onTick?()
        updateTimer()
    }

    /// The menu rounds remaining time up. Align the next tick to when that number
    /// changes, even after a fractional pause, delayed callback or wake from sleep.
    func nextTickDate(at now: Date) -> Date? {
        if let undo { return undo.expiresAt }
        guard let end = focusRun?.endsAt ?? breakRun?.endsAt else { return nil }
        let seconds = end.timeIntervalSince(now)
        let minuteTick = end.addingTimeInterval(-max(0, seconds.rounded(.up) - 1))
        if let passExpiry = focusRun?.nextPassExpiry(after: now) {
            return min(minuteTick, passExpiry)
        }
        return minuteTick
    }

    private func updateTimer() {
        guard autoTick else { return }
        timer?.invalidate()
        timer = nil
        guard let date = nextTickDate(at: clock.now) else { return }
        let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    #if DEBUG
    /// Snapshot mode only: jump straight to a state.
    func debugSet(phase: EnginePhase, pendingRating: PendingRating? = nil, undo: UndoInfo? = nil) {
        self.phase = phase
        self.pendingRating = pendingRating
        self.undo = undo
    }
    #endif

    // MARK: - Persistence & recovery

    func persistNow() {
        lastPersist = clock.now
        if phase == .idle, pendingRating == nil {
            stateStore.save(nil)
        } else {
            stateStore.save(PersistedEngineState(phase: phase, pendingRating: pendingRating, savedAt: clock.now))
        }
    }

    /// Restores state saved by a previous launch. Returns info when an interrupted focus
    /// session needs the user's decision (`resolveRecovery`).
    func restorePersistedState() -> RecoveryInfo? {
        guard let state = stateStore.load() else { return nil }
        pendingRating = state.pendingRating
        switch state.phase {
        case .idle:
            changed()
            return nil
        case .onBreak(let breakRun):
            if breakRun.endsAt > clock.now {
                phase = .onBreak(breakRun)
                notifier.scheduleBreakEnd(at: breakRun.endsAt)
            }
            changed()
            return nil
        case .focusing(let run):
            // A "session complete" reminder from before the shutdown would now be wrong.
            notifier.cancelAll()
            recovering = (run, state.savedAt)
            return RecoveryInfo(subjectID: run.currentSubjectID, focusedSeconds: run.focused(at: state.savedAt),
                                plannedSeconds: run.plannedSeconds, isPaused: run.isPaused, savedAt: state.savedAt)
        }
    }

    /// Resume continues from where the app left off (time while it wasn't running isn't counted).
    func resolveRecovery(resume: Bool) {
        guard let (run, savedAt) = recovering else { return }
        recovering = nil
        let focused = run.focused(at: savedAt)
        if resume {
            var restored = run
            restored.accumulated = focused
            // Time with the app closed is an interruption too (a paused run notes it on resume).
            if !run.isPaused { restored.noteInterruption(from: savedAt, to: clock.now, at: focused) }
            restored.runningSince = run.isPaused ? nil : clock.now
            phase = .focusing(restored)
            if let end = restored.endsAt { notifier.scheduleFocusEnd(at: end, run: restored) }
        } else {
            if focused >= Self.minimumSavedSeconds {
                recorder.record(run.finished(endedAt: savedAt, focused: focused, completed: false))
            }
            phase = .idle
        }
        changed()
        tick()
    }
}
