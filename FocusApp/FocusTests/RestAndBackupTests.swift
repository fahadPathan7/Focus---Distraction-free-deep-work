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
        let id = book.standing[0].id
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
        let id = book.standing[0].id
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

    @Test func aCopyKeepsTheGoalsAndTargetsWithIt() throws {
        let (root, store, backups) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        var book = HabitBook()
        book.add("Read", on: date(2026, 3, 1))
        book.setWeekdays([2, 4], for: book.standing[0].id, on: date(2026, 3, 1))
        var targets = GoalHistory(minutes: 120)
        targets.setRest(true, on: date(2026, 3, 1))
        let settings = SettingsBackup(goals: book, targets: targets)

        let copy = try #require(AutoBackup.runIfDue(store: store, backups: backups, settings: settings, now: date(2026, 3, 1)))
        #expect(SettingsBackup.read(from: copy) == settings)
        // An older copy has none.
        let older = root.appending(path: "older", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: older, withIntermediateDirectories: true)
        #expect(SettingsBackup.read(from: older) == nil)
    }

    @Test func doesNothingWithoutAStore() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "focus-backup-\(UUID().uuidString)")
        #expect(AutoBackup.runIfDue(store: root.appending(path: "Focus.store"), backups: root) == nil)
    }

    @Test func putsTheNewestCopyBackAndKeepsWhatWasThere() throws {
        let (root, store, backups) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        AutoBackup.runIfDue(store: store, backups: backups, now: date(2026, 3, 1))
        // A week later the store is damaged.
        try Data("damaged".utf8).write(to: store)
        let backup = try #require(StoreRestore.newest(in: backups))

        let kept = try StoreRestore.restore(backup.url, to: store, backups: backups, now: date(2026, 3, 8))

        #expect(try String(contentsOf: store, encoding: .utf8) == "db")
        #expect(try String(contentsOf: URL(filePath: store.path + "-wal"), encoding: .utf8) == "wal")
        #expect(try String(contentsOf: kept.appending(path: "Focus.store"), encoding: .utf8) == "damaged")
        // What was replaced isn't a copy: it is never offered as one, and trimming never removes it.
        #expect(StoreRestore.newest(in: backups)?.url == backup.url)
        #expect(kept.lastPathComponent.hasPrefix(StoreRestore.replacedPrefix))
    }

    @Test func undoPutsTheOriginalFilesBack() throws {
        let (root, store, backups) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        AutoBackup.runIfDue(store: store, backups: backups, now: date(2026, 3, 1))
        try Data("damaged".utf8).write(to: store)
        let backup = try #require(StoreRestore.newest(in: backups))
        let kept = try StoreRestore.restore(backup.url, to: store, backups: backups, now: date(2026, 3, 8))

        StoreRestore.putBack(kept, to: store)

        #expect(try String(contentsOf: store, encoding: .utf8) == "damaged")
        #expect(try String(contentsOf: URL(filePath: store.path + "-wal"), encoding: .utf8) == "wal")
        #expect(!FileManager.default.fileExists(atPath: kept.path))
    }

    @Test func aCopyWithoutAStoreIsntRestored() throws {
        let (root, store, backups) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let empty = backups.appending(path: "auto-20260301-000000", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)

        #expect(throws: (any Error).self) {
            try StoreRestore.restore(empty, to: store, backups: backups)
        }
        #expect(try String(contentsOf: store, encoding: .utf8) == "db")
        // Nothing was moved aside.
        #expect(try FileManager.default.contentsOfDirectory(atPath: backups.path) == ["auto-20260301-000000"])
    }

    @Test func aCopyThatCantBeCompletedPutsEverythingBack() throws {
        let (root, store, backups) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let copy = backups.appending(path: "auto-20260301-000000", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
        try Data("newer".utf8).write(to: copy.appending(path: "Focus.store"))
        let locked = copy.appending(path: "Focus.store-wal")
        try Data("log".utf8).write(to: locked)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path) }

        #expect(throws: (any Error).self) {
            try StoreRestore.restore(copy, to: store, backups: backups, now: date(2026, 3, 8))
        }
        #expect(try String(contentsOf: store, encoding: .utf8) == "db")
        #expect(try String(contentsOf: URL(filePath: store.path + "-wal"), encoding: .utf8) == "wal")
        #expect(try FileManager.default.contentsOfDirectory(atPath: backups.path) == ["auto-20260301-000000"])
    }
}
