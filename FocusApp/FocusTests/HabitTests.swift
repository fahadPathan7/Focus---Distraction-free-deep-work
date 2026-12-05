import Foundation
import Testing
@testable import Focus

struct HabitTests {
    let calendar = Calendar.testing
    let day1 = date(2026, 3, 6)
    let day2 = date(2026, 3, 7)
    let day3 = date(2026, 3, 8) // DST starts in the testing calendar.

    private func start(_ day: Date) -> Date { calendar.startOfDay(for: day) }

    private func book(_ names: String...) -> HabitBook {
        var book = HabitBook()
        for name in names { book.add(name, on: day1, calendar: calendar) }
        return book
    }

    @Test func starterHasSixGoalsAndNoneTickThemselves() {
        let book = HabitBook.starter(on: day1, calendar: calendar)
        #expect(book.current.count == 6)
        #expect(book.progress(on: day1, calendar: calendar) == (0, 6))
    }

    /// Data saved while the study goal still ticked itself loads as an ordinary goal.
    @Test func olderStudyGoalDecodesAsManual() throws {
        let json = #"{"habits":[{"id":"6F1C0000-0000-0000-0000-000000000001","name":"Study at least 1h","studyMinutes":60,"addedDay":"2026-03-06"}],"done":{}}"#
        var book = try JSONDecoder().decode(HabitBook.self, from: Data(json.utf8))
        book.toggle(book.habits[0].id, on: day1, now: day1, calendar: calendar)
        #expect(book.progress(on: day1, calendar: calendar) == (1, 1))
    }

    @Test func tickingCountsOnlyThatDay() {
        var book = book("Exercise", "Meditate")
        book.toggle(book.habits[0].id, on: day2, now: day2, calendar: calendar)
        #expect(book.progress(on: day2, calendar: calendar) == (1, 2))
        #expect(book.progress(on: day1, calendar: calendar) == (0, 2))
        book.toggle(book.habits[0].id, on: day2, now: day2, calendar: calendar)
        #expect(book.done.isEmpty)
    }

    @Test func addingAndRemovingLeavePastDaysAlone() {
        var book = book("Exercise")
        book.add("Read", on: day2, calendar: calendar)
        book.remove(book.habits[0].id, on: day3, calendar: calendar)
        #expect(book.habits(on: day1, calendar: calendar).map(\.name) == ["Exercise"])
        #expect(book.habits(on: day2, calendar: calendar).map(\.name) == ["Exercise", "Read"])
        #expect(book.habits(on: day3, calendar: calendar).map(\.name) == ["Read"])
        book.add("Typo", on: day3, calendar: calendar)
        book.remove(book.habits[2].id, on: day3, calendar: calendar)
        #expect(book.habits.count == 2)
    }

    @Test(arguments: [(6, 6, GoalDayStatus.all), (4, 6, .most), (3, 6, .missed), (4, 7, .most), (3, 7, .missed),
                      (5, 8, .most), (4, 8, .missed), (0, 6, .missed)])
    func calendarColours(done: Int, total: Int, expected: GoalDayStatus) {
        #expect(GoalDayStatus(done: done, total: total, isClosed: true) == expected)
    }

    @Test func todayIsNeverRed() {
        #expect(GoalDayStatus(done: 0, total: 6, isClosed: false) == .open)
        #expect(GoalDayStatus(done: 3, total: 6, isClosed: false) == .open)
        #expect(GoalDayStatus(done: 4, total: 6, isClosed: false) == .most)
    }

    @Test func pastDaysAreFinal() {
        var book = book("Exercise")
        let id = book.habits[0].id
        book.toggle(id, on: day1, now: date(2026, 3, 7, 0, 5), calendar: calendar)
        #expect(book.done.isEmpty)
        book.rename(id, to: "Run", on: day2, calendar: calendar)
        #expect(book.name(of: book.habits[0], on: day1, calendar: calendar) == "Exercise")
        #expect(book.name(of: book.habits[0], on: day3, calendar: calendar) == "Run")
        #expect(book.habits[0].latestName == "Run")
    }

    @Test func studyDayEndsAtFourInTheMorning() {
        #expect(StudyDay.of(date(2026, 3, 6, 23, 45), calendar: calendar) == start(day1))
        #expect(StudyDay.of(date(2026, 3, 7, 1), calendar: calendar) == start(day1))
        #expect(StudyDay.of(date(2026, 3, 7, 3, 59), calendar: calendar) == start(day1))
        #expect(StudyDay.of(date(2026, 3, 7, 4), calendar: calendar) == start(day2))
        // The night the clocks jump forward.
        #expect(StudyDay.of(date(2026, 3, 8, 4, 30), calendar: calendar) == start(day3))
        #expect(StudyDay.of(date(2026, 3, 8, 1, 30), calendar: calendar) == start(day2))
    }

    @Test func goalsAreMeasuredAsTheAveragePercentage() {
        var book = book("Exercise", "Meditate")
        let ids = book.habits.map(\.id)
        for id in ids { book.toggle(id, on: day1, now: day1, calendar: calendar) }
        // A third goal from day 2: that day is 1 of 3, not 1 of 2.
        book.add("Read", on: day2, calendar: calendar)
        book.toggle(ids[0], on: day2, now: day2, calendar: calendar)
        let tally = book.tally(book.trackedDays(today: day2, calendar: calendar), calendar: calendar)
        #expect(tally.percent == 67) // (100% + 33%) ÷ 2
        #expect(tally.perfectDays == 1)
        #expect(HabitBook.percent(done: 4, total: 6) == 67)
        #expect(book.perfectStreak(today: day2, calendar: calendar) == StreakInfo(current: 1, best: 1))
        #expect(book.perfectStreak(today: day3, calendar: calendar) == StreakInfo(current: 0, best: 1))
    }

    @Test func perfectWeeksNeedAllSevenDays() {
        var book = HabitBook()
        book.add("Exercise", on: date(2026, 3, 2), calendar: calendar) // A Monday.
        let id = book.habits[0].id
        for d in 2...15 where d != 10 {
            book.toggle(id, on: date(2026, 3, d), now: date(2026, 3, d), calendar: calendar)
        }
        #expect(book.perfectWeeks(today: date(2026, 3, 8), calendar: calendar) == 0) // Not over yet.
        #expect(book.perfectWeeks(today: date(2026, 3, 16), calendar: calendar) == 1)
    }

    @Test func reminderSkipsTodayWhenDoneOrPast() {
        let noon = date(2026, 3, 6, 12)
        let open = HabitBook.reminderDates(now: noon, minutesAfterMidnight: 22 * 60, todayComplete: false, calendar: calendar)
        #expect(open.count == 7 && open[0] == date(2026, 3, 6, 22))
        let done = HabitBook.reminderDates(now: noon, minutesAfterMidnight: 22 * 60, todayComplete: true, calendar: calendar)
        #expect(done.count == 6 && done[0] == date(2026, 3, 7, 22))
        let late = HabitBook.reminderDates(now: date(2026, 3, 6, 23), minutesAfterMidnight: 22 * 60,
                                           todayComplete: false, calendar: calendar)
        #expect(late.first == date(2026, 3, 7, 22))
    }

    @Test func preferencesKeepGoalsAcrossLaunches() throws {
        let suite = "FocusTests.habits.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = Preferences(defaults: defaults)
        let id = first.habitBook.current[0].id
        first.habitBook.toggle(id, on: .now)
        let second = Preferences(defaults: defaults)
        #expect(second.habitBook == first.habitBook)
        #expect(second.goalReminderOn && second.goalReminderMinutes == 22 * 60)
    }
}
