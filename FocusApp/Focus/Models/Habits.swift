import Foundation

/// One of the fixed things to do every day. Shown as "Daily goals"; unrelated to the focus score.
nonisolated struct Habit: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    /// "yyyy-MM-dd" of the first day it applies.
    var addedDay: String
    /// First day it no longer applies.
    var removedDay: String?

    /// "yyyy-MM-dd" → name from that day on, so renaming leaves earlier days as they were.
    var renames: [String: String]?

    func name(on key: String) -> String {
        let latest = renames?.keys.filter { $0 <= key }.max()
        return latest.flatMap { renames?[$0] } ?? name
    }

    var latestName: String { name(on: "9999-99-99") }

    func applies(on key: String) -> Bool { key >= addedDay && removedDay.map { key < $0 } != false }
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

/// The daily goals and which were ticked on which day. Only you tick them; focus time plays no part. Adding or removing a goal never changes past days.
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

    /// Goals that apply to `date`, in list order.
    func habits(on date: Date, calendar: Calendar = .current) -> [Habit] {
        let key = Self.key(date, calendar)
        return habits.filter { $0.applies(on: key) }
    }

    /// Goals still on the list.
    var current: [Habit] { habits.filter { $0.removedDay == nil } }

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

    mutating func add(_ name: String, on date: Date, calendar: Calendar = .current) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !trimmed.isEmpty else { return }
        habits.append(Habit(name: trimmed, addedDay: Self.key(date, calendar)))
    }

    /// Applies from `date` on; earlier days keep the old name.
    mutating func rename(_ id: UUID, to name: String, on date: Date, calendar: Calendar = .current) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !trimmed.isEmpty, let index = habits.firstIndex(where: { $0.id == id }) else { return }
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
        let list = current
        guard let from = list.firstIndex(where: { $0.id == id }), list.indices.contains(from + offset),
              let a = habits.firstIndex(where: { $0.id == id }),
              let b = habits.firstIndex(where: { $0.id == list[from + offset].id }) else { return }
        habits.swapAt(a, b)
    }

    mutating func clearTicks() { done = [:] }

    /// First day any goal applied.
    func firstDay(calendar: Calendar = .current) -> Date? {
        guard let key = habits.map(\.addedDay).min() else { return nil }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// When to send the evening reminder over the next week; today is left out once everything is done.
    static func reminderDates(now: Date, minutesAfterMidnight: Int, todayComplete: Bool,
                              days: Int = 7, calendar: Calendar = .current) -> [Date] {
        // A day's reminder belongs to its study day, which only starts at 4 AM.
        let today = StudyDay.of(now, calendar: calendar)
        return (0..<days).compactMap { offset in
            guard !(offset == 0 && todayComplete),
                  let day = calendar.date(byAdding: .day, value: offset, to: today),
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

    /// Days in a row at 100%. Today doesn't break it until it's over.
    func perfectStreak(today: Date, calendar: Calendar = .current, isRest: (Date) -> Bool = { _ in false }) -> StreakInfo {
        var info = StreakInfo()
        var run = 0
        for day in trackedDays(today: today, calendar: calendar) where !isRest(day) {
            let progress = progress(on: day, calendar: calendar)
            if progress.total > 0 && progress.done == progress.total {
                run += 1
                info.best = max(info.best, run)
            } else if !calendar.isDate(day, inSameDayAs: today) {
                run = 0
            }
        }
        info.current = run
        return info
    }
}
