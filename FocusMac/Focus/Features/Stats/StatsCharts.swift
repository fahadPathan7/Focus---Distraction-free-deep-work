import Charts
import SwiftUI

// MARK: - Target status

/// How a day stands against its target. A day still in progress is neither met nor missed yet.
enum TargetStatus {
    case met, missed, inProgress, rest

    var color: Color {
        switch self {
        case .met: Color.targetMet
        case .missed: Color.targetMissed
        case .inProgress: Color.focusTint
        case .rest: Color.gray
        }
    }

    var label: String {
        switch self {
        case .met: "Target met"
        case .missed: "Target not met"
        case .inProgress: "In progress"
        case .rest: "Rest day"
        }
    }
}

extension DayStats {
    var targetStatus: TargetStatus {
        if isRest { return .rest }
        if goalMet { return .met }
        return day >= StudyDay.today ? .inProgress : .missed
    }
}

// MARK: - Daily bars (coloured by target)

struct DailyBarsChart: View {
    var series: [DayStats]
    var interval: DateInterval

    /// The hovered day (settable so snapshots can show the tooltip).
    @State var selected: Date? = nil

    private static let tooltipWidth: CGFloat = 180

    var body: some View {
        Chart {
            ForEach(series.filter { $0.focusSeconds > 0 }) { day in
                BarMark(x: .value("Day", day.day, unit: .day),
                        y: .value("Hours", day.focusSeconds / 3600))
                    .foregroundStyle(day.targetStatus.color)
                    .cornerRadius(3)
                    .opacity(selectedDay == nil || selectedDay == day.day ? 1 : 0.45)
            }
            // Each day's own target.
            ForEach(series.filter { $0.day <= StudyDay.today && $0.goalSeconds > 0 }) { day in
                RuleMark(xStart: .value("From", day.day.addingTimeInterval(2 * 3600)),
                         xEnd: .value("To", day.day.addingTimeInterval(22 * 3600)),
                         y: .value("Target", day.goalSeconds / 3600))
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .foregroundStyle(Color.primary.opacity(0.55))
            }
            if let day = selectedDay {
                RuleMark(x: .value("Selected", day, unit: .day))
                    .foregroundStyle(Color.primary.opacity(0.08))
                    .lineStyle(StrokeStyle(lineWidth: 18))
                    .zIndex(-1)
            }
        }
        .chartOverlay { proxy in tooltip(proxy) }
        .chartXScale(domain: interval.start...interval.end)
        .chartXSelection(value: $selected)
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let hours = value.as(Double.self) { Text("\(hours.formatted())h") }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: series.count > 10 ? 7 : 1)) { _ in
                AxisGridLine()
                AxisValueLabel(format: series.count > 10 ? .dateTime.month(.abbreviated).day() : .dateTime.weekday(.abbreviated),
                               centered: true)
            }
        }
        .frame(height: 240)
        .accessibilityLabel("Focus hours per day, coloured by whether the target was met")
        .padding(.bottom, 22)
        .overlay(alignment: .bottomLeading) {
            TargetLegend(showsLine: true,
                         showsRest: series.contains { $0.isRest && $0.focusSeconds > 0 },
                         showsOpen: series.contains { $0.targetStatus == .inProgress && $0.focusSeconds > 0 })
        }
    }

    private var selectedDay: Date? {
        selected.map { Calendar.current.startOfDay(for: $0) }
    }

    /// Drawn above the bars, beside the hovered day so it never hides that day's bar.
    private func tooltip(_ proxy: ChartProxy) -> some View {
        GeometryReader { geometry in
            if let day = selectedDay, let stats = series.first(where: { $0.day == day }),
               let anchor = proxy.plotFrame,
               let next = Calendar.current.date(byAdding: .day, value: 1, to: day),
               let start = proxy.position(forX: day), let end = proxy.position(forX: next) {
                let plot = geometry[anchor]
                let onRightHalf = (start + end) / 2 > plot.width / 2
                let x = onRightHalf ? plot.minX + start - Self.tooltipWidth - 4 : plot.minX + end + 4
                DayTooltip(stats: stats)
                    .frame(width: Self.tooltipWidth)
                    .offset(x: min(max(0, x), max(0, geometry.size.width - Self.tooltipWidth)), y: plot.minY)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct TargetLegend: View {
    var showsLine = false
    var showsRest = false
    var showsOpen = false

    var body: some View {
        HStack(spacing: Spacing.m) {
            item(Color.targetMet, "Target met")
            item(Color.targetMissed, "Not met")
            if showsOpen { item(Color.focusTint, "In progress") }
            if showsRest { item(Color.gray, "Rest day") }
            if showsLine {
                HStack(spacing: 4) {
                    Rectangle().fill(Color.primary.opacity(0.55)).frame(width: 12, height: 2)
                    Text("Target")
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func item(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 9, height: 9)
            Text(title)
        }
    }
}

struct DayTooltip: View {
    @Environment(HistoryStore.self) private var store
    var stats: DayStats

    private func line(_ title: String, _ value: String) -> some View {
        HStack(spacing: Spacing.m) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(value).monospacedDigit()
        }
        .font(.caption)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(stats.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .font(.caption.weight(.semibold))
            line("Target", Fmt.duration(stats.goalSeconds))
            line("Focus", Fmt.duration(stats.focusSeconds))
            if stats.sessionCount > 0 {
                line("Score", Fmt.score(stats.score))
                line("Avg rating", Fmt.rating(stats.averageRating))
                Text(stats.targetStatus.label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(stats.targetStatus.color)
            }
            ForEach(stats.bySubject.sorted { $0.value > $1.value }, id: \.key) { id, seconds in
                let legend = store.legend(for: id)
                HStack(spacing: 4) {
                    SubjectDot(color: legend.color, size: 6)
                    Text("\(legend.name) \(Fmt.duration(seconds))").font(.caption2)
                }
            }
        }
        .padding(Spacing.s)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}

// MARK: - Monthly totals

struct MonthlyChart: View {
    var months: [(month: Date, seconds: Double)]
    var summary: (Date) -> PeriodSummary
    /// The hovered month.
    @State var selected: Date? = nil

    private static let tooltipWidth: CGFloat = 170

    private var selectedMonth: Date? {
        selected.flatMap { Calendar.current.dateInterval(of: .month, for: $0)?.start }
    }

    var body: some View {
        Chart {
            ForEach(months, id: \.month) { item in
                BarMark(x: .value("Month", item.month, unit: .month),
                        y: .value("Hours", item.seconds / 3600))
                    .foregroundStyle(Color.focusTint.gradient)
                    .cornerRadius(4)
                    .opacity(selectedMonth == nil || selectedMonth == item.month ? 1 : 0.45)
            }
        }
        .chartXSelection(value: $selected)
        .chartOverlay { proxy in tooltip(proxy) }
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let hours = value.as(Double.self) { Text("\(hours.formatted())h") }
                }
            }
        }
        .frame(height: 180)
        .accessibilityLabel("Focus hours per month")
    }

    /// Beside the hovered month, drawn above the bars.
    private func tooltip(_ proxy: ChartProxy) -> some View {
        GeometryReader { geometry in
            if let month = selectedMonth, let item = months.first(where: { $0.month == month }),
               let anchor = proxy.plotFrame,
               let next = Calendar.current.date(byAdding: .month, value: 1, to: month),
               let start = proxy.position(forX: month), let end = proxy.position(forX: next) {
                let plot = geometry[anchor]
                let onRightHalf = (start + end) / 2 > plot.width / 2
                let x = onRightHalf ? plot.minX + start - Self.tooltipWidth - 4 : plot.minX + end + 4
                let totals = summary(month)
                VStack(alignment: .leading, spacing: 4) {
                    Text(month.formatted(.dateTime.month(.wide).year())).font(.caption.weight(.semibold))
                    if totals.sessions > 0 {
                        line("Avg focus", "\(Fmt.duration(totals.focusSecondsPerDay)) / day")
                        line("Avg score", Fmt.score(totals.score))
                        line("Avg rating", Fmt.rating(totals.ratingPerDay))
                        line("Targets met", "\(totals.targetsMet) of \(totals.countedDays)")
                    } else {
                        line("Focus", Fmt.duration(item.seconds))
                    }
                }
                .padding(Spacing.s)
                .frame(width: Self.tooltipWidth)
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                .offset(x: min(max(0, x), max(0, geometry.size.width - Self.tooltipWidth)), y: plot.minY)
                .allowsHitTesting(false)
            }
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack(spacing: Spacing.m) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(value).monospacedDigit()
        }
        .font(.caption)
    }
}

// MARK: - Year heatmap

/// GitHub-style grid: green = target met, red = not met, darker = more focus time.
struct HeatmapView: View {
    var year: DateInterval
    var days: [Date: DayStats]
    var targetSeconds: (Date) -> Double
    var isRest: (Date) -> Bool
    var calendar: Calendar

    /// Columns of 7 dates (nil outside the year), worked out once per layout rather than on every redraw.
    private let weeks: [[Date?]]
    private let hasRestDay: Bool
    /// Which day is hovered. Only `HoverCaption` reads it, so hovering redraws that line alone.
    @State private var hover = HeatmapHover()
    @State private var width: CGFloat = 700

    private let gap: CGFloat = 3
    private let labelWidth: CGFloat = 30

    init(year: DateInterval, days: [Date: DayStats], targetSeconds: @escaping (Date) -> Double,
         isRest: @escaping (Date) -> Bool = { _ in false }, calendar: Calendar = Calendar.current) {
        self.year = year
        self.days = days
        self.targetSeconds = targetSeconds
        self.isRest = isRest
        self.calendar = calendar
        weeks = Self.columns(for: year, calendar: calendar)
        hasRestDay = Self.containsRestDay(year, calendar: calendar, isRest: isRest)
    }

    var body: some View {
        let cell = max(7, min(16, floor((width - labelWidth) / CGFloat(max(1, weeks.count))) - gap))
        let today = StudyDay.today
        VStack(alignment: .leading, spacing: Spacing.s) {
            HoverCaption(hover: hover) { description(for: $0) }

            HStack(alignment: .top, spacing: 0) {
                weekdayLabels(cell: cell)
                VStack(alignment: .leading, spacing: 4) {
                    monthLabels(weeks: weeks, cell: cell)
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(weeks.indices, id: \.self) { column in
                            VStack(spacing: gap) {
                                ForEach(0..<7, id: \.self) { row in
                                    cellView(weeks[column][row], size: cell, today: today)
                                }
                            }
                        }
                    }
                }
            }

            legend(cell: min(cell, 11))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    // MARK: Layout

    /// Columns of 7 dates (nil outside the year).
    private static func columns(for year: DateInterval, calendar: Calendar) -> [[Date?]] {
        guard let gridStart = calendar.dateInterval(of: .weekOfYear, for: year.start)?.start else { return [] }
        var result: [[Date?]] = []
        var weekStart = gridStart
        while weekStart < year.end {
            var column: [Date?] = []
            for offset in 0..<7 {
                let date = calendar.date(byAdding: .day, value: offset, to: weekStart)
                column.append(date.flatMap { year.contains($0) && $0 < year.end ? $0 : nil })
            }
            result.append(column)
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: weekStart) else { break }
            weekStart = next
        }
        return result
    }

    @ViewBuilder
    private func cellView(_ date: Date?, size: CGFloat, today: Date) -> some View {
        let shape = RoundedRectangle(cornerRadius: max(2, size * 0.22), style: .continuous)
        if let date {
            let stats = days[date]
            let isToday = calendar.isDate(date, inSameDayAs: today)
            let isFuture = date > today
            let text = description(for: date)
            shape
                .fill(fill(for: stats?.focusSeconds ?? 0, status: stats?.targetStatus ?? .missed,
                           rest: isRest(date), future: isFuture))
                .overlay(shape.strokeBorder(isToday ? Color.primary.opacity(0.8) : .clear, lineWidth: 1.5))
                .frame(width: size, height: size)
                .onHover { inside in
                    if inside { hover.day = date } else if hover.day == date { hover.day = nil }
                }
                .help(text)
                .accessibilityElement()
                .accessibilityLabel(text)
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }

    private func fill(for seconds: Double, status: TargetStatus, rest: Bool, future: Bool) -> Color {
        if future { return Color.primary.opacity(0.03) }
        if rest { return Color.gray.opacity(seconds > 0 ? 0.55 : 0.3) }
        guard seconds > 0 else { return Color.primary.opacity(0.07) }
        let opacity: Double = switch seconds / 3600 {
        case ..<1: 0.4
        case ..<2: 0.6
        case ..<3: 0.8
        default: 1
        }
        return status.color.opacity(opacity)
    }

    private func weekdayLabels(cell: CGFloat) -> some View {
        let symbols = calendar.shortWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 14 + 4) // month label row + its spacing
            VStack(alignment: .leading, spacing: gap) {
                ForEach(0..<7, id: \.self) { row in
                    Text(row % 2 == 1 ? symbols[(first + row) % 7] : "")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .frame(width: labelWidth, height: cell, alignment: .leading)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func monthLabels(weeks: [[Date?]], cell: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(weeks.indices, id: \.self) { column in
                if let first = weeks[column].compactMap({ $0 }).first(where: { calendar.component(.day, from: $0) == 1 }) {
                    Text(first.formatted(.dateTime.month(.abbreviated)))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .offset(x: CGFloat(column) * (cell + gap))
                }
            }
        }
        .frame(height: 14, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func legend(cell: CGFloat) -> some View {
        HStack {
            Spacer()
            TargetLegend(showsRest: hasRestDay,
                         showsOpen: days[StudyDay.today].map { $0.targetStatus == .inProgress && $0.focusSeconds > 0 } ?? false)
        }
    }

    /// Only worth a legend entry when the year has one.
    private static func containsRestDay(_ year: DateInterval, calendar: Calendar, isRest: (Date) -> Bool) -> Bool {
        var day = year.start
        while day < year.end {
            if isRest(day) { return true }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return false
    }

    private func description(for date: Date) -> String {
        let label = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let target = "target \(Fmt.duration(targetSeconds(date)))"
        let rest = isRest(date) ? " · rest day" : ""
        guard let stats = days[date], stats.focusSeconds > 0 else { return "\(label) · \(target) · no focus\(rest)" }
        return "\(label) · \(target) (\(stats.targetStatus.label.lowercased())) · \(Fmt.duration(stats.focusSeconds))"
            + " · score \(Fmt.score(stats.score)) · rating \(Fmt.rating(stats.averageRating))"
    }
}

/// Which day of the heatmap is hovered.
@Observable
private final class HeatmapHover {
    var day: Date?
}

/// The line above the grid that describes the hovered day. A view of its own, so a hover redraws only this.
private struct HoverCaption: View {
    var hover: HeatmapHover
    var describe: (Date) -> String

    var body: some View {
        Text(hover.day.map(describe) ?? "Hover a day to see details.")
            .font(.callout.monospacedDigit())
            .foregroundStyle(hover.day == nil ? Color.secondary : Color.primary)
            .animation(nil, value: hover.day)
    }
}

// MARK: - Subject bars

/// One bar per subject, longest first, each labelled with its total time.
struct SubjectBarChart: View {
    var items: [(id: UUID?, name: String, color: Color, seconds: Double)]

    @State private var width: CGFloat = 600

    var body: some View {
        // Each name gets only its own bar's share of the width, so neighbours never overlap.
        let slot = max(0, width - 44) / CGFloat(max(1, items.count))
        let labelWidth = max(24, slot - 10)
        let longest = items.map(\.seconds).max() ?? 0
        // Short periods read better in minutes than in fractions of an hour.
        let unit: Double = longest < 2 * 3600 ? 60 : 3600
        let suffix = unit == 60 ? "m" : "h"
        // Keyed by id: an archived subject may share its name with a new one.
        let keys = items.map { $0.id?.uuidString ?? "none" }

        Chart(Array(zip(keys, items)), id: \.0) { key, item in
            BarMark(x: .value("Topic", key),
                    y: .value("Time", item.seconds / unit),
                    width: .fixed(min(32, max(6, slot * 0.6))))
                .foregroundStyle(item.color)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                .annotation(position: .top, spacing: 4) {
                    Text(Fmt.duration(item.seconds))
                        .font(.caption.weight(.medium).monospacedDigit())
                }
                .accessibilityLabel(item.name)
                .accessibilityValue(Fmt.duration(item.seconds))
        }
        .chartXScale(domain: keys)
        // Headroom so the tallest bar's label isn't clipped.
        .chartYScale(domain: 0...max(1, longest / unit * 1.15))
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) { Text("\(amount.formatted())\(suffix)") }
                }
            }
        }
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel(collisionResolution: .disabled) {
                    if let key = value.as(String.self), let index = keys.firstIndex(of: key) {
                        Text(items[index].name)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .frame(width: labelWidth, alignment: .top)
                            .help(items[index].name)
                    }
                }
            }
        }
        .frame(height: 236)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

// MARK: - Score line charts

/// Daily score line chart for Week and Month views.
struct DailyScoreChart: View {
    var series: [DayStats]
    var interval: DateInterval
    var firstDay: Date
    var average: Double?
    @State var selected: Date? = nil

    private static let tooltipWidth: CGFloat = 175

    private var points: [DayStats] {
        let today = StudyDay.today
        return series.filter { $0.day <= today && $0.day >= firstDay && !$0.isRest }
    }

    private var selectedDay: Date? {
        selected.map { Calendar.current.startOfDay(for: $0) }
    }

    var body: some View {
        Chart {
            if let average, !points.isEmpty {
                RuleMark(y: .value("Average", average))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.secondary.opacity(0.55))
                    .annotation(position: .top, alignment: .trailing) {
                        Text("Avg \(Fmt.score(average))")
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
            }
            ForEach(points) { day in
                AreaMark(x: .value("Day", day.day, unit: .day),
                         yStart: .value("Baseline", 0),
                         yEnd: .value("Score", day.score))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.focusTint.opacity(0.18), Color.focusTint.opacity(0.01)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                LineMark(x: .value("Day", day.day, unit: .day),
                         y: .value("Score", day.score))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.focusTint)
                PointMark(x: .value("Day", day.day, unit: .day),
                          y: .value("Score", day.score))
                    .symbolSize(selectedDay == day.day ? 56 : (series.count > 10 ? 22 : 36))
                    .foregroundStyle(Color.focusTint)
            }
            if let day = selectedDay, points.contains(where: { $0.day == day }) {
                RuleMark(x: .value("Selected", day, unit: .day))
                    .foregroundStyle(Color.primary.opacity(0.12))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .zIndex(-1)
            }
        }
        .chartOverlay { proxy in tooltip(proxy) }
        .chartXScale(domain: interval.start...interval.end)
        .chartYScale(domain: 0...100)
        .chartXSelection(value: $selected)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let score = value.as(Int.self) { Text("\(score)") }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: series.count > 10 ? 7 : 1)) { _ in
                AxisGridLine()
                AxisValueLabel(format: series.count > 10 ? .dateTime.month(.abbreviated).day() : .dateTime.weekday(.abbreviated),
                               centered: true)
            }
        }
        .frame(height: 200)
        .accessibilityLabel("Focus score per day")
    }

    private func tooltip(_ proxy: ChartProxy) -> some View {
        GeometryReader { geometry in
            if let day = selectedDay, let stats = points.first(where: { $0.day == day }),
               let anchor = proxy.plotFrame,
               let next = Calendar.current.date(byAdding: .day, value: 1, to: day),
               let start = proxy.position(forX: day), let end = proxy.position(forX: next) {
                let plot = geometry[anchor]
                let mid = (start + end) / 2
                let onRightHalf = mid > plot.width / 2
                let x = onRightHalf ? plot.minX + mid - Self.tooltipWidth - 10 : plot.minX + mid + 10
                VStack(alignment: .leading, spacing: 4) {
                    Text(stats.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        .font(.caption.weight(.semibold))
                    tooltipLine("Score", "\(Fmt.score(stats.score)) / 100")
                    tooltipLine("Focus", Fmt.duration(stats.focusSeconds))
                    if let rating = stats.averageRating {
                        tooltipLine("Avg rating", Fmt.rating(rating))
                    }
                }
                .padding(Spacing.s)
                .frame(width: Self.tooltipWidth)
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                .offset(x: min(max(0, x), max(0, geometry.size.width - Self.tooltipWidth)), y: plot.minY)
                .allowsHitTesting(false)
            }
        }
    }
}

/// Monthly average score line chart for the Year view.
struct MonthlyScoreChart: View {
    var months: [(month: Date, summary: PeriodSummary)]
    var average: Double?
    @State var selected: Date? = nil

    private static let tooltipWidth: CGFloat = 180

    private var points: [(month: Date, summary: PeriodSummary)] {
        months.filter { $0.summary.countedDays > 0 }
    }

    private var selectedMonth: Date? {
        selected.flatMap { Calendar.current.dateInterval(of: .month, for: $0)?.start }
    }

    private var xDomain: ClosedRange<Date>? {
        guard let first = months.first?.month,
              let last = months.last?.month,
              let end = Calendar.current.date(byAdding: .month, value: 1, to: last) else { return nil }
        return first...end
    }

    var body: some View {
        Chart {
            if let average, !points.isEmpty {
                RuleMark(y: .value("Average", average))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.secondary.opacity(0.55))
                    .annotation(position: .top, alignment: .trailing) {
                        Text("Avg \(Fmt.score(average))")
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
            }
            ForEach(points, id: \.month) { item in
                AreaMark(x: .value("Month", item.month, unit: .month),
                         yStart: .value("Baseline", 0),
                         yEnd: .value("Score", item.summary.score))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.focusTint.opacity(0.18), Color.focusTint.opacity(0.01)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                LineMark(x: .value("Month", item.month, unit: .month),
                         y: .value("Score", item.summary.score))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.focusTint)
                PointMark(x: .value("Month", item.month, unit: .month),
                          y: .value("Score", item.summary.score))
                    .symbolSize(selectedMonth == item.month ? 60 : 36)
                    .foregroundStyle(Color.focusTint)
            }
            if let month = selectedMonth, points.contains(where: { $0.month == month }) {
                RuleMark(x: .value("Selected", month, unit: .month))
                    .foregroundStyle(Color.primary.opacity(0.12))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .zIndex(-1)
            }
        }
        .chartOverlay { proxy in tooltip(proxy) }
        .chartXScale(domain: xDomain ?? (Date()...Date()))
        .chartYScale(domain: 0...100)
        .chartXSelection(value: $selected)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let score = value.as(Int.self) { Text("\(score)") }
                }
            }
        }
        .frame(height: 180)
        .accessibilityLabel("Average focus score per month")
    }

    private func tooltip(_ proxy: ChartProxy) -> some View {
        GeometryReader { geometry in
            if let month = selectedMonth, let item = points.first(where: { $0.month == month }),
               let anchor = proxy.plotFrame,
               let next = Calendar.current.date(byAdding: .month, value: 1, to: month),
               let start = proxy.position(forX: month), let end = proxy.position(forX: next) {
                let plot = geometry[anchor]
                let mid = (start + end) / 2
                let onRightHalf = mid > plot.width / 2
                let x = onRightHalf ? plot.minX + mid - Self.tooltipWidth - 10 : plot.minX + mid + 10
                VStack(alignment: .leading, spacing: 4) {
                    Text(month.formatted(.dateTime.month(.wide).year())).font(.caption.weight(.semibold))
                    tooltipLine("Avg score", "\(Fmt.score(item.summary.score)) / 100")
                    tooltipLine("Avg focus", "\(Fmt.duration(item.summary.focusSecondsPerDay)) / day")
                    tooltipLine("Targets met", "\(item.summary.targetsMet) of \(item.summary.countedDays)")
                }
                .padding(Spacing.s)
                .frame(width: Self.tooltipWidth)
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                .offset(x: min(max(0, x), max(0, geometry.size.width - Self.tooltipWidth)), y: plot.minY)
                .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - Goal completion line chart

struct GoalDayPoint: Identifiable, Hashable {
    var id: Date { day }
    let day: Date
    let done: Int
    let total: Int
    let percent: Int
}

/// Daily goal completion percentage line chart for the Goals tab.
struct GoalCompletionChart: View {
    var points: [GoalDayPoint]
    var interval: DateInterval
    var average: Int?
    @State var selected: Date? = nil

    private static let tooltipWidth: CGFloat = 160

    private var selectedDay: Date? {
        selected.map { Calendar.current.startOfDay(for: $0) }
    }

    var body: some View {
        Chart {
            if let average, !points.isEmpty {
                RuleMark(y: .value("Average", average))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.secondary.opacity(0.55))
                    .annotation(position: .top, alignment: .trailing) {
                        Text("Avg \(average)%")
                            .font(.caption2.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
            }
            ForEach(points) { point in
                AreaMark(x: .value("Day", point.day, unit: .day),
                         yStart: .value("Baseline", 0),
                         yEnd: .value("Completion", point.percent))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.targetMet.opacity(0.18), Color.targetMet.opacity(0.01)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                LineMark(x: .value("Day", point.day, unit: .day),
                         y: .value("Completion", point.percent))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.targetMet)
                PointMark(x: .value("Day", point.day, unit: .day),
                          y: .value("Completion", point.percent))
                    .symbolSize(selectedDay == point.day ? 56 : 24)
                    .foregroundStyle(Color.targetMet)
            }
            if let day = selectedDay, points.contains(where: { $0.day == day }) {
                RuleMark(x: .value("Selected", day, unit: .day))
                    .foregroundStyle(Color.primary.opacity(0.12))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .zIndex(-1)
            }
        }
        .chartOverlay { proxy in tooltip(proxy) }
        .chartXScale(domain: interval.start...interval.end)
        .chartYScale(domain: 0...100)
        .chartXSelection(value: $selected)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let pct = value.as(Int.self) { Text("\(pct)%") }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: true)
            }
        }
        .frame(height: 200)
        .accessibilityLabel("Daily goal completion percentage")
    }

    private func tooltip(_ proxy: ChartProxy) -> some View {
        GeometryReader { geometry in
            if let day = selectedDay, let point = points.first(where: { $0.day == day }),
               let anchor = proxy.plotFrame,
               let next = Calendar.current.date(byAdding: .day, value: 1, to: day),
               let start = proxy.position(forX: day), let end = proxy.position(forX: next) {
                let plot = geometry[anchor]
                let mid = (start + end) / 2
                let onRightHalf = mid > plot.width / 2
                let x = onRightHalf ? plot.minX + mid - Self.tooltipWidth - 10 : plot.minX + mid + 10
                VStack(alignment: .leading, spacing: 4) {
                    Text(point.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        .font(.caption.weight(.semibold))
                    tooltipLine("Completed", "\(point.percent)%")
                    tooltipLine("Goals", "\(point.done) of \(point.total)")
                }
                .padding(Spacing.s)
                .frame(width: Self.tooltipWidth)
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                .offset(x: min(max(0, x), max(0, geometry.size.width - Self.tooltipWidth)), y: plot.minY)
                .allowsHitTesting(false)
            }
        }
    }
}

private func tooltipLine(_ title: String, _ value: String) -> some View {
    HStack(spacing: Spacing.m) {
        Text(title).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Text(value).monospacedDigit()
    }
    .font(.caption)
}
