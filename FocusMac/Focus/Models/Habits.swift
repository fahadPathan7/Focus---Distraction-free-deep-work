import Foundation

nonisolated struct GoalFocusPreset: Codable, Hashable, Sendable {
    var subjectID: UUID
    var minutes: Int
    var breakMinutes: Int
    var intention: String
    /// Optional distracting app bundleIDs / normalized domains allowed when starting this goal preset.
    var allowedTargets: [String]? = nil
}

/// One of the things to do on certain days of the week, or on one day only. Shown as "Daily goals"; unrelated to the
/// focus score.
nonisolated struct Habit: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    /// "yyyy-MM-dd" of the first day it applies.
    var addedDay: String
    /// First day it no longer applies.
    var removedDay: String?
    /// The one day this goal is for, when it was added from the menu for that day only.
    var onlyDay: String?

    /// "yyyy-MM-dd" → name from that day on, so renaming leaves earlier days as they were.
    var renames: [String: String]?
    /// "yyyy-MM-dd" → weekdays (1 = Sunday … 7) it applies to from that day on. Until then: every day.
    var schedules: [String: [Int]]?
    /// Optional focus session started from this goal. Existing saved goals decode with no preset.
    var focusPreset: GoalFocusPreset?

    var isOneOff: Bool { onlyDay != nil }

    /// Every day of the week.
    static let allWeekdays = Array(1...7)

    func name(on key: String) -> String {
        let latest = renames?.keys.filter { $0 <= key }.max()
        return latest.flatMap { renames?[$0] } ?? name
    }

    var latestName: String { name(on: "9999-99-99") }

    /// The weekdays it applies to on `key` (1 = Sunday … 7).
    func weekdays(on key: String) -> [Int] {
        guard let latest = schedules?.keys.filter({ $0 <= key }).max(), let days = schedules?[latest],
              !days.isEmpty else { return Self.allWeekdays }
        return days
    }

    /// `weekday` is 1 = Sunday … 7. A goal for one day only applies there; any other on its days and weekdays.
    func applies(on key: String, weekday: Int) -> Bool {
        if let onlyDay { return key == onlyDay }
        return key >= addedDay && removedDay.map { key < $0 } != false && weekdays(on: key).contains(weekday)
    }
}

/// How a day's goals went, for the calendar colours.
nonisolated enum GoalDayStatus: Equatable, Sendable {
    /// Every goal done (green).
    case all
    /// Strictly more than half (orange).
    case most
    /// Half or fewer on a day that has closed (red).
    case missed
    /// Today, not past half yet (grey).
    case open
    /// A rest day: not counted.
    case rest

    init(done: Int, total: Int, isClosed: Bool) {
        if total > 0 && done >= total {
            self = .all
        } else if done * 2 > total {
            self = .most
        } else {
            self = isClosed && total > 0 ? .missed : .open
        }
    }
}

/// The daily goals and which were ticked on which day. Only you tick them; focus time plays no part. Adding, removing
/// or rescheduling a goal never changes past days: each day keeps the goals that applied to it.
nonisolated struct HabitBook: Codable, Equatable, Sendable {
    private(set) var habits: [Habit] = []
    /// "yyyy-MM-dd" → goals ticked that day.
    private(set) var done: [String: Set<UUID>] = [:]

    static func starter(on date: Date, calendar: Calendar = .current) -> HabitBook {
        var book = HabitBook()
        for name in ["Slept before 1 AM last night", "Woke up before 8 AM", "Exercise 10 minutes",
                     "Pray at least once", "Meditate 10 minutes", "Study at least 1h"] {
            book.add(name, on: date, calendar: calendar)
        }
        return book
    }

    private static func key(_ date: Date, _ calendar: Calendar) -> String { GoalHistory.key(date, calendar: calendar) }

    /// Goals that apply to `date`, in list order: the standing ones first, then any added for that day only.
    func habits(on date: Date, calendar: Calendar = .current) -> [Habit] {
        let key = Self.key(date, calendar)
        let applying = habits.filter { $0.applies(on: key, weekday: calendar.component(.weekday, from: date)) }
        return applying.filter { !$0.isOneOff } + applying.filter(\.isOneOff)
    }

    /// The list Settings manages. A goal for one day only isn't among them.
    var standing: [Habit] { habits.filter { $0.removedDay == nil && !$0.isOneOff } }

    /// Goals added from the menu for `date` only.
    func oneOffs(on date: Date, calendar: Calendar = .current) -> [Habit] {
        let key = Self.key(date, calendar)
        return habits.filter { $0.onlyDay == key }
    }

    /// The weekdays `id` applies to on `date` (1 = Sunday … 7); every day when there is no such goal.
    func weekdays(_ id: UUID, on date: Date, calendar: Calendar = .current) -> [Int] {
        habits.first { $0.id == id }?.weekdays(on: Self.key(date, calendar)) ?? Habit.allWeekdays
    }

    func isDone(_ habit: Habit, on date: Date, calendar: Calendar = .current) -> Bool {
        done[Self.key(date, calendar)]?.contains(habit.id) == true
    }

    func progress(on date: Date, calendar: Calendar = .current) -> (done: Int, total: Int) {
        let list = habits(on: date, calendar: calendar)
        return (list.filter { isDone($0, on: date, calendar: calendar) }.count, list.count)
    }

    func name(of habit: Habit, on date: Date, calendar: Calendar = .current) -> String {
        habit.name(on: Self.key(date, calendar))
    }

    /// Ticks or unticks. Only today can change (a day closes at 4 AM, like the study day).
    mutating func toggle(_ id: UUID, on date: Date, now: Date = StudyDay.today, calendar: Calendar = .current) {
        guard calendar.isDate(date, inSameDayAs: now), habits.contains(where: { $0.id == id }) else { return }
        let key = Self.key(date, calendar)
        var set = done[key] ?? []
        set.formSymmetricDifference([id])
        done[key] = set.isEmpty ? nil : set
    }

    /// A completed session checks the goal on the study day it started, including across the 4 AM boundary.
    /// This is idempotent and only applies if the goal was actually scheduled for that day.
    mutating func completeLinkedGoal(_ id: UUID, on date: Date, calendar: Calendar = .current) {
        guard let habit = habits.first(where: { $0.id == id }),
              habit.applies(on: Self.key(date, calendar), weekday: calendar.component(.weekday, from: date)) else { return }
        done[Self.key(date, calendar), default: []].insert(id)
    }

    mutating func setFocusPreset(_ preset: GoalFocusPreset?, for id: UUID) {
        guard let index = habits.firstIndex(where: { $0.id == id && !$0.isOneOff && $0.removedDay == nil }) else { return }
        habits[index].focusPreset = preset
    }

    mutating func add(_ name: String, on date: Date, calendar: Calendar = .current) {
        guard let trimmed = Self.cleaned(name) else { return }
        habits.append(Habit(name: trimmed, addedDay: Self.key(date, calendar)))
    }

    /// A goal for `date` only, added from the menu.
    mutating func addOneOff(_ name: String, on date: Date, calendar: Calendar = .current) {
        guard let trimmed = Self.cleaned(name) else { return }
        let key = Self.key(date, calendar)
        habits.append(Habit(name: trimmed, addedDay: key, onlyDay: key))
    }

    /// Applies to `weekdays` (1 = Sunday … 7) from `date` on; earlier days keep their weekdays. One stays on.
    mutating func setWeekdays(_ weekdays: Set<Int>, for id: UUID, on date: Date, calendar: Calendar = .current) {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
        let kept = weekdays.intersection(Set(Habit.allWeekdays))
        guard !kept.isEmpty else { return }
        let key = Self.key(date, calendar)
        habits[index].schedules = (habits[index].schedules ?? [:]).merging([key: kept.sorted()]) { _, new in new }
    }

    private static func cleaned(_ name: String) -> String? {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Applies from `date` on; earlier days keep the old name.
    mutating func rename(_ id: UUID, to name: String, on date: Date, calendar: Calendar = .current) {
        guard let trimmed = Self.cleaned(name), let index = habits.firstIndex(where: { $0.id == id }) else { return }
        let key = Self.key(date, calendar)
        if habits[index].addedDay >= key {
            habits[index].name = trimmed
        } else {
            habits[index].renames = (habits[index].renames ?? [:]).merging([key: trimmed]) { _, new in new }
        }
    }

    /// Gone from today on. A goal added today disappears completely.
    mutating func remove(_ id: UUID, on date: Date, calendar: Calendar = .current) {
        let key = Self.key(date, calendar)
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
        if habits[index].addedDay >= key {
            habits.remove(at: index)
            for (day, set) in done where set.contains(id) {
                done[day] = set.count == 1 ? nil : set.subtracting([id])
            }
        } else {
            habits[index].removedDay = key
        }
    }

    /// Swaps a goal with its neighbour on the current list (`offset` −1 up, +1 down).
    mutating func move(_ id: UUID, by offset: Int) {
        let list = standing
        guard let from = list.firstIndex(where: { $0.id == id }), list.indices.contains(from + offset),
              let a = habits.firstIndex(where: { $0.id == id }),
              let b = habits.firstIndex(where: { $0.id == list[from + offset].id }) else { return }
        habits.swapAt(a, b)
    }

    mutating func clearTicks() { done = [:] }

    /// Whether anything here is from before `date`: a list that has just started has only its goals, none ticked.
    func isFresh(asOf date: Date = StudyDay.today, calendar: Calendar = .current) -> Bool {
        let key = Self.key(date, calendar)
        return done.isEmpty && habits.allSatisfy { $0.addedDay >= key }
    }

    /// First day any goal applied.
    func firstDay(calendar: Calendar = .current) -> Date? {
        guard let key = habits.map(\.addedDay).min() else { return nil }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// When to send the evening reminder over the next week. Today is left out once everything is done, and so is
    /// any day without goals (`hasGoals`).
    static func reminderDates(now: Date, minutesAfterMidnight: Int, todayComplete: Bool,
                              days: Int = 7, calendar: Calendar = .current,
                              hasGoals: (Date) -> Bool = { _ in true }) -> [Date] {
        // A day's reminder belongs to its study day, which only starts at 4 AM.
        let today = StudyDay.of(now, calendar: calendar)
        // One set between midnight and 4 AM comes at the end of that day, on the next calendar day.
        let calendarDaysLater = minutesAfterMidnight < StudyDay.resetHour * 60 ? 1 : 0
        return (0..<days).compactMap { offset in
            guard !(offset == 0 && todayComplete),
                  let studyDay = calendar.date(byAdding: .day, value: offset, to: today),
                  hasGoals(studyDay),
                  let day = calendar.date(byAdding: .day, value: calendarDaysLater, to: studyDay),
                  let time = calendar.date(bySettingHour: minutesAfterMidnight / 60,
                                           minute: minutesAfterMidnight % 60, second: 0, of: day),
                  time > now else { return nil }
            return time
        }
    }
}

// MARK: - Measures

/// Goals are measured in percentages: the number of goals can differ from day to day.
nonisolated struct GoalTally: Equatable, Sendable {
    /// Days that had goals.
    var days = 0
    /// Days at 100%.
    var perfectDays = 0
    /// Each day's share done (0…1), added up.
    var shares = 0.0

    /// The average day, 0…100; nil when nothing was tracked.
    var percent: Int? { days > 0 ? Int((shares / Double(days) * 100).rounded()) : nil }
    var percentText: String { percent.map { "\($0)%" } ?? "–" }
}

extension HabitBook {
    /// One day's share done, 0…100.
    static func percent(done: Int, total: Int) -> Int {
        total > 0 ? Int((Double(done) / Double(total) * 100).rounded()) : 0
    }

    /// Every day from the first tracked one up to `today`.
    func trackedDays(today: Date, calendar: Calendar = .current) -> [Date] {
        guard var day = firstDay(calendar: calendar) else { return [] }
        var result: [Date] = []
        while day <= calendar.startOfDay(for: today) {
            result.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = calendar.startOfDay(for: next)
        }
        return result
    }

    /// Rest days are left out (`isRest`).
    func tally(_ days: [Date], calendar: Calendar = .current, isRest: (Date) -> Bool = { _ in false }) -> GoalTally {
        var result = GoalTally()
        for day in days where !isRest(day) {
            let progress = progress(on: day, calendar: calendar)
            guard progress.total > 0 else { continue }
            result.days += 1
            result.shares += Double(progress.done) / Double(progress.total)
            result.perfectDays += progress.done == progress.total ? 1 : 0
        }
        return result
    }

    /// The tally of the tracked days inside `interval`.
    func tally(in interval: DateInterval, today: Date, calendar: Calendar = .current,
               isRest: (Date) -> Bool = { _ in false }) -> GoalTally {
        tally(trackedDays(today: today, calendar: calendar).filter { $0 >= interval.start && $0 < interval.end },
              calendar: calendar, isRest: isRest)
    }

    /// Finished calendar weeks with all seven days at 100%.
    func perfectWeeks(today: Date, calendar: Calendar = .current, isRest: (Date) -> Bool = { _ in false }) -> Int {
        let weeks = Dictionary(grouping: trackedDays(today: today, calendar: calendar)) {
            calendar.dateInterval(of: .weekOfYear, for: $0)?.start ?? $0
        }
        return weeks.filter { start, days in
            guard let end = calendar.dateInterval(of: .weekOfYear, for: start)?.end, end <= today else { return false }
            let active = days.filter { !isRest($0) }
            return days.count == 7 && !active.isEmpty && tally(active, calendar: calendar).perfectDays == active.count
        }.count
    }

    /// Days in a row at 100%. Today doesn't break it until it's over; a day without goals is skipped.
    func perfectStreak(today: Date, calendar: Calendar = .current, isRest: (Date) -> Bool = { _ in false }) -> StreakInfo {
        var info = StreakInfo()
        var run = 0
        for day in trackedDays(today: today, calendar: calendar) where !isRest(day) {
            let progress = progress(on: day, calendar: calendar)
            guard progress.total > 0 else { continue }
            if progress.done == progress.total {
                run += 1
                info.best = max(info.best, run)
            } else if !calendar.isDate(day, inSameDayAs: today) {
                run = 0
            }
        }
        info.current = run
        return info
    }

    /// One row per day that had goals, newest last: date, done, total, percent, the goals ticked, the ones missed.
    func exportCSV(today: Date, calendar: Calendar = .current) -> String {
        var lines = ["date,done,total,percent,ticked,missed"]
        for day in trackedDays(today: today, calendar: calendar) {
            let list = habits(on: day, calendar: calendar)
            let ticked = list.filter { isDone($0, on: day, calendar: calendar) }
            guard !list.isEmpty else { continue }
            let missed = list.filter { !ticked.contains($0) }
            let percent = Self.percent(done: ticked.count, total: list.count)
            lines.append("\(Self.key(day, calendar)),\(ticked.count),\(list.count),\(percent),\(csvNames(ticked, on: day, calendar: calendar)),\(csvNames(missed, on: day, calendar: calendar))")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func csvNames(_ list: [Habit], on day: Date, calendar: Calendar) -> String {
        "\"" + list.map { name(of: $0, on: day, calendar: calendar).replacingOccurrences(of: "\"", with: "\"\"") }
            .joined(separator: "; ") + "\""
    }
}
