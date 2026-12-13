import Foundation
import SwiftData
import Testing
@testable import Focus

@Suite("Completion extensions")
struct ExtensionTests {
    @Test func cumulativeLimitAndOriginalBreak() throws {
        let h = EngineHarness(breakMinutes: 10)
        let engine = h.engine
        engine.nextIntention = "Finish practice"
        engine.startFocus(subjectID: UUID(), minutes: 45)
        let id = try #require(engine.focusRun?.sessionID)
        h.clock.advance(1200)
        engine.recordSlip(kind: .website, target: "test.example", continued: true)
        engine.pause()
        h.clock.advance(90)
        engine.resume()
        h.clock.advance(1500)
        engine.tick()
        #expect(engine.extensionOptions(for: id, at: h.clock.now) == [5,10,15])
        #expect(!engine.extend(sessionID: UUID(), minutes: 5))
        #expect(!engine.extend(sessionID: id, minutes: 12))
        let cancellations = h.notifier.cancelCount
        h.clock.advance(35)
        #expect(engine.extend(sessionID: id, minutes: 5))
        #expect(engine.focusRun?.remaining(at: h.clock.now) == 300)
        #expect(engine.breakRun == nil && h.notifier.cancelCount == cancellations + 1)
        #expect(h.notifier.focusEnds.last == h.clock.now.addingTimeInterval(300))
        #expect(engine.pendingRating == nil && h.recorder.recorded.isEmpty)
        #expect(!engine.extend(sessionID: id, minutes: 5))
        engine.breakMinutes = { 20 }
        h.clock.advance(300)
        engine.tick()
        #expect(engine.extensionOptions(for: id, at: h.clock.now) == [5,10])
        #expect(!engine.extend(sessionID: id, minutes: 15))
        #expect(engine.extend(sessionID: id, minutes: 10))
        h.clock.advance(600)
        engine.tick()
        #expect(engine.extensionOptions(for: id, at: h.clock.now).isEmpty)
        #expect(engine.breakRun?.duration == 600)
        #expect(h.recorder.recorded.count == 1)
        let saved = try #require(h.recorder.recorded.first)
        #expect(saved.id == id && saved.focusedSeconds == 3600 && saved.plannedMinutes == 60)
        #expect(saved.pauseOffsets == [1200] && saved.slips.count == 1)
        #expect(saved.intention == "Finish practice")
        engine.rate(5)
        #expect(h.recorder.ratings == [id: 5])
    }

    @Test(arguments: ["timeout", "skip", "rating", "stop", "new", "late"])
    func closedOffers(reason: String) throws {
        let h = EngineHarness()
        h.engine.startFocus(subjectID: UUID(), minutes: 15)
        let id = try #require(h.engine.focusRun?.sessionID)
        h.clock.advance(reason == "stop" ? 350 : reason == "late" ? 965 : 900)
        if reason == "stop" { h.engine.stop(); h.clock.advance(5) }
        h.engine.tick()
        switch reason {
        case "timeout": h.clock.advance(60)
        case "skip": h.engine.rate(nil)
        case "rating": h.engine.rate(4)
        case "new": h.engine.startFocus(subjectID: UUID(), minutes: 20)
        default: break
        }
        #expect(!h.engine.extend(sessionID: id, minutes: 5))
        #expect(h.recorder.recorded.count == 1)
    }

    @Test func restoreAfterCompletionAndDuringExtension() throws {
        let h = EngineHarness(breakMinutes: 0)
        h.engine.startFocus(subjectID: UUID(), minutes: 15)
        let id = try #require(h.engine.focusRun?.sessionID)
        h.clock.advance(900)
        h.engine.tick()
        func reopen() throws -> SessionEngine {
            let data = try JSONEncoder().encode(h.store.state)
            h.store.state = try JSONDecoder().decode(PersistedEngineState.self, from: data)
            let engine = SessionEngine(clock: h.clock, recorder: h.recorder, notifier: h.notifier,
                                       stateStore: h.store, autoTick: false)
            if engine.restorePersistedState() != nil { engine.resolveRecovery(resume: true) }
            return engine
        }
        h.clock.advance(59)
        let first = try reopen()
        #expect(first.extend(sessionID: id, minutes: 10))
        let second = try reopen()
        h.clock.advance(600)
        second.tick()
        #expect(second.extensionOptions(for: id, at: h.clock.now) == [5])
        #expect(second.breakRun == nil)
    }

    @Test func swiftDataRoundTripRetainsCorrectedTopicAndEvents() throws {
        let db = try Persistence.makeContainer(inMemory: true)
        let store = HistoryStore(context: db.mainContext)
        let a = try #require(store.addSubject(name: "A")?.id)
        let b = try #require(store.addSubject(name: "B")?.id)
        let clock = FakeClock()
        let engine = SessionEngine(clock: clock, recorder: store, notifier: FakeNotifier(),
                                   stateStore: MemoryStateStore(), autoTick: false)
        engine.startFocus(subjectID: a, minutes: 15)
        engine.recordSlip(kind: .app, target: "app", continued: true)
        engine.allowTarget("site", kind: .website)
        engine.recordSlip(kind: .youtubeShorts, target: "shorts", continued: false)
        clock.advance(900)
        engine.tick()
        let row = try #require(store.snapshots.first)
        #expect(store.correctTopic(sessionID: row.id, expectedTopics: row.topics, segment: 0, subjectID: b))
        #expect(engine.extend(sessionID: row.id, minutes: 15))
        #expect(store.snapshots.isEmpty)
        clock.advance(900)
        engine.tick()
        engine.rate(4)
        store.reload()
        #expect(store.snapshots.count == 1)
        let saved = try #require(store.snapshots.first)
        #expect(saved.id == row.id && saved.subjectID == b && saved.rating == 4)
        #expect(saved.focusedSeconds == 1800 && saved.responses == row.responses)
        let day = StudyDay.of(row.startedAt)
        let report = DistractionReport([saved], start: day, through: day)
        #expect(report.needed == 1 && report.returned == 1 && report.slips == 1 && report.rate == 2)
        let sites = DistractionReport([saved], filter: .sites, start: day, through: day)
        #expect(sites.slips == 0 && sites.needed == 1 && sites.returned == 1)
    }
}

@Suite("Weekly targets and insights")
struct InsightsTests {
    let topic = UUID()
    let cal = Calendar.testing

    private func session(_ day: Int, _ hour: Int, rating: Int? = 4) -> SessionSnapshot {
        let start = date(2026, 12, day, hour, calendar: cal)
        return SessionSnapshot(id: UUID(), subjectID: topic, startedAt: start, endedAt: start.addingTimeInterval(3600),
                               plannedMinutes: 60, focusedSeconds: 3600, completed: true, rating: rating, continuedSlips: 0)
    }

    @Test func targetsCarryForwardAndRespectStudyDay() throws {
        var targets = WeeklyTargets()
        let monday = date(2026, 12, 7, calendar: cal)
        let next = date(2026, 12, 14, calendar: cal)
        targets.set(topic, minutes: 90, on: date(2026,12,10,calendar: cal), calendar: cal)
        #expect(targets.minutes(topic, on: next, calendar: cal) == 90)
        targets.set(topic, minutes: 0, on: next, calendar: cal)
        let saved = try JSONDecoder().decode(WeeklyTargets.self, from: JSONEncoder().encode(targets))
        #expect(saved.seconds(on: monday, calendar: cal)[topic] == 5400)
        #expect(saved.seconds(on: next, calendar: cal).isEmpty)
        let other = UUID()
        var row = session(14, 2)
        row.topicChanges = [TopicChange(offset: 900, subjectID: other)]
        let result = WeeklyTargets.progress([row, session(14, 4)], on: monday, calendar: cal)
        #expect(result[topic] == 900 && result[other] == 2700)
    }

    @Test func weeklySettingsPersistAndRestore() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = Preferences(defaults: defaults)
        prefs.weeklyTopics.set(topic, minutes: 120, on: StudyDay.today)
        let saved = try JSONDecoder().decode(SettingsBackup.self, from: JSONEncoder().encode(prefs.settingsForBackup))
        let restored = Preferences(defaults: defaults)
        #expect(restored.weeklyTopics == prefs.weeklyTopics)
        restored.weeklyTopics = WeeklyTargets()
        restored.restore(from: saved)
        #expect(restored.weeklyTopics.minutes(topic, on: StudyDay.today) == 120)
        restored.weeklyTopics.set(topic, minutes: 60, on: StudyDay.today)
        restored.restore(from: saved)
        #expect(restored.weeklyTopics.minutes(topic, on: StudyDay.today) == 60)
    }

    @Test func weeklyTrendIncludesEmptyWeeksAndSeparatesResponses() {
        let start = date(2026,12,7,calendar: cal)
        let end = date(2026,12,21,calendar: cal)
        var row = session(14, 3)
        row.responses = [
            SlipDraft(at: row.startedAt, kind: .app, target: "chat", continued: true),
            SlipDraft(at: row.startedAt, kind: .website, target: "test", continued: true),
            SlipDraft(at: row.startedAt, kind: .app, target: "other", continued: false, needed: true)
        ]
        let report = DistractionReport([row], filter: .apps, start: start, through: end, calendar: cal)
        #expect(report.weeks.map(\.count) == [1,0,0])
        #expect(report.sources.map(\.target) == ["chat"])
        #expect(report.needed == 1 && report.rate == 1)
        let interval = DateInterval(start: start, end: date(2026,12,14,calendar: cal))
        #expect([row, session(14,4)].during(interval, calendar: cal) == [row])
    }

    @Test func crossHourUsesMinutesAndActualSlipTime() throws {
        let start = date(2026, 12, 8, 3, 50, calendar: cal)
        let row = SessionSnapshot(id: UUID(), subjectID: topic, startedAt: start, endedAt: start.addingTimeInterval(2400),
                                  plannedMinutes: 40, focusedSeconds: 2400, completed: true, rating: 5, continuedSlips: 1,
                                  responses: [SlipDraft(at: start.addingTimeInterval(900), kind: .app, target: "x", continued: true)])
        let hours = FocusHour.buckets([row], calendar: cal)
        #expect(hours.map(\.id) == [3,4])
        #expect(hours.map(\.seconds) == [600,1800])
        #expect(hours.map(\.slips) == [0,1])
        let combined = FocusHour.buckets([row, session(9,4,rating:2)], calendar: cal)
        let four = try #require(combined.first { $0.id == 4 })
        #expect(four.rating == 3 && four.seconds == 5400 && four.eligible)
        #expect(!hours[0].eligible)
    }

    @Test func pausesAcrossHourBoundariesSurviveStorage() throws {
        let db = try Persistence.makeContainer(inMemory: true)
        let store = HistoryStore(context: db.mainContext)
        let id = try #require(store.addSubject(name: "Focus")?.id)
        let clock = FakeClock(date(2026,12,8,3,50,calendar: cal))
        let engine = SessionEngine(clock: clock, recorder: store, notifier: FakeNotifier(),
                                   stateStore: MemoryStateStore(), autoTick: false)
        engine.startFocus(subjectID: id, minutes: 40)
        clock.advance(300)
        engine.pause()
        clock.advance(30)
        engine.resume()
        clock.advance(180)
        engine.pause()
        clock.advance(1200)
        engine.resume()
        clock.advance(1920)
        engine.tick()
        store.reload()
        let row = try #require(store.snapshots.first)
        #expect(row.pauseOffsets == [480])
        #expect(row.gaps?.map(\.duration) == [30,1200])
        let hours = FocusHour.buckets([row], calendar: cal)
        #expect(hours.map(\.seconds) == [480,1920])
        #expect(hours.allSatisfy { !$0.estimated })
        var legacy = row
        legacy.gaps = nil
        let approx = FocusHour.buckets([legacy], calendar: cal)
        #expect(approx.allSatisfy { $0.estimated })
        #expect(approx.map(\.seconds).reduce(0,+) == 2400)
    }

    @Test func repeatedHourAndMidnightConserveFocusedTime() {
        for start in [date(2026,11,1,1,30,calendar: cal), date(2026,12,8,23,30,calendar: cal)] {
            let row = SessionSnapshot(id: UUID(), subjectID: topic, startedAt: start, endedAt: start.addingTimeInterval(3600),
                                      plannedMinutes: 60, focusedSeconds: 3600, completed: true, rating: 4, continuedSlips: 0)
            let hours = FocusHour.buckets([row], calendar: cal)
            #expect(hours.map(\.seconds).reduce(0,+) == 3600)
            #expect(hours.allSatisfy { $0.count == 1 })
            if cal.component(.hour, from: start) == 23 {
                #expect(hours.map(\.id) == [0,23])
            } else {
                #expect(hours.map(\.id) == [1])
            }
        }
    }

    @Test func sparseHoursAndComparableWeek() {
        let rows = [session(7, 9), session(8, 9), session(9, 9, rating: nil), session(10, 5, rating: 5)]
        let hours = FocusHour.buckets(rows, calendar: cal)
        #expect(hours.filter(\.eligible).map(\.id) == [9])
        #expect(abs((hours.last?.quality ?? 0) - 8.933333) < 0.001)
        let calc = StatsCalculator(calendar: cal, goalSeconds: 3600)
        let summary = calc.previousWeekToDate(rows, now: date(2026, 12, 16, 9, 30, calendar: cal))
        #expect(summary.sessions == 2 && summary.focusSeconds == 7200)
    }
}
