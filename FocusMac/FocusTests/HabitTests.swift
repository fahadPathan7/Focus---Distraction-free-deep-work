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
        #expect(book.standing.count == 6)
        #expect(book.progress(on: day1, calendar: calendar) == (0, 6))
    }

    @Test func aGoalAppliesOnlyOnItsDays() {
        var book = book("Exercise", "Read")
        let exercise = book.standing[0].id
        book.setWeekdays([7, 1], for: exercise, on: day1, calendar: calendar) // Weekends: 1 is Sunday.
        #expect(book.habits(on: day1, calendar: calendar).map(\.name) == ["Read"]) // Friday
        #expect(book.habits(on: day2, calendar: calendar).map(\.name) == ["Exercise", "Read"]) // Saturday
        // A day it doesn't apply to isn't counted against you.
        #expect(book.progress(on: day1, calendar: calendar) == (0, 1))
        #expect(book.progress(on: day2, calendar: calendar) == (0, 2))
    }

    @Test func changingDaysAppliesFromThatDay() {
        var book = book("Exercise", "Read")
        let exercise = book.standing[0].id
        let read = book.standing[1].id
        book.setWeekdays([2], for: exercise, on: day2, calendar: calendar) // Mondays.
        #expect(book.weekdays(exercise, on: day3, calendar: calendar) == [2])
        #expect(book.weekdays(exercise, on: day1, calendar: calendar) == Habit.allWeekdays)
        // A goal keeps at least one day.
        book.setWeekdays([], for: exercise, on: day3, calendar: calendar)
        #expect(book.weekdays(exercise, on: date(2026, 3, 9), calendar: calendar) == [2])
        // Still on the list, where it was.
        #expect(book.standing.map(\.id) == [exercise, read])
    }

    @Test func goalsSavedBeforeDaysAndOneOffsDecode() throws {
        let json = #"{"habits":[{"id":"6F1C0000-0000-0000-0000-000000000001","name":"Exercise","addedDay":"2026-03-06","removedDay":"2026-03-08"},{"id":"6F1C0000-0000-0000-0000-000000000002","name":"Read","addedDay":"2026-03-06"}],"done":{"2026-03-06":["6F1C0000-0000-0000-0000-000000000001","6F1C0000-0000-0000-0000-000000000002"]}}"#
        let book = try JSONDecoder().decode(HabitBook.self, from: Data(json.utf8))
        #expect(book.standing.map(\.name) == ["Read"])
        #expect(book.progress(on: day1, calendar: calendar) == (2, 2))
        #expect(book.progress(on: day3, calendar: calendar) == (0, 1))
        #expect(book.standing[0].focusPreset == nil)
    }

    @Test func linkedGoalChecksOnlyItsScheduledDayAndPresetSurvivesSaving() throws {
        var book = book("Finnish")
        let id = book.standing[0].id
        let preset = GoalFocusPreset(subjectID: UUID(), minutes: 45, breakMinutes: 10,
                                     intention: "Finnish learning")
        book.setFocusPreset(preset, for: id)
        book = try JSONDecoder().decode(HabitBook.self, from: JSONEncoder().encode(book))
        #expect(book.standing[0].focusPreset == preset)
        book.setWeekdays([7], for: id, on: day1, calendar: calendar)
        book.completeLinkedGoal(id, on: day1, calendar: calendar) // Friday is not scheduled.
        #expect(book.progress(on: day1, calendar: calendar) == (0, 0))
        book.completeLinkedGoal(id, on: day2, calendar: calendar)
        book.completeLinkedGoal(id, on: day2, calendar: calendar)
        #expect(book.progress(on: day2, calendar: calendar) == (1, 1))
    }

    @Test func aGoalForOneDayCountsOnlyThere() {
        var book = book("Exercise")
        book.addOneOff("  Call the dentist ", on: day2, calendar: calendar)
        book.addOneOff("   ", on: day2, calendar: calendar)
        #expect(book.standing.map(\.name) == ["Exercise"])
        // After the standing goals, and only that day.
        #expect(book.habits(on: day2, calendar: calendar).map(\.name) == ["Exercise", "Call the dentist"])
        #expect(book.habits(on: day3, calendar: calendar).map(\.name) == ["Exercise"])
        let oneOff = book.oneOffs(on: day2, calendar: calendar)[0].id
        book.toggle(oneOff, on: day2, now: day2, calendar: calendar)
        #expect(book.progress(on: day2, calendar: calendar) == (1, 2))
        // Removed the day it was added: gone with its tick.
        book.remove(oneOff, on: day2, calendar: calendar)
        #expect(book.habits.map(\.name) == ["Exercise"])
        #expect(book.done.isEmpty)
        #expect(book.oneOffs(on: day2, calendar: calendar).isEmpty)
    }

    @Test func aDayWithoutGoalsIsLeftOutOfTheNumbers() {
        var book = book("Exercise", "Read")
        for habit in book.standing { book.setWeekdays([2], for: habit.id, on: day1, calendar: calendar) } // Mondays.
        book.toggle(book.standing[0].id, on: date(2026, 3, 9), now: date(2026, 3, 9), calendar: calendar)
        let monday = date(2026, 3, 9)
        #expect(book.habits(on: day2, calendar: calendar).isEmpty)
        let tally = book.tally(book.trackedDays(today: monday, calendar: calendar), calendar: calendar)
        #expect(tally == GoalTally(days: 1, perfectDays: 0, shares: 0.5))
        #expect(book.perfectStreak(today: monday, calendar: calendar) == StreakInfo(current: 0, best: 0))
    }

    @Test func aDayWithoutGoalsNeitherBreaksNorExtendsAStreak() {
        var book = book("Exercise")
        let id = book.standing[0].id
        book.setWeekdays([6], for: id, on: day1, calendar: calendar) // Fridays.
        book.toggle(id, on: day1, now: day1, calendar: calendar)
        #expect(book.perfectStreak(today: date(2026, 3, 12), calendar: calendar) == StreakInfo(current: 1, best: 1))
        book.toggle(id, on: date(2026, 3, 13), now: date(2026, 3, 13), calendar: calendar)
        #expect(book.perfectStreak(today: date(2026, 3, 13), calendar: calendar) == StreakInfo(current: 2, best: 2))
        #expect(book.perfectStreak(today: date(2026, 3, 16), calendar: calendar) == StreakInfo(current: 2, best: 2))
    }

    @Test func reminderLeavesOutDaysWithoutGoals() {
        var book = book("Exercise")
        book.setWeekdays([7, 1], for: book.standing[0].id, on: day1, calendar: calendar) // Weekends.
        let dates = HabitBook.reminderDates(now: date(2026, 3, 9, 12), minutesAfterMidnight: 22 * 60, todayComplete: false,
                                            calendar: calendar) { !book.habits(on: $0, calendar: calendar).isEmpty }
        #expect(dates == [date(2026, 3, 14, 22), date(2026, 3, 15, 22)])
    }

    @Test func goalsExportListsEachDayThatHadGoals() {
        var book = book("Exercise", "Read \"a\" lot")
        book.setWeekdays([6], for: book.standing[0].id, on: day1, calendar: calendar) // Fridays.
        book.setWeekdays([7], for: book.standing[1].id, on: day1, calendar: calendar) // Saturdays.
        book.toggle(book.standing[0].id, on: day1, now: day1, calendar: calendar)
        let lines = book.exportCSV(today: day3, calendar: calendar).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines == ["date,done,total,percent,ticked,missed", "2026-03-06,1,1,100,\"Exercise\",\"\"",
                         "2026-03-07,0,1,0,\"\",\"Read \"\"a\"\" lot\"", ""]) // Sunday had no goals.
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

    @Test func reminderAfterMidnightComesAtTheEndOfItsStudyDay() {
        let evening = date(2026, 3, 6, 20)
        // Still something to tick: tonight, before this study day ends at 4 AM.
        let open = HabitBook.reminderDates(now: evening, minutesAfterMidnight: 30, todayComplete: false, calendar: calendar)
        #expect(open.first == date(2026, 3, 7, 0, 30))
        // Everything ticked: no reminder tonight, the next one ends tomorrow's study day.
        let done = HabitBook.reminderDates(now: evening, minutesAfterMidnight: 30, todayComplete: true, calendar: calendar)
        #expect(done.first == date(2026, 3, 8, 0, 30))
        // Tonight's is past: the one after belongs to the next study day.
        let after = HabitBook.reminderDates(now: date(2026, 3, 7, 1), minutesAfterMidnight: 30, todayComplete: false, calendar: calendar)
        #expect(after.first == date(2026, 3, 8, 0, 30))
    }

    @Test func preferencesKeepGoalsAcrossLaunches() throws {
        let suite = "FocusTests.habits.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = Preferences(defaults: defaults)
        let id = first.habitBook.standing[0].id
        first.habitBook.toggle(id, on: .now)
        let second = Preferences(defaults: defaults)
        #expect(second.habitBook == first.habitBook)
        #expect(second.goalReminderOn && second.goalReminderMinutes == 22 * 60)
    }

    @Test func aCopyPutsGoalsBackOnlyWhereNoneAreKept() throws {
        let suite = "FocusTests.restore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var saved = HabitBook()
        saved.add("Read", on: date(2026, 3, 2), calendar: calendar)
        saved.toggle(saved.standing[0].id, on: date(2026, 3, 2), now: date(2026, 3, 2), calendar: calendar)
        var targets = GoalHistory(minutes: 90)
        targets.setRest(true, on: date(2026, 3, 2), calendar: calendar)

        // Fresh preferences, as after the data was lost: both come back.
        let fresh = Preferences(defaults: defaults)
        #expect(fresh.habitBook.isFresh() && fresh.goalHistory.isFresh)
        #expect(!saved.isFresh())
        fresh.restore(from: SettingsBackup(goals: saved, targets: targets))
        #expect(fresh.habitBook == saved)
        #expect(fresh.goalHistory == targets)

        // Goals that are still here are newer than any copy: they stay, and so do the targets.
        let kept = Preferences(defaults: defaults)
        kept.habitBook.add("Stretch", on: date(2026, 3, 3), calendar: calendar)
        let before = kept.habitBook
        kept.restore(from: SettingsBackup(goals: HabitBook.starter(on: date(2026, 3, 1), calendar: calendar),
                                          targets: GoalHistory(minutes: 30)))
        kept.restore(from: nil)
        #expect(kept.habitBook == before)
        #expect(kept.goalHistory == targets)
    }
}
