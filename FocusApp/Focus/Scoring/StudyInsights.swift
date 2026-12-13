import Foundation

/// Starting week -> changes only. A zero retires a goal without rewriting prior weeks.
nonisolated struct WeeklyTargets: Codable, Equatable, Sendable {
    private var changes: [String: [UUID: Int]] = [:]
    var isEmpty: Bool { changes.isEmpty }

    private func key(_ day: Date, _ calendar: Calendar) -> String {
        GoalHistory.key(calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day, calendar: calendar)
    }

    mutating func set(_ id: UUID, minutes: Int, on day: Date, calendar: Calendar = .current) {
        let week = key(day, calendar)
        changes[week, default: [:]][id] = min(7 * 24 * 60, max(0, minutes))
    }

    func minutes(_ id: UUID, on day: Date, calendar: Calendar = .current) -> Int {
        let week = key(day, calendar)
        let latest = changes.keys.filter { $0 <= week && changes[$0]?[id] != nil }.max()
        return latest.flatMap { changes[$0]?[id] } ?? 0
    }

    func seconds(on day: Date, calendar: Calendar = .current) -> [UUID: Double] {
        let week = key(day, calendar)
        var targets: [UUID: Double] = [:]
        for date in changes.keys.sorted() where date <= week {
            for (id, value) in changes[date] ?? [:] {
                targets[id] = value > 0 ? Double(value * 60) : nil
            }
        }
        return targets
    }

    static func progress(_ sessions: [SessionSnapshot], on day: Date, calendar: Calendar = .current) -> [UUID?: Double] {
        let calc = StatsCalculator(calendar: calendar, goalSeconds: 0)
        let week = calc.interval(.weekOfYear, containing: day)
        let rows = sessions.reversed().prefix { StudyDay.of($0.startedAt, calendar: calendar) >= week.start }
        return calc.summary(in: week, days: calc.dayMap(Array(rows)), today: day).bySubject
    }
}

nonisolated struct FocusHour: Identifiable {
    let id: Int
    var count = 0
    var rated = 0
    var seconds = 0.0
    var slips = 0
    var estimated = false
    private var dates = Set<Date>()
    private var ratedSeconds = 0.0
    private var ratingSum = 0.0
    private var completedSeconds = 0.0
    private var continuitySeconds = 0.0

    var days: Int { dates.count }
    var rating: Double? { ratedSeconds > 0 ? ratingSum / ratedSeconds : nil }
    var completion: Double { completedSeconds / seconds }
    var continuity: Double { continuitySeconds / seconds }
    var dailyMinutes: Double { seconds / 60 / Double(days) }
    var eligible: Bool { seconds >= 3600 && ratedSeconds >= 1800 && days >= 2 && rated >= 2 }
    var quality: Double {
        let weightedRating = (ratingSum + (seconds - ratedSeconds) * Scoring.neutralRating) / seconds
        let performance = completion + 2 * continuity + 1 / (1 + Double(slips) * 3600 / seconds)
        return 4 * weightedRating / 5 + performance + 2 * min(1, dailyMinutes / 45)
    }

    static func buckets(_ sessions: [SessionSnapshot], calendar: Calendar = .current) -> [Self] {
        var hours: [Int: Self] = [:]
        for row in sessions where row.focusedSeconds > 0 {
            var touched = Set<Int>()
            let continuity = row.scored.continuity
            let elapsed = row.endedAt.timeIntervalSince(row.startedAt)
            let estimated = row.gaps == nil && elapsed > row.focusedSeconds + 0.01
            // Legacy records contain break offsets but no durations. Spread any
            // missing time over the saved pauses, or proportionally if none exist.
            let cuts = row.pauseOffsets.filter { $0 > 0 && $0 < row.focusedSeconds }.sorted()
            let gapLength = max(0, elapsed - row.focusedSeconds) / Double(max(1, cuts.count))
            let gaps = row.gaps ?? cuts.map { FocusGap(offset: $0, duration: gapLength) }
            let scale = estimated && cuts.isEmpty ? elapsed / row.focusedSeconds : 1
            var start = row.startedAt
            var offset = 0.0
            for gap in gaps + [FocusGap(offset: row.focusedSeconds, duration: 0)] {
                let stop = min(row.focusedSeconds, max(offset, gap.offset))
                let end = start.addingTimeInterval((stop - offset) * scale)
                while start < end {
                    let hour = calendar.component(.hour, from: start)
                    let boundary = calendar.dateInterval(of: .hour, for: start)?.end ?? end
                    let next = boundary > start ? min(boundary, end) : end
                    let seconds = next.timeIntervalSince(start) / scale
                    var bucket = hours[hour] ?? Self(id: hour)
                    let first = touched.insert(hour).inserted
                    if first { bucket.count += 1 }
                    bucket.seconds += seconds
                    bucket.dates.insert(calendar.startOfDay(for: start))
                    bucket.estimated = bucket.estimated || estimated
                    bucket.continuitySeconds += seconds * continuity
                    if row.completed { bucket.completedSeconds += seconds }
                    if let rating = row.rating {
                        if first { bucket.rated += 1 }
                        bucket.ratedSeconds += seconds
                        bucket.ratingSum += Double(rating) * seconds
                    }
                    hours[hour] = bucket
                    start = next
                }
                start = end.addingTimeInterval(gap.duration)
                offset = stop
            }
            for slip in row.responses where slip.continued && slip.needed != true {
                let hour = calendar.component(.hour, from: slip.at)
                if touched.contains(hour) { hours[hour]?.slips += 1 }
            }
        }
        return hours.values.sorted { $0.id < $1.id }
    }
}

nonisolated enum ResponseFilter: String, CaseIterable {
    case all = "All", apps = "Apps", sites = "Websites"
}

nonisolated struct DistractionReport {
    struct Source: Identifiable {
        let kind: SlipKind
        let target: String
        var count: Int
        var id: String { kind.rawValue + ":" + target }
    }
    struct Week: Identifiable {
        var id: Date
        var count: Int
    }
    var sources: [Source]
    var weeks: [Week]
    var needed: Int
    var returned: Int
    var slips: Int
    var rate: Double?

    init(_ rows: [SessionSnapshot], filter: ResponseFilter = .all, start: Date, through today: Date,
         calendar: Calendar = .current) {
        func week(_ day: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day }
        var counts: [Date: Int] = [:]
        var bySource: [String: Source] = [:]
        needed = 0
        returned = 0
        slips = 0
        for row in rows where !row.responses.isEmpty {
            let startWeek = week(StudyDay.of(row.startedAt, calendar: calendar))
            for event in row.responses {
                if filter == .apps && event.kind != .app { continue }
                if filter == .sites && event.kind == .app { continue }
                if event.needed == true { needed += 1; continue }
                if !event.continued { returned += 1; continue }
                slips += 1
                counts[startWeek, default: 0] += 1
                let source = Source(kind: event.kind, target: event.target, count: 0)
                bySource[source.id, default: source].count += 1
            }
        }
        let seconds = rows.map(\.focusedSeconds).reduce(0,+)
        rate = seconds > 0 ? Double(slips) * 3600 / seconds : nil
        sources = bySource.values.sorted { $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count }
        var date = week(start)
        weeks = []
        while date <= today {
            weeks.append(Week(id: date, count: counts[date] ?? 0))
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: date) else { break }
            date = next
        }
    }
}

extension Array where Element == SessionSnapshot {
    func during(_ interval: DateInterval, calendar: Calendar = .current) -> Self {
        // Period boundaries are study-day labels (midnight). Convert each once.
        func boundary(_ day: Date) -> Date {
            calendar.date(bySettingHour: StudyDay.resetHour, minute: 0, second: 0, of: day) ?? day
        }
        let start = boundary(interval.start), end = boundary(interval.end)
        return filter { $0.startedAt >= start && $0.startedAt < end }
    }
}

extension StatsCalculator {
    /// Compare saved sessions through the same local time, including pre-4 AM starts.
    func previousWeekToDate(_ sessions: [SessionSnapshot], now: Date) -> PeriodSummary {
        let cutoff = calendar.date(byAdding: .weekOfYear, value: -1, to: now) ?? now
        let day = StudyDay.of(cutoff, calendar: calendar)
        let week = interval(.weekOfYear, containing: day)
        let end = calendar.date(byAdding: .day, value: 1, to: day) ?? week.end
        let window = DateInterval(start: week.start, end: end)
        let rows = sessions.during(window, calendar: calendar).filter { $0.endedAt <= cutoff }
        var days = dayMap(rows)
        // Keep the first-use boundary for zero days without rebuilding years of stats.
        if let first = sessions.first {
            let firstDay = StudyDay.of(first.startedAt, calendar: calendar)
            if firstDay < week.start { days[firstDay] = DayStats(day: firstDay) }
        }
        return summary(in: window, days: days, today: cutoff)
    }
}
