import Foundation
import Testing
@testable import Focus

@Suite("Rest days")
struct RestDayTests {
    let calendar = Calendar.testing

    private func midnight(_ d: Int) -> Date { calendar.startOfDay(for: date(2026, 3, d)) }

    private func calculator(rest: [Int]) -> StatsCalculator {
        var history = GoalHistory(minutes: 60)
        for d in rest { history.setRest(true, on: midnight(d), calendar: calendar) }
        return StatsCalculator(calendar: calendar, goalSeconds: 3600, goalHistory: history)
    }

    private func totals(_ days: [Int]) -> [Date: Double] {
        Dictionary(uniqueKeysWithValues: days.map { (midnight($0), 3600.0) })
    }

    @Test func aRestDayDoesNotBreakAStreak() {
        let calc = calculator(rest: [3])
        // Met on the 2nd and 4th, rest on the 3rd: still one run of two.
        let streak = calc.streak(dayTotals: totals([2, 4]), today: date(2026, 3, 4))
        #expect(streak == StreakInfo(current: 2, best: 2))
    }

    @Test func aMissedDayStillBreaksIt() {
        let calc = calculator(rest: [])
        let streak = calc.streak(dayTotals: totals([2, 4]), today: date(2026, 3, 4))
        #expect(streak == StreakInfo(current: 1, best: 1))
    }

    @Test func todayBeingRestKeepsTheStreakAlive() {
        let calc = calculator(rest: [5])
        let streak = calc.streak(dayTotals: totals([3, 4]), today: date(2026, 3, 5))
        #expect(streak.current == 2)
    }

    @Test func restDaysAreLeftOutOfAverages() {
        let calc = calculator(rest: [3])
        let days = calc.dayMap([
            SessionSnapshot(id: UUID(), subjectID: nil, startedAt: date(2026, 3, 2, 9), endedAt: date(2026, 3, 2, 10),
                            plannedMinutes: 60, focusedSeconds: 3600, completed: true, rating: 5, continuedSlips: 0),
        ])
        let week = calc.interval(.weekOfYear, containing: date(2026, 3, 3))
        let summary = calc.summary(in: week, days: days, today: date(2026, 3, 4))
        // The 2nd, 3rd (rest) and 4th: only two days count.
        #expect(summary.countedDays == 2)
        #expect(calc.series(in: week, days: days).filter(\.isRest).count == 1)
    }

    @Test func goalPercentagesAndPerfectStreakSkipRestDays() {
        var book = HabitBook()
        book.add("Read", on: midnight(2), calendar: calendar)
        let id = book.current[0].id
        book.toggle(id, on: midnight(2), now: midnight(2), calendar: calendar)
        book.toggle(id, on: midnight(4), now: midnight(4), calendar: calendar)
        let rest: (Date) -> Bool = { calendar.isDate($0, inSameDayAs: midnight(3)) }
        let today = midnight(4)
        #expect(book.perfectStreak(today: today, calendar: calendar, isRest: rest) == StreakInfo(current: 2, best: 2))
        #expect(book.perfectStreak(today: today, calendar: calendar) == StreakInfo(current: 1, best: 1))
        let tally = book.tally(book.trackedDays(today: today, calendar: calendar), calendar: calendar, isRest: rest)
        #expect(tally.days == 2)
        #expect(tally.percent == 100)
    }

    @Test func restDaysSurviveSaving() throws {
        var history = GoalHistory(minutes: 90)
        history.setRest(true, on: midnight(3), calendar: calendar)
        let decoded = try JSONDecoder().decode(GoalHistory.self, from: JSONEncoder().encode(history))
        #expect(decoded.isRest(midnight(3), calendar: calendar))
        #expect(!decoded.isRest(midnight(4), calendar: calendar))
    }

    @Test func goalsCloseAtFourInTheMorning() {
        // A tick at 2 AM on the 5th belongs to the 4th: only the study day's own date can be ticked.
        var book = HabitBook()
        book.add("Sleep", on: midnight(4), calendar: calendar)
        let id = book.current[0].id
        let studyDay = StudyDay.of(date(2026, 3, 5, 2), calendar: calendar)
        book.toggle(id, on: studyDay, now: studyDay, calendar: calendar)
        #expect(book.progress(on: midnight(4), calendar: calendar) == (1, 1))
        #expect(book.progress(on: midnight(5), calendar: calendar) == (0, 1))
    }
}

@Suite("Automatic backups")
struct AutoBackupTests {
    private func makeStore() throws -> (root: URL, store: URL, backups: URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: "focus-backup-\(UUID().uuidString)")
        let backups = root.appending(path: "Backups")
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let store = root.appending(path: "Focus.store")
        try Data("db".utf8).write(to: store)
        try Data("wal".utf8).write(to: URL(filePath: store.path + "-wal"))
        return (root, store, backups)
    }

    @Test func copiesTheStoreAndItsLogOnceAWeek() throws {
        let (root, store, backups) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let start = date(2026, 3, 1)

        let first = AutoBackup.runIfDue(store: store, backups: backups, now: start)
        #expect(first != nil)
        #expect(FileManager.default.fileExists(atPath: first!.appending(path: "Focus.store").path))
        #expect(FileManager.default.fileExists(atPath: first!.appending(path: "Focus.store-wal").path))

        // Not due again for a week.
        #expect(AutoBackup.runIfDue(store: store, backups: backups, now: start.addingTimeInterval(3 * 86_400)) == nil)
        #expect(AutoBackup.runIfDue(store: store, backups: backups, now: start.addingTimeInterval(8 * 86_400)) != nil)
    }

    @Test func keepsOnlyTheNewestFourAndNeverTouchesOthers() throws {
        let (root, store, backups) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let manual = backups.appending(path: "before-something")
        try FileManager.default.createDirectory(at: manual, withIntermediateDirectories: true)

        var now = date(2026, 3, 1)
        for _ in 0..<6 {
            AutoBackup.runIfDue(store: store, backups: backups, now: now)
            now = now.addingTimeInterval(8 * 86_400)
        }
        #expect(AutoBackup.folders(in: backups).count == AutoBackup.keep)
        #expect(FileManager.default.fileExists(atPath: manual.path))
    }

    @Test func doesNothingWithoutAStore() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "focus-backup-\(UUID().uuidString)")
        #expect(AutoBackup.runIfDue(store: root.appending(path: "Focus.store"), backups: root) == nil)
    }
}
