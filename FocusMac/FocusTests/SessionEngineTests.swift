import Foundation
import Testing
@testable import Focus

@Suite("Session engine")
struct SessionEngineTests {
    let subject = UUID()

    @Test func intentionIsLimitedAndUsedOnce() {
        let h = EngineHarness()
        let limit = String(repeating: "👩🏽‍💻", count: 30)
        h.engine.nextIntention = limit + "extra"
        #expect(h.engine.nextIntention == limit)
        h.engine.startFocus(subjectID: subject, minutes: 25)
        #expect(h.engine.nextIntention.isEmpty)
        h.clock.advance(1500)
        h.engine.tick()
        #expect(h.recorder.recorded.first?.intention == limit)
        h.engine.nextIntention = "  \n  "
        h.engine.startFocus(subjectID: subject, minutes: 25)
        #expect(h.engine.focusRun?.intention == nil)
    }

    @Test func linkedPresetChecksOnlyAfterCompletionAndKeepsItsBreakAcrossRecovery() throws {
        let h = EngineHarness(breakMinutes: 5)
        let goalID = UUID()
        let preset = GoalFocusPreset(subjectID: subject, minutes: 45, breakMinutes: 10,
                                     intention: "Finnish learning")
        var completed: [(UUID, Date)] = []
        h.engine.onLinkedGoalCompleted = { completed.append(($0, $1)) }
        h.engine.startFocus(subjectID: subject, minutes: preset.minutes, goalID: goalID, preset: preset)
        #expect(h.engine.focusRun?.linkedGoalID == goalID)
        #expect(h.engine.focusRun?.originalBreak == 10)
        #expect(h.engine.focusRun?.intention == "Finnish learning")
        h.clock.advance(60)
        h.engine.pause()
        let reopened = SessionEngine(clock: h.clock, recorder: h.recorder, notifier: h.notifier,
                                     stateStore: h.store, autoTick: false)
        reopened.onLinkedGoalCompleted = { completed.append(($0, $1)) }
        _ = try #require(reopened.restorePersistedState())
        reopened.resolveRecovery(resume: true)
        reopened.resume()
        h.clock.advance(44 * 60)
        reopened.tick()
        #expect(completed.count == 1)
        #expect(completed.first?.0 == goalID)
        #expect(completed.first?.1 == StudyDay.of(h.clock.now.addingTimeInterval(-45 * 60)))
        #expect(abs((reopened.breakRun?.duration ?? 0) - 10 * 60) < 0.001)
    }

    @Test func stoppingLinkedPresetEarlyLeavesGoalUnchecked() {
        let h = EngineHarness()
        let preset = GoalFocusPreset(subjectID: subject, minutes: 45, breakMinutes: 10, intention: "")
        var completions = 0
        h.engine.onLinkedGoalCompleted = { _, _ in completions += 1 }
        h.engine.startFocus(subjectID: subject, minutes: 45, goalID: UUID(), preset: preset)
        h.clock.advance(10 * 60)
        h.engine.stop()
        #expect(completions == 0)
        #expect(h.recorder.recorded.first?.completed == false)
    }

    @Test func longPauseRestoresPausedWithoutCountingDowntime() throws {
        let h = EngineHarness()
        h.engine.nextIntention = " Review notes "
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.clock.advance(420)
        h.engine.pause()
        h.clock.advance(7200)
        let reopened = SessionEngine(clock: h.clock, recorder: h.recorder, notifier: h.notifier,
                                     stateStore: h.store, autoTick: false)
        let info = try #require(reopened.restorePersistedState())
        #expect(info.isPaused)
        #expect(info.focusedSeconds == 420)
        reopened.resolveRecovery(resume: true)
        #expect(reopened.focusRun?.intention == "Review notes")
        #expect(reopened.focusRun?.isPaused == true)
        #expect(reopened.nextTickDate(at: h.clock.now) == nil)
        reopened.resume()
        #expect(reopened.focusRun?.remaining(at: h.clock.now) == 1080)
    }

    @Test func earlyStopRatingSurvivesRelaunchAfterUndoExpires() throws {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.clock.advance(360)
        h.engine.stop()
        #expect(h.store.state?.pendingRating == nil)
        h.clock.advance(SessionEngine.undoWindow)
        h.engine.tick()
        let pending = try #require(h.engine.pendingRating)
        let reopened = SessionEngine(clock: h.clock, recorder: h.recorder, notifier: h.notifier,
                                     stateStore: h.store, autoTick: false)
        #expect(reopened.restorePersistedState() == nil)
        #expect(reopened.pendingRating == pending)
        reopened.rate(4)
        #expect(h.recorder.ratings[pending.sessionID] == 4)
        #expect(h.store.state == nil)
    }

    @Test func schedulesOnlyVisibleCountdownChangesAndUndoExpiry() {
        let h = EngineHarness(breakMinutes: 5)
        let start = h.clock.now
        #expect(h.engine.nextTickDate(at: start) == nil)
        h.engine.startFocus(subjectID: subject, minutes: 25)
        #expect(h.engine.nextTickDate(at: start) == start.addingTimeInterval(1))
        h.clock.advance(2.75)
        #expect(h.engine.nextTickDate(at: h.clock.now) == start.addingTimeInterval(3))
        h.engine.pause()
        let saved = h.store.state?.savedAt
        h.clock.advance(90)
        h.engine.tick()
        #expect(h.engine.nextTickDate(at: h.clock.now) == nil)
        #expect(h.store.state?.savedAt == saved)
        h.engine.resume()
        #expect(h.engine.nextTickDate(at: h.clock.now) == h.clock.now.addingTimeInterval(0.25))
        h.engine.stop()
        #expect(h.engine.nextTickDate(at: h.clock.now) == h.clock.now.addingTimeInterval(5))
        h.clock.advance(5)
        h.engine.tick()
        #expect(h.engine.undo == nil)
        #expect(h.engine.nextTickDate(at: h.clock.now) == nil)
    }

    @Test func delayedTickKeepsOriginalBreakDeadlineAndRefreshesOnce() {
        let h = EngineHarness(breakMinutes: 5)
        let start = h.clock.now
        h.engine.startFocus(subjectID: subject, minutes: 25)
        var refreshes = 0
        h.engine.onTick = { refreshes += 1 }
        h.clock.advance(1500.75)
        h.engine.tick()
        #expect(refreshes == 1)
        #expect(h.engine.nextTickDate(at: h.clock.now) == start.addingTimeInterval(1501))
        h.clock.advance(299.25)
        h.engine.tick()
        #expect(refreshes == 2)
        #expect(h.engine.phase == .idle)
        #expect(h.engine.nextTickDate(at: h.clock.now) == nil)
    }

    @Test func correctsTopicWithoutRestartingTheTimerAndPersistsAcrossRecovery() throws {
        let h = EngineHarness()
        let cloud = UUID()
        h.engine.startFocus(subjectID: subject, minutes: 45)
        h.clock.advance(15 * 60)
        h.engine.pause()
        h.clock.advance(5 * 60)
        h.engine.resume()
        h.clock.advance(10 * 60)
        let before = try #require(h.engine.focusRun)
        let changed = h.engine.correctTopic(sessionID: before.sessionID, expectedTopics: before.topics,
                                           segment: 0, subjectID: cloud)
        #expect(changed)
        let after = try #require(h.engine.focusRun)
        #expect(after.currentSubjectID == cloud)
        #expect(after.endsAt == before.endsAt)
        #expect(after.focused(at: h.clock.now) == 25 * 60)
        let data = try JSONEncoder().encode(try #require(h.store.state))
        h.store.state = try JSONDecoder().decode(PersistedEngineState.self, from: data)
        let reopened = SessionEngine(clock: h.clock, recorder: h.recorder, notifier: h.notifier,
                                     stateStore: h.store, autoTick: false)
        #expect(reopened.restorePersistedState()?.subjectID == cloud)
        reopened.resolveRecovery(resume: true)
        h.clock.advance(20 * 60)
        reopened.tick()
        let saved = try #require(h.recorder.recorded.first)
        #expect(h.recorder.recorded.count == 1)
        #expect(saved.subjectID == cloud)
        #expect(saved.topicChanges.isEmpty)
        #expect(saved.pauseOffsets == [15 * 60])
        #expect(saved.focusedSeconds == 45 * 60)
        #expect(saved.completed)
    }

    @Test func startSchedulesEndAndCounts() {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 45)
        #expect(h.engine.focusRun?.plannedSeconds == 2700)
        #expect(h.notifier.focusEnds == [h.clock.now.addingTimeInterval(2700)])
        h.clock.advance(600)
        #expect(h.engine.focusRun?.remaining(at: h.clock.now) == 2100)
    }

    @Test func completionRecordsStartsBreakAndAsksForRating() {
        let h = EngineHarness(breakMinutes: 10)
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.clock.advance(25 * 60)
        h.engine.tick()

        #expect(h.recorder.recorded.count == 1)
        #expect(h.recorder.recorded.first?.completed == true)
        #expect(h.recorder.recorded.first?.focusedSeconds == 1500)
        #expect(h.engine.breakRun != nil)
        #expect(h.engine.pendingRating?.completed == true)
        #expect(h.events.contains { if case .focusCompleted = $0 { true } else { false } })

        h.clock.advance(10 * 60)
        h.engine.tick()
        #expect(h.engine.phase == .idle)
        #expect(h.events.last == .breakEnded(overdue: false))
    }

    @Test func pauseExcludesPausedTime() {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.clock.advance(300)
        h.engine.pause()
        h.clock.advance(3600) // paused for an hour
        h.engine.tick()
        #expect(h.engine.focusRun?.focused(at: h.clock.now) == 300)
        #expect(h.recorder.recorded.isEmpty)
        h.engine.resume()
        h.clock.advance(1200)
        h.engine.tick()
        #expect(h.recorder.recorded.first?.focusedSeconds == 1500)
    }

    @Test func stopEarlySavesIncompleteAndUndoRestores() {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 45)
        let id = h.engine.focusRun?.sessionID
        h.clock.advance(18 * 60)
        h.engine.stop()

        #expect(h.engine.phase == .idle)
        #expect(h.recorder.recorded.first?.completed == false)
        #expect(h.recorder.recorded.first?.focusedSeconds == 1080)
        #expect(h.engine.undo?.recorded == true)

        h.clock.advance(2)
        h.engine.undoStop()
        #expect(h.recorder.deleted == [id].compactMap { $0 })
        #expect(h.recorder.recorded.isEmpty)
        #expect(h.engine.focusRun?.sessionID == id)
        // Time kept running during the 2 seconds before undo.
        #expect(h.engine.focusRun?.focused(at: h.clock.now) == 1082)
    }

    @Test func undoExpiresThenAsksForRating() {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 45)
        h.clock.advance(10 * 60)
        h.engine.stop()
        #expect(h.engine.pendingRating == nil)
        h.clock.advance(SessionEngine.undoWindow + 0.1)
        h.engine.tick()
        #expect(h.engine.undo == nil)
        #expect(h.engine.pendingRating?.completed == false)
    }

    @Test func sessionsUnderAMinuteAreNotSaved() {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.clock.advance(30)
        h.engine.stop()
        #expect(h.recorder.recorded.isEmpty)
        #expect(h.engine.undo?.recorded == false)
        h.clock.advance(10)
        h.engine.tick()
        #expect(h.engine.pendingRating == nil)
    }

    @Test func ratingIsSavedAndCleared() {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.clock.advance(1500)
        h.engine.tick()
        let id = h.engine.pendingRating?.sessionID
        h.engine.rate(4)
        #expect(id.flatMap { h.recorder.ratings[$0] } == 4)
        #expect(h.engine.pendingRating == nil)
    }

    @Test func sleepingPastTheEndCompletesOnWake() {
        let h = EngineHarness(breakMinutes: 10)
        h.engine.startFocus(subjectID: subject, minutes: 25)
        let endsAt = h.engine.focusRun?.endsAt
        h.clock.advance(3 * 3600) // lid closed for three hours
        h.engine.tick()
        #expect(h.recorder.recorded.first?.endedAt == endsAt)
        #expect(h.recorder.recorded.first?.completed == true)
        #expect(h.engine.phase == .idle) // the break is long over
        #expect(h.engine.pendingRating != nil)
    }

    @Test func slipsAreTrackedPerSession() {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.engine.recordSlip(kind: .app, target: "com.hnc.Discord", continued: false)
        #expect(!h.engine.hasContinued("com.hnc.Discord"))
        h.engine.recordSlip(kind: .app, target: "com.hnc.Discord", continued: true)
        #expect(h.engine.hasContinued("com.hnc.Discord"))
        h.clock.advance(1500)
        h.engine.tick()
        #expect(h.recorder.recorded.first?.slips.count == 2)
        #expect(h.engine.pendingRating?.continuedSlips == 1)
    }

    @Test func needingATargetForStudyIsNotASlip() {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.engine.allowTarget("reddit.com", kind: .website)
        #expect(h.engine.hasContinued("reddit.com")) // not warned about again
        h.clock.advance(1500)
        h.engine.tick()
        // Kept as a note in the history, never counted as a slip.
        #expect(h.recorder.recorded.first?.slips.count == 1)
        #expect(h.recorder.recorded.first?.slips.first?.needed == true)
        #expect(h.engine.pendingRating?.continuedSlips == 0)
    }

    @Test func skipBreakAndStartFromBreak() {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.clock.advance(1500)
        h.engine.tick()
        h.engine.skipBreak()
        #expect(h.engine.phase == .idle)

        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.clock.advance(1500)
        h.engine.tick()
        h.engine.startFocus(subjectID: subject, minutes: 35)
        #expect(h.engine.focusRun?.plannedMinutes == 35)
    }

    @Test func recoveryResumeIgnoresTimeWhileQuit() throws {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 45)
        h.clock.advance(20 * 60)
        h.engine.persistNow()

        // Relaunch two hours later with the same saved state.
        let relaunched = SessionEngine(clock: h.clock, recorder: h.recorder, notifier: h.notifier,
                                       stateStore: h.store, autoTick: false)
        h.clock.advance(2 * 3600)
        let info = try #require(relaunched.restorePersistedState())
        #expect(info.focusedSeconds == 1200)
        relaunched.resolveRecovery(resume: true)
        #expect(relaunched.focusRun?.remaining(at: h.clock.now) == 1500.0)
    }

    @Test func recoverySaveAsIncomplete() throws {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 45)
        h.clock.advance(20 * 60)
        h.engine.persistNow()
        let relaunched = SessionEngine(clock: h.clock, recorder: h.recorder, notifier: h.notifier,
                                       stateStore: h.store, autoTick: false)
        h.clock.advance(3600)
        _ = try #require(relaunched.restorePersistedState())
        relaunched.resolveRecovery(resume: false)
        #expect(relaunched.phase == .idle)
        #expect(h.recorder.recorded.last?.completed == false)
        #expect(h.recorder.recorded.last?.focusedSeconds == 1200)
        #expect(h.store.state == nil)
    }

    @Test func persistedStateRoundTrips() throws {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.engine.recordSlip(kind: .website, target: "reddit.com", continued: true)
        let data = try JSONEncoder().encode(h.store.state)
        let decoded = try JSONDecoder().decode(PersistedEngineState.self, from: data)
        #expect(decoded == h.store.state)
    }

    @Test func noBreakGoesStraightToIdle() {
        let h = EngineHarness(breakMinutes: 0)
        h.engine.startFocus(subjectID: UUID(), minutes: 45)
        h.clock.advance(45 * 60)
        h.engine.tick()
        #expect(h.engine.phase == .idle)
        #expect(h.engine.pendingRating != nil)
        #expect(!h.events.contains(.breakEnded(overdue: false)))
    }

    @Test(arguments: [(299.0, false), (300.0, true)])
    func onlySessionsOfAtLeastFiveMinutesAreSaved(seconds: Double, saved: Bool) {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: UUID(), minutes: 45)
        h.clock.advance(seconds)
        h.engine.stop()
        #expect(h.recorder.recorded.count == (saved ? 1 : 0))
        #expect(h.engine.undo?.recorded == saved)
    }

    @Test(arguments: [(59.0, [Double]()), (60.0, [1200.0])])
    func onlyPausesOfAMinuteBreakTheStretch(pause: Double, expected: [Double]) {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: UUID(), minutes: 45)
        h.clock.advance(20 * 60)
        h.engine.pause()
        h.clock.advance(pause)
        h.engine.resume()
        h.clock.advance(25 * 60)
        h.engine.tick()
        #expect(h.recorder.recorded.first?.pauseOffsets == expected)
    }

    @Test func extendBreakCapsAtTenMinutesAndTracksCompletedBreakAndIdleTime() {
        let h = EngineHarness(breakMinutes: 5)
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.clock.advance(25 * 60)
        h.engine.tick()
        #expect(h.engine.breakExtensionOptions == [5, 10])
        #expect(abs((h.engine.breakRun?.remaining(at: h.clock.now) ?? 0) - 300) < 0.001)

        // First +5m during break leaves only [5], rejecting +10m
        #expect(h.engine.extendBreak(minutes: 5))
        #expect(h.engine.breakExtensionOptions == [5])
        #expect(!h.engine.extendBreak(minutes: 10))
        #expect(abs((h.engine.breakRun?.remaining(at: h.clock.now) ?? 0) - 600) < 0.001)

        // Let the 10m break finish, sit idle 90s on Break's Over, then use final +5m
        h.clock.advance(600)
        h.engine.tick()
        #expect(h.engine.phase == .idle)
        #expect(h.engine.lastCompletedBreak?.totalDuration == 600)
        #expect(h.engine.breakExtensionOptions == [5])
        h.clock.advance(90)
        #expect(abs(h.clock.now.timeIntervalSince(h.engine.lastCompletedBreak?.endsAt ?? h.clock.now) - 90) < 0.001)

        #expect(h.engine.extendBreak(minutes: 5))
        #expect(h.engine.breakExtensionOptions.isEmpty)
        #expect(!h.engine.extendBreak(minutes: 5))
        #expect(abs((h.engine.breakRun?.totalElapsed(at: h.clock.now) ?? 0) - 600) < 0.001)

        // Finish final +5m -> total break past is 15m (900s), no extensions left
        h.clock.advance(300)
        h.engine.tick()
        #expect(h.engine.lastCompletedBreak?.totalDuration == 900)
        #expect(h.engine.breakExtensionOptions.isEmpty)
        #expect(!h.engine.extendBreak(minutes: 5))

        // Starting next focus session resets allowance for the next break (one +10m uses all 10m)
        h.engine.startFocus(subjectID: subject, minutes: 20)
        #expect(h.engine.lastCompletedBreak == nil)
        #expect(h.engine.breakExtensionOptions.isEmpty)
        h.clock.advance(20 * 60)
        h.engine.tick()
        #expect(h.engine.breakExtensionOptions == [5, 10])
        #expect(h.engine.extendBreak(minutes: 10))
        #expect(h.engine.breakExtensionOptions.isEmpty)
    }

    @Test func trimIdleSubtractsAwayTimeAndRecordsPauseOffset() {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 45)
        h.clock.advance(25 * 60) // 10m focused + 15m idle
        #expect(h.engine.trimIdle(seconds: 15 * 60))
        #expect(abs((h.engine.focusRun?.focused(at: h.clock.now) ?? 0) - 10 * 60) < 0.001)
        #expect(abs((h.engine.focusRun?.remaining(at: h.clock.now) ?? 0) - 35 * 60) < 0.001)
        #expect(h.engine.focusRun?.pauseOffsets == [10 * 60])
    }

    @Test func ratingSavesTrimmedPostSessionNoteEvenWhenRatingSkipped() throws {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: subject, minutes: 25)
        h.clock.advance(25 * 60)
        h.engine.tick()
        let sid = try #require(h.engine.pendingRating?.sessionID)
        h.engine.rate(nil, note: "  Finished Theorem 3.2\nNext: Lemma 4  ")
        #expect(h.recorder.ratings[sid] == nil)
        #expect(h.recorder.notes[sid] == "Finished Theorem 3.2 Next: Lemma 4")
    }

    @Test @MainActor func idleMonitorPromptsOnReturnFromTenMinutesAway() throws {
        let h = EngineHarness()
        let db = try Persistence.makeContainer(inMemory: true)
        let store = HistoryStore(context: db.mainContext)
        let topic = try #require(store.addSubject(name: "Math"))
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = Preferences(defaults: defaults)

        var simulatedIdle: TimeInterval = 0
        var prompts: [(TimeInterval, String)] = []
        let monitor = IdleMonitor(engine: h.engine, prefs: prefs, store: store,
                                  idleSecondsProvider: { simulatedIdle }) { secs, name in
            prompts.append((secs, name))
        }

        h.engine.startFocus(subjectID: topic.id, minutes: 45)
        h.clock.advance(15 * 60)
        simulatedIdle = 12 * 60
        monitor.checkNow()
        #expect(prompts.isEmpty) // still away

        simulatedIdle = 1
        monitor.checkNow()
        #expect(prompts.count == 1)
        #expect(prompts.first?.1 == "Math")
    }

    @Test func breakCountdownUrgencyThresholds() {
        #expect(BreakCountdownUrgency(remainingSeconds: 180) == .calm)
        #expect(BreakCountdownUrgency(remainingSeconds: 120.1) == .calm)
        #expect(BreakCountdownUrgency(remainingSeconds: 120) == .soon)
        #expect(BreakCountdownUrgency(remainingSeconds: 60.1) == .soon)
        #expect(BreakCountdownUrgency(remainingSeconds: 60) == .final)
        #expect(BreakCountdownUrgency(remainingSeconds: 0) == .final)
    }

    @Test func stoppingAtEightyPercentOrMoreCompletesAndStartsIntendedBreak() {
        let h = EngineHarness(breakMinutes: 10)
        let goalID = UUID()
        let preset = GoalFocusPreset(subjectID: subject, minutes: 45, breakMinutes: 10, intention: "")
        var linkedCompleted = 0
        h.engine.onLinkedGoalCompleted = { _, _ in linkedCompleted += 1 }

        h.engine.startFocus(subjectID: subject, minutes: 45, goalID: goalID, preset: preset)
        h.clock.advance(40 * 60) // 40/45 = 88.9% >= 80%
        h.engine.stop()

        #expect(h.engine.undo?.completedEarly == true)
        #expect(h.recorder.recorded.first?.completed == true)
        #expect(h.recorder.recorded.first?.plannedMinutes == 40)
        #expect(h.engine.breakRun == nil) // waits for 5s undo window
        #expect(linkedCompleted == 0)

        h.clock.advance(SessionEngine.undoWindow)
        h.engine.tick()
        #expect(linkedCompleted == 1)
        #expect(h.engine.pendingRating?.completed == true)
        #expect(abs((h.engine.breakRun?.duration ?? 0) - 600) < 0.001)
    }

    @Test func stoppingUnderEightyPercentAllowsOptionalFiveOrTenMinuteBreak() {
        let h = EngineHarness(breakMinutes: 10)
        h.engine.startFocus(subjectID: subject, minutes: 45)
        h.clock.advance(20 * 60) // 20/45 = 44.4% < 80%
        h.engine.stop()

        #expect(h.engine.undo?.completedEarly == false)
        #expect(h.recorder.recorded.first?.completed == false)
        h.clock.advance(SessionEngine.undoWindow)
        h.engine.tick()
        #expect(h.engine.breakRun == nil)
        #expect(h.engine.pendingRating?.completed == false)

        // Optional 5-minute break from Rating panel
        #expect(h.engine.startBreak(minutes: 5))
        #expect(abs((h.engine.breakRun?.duration ?? 0) - 300) < 0.001)
        #expect(!h.engine.startBreak(minutes: 10)) // already on break
    }

    @Test func frictionModeTimedPassExpiresAfterTwoMinutes() {
        let h = EngineHarness()
        h.engine.distractionStrictness = { .friction }
        h.engine.startFocus(subjectID: subject, minutes: 30)

        h.engine.recordSlip(kind: .website, target: "reddit.com", continued: true)
        #expect(h.engine.isTargetAllowed("reddit.com"))

        h.clock.advance(119)
        #expect(h.engine.isTargetAllowed("reddit.com"))

        h.clock.advance(2) // past 2 minutes
        #expect(!h.engine.isTargetAllowed("reddit.com"))
    }

    @Test func strictLockBlocksContinueAndCapsEmergencyPassAtOne() {
        let h = EngineHarness()
        h.engine.distractionStrictness = { .strict }
        h.engine.startFocus(subjectID: subject, minutes: 30)

        // Continue does not unlock in Strict Lock
        h.engine.recordSlip(kind: .website, target: "instagram.com", continued: true)
        #expect(!h.engine.isTargetAllowed("instagram.com"))

        // First emergency study pass succeeds
        #expect(h.engine.canUsePurposePass)
        #expect(h.engine.allowTarget("net.whatsapp.WhatsApp", kind: .app))
        #expect(h.engine.isTargetAllowed("net.whatsapp.WhatsApp"))

        // Second emergency pass is rejected in the same session
        #expect(!h.engine.canUsePurposePass)
        #expect(!h.engine.allowTarget("linkedin.com", kind: .website))
        #expect(!h.engine.isTargetAllowed("linkedin.com"))
    }

    @Test func topicAndPreStartExceptionsAllowTargetsInStrictLock() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = Preferences(defaults: defaults)
        let career = UUID()
        let academic = UUID()

        prefs.toggleTargetAllowed("linkedin.com", for: career)
        #expect(prefs.isTargetAllowed("linkedin.com", for: career))
        #expect(!prefs.isTargetAllowed("linkedin.com", for: academic))

        let h = EngineHarness()
        h.engine.distractionStrictness = { .strict }
        h.engine.nextAllowedTargets = ["net.whatsapp.WhatsApp"]
        h.engine.startFocus(subjectID: career, minutes: 30)

        // Pre-start exceptions are consumed into the run
        #expect(h.engine.nextAllowedTargets.isEmpty)
        let careerAllowed = prefs.allowedTargets(for: career)
        #expect(h.engine.isTargetAllowed("linkedin.com", topicAllowed: careerAllowed))
        #expect(h.engine.isTargetAllowed("net.whatsapp.WhatsApp", topicAllowed: careerAllowed))
        #expect(!h.engine.isTargetAllowed("instagram.com", topicAllowed: careerAllowed))

        // Switching to a topic without linkedin.com re-locks linkedin.com
        let academicAllowed = prefs.allowedTargets(for: academic)
        #expect(!h.engine.isTargetAllowed("linkedin.com", topicAllowed: academicAllowed))
    }

    @Test func goalPresetAllowedTargetsUnlockDuringGoalSession() {
        let h = EngineHarness()
        h.engine.distractionStrictness = { .strict }
        let preset = GoalFocusPreset(subjectID: subject, minutes: 15, breakMinutes: 5,
                                     intention: "Job Search", allowedTargets: ["linkedin.com"])
        h.engine.startFocus(subjectID: subject, minutes: 15, goalID: UUID(), preset: preset)

        #expect(h.engine.isTargetAllowed("linkedin.com"))
        #expect(!h.engine.isTargetAllowed("instagram.com"))
    }
}

import SwiftUI
import SwiftData

@Test @MainActor func idleReturnStartsWithoutIntention() async throws {
    let h = EngineHarness()
    let db = try Persistence.makeContainer(inMemory: true)
    let store = HistoryStore(context: db.mainContext)
    let topic = try #require(store.addSubject(name: "Study"))
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let view = IdleView().environment(h.engine).environment(store)
        .environment(Preferences(defaults: defaults)).environment(PopoverClock()).frame(width: 320)
    let window = NSWindow(contentViewController: NSHostingController(rootView: view))
    window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(200))
    #expect(!(window.firstResponder is NSTextView))
    let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
    window.sendEvent(event)
    try await Task.sleep(for: .milliseconds(200))
    #expect(h.engine.focusRun?.subjectID == topic.id)
    #expect(h.engine.focusRun?.intention == nil)
}
