import Foundation

/// An immutable copy of a saved session, safe to use off the main thread.
nonisolated struct SessionSnapshot: Identifiable, Hashable, Sendable {
    let id: UUID
    let subjectID: UUID?
    let startedAt: Date
    let endedAt: Date
    let plannedMinutes: Int
    let focusedSeconds: Double
    let completed: Bool
    let rating: Int?
    /// Slips where the user chose "Continue anyway".
    let continuedSlips: Int
    /// Focused-seconds offsets where a pause of at least a minute happened.
    var pauseOffsets: [Double] = []
    /// Times the user said "I need this" for study (not slips).
    var neededCount = 0
    var topicChanges: [TopicChange] = []
    var topics: TopicTimeline { TopicTimeline(initialSubjectID: subjectID, changes: topicChanges) }

    /// Lengths of the unbroken pieces of the session.
    var stretches: [Double] {
        let cuts = [0] + pauseOffsets.filter { $0 > 0 && $0 < focusedSeconds }.sorted() + [focusedSeconds]
        return zip(cuts.dropFirst(), cuts).map(-).filter { $0 > 0 }
    }

    var scored: ScoredSession { ScoredSession(seconds: focusedSeconds, rating: rating, stretches: stretches) }
}

/// A study day runs from 4 AM to 4 AM, so a late night counts for the day it began on.
/// Focus time, scores and targets use it. Daily goals use the plain calendar day instead.
nonisolated enum StudyDay {
    static let resetHour = 4

    /// The study day `moment` belongs to, as that day's midnight.
    static func of(_ moment: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: moment)
        guard calendar.component(.hour, from: moment) < resetHour,
              let previous = calendar.date(byAdding: .day, value: -1, to: day) else { return day }
        return calendar.startOfDay(for: previous)
    }

    static var today: Date { of(.now) }
}

/// The part of a session the score needs.
nonisolated struct ScoredSession: Hashable, Sendable {
    var seconds: Double
    var rating: Int?
    /// Unbroken pieces; `nil` means the whole session was one.
    var stretches: [Double]? = nil
}

/// Score formulas. See readme §2 "Scoring". The daily target is not part of the score.
nonisolated enum Scoring {
    /// Rating used when a session wasn't rated.
    static let neutralRating = 3.0
    /// Focus time that earns the full time points, the same every day.
    static let fullDaySeconds: Double = 4 * 3600
    /// Session length that earns the full deep-focus points.
    static let deepSessionSeconds: Double = 45 * 60
    static let freeSlips = 10

    /// Up to 40 for focus time, 30 for rating, 20 for deep focus, 10 for staying distraction-free.
    struct DayBreakdown: Equatable, Sendable {
        var focusSeconds: Double
        /// 1…5, longer sessions count more.
        var averageRating: Double
        /// Typical unbroken stretch (each capped at 45 minutes), longer ones count more.
        var deepSeconds: Double
        var slips: Int

        var timePoints: Double { 40 * min(1, focusSeconds / Scoring.fullDaySeconds) }
        var ratingPoints: Double { 30 * (averageRating / 5) }
        var deepPoints: Double { 20 * min(1, deepSeconds / Scoring.deepSessionSeconds) }
        /// 10, minus 1 per slip; beyond 10 slips each extra one costs 3 points of the total.
        var distractionPoints: Double {
            Double(slips <= Scoring.freeSlips ? Scoring.freeSlips - slips : -3 * (slips - Scoring.freeSlips))
        }
        var total: Int {
            min(100, max(0, Int((timePoints + ratingPoints + deepPoints + distractionPoints).rounded())))
        }
    }

    /// Nil for a day without sessions.
    static func dayBreakdown(sessions: [ScoredSession], slips: Int) -> DayBreakdown? {
        let total = sessions.map(\.seconds).reduce(0, +)
        guard total > 0 else { return nil }
        let rating = sessions.map { ($0.rating.map(Double.init) ?? neutralRating) * $0.seconds }.reduce(0, +) / total
        let stretches = sessions.flatMap { $0.stretches ?? [$0.seconds] }
        let deep = stretches.map { min($0, deepSessionSeconds) * $0 }.reduce(0, +) / total
        return DayBreakdown(focusSeconds: total, averageRating: rating, deepSeconds: deep, slips: slips)
    }

    /// A day without sessions scores 0.
    static func dayScore(sessions: [ScoredSession], slips: Int) -> Int {
        dayBreakdown(sessions: sessions, slips: slips)?.total ?? 0
    }
}

/// Daily targets: a default for each weekday plus one-off changes for single dates.
/// Weekday defaults are versioned by the day they changed, so editing them never rewrites the past.
nonisolated struct GoalHistory: Codable, Hashable, Sendable {
    static let range = 30...720
    static let step = 30
    private static let beginning = "0000-00-00"

    /// "yyyy-MM-dd" → seven targets in minutes (index 0 = Sunday) from that day on.
    private(set) var weekly: [String: [Int]]
    /// "yyyy-MM-dd" → target for that date only.
    private(set) var overrides: [String: Int] = [:]
    /// "yyyy-MM-dd" of days marked as rest.
    private(set) var rest: Set<String> = []

    /// `minutes` for every weekday, applying until the first change.
    init(minutes: Int) { weekly = [Self.beginning: Array(repeating: minutes, count: 7)] }

    private enum CodingKeys: String, CodingKey { case weekly, overrides, entries, rest }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let weekly = try c.decodeIfPresent([String: [Int]].self, forKey: .weekly) {
            self.weekly = weekly
            overrides = try c.decodeIfPresent([String: Int].self, forKey: .overrides) ?? [:]
            rest = try c.decodeIfPresent(Set<String>.self, forKey: .rest) ?? []
        } else {
            // Earlier format: one target for every day, "date → minutes".
            let entries = try c.decode([String: Int].self, forKey: .entries)
            weekly = entries.mapValues { Array(repeating: $0, count: 7) }
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(weekly, forKey: .weekly)
        try c.encode(overrides, forKey: .overrides)
        if !rest.isEmpty { try c.encode(rest, forKey: .rest) }
    }

    static func key(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private func week(for key: String) -> [Int] {
        let latest = weekly.keys.filter { $0 <= key }.max() ?? weekly.keys.min()
        return latest.flatMap { weekly[$0] } ?? Array(repeating: 0, count: 7)
    }

    /// The weekday's default as of `date`. `weekday` is 1 (Sunday) … 7.
    func defaultMinutes(weekday: Int, asOf date: Date, calendar: Calendar = .current) -> Int {
        let week = week(for: Self.key(date, calendar: calendar))
        return week.indices.contains(weekday - 1) ? week[weekday - 1] : 0
    }

    func minutes(on date: Date, calendar: Calendar = .current) -> Int {
        overrides[Self.key(date, calendar: calendar)]
            ?? defaultMinutes(weekday: calendar.component(.weekday, from: date), asOf: date, calendar: calendar)
    }

    func isRest(_ date: Date, calendar: Calendar = .current) -> Bool {
        rest.contains(Self.key(date, calendar: calendar))
    }

    mutating func setRest(_ on: Bool, on date: Date, calendar: Calendar = .current) {
        let key = Self.key(date, calendar: calendar)
        if on { rest.insert(key) } else { rest.remove(key) }
    }

    func isOverridden(_ date: Date, calendar: Calendar = .current) -> Bool {
        overrides[Self.key(date, calendar: calendar)] != nil
    }

    /// Changes a weekday's default from `date` on.
    mutating func setDefault(_ minutes: Int, weekday: Int, from date: Date, calendar: Calendar = .current) {
        let key = Self.key(date, calendar: calendar)
        var week = week(for: key)
        guard week.indices.contains(weekday - 1) else { return }
        week[weekday - 1] = minutes
        weekly[key] = week
    }

    /// Changes one date only. Setting it back to the weekday default removes the change.
    mutating func setTarget(_ minutes: Int, on date: Date, calendar: Calendar = .current) {
        let usual = defaultMinutes(weekday: calendar.component(.weekday, from: date), asOf: date, calendar: calendar)
        overrides[Self.key(date, calendar: calendar)] = minutes == usual ? nil : minutes
    }

    /// Whether only the starting defaults are here: no weekday was changed, no day was set apart or marked as rest.
    var isFresh: Bool { weekly.count == 1 && overrides.isEmpty && rest.isEmpty }
}

/// Everything that happened on one calendar day.
nonisolated struct DayStats: Identifiable, Hashable, Sendable {
    var id: Date { day }
    let day: Date
    var focusSeconds: Double = 0
    var sessionCount = 0
    var completedCount = 0
    var sessions: [ScoredSession] = []
    var goalSeconds: Double = 0
    var slips = 0
    var bySubject: [UUID?: Double] = [:]
    var score = 0
    /// A day marked as rest: not counted for targets, score averages or streaks.
    var isRest = false

    var goalMet: Bool { goalSeconds > 0 ? focusSeconds >= goalSeconds : focusSeconds > 0 }

    /// Rated sessions only, longer ones counting more.
    var averageRating: Double? { Self.weightedRating(sessions) }

    static func weightedRating(_ sessions: [ScoredSession]) -> Double? {
        let rated = sessions.filter { $0.rating != nil }
        let seconds = rated.map(\.seconds).reduce(0, +)
        guard seconds > 0 else { return nil }
        return rated.map { Double($0.rating ?? 0) * $0.seconds }.reduce(0, +) / seconds
    }
}

nonisolated struct PeriodSummary: Hashable, Sendable {
    var focusSeconds: Double = 0
    var sessions = 0
    var slips = 0
    var score = 0
    var averageRating: Double?
    var activeDays = 0
    var targetsMet = 0
    /// Days the period is judged on (from first use up to today).
    var countedDays = 0
    /// Plain per-day means: sum over the counted days ÷ number of days (days off count as zero).
    var focusSecondsPerDay: Double = 0
    var ratingPerDay: Double?
    var bySubject: [UUID?: Double] = [:]
}

nonisolated struct StreakInfo: Hashable, Sendable {
    var current = 0
    var best = 0
}

/// Pure aggregation of snapshots into days, periods and streaks.
nonisolated struct StatsCalculator: Sendable {
    let calendar: Calendar
    let goalSeconds: Double
    /// Per-day targets; without it every day uses `goalSeconds`.
    var goalHistory: GoalHistory? = nil

    func goalSeconds(on day: Date) -> Double {
        goalHistory.map { Double($0.minutes(on: day, calendar: calendar) * 60) } ?? goalSeconds
    }

    func isRest(_ day: Date) -> Bool { goalHistory?.isRest(day, calendar: calendar) ?? false }

    /// Groups sessions by the study day they **started** in.
    func dayMap(_ snapshots: [SessionSnapshot]) -> [Date: DayStats] {
        var map: [Date: DayStats] = [:]
        for s in snapshots {
            let day = StudyDay.of(s.startedAt, calendar: calendar)
            var stats = map[day] ?? DayStats(day: day, goalSeconds: goalSeconds(on: day), isRest: isRest(day))
            stats.focusSeconds += s.focusedSeconds
            stats.sessionCount += 1
            stats.completedCount += s.completed ? 1 : 0
            stats.sessions.append(s.scored)
            stats.slips += s.continuedSlips
            let topics = s.topics
            for (index, topic) in topics.subjectIDs.enumerated() {
                let span = topics.bounds(for: index, focused: s.focusedSeconds)
                let seconds = span.upperBound - span.lowerBound
                if seconds > 0 { stats.bySubject[topic, default: 0] += seconds }
            }
            map[day] = stats
        }
        for (day, stats) in map {
            var scored = stats
            scored.score = Scoring.dayScore(sessions: stats.sessions, slips: stats.slips)
            map[day] = scored
        }
        return map
    }

    /// One entry per day in `interval` (empty days included).
    func series(in interval: DateInterval, days: [Date: DayStats]) -> [DayStats] {
        var result: [DayStats] = []
        var day = calendar.startOfDay(for: interval.start)
        while day < interval.end {
            var stats = days[day] ?? DayStats(day: day, goalSeconds: goalSeconds(on: day))
            stats.isRest = isRest(day)
            result.append(stats)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    /// Totals for a period. The score averages day scores from the first day you used the app
    /// (earlier days don't count against you) up to `today`.
    func summary(in interval: DateInterval, days: [Date: DayStats], today: Date) -> PeriodSummary {
        let todayStart = StudyDay.of(today, calendar: calendar)
        let firstDay = days.keys.min() ?? todayStart
        let all = series(in: interval, days: days)
        var summary = PeriodSummary()
        var allSessions: [ScoredSession] = []
        for d in all {
            summary.focusSeconds += d.focusSeconds
            summary.sessions += d.sessionCount
            summary.slips += d.slips
            summary.activeDays += d.sessionCount > 0 ? 1 : 0
            allSessions += d.sessions
            for (k, v) in d.bySubject { summary.bySubject[k, default: 0] += v }
        }
        let scoredDays = all.filter { $0.day <= todayStart && $0.day >= firstDay && !$0.isRest }
        if !scoredDays.isEmpty {
            summary.score = Int((Double(scoredDays.map(\.score).reduce(0, +)) / Double(scoredDays.count)).rounded())
        }
        summary.countedDays = scoredDays.count
        if !scoredDays.isEmpty {
            summary.focusSecondsPerDay = scoredDays.map(\.focusSeconds).reduce(0, +) / Double(scoredDays.count)
        }
        // A day studied but never rated has no rating to add, so it isn't divided by either.
        let ratingDays = scoredDays.filter { $0.sessionCount == 0 || $0.averageRating != nil }
        if scoredDays.contains(where: { $0.averageRating != nil }) {
            summary.ratingPerDay = ratingDays.map { $0.averageRating ?? 0 }.reduce(0, +) / Double(ratingDays.count)
        }
        summary.targetsMet = scoredDays.filter { $0.sessionCount > 0 && $0.goalMet }.count
        summary.averageRating = DayStats.weightedRating(allSessions)
        return summary
    }

    func goalMet(_ seconds: Double, on day: Date) -> Bool {
        let goal = goalSeconds(on: day)
        return goal > 0 ? seconds >= goal : seconds > 0
    }

    /// Current streak counts back from today if today's goal is met, otherwise from yesterday
    /// (today doesn't break the streak until it's over).
    func streak(dayTotals: [Date: Double], today: Date) -> StreakInfo {
        let metDays = Set(dayTotals.filter { goalMet($0.value, on: $0.key) }.keys)
        var info = StreakInfo()
        let todayStart = StudyDay.of(today, calendar: calendar)

        // Rest days neither add to a streak nor break it.
        var cursor = metDays.contains(todayStart) || isRest(todayStart)
            ? todayStart
            : (calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart)
        while metDays.contains(cursor) || isRest(cursor) {
            if metDays.contains(cursor) { info.current += 1 }
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }

        /// True when only rest days lie between `a` and `b`.
        func connects(_ a: Date, _ b: Date) -> Bool {
            var day = calendar.date(byAdding: .day, value: 1, to: a) ?? b
            while day < b {
                if !isRest(day) { return false }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return false }
                day = next
            }
            return true
        }

        var run = 0
        var previous: Date?
        for day in metDays.sorted() {
            if let previous, connects(previous, day) {
                run += 1
            } else {
                run = 1
            }
            info.best = max(info.best, run)
            previous = day
        }
        info.best = max(info.best, info.current)
        return info
    }

    func interval(_ component: Calendar.Component, containing date: Date) -> DateInterval {
        calendar.dateInterval(of: component, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 86_400)
    }
}

/// Normalizes and matches website domains. Mirrors extension/shared/domain.js.
nonisolated enum DomainRules {
    /// "https://www.Facebook.com/path" → "facebook.com". Returns nil when it isn't a plausible domain.
    static func normalize(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = s.range(of: "://") { s = String(s[range.upperBound...]) }
        if let cut = s.firstIndex(where: { "/?#".contains($0) }) { s = String(s[..<cut]) }
        if let colon = s.lastIndex(of: ":") { s = String(s[..<colon]) }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        while s.hasSuffix(".") { s.removeLast() }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard s.contains("."), !s.hasPrefix("."), s.count <= 253,
              s.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return s
    }

    /// True when `host` is `domain` or one of its subdomains.
    static func host(_ host: String, matches domain: String) -> Bool {
        guard let h = normalize(host), let d = normalize(domain) else { return false }
        return h == d || h.hasSuffix("." + d)
    }
}
