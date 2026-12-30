import Foundation
@testable import Focus

final class FakeClock: AppClock {
    var now: Date
    init(_ now: Date = Date(timeIntervalSinceReferenceDate: 800_000_000)) { self.now = now }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

final class FakeRecorder: SessionRecorder {
    var recorded: [FinishedSession] = []
    var deleted: [UUID] = []
    var ratings: [UUID: Int] = [:]
    var notes: [UUID: String] = [:]

    func record(_ session: FinishedSession) { recorded.append(session) }
    func reopenSession(id: UUID) -> TopicTimeline? {
        guard let session = recorded.first(where: { $0.id == id }) else { return nil }
        deleteSession(id: id)
        return TopicTimeline(initialSubjectID: session.subjectID, changes: session.topicChanges)
    }
    func deleteSession(id: UUID) {
        deleted.append(id)
        recorded.removeAll { $0.id == id }
    }
    func setRating(_ rating: Int, sessionID: UUID) { ratings[sessionID] = rating }
    func setNote(_ note: String?, sessionID: UUID) { notes[sessionID] = note }
}

final class FakeNotifier: EngineNotifying {
    var focusEnds: [Date] = []
    var breakEnds: [Date] = []
    var cancelCount = 0

    func scheduleFocusEnd(at date: Date, run: FocusRun) { focusEnds.append(date) }
    func scheduleBreakEnd(at date: Date) { breakEnds.append(date) }
    func cancelAll() { cancelCount += 1 }
}

final class MemoryStateStore: EngineStateStoring {
    var state: PersistedEngineState?
    func load() -> PersistedEngineState? { state }
    func save(_ state: PersistedEngineState?) { self.state = state }
}

struct EngineHarness {
    let clock = FakeClock()
    let recorder = FakeRecorder()
    let notifier = FakeNotifier()
    let store = MemoryStateStore()
    let engine: SessionEngine
    var events: [EngineEvent] { eventLog.events }
    private let eventLog = EventLog()

    init(breakMinutes: Int = 10) {
        engine = SessionEngine(clock: clock, recorder: recorder, notifier: notifier, stateStore: store, autoTick: false)
        engine.breakMinutes = { breakMinutes }
        let log = eventLog
        engine.onEvent = { log.events.append($0) }
    }

    final class EventLog {
        var events: [EngineEvent] = []
    }
}

extension Calendar {
    static var testing: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        calendar.firstWeekday = 2
        return calendar
    }
}

func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0, calendar: Calendar = .testing) -> Date {
    calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min)) ?? .distantPast
}
