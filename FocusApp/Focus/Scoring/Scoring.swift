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
}

/// Score formulas. See readme §2 "Scoring".
nonisolated enum Scoring {
    /// Rating used for the rating part of the score when a session wasn't rated.
    static let neutralRating = 3.0

    /// `rating × 20 − 10 × slips`, clamped to 0…100.
    static func sessionScore(rating: Int?, slips: Int) -> Int {
        let ratingPart = (rating.map(Double.init) ?? neutralRating) * 20
        return clamp(Int((ratingPart - Double(10 * slips)).rounded()))
    }

    /// 50% goal progress + 30% average rating + 20% distraction-free. A day without sessions scores 0.
    static func dayScore(focusSeconds: Double, goalSeconds: Double, ratings: [Int?], slips: Int) -> Int {
        guard !ratings.isEmpty else { return 0 }
        let progress = goalSeconds > 0 ? min(1, focusSeconds / goalSeconds) : 1
        let avgRating = ratings.map { $0.map(Double.init) ?? neutralRating }.reduce(0, +) / Double(ratings.count)
        let distractionFree = Double(max(0, 100 - 10 * slips)) / 100
        return clamp(Int((50 * progress + 30 * (avgRating / 5) + 20 * distractionFree).rounded()))
    }

    private static func clamp(_ value: Int) -> Int { min(100, max(0, value)) }
}

/// Everything that happened on one calendar day.
nonisolated struct DayStats: Identifiable, Hashable, Sendable {
    var id: Date { day }
    let day: Date
    var focusSeconds: Double = 0
    var sessionCount = 0
    var completedCount = 0
    var ratings: [Int?] = []
    var slips = 0
    var bySubject: [UUID?: Double] = [:]
    var score = 0

    var averageRating: Double? {
        let rated = ratings.compactMap { $0 }
        return rated.isEmpty ? nil : Double(rated.reduce(0, +)) / Double(rated.count)
    }
}

nonisolated struct PeriodSummary: Hashable, Sendable {
    var focusSeconds: Double = 0
    var sessions = 0
    var slips = 0
    var score = 0
    var averageRating: Double?
    var activeDays = 0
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

    /// Groups sessions by the local day they **started** on.
    func dayMap(_ snapshots: [SessionSnapshot]) -> [Date: DayStats] {
        var map: [Date: DayStats] = [:]
        for s in snapshots {
            let day = calendar.startOfDay(for: s.startedAt)
            var stats = map[day] ?? DayStats(day: day)
            stats.focusSeconds += s.focusedSeconds
            stats.sessionCount += 1
            stats.completedCount += s.completed ? 1 : 0
            stats.ratings.append(s.rating)
            stats.slips += s.continuedSlips
            stats.bySubject[s.subjectID, default: 0] += s.focusedSeconds
            map[day] = stats
        }
        for (day, stats) in map {
            var scored = stats
            scored.score = Scoring.dayScore(focusSeconds: stats.focusSeconds, goalSeconds: goalSeconds,
                                            ratings: stats.ratings, slips: stats.slips)
            map[day] = scored
        }
        return map
    }

    /// One entry per day in `interval` (empty days included).
    func series(in interval: DateInterval, days: [Date: DayStats]) -> [DayStats] {
        var result: [DayStats] = []
        var day = calendar.startOfDay(for: interval.start)
        while day < interval.end {
            result.append(days[day] ?? DayStats(day: day))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    /// Totals for a period. The score averages day scores from the first day you used the app
    /// (earlier days don't count against you) up to `today`.
    func summary(in interval: DateInterval, days: [Date: DayStats], today: Date) -> PeriodSummary {
        let todayStart = calendar.startOfDay(for: today)
        let firstDay = days.keys.min() ?? todayStart
        let all = series(in: interval, days: days)
        var summary = PeriodSummary()
        var allRatings: [Int] = []
        for d in all {
            summary.focusSeconds += d.focusSeconds
            summary.sessions += d.sessionCount
            summary.slips += d.slips
            summary.activeDays += d.sessionCount > 0 ? 1 : 0
            allRatings += d.ratings.compactMap { $0 }
            for (k, v) in d.bySubject { summary.bySubject[k, default: 0] += v }
        }
        let scoredDays = all.filter { $0.day <= todayStart && $0.day >= firstDay }
        if !scoredDays.isEmpty {
            summary.score = Int((Double(scoredDays.map(\.score).reduce(0, +)) / Double(scoredDays.count)).rounded())
        }
        if !allRatings.isEmpty {
            summary.averageRating = Double(allRatings.reduce(0, +)) / Double(allRatings.count)
        }
        return summary
    }

    func goalMet(_ seconds: Double) -> Bool {
        goalSeconds > 0 ? seconds >= goalSeconds : seconds > 0
    }

    /// Current streak counts back from today if today's goal is met, otherwise from yesterday
    /// (today doesn't break the streak until it's over).
    func streak(dayTotals: [Date: Double], today: Date) -> StreakInfo {
        let metDays = Set(dayTotals.filter { goalMet($0.value) }.keys)
        var info = StreakInfo()
        let todayStart = calendar.startOfDay(for: today)

        var cursor = metDays.contains(todayStart)
            ? todayStart
            : (calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart)
        while metDays.contains(cursor) {
            info.current += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }

        var run = 0
        var previous: Date?
        for day in metDays.sorted() {
            if let previous, let expected = calendar.date(byAdding: .day, value: 1, to: previous),
               calendar.isDate(expected, inSameDayAs: day) {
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
