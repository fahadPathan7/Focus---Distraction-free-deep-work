import Foundation
import Observation

enum StatsSection: String, CaseIterable, Identifiable {
    case today, week, month, year, goals, records, insights

    /// A line is drawn above these in the sidebar.
    var startsGroup: Bool { self == .goals || self == .records }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Today"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        case .records: "Records"
        case .insights: "Insights"
        case .goals: "Goals"
        }
    }

    var systemImage: String {
        switch self {
        case .today: "sun.max"
        case .week: "calendar.day.timeline.left"
        case .month: "calendar"
        case .year: "square.grid.4x3.fill"
        case .records: "trophy"
        case .insights: "chart.bar.xaxis"
        case .goals: "checklist"
        }
    }
}

enum RecordsTab: String, CaseIterable, Identifiable {
    case focus, goals

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Navigation state and cached aggregates for the Stats window.
@Observable
final class StatsModel {
    var section: StatsSection = .today
    var anchor = StudyDay.today
    var recordsTab: RecordsTab = .focus

    private(set) var days: [Date: DayStats] = [:]
    private(set) var goalSeconds: Double = 0
    private(set) var goalHistory: GoalHistory?
    private(set) var isLoaded = false

    let calendar = Calendar.current

    /// "Today" is the current study day (it starts at 4 AM) for every section, goals included.
    var currentDay: Date { StudyDay.today }

    var calculator: StatsCalculator {
        StatsCalculator(calendar: calendar, goalSeconds: goalSeconds, goalHistory: goalHistory)
    }

    /// Aggregates off the main thread.
    func refresh(snapshots: [SessionSnapshot], goalSeconds: Double, goalHistory: GoalHistory) async {
        let calculator = StatsCalculator(calendar: calendar, goalSeconds: goalSeconds, goalHistory: goalHistory)
        let computed = await Task.detached(priority: .userInitiated) {
            calculator.dayMap(snapshots)
        }.value
        // A newer refresh may have started meanwhile; its result is the one to keep.
        guard !Task.isCancelled else { return }
        days = computed
        self.goalSeconds = goalSeconds
        self.goalHistory = goalHistory
        isLoaded = true
    }

    // MARK: - Periods

    var component: Calendar.Component? {
        switch section {
        case .today: .day
        case .week: .weekOfYear
        case .month, .goals: .month
        case .year: .year
        case .records, .insights: nil
        }
    }

    var interval: DateInterval {
        guard let component else { return allTime }
        return calculator.interval(component, containing: anchor)
    }

    var previousInterval: DateInterval? {
        guard let component, let prev = calendar.date(byAdding: component, value: -1, to: anchor) else { return nil }
        return calculator.interval(component, containing: prev)
    }

    private var allTime: DateInterval {
        let first = days.keys.min() ?? StudyDay.today
        let end = calendar.date(byAdding: .day, value: 1, to: StudyDay.today) ?? .now
        return DateInterval(start: first, end: max(end, first))
    }

    var showsNavigation: Bool { component != nil }

    var canGoForward: Bool {
        guard let component, let next = calendar.date(byAdding: component, value: 1, to: anchor) else { return false }
        return calculator.interval(component, containing: next).start <= currentDay
    }

    var isAtToday: Bool {
        guard let component else { return true }
        return calendar.isDate(anchor, equalTo: currentDay, toGranularity: component)
    }

    func move(_ delta: Int) {
        guard let component, let date = calendar.date(byAdding: component, value: delta, to: anchor) else { return }
        if delta > 0, !canGoForward { return }
        anchor = date
    }

    func goToToday() { anchor = currentDay }

    var periodTitle: String {
        let interval = interval
        switch component {
        case .day:
            if calendar.isDate(anchor, inSameDayAs: StudyDay.today) { return "Today" }
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: StudyDay.today),
               calendar.isDate(anchor, inSameDayAs: yesterday) { return "Yesterday" }
            return anchor.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        case .weekOfYear:
            let last = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
            let start = interval.start.formatted(.dateTime.month(.abbreviated).day())
            let sameMonth = calendar.isDate(interval.start, equalTo: last, toGranularity: .month)
            let end = sameMonth ? last.formatted(.dateTime.day()) : last.formatted(.dateTime.month(.abbreviated).day())
            return "\(start) – \(end), \(last.formatted(.dateTime.year()))"
        case .month:
            return anchor.formatted(.dateTime.month(.wide).year())
        case .year:
            return anchor.formatted(.dateTime.year())
        default:
            return "All Time"
        }
    }

    /// "yesterday", "last week", … for comparisons.
    var previousLabel: String {
        switch component {
        case .day: "the day before"
        case .weekOfYear: "last week"
        case .month: "last month"
        case .year: "last year"
        default: ""
        }
    }

    // MARK: - Derived data

    func series(_ interval: DateInterval) -> [DayStats] { calculator.series(in: interval, days: days) }

    func summary(_ interval: DateInterval) -> PeriodSummary {
        calculator.summary(in: interval, days: days, today: .now)
    }

    var dayTotals: [Date: Double] { days.mapValues(\.focusSeconds) }

    var streak: StreakInfo { calculator.streak(dayTotals: dayTotals, today: .now) }

    var bestDay: DayStats? {
        days.values.filter { $0.focusSeconds > 0 }.max { $0.focusSeconds < $1.focusSeconds }
    }

    var bestWeek: (start: Date, seconds: Double)? {
        var weeks: [Date: Double] = [:]
        for day in days.values where day.focusSeconds > 0 {
            weeks[calculator.interval(.weekOfYear, containing: day.day).start, default: 0] += day.focusSeconds
        }
        return weeks.max { $0.value < $1.value }.map { ($0.key, $0.value) }
    }

    /// Total focus per month of the anchor's year.
    func monthlyTotals() -> [(month: Date, seconds: Double)] {
        let year = calculator.interval(.year, containing: anchor)
        var result: [(Date, Double)] = []
        var month = year.start
        while month < year.end {
            let interval = calculator.interval(.month, containing: month)
            let total = series(interval).map(\.focusSeconds).reduce(0, +)
            result.append((month, total))
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            month = next
        }
        return result
    }
}

/// Comparison text helpers.
enum Comparison {
    static func time(_ current: Double, _ previous: Double, label: String) -> StatCard.Delta? {
        guard !label.isEmpty else { return nil }
        if previous <= 0 {
            return current > 0 ? StatCard.Delta(text: "New vs \(label)", isPositive: true) : nil
        }
        let change = (current - previous) / previous * 100
        let rounded = Int(change.rounded())
        if rounded == 0 { return StatCard.Delta(text: "Same as \(label)", isPositive: false) }
        return StatCard.Delta(text: "\(rounded > 0 ? "▲" : "▼") \(abs(rounded))% vs \(label)", isPositive: rounded > 0)
    }

    static func points(_ current: Int, _ previous: Int, label: String) -> StatCard.Delta? {
        guard !label.isEmpty else { return nil }
        let diff = current - previous
        if diff == 0 { return StatCard.Delta(text: "Same as \(label)", isPositive: false) }
        return StatCard.Delta(text: "\(diff > 0 ? "▲" : "▼") \(abs(diff)) pts vs \(label)", isPositive: diff > 0)
    }

    static func points(_ current: Double, _ previous: Double, label: String) -> StatCard.Delta? {
        guard !label.isEmpty else { return nil }
        let diff = ((current - previous) * 100).rounded() / 100
        if diff == 0 { return StatCard.Delta(text: "Same as \(label)", isPositive: false) }
        return StatCard.Delta(text: "\(diff > 0 ? "▲" : "▼") \(Fmt.score(abs(diff))) pts vs \(label)", isPositive: diff > 0)
    }

    /// Compared to one decimal, as shown on the card.
    static func rating(_ current: Double?, _ previous: Double?, label: String) -> StatCard.Delta? {
        guard !label.isEmpty, let current, let previous else { return nil }
        let diff = ((current * 10).rounded() - (previous * 10).rounded()) / 10
        if diff == 0 { return StatCard.Delta(text: "Same as \(label)", isPositive: false) }
        return StatCard.Delta(text: "\(diff > 0 ? "▲" : "▼") \(abs(diff).formatted(.number.precision(.fractionLength(1)))) vs \(label)",
                              isPositive: diff > 0)
    }

    /// Fewer slips is better.
    static func slips(_ current: Int, _ previous: Int, label: String) -> StatCard.Delta? {
        guard !label.isEmpty else { return nil }
        let diff = current - previous
        if diff == 0 { return StatCard.Delta(text: "Same as \(label)", isPositive: false) }
        return StatCard.Delta(text: "\(diff > 0 ? "▲" : "▼") \(abs(diff)) vs \(label)", isPositive: diff < 0)
    }
}
