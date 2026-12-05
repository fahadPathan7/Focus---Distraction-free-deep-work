import Charts
import SwiftUI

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
                    .foregroundStyle(day.goalMet ? Color.targetMet : Color.targetMissed)
                    .cornerRadius(3)
                    .opacity(selectedDay == nil || selectedDay == day.day ? 1 : 0.45)
            }
            // Each day's own target.
            ForEach(series.filter { $0.day <= .now && $0.goalSeconds > 0 }) { day in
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
        .overlay(alignment: .bottomLeading) { TargetLegend(showsLine: true) }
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

    var body: some View {
        HStack(spacing: Spacing.m) {
            item(Color.targetMet, "Target met")
            item(Color.targetMissed, "Not met")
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
                line("Score", "\(stats.score)")
                line("Avg rating", Fmt.rating(stats.averageRating))
                Text(stats.goalMet ? "Target met" : "Target not met")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(stats.goalMet ? Color.targetMet : Color.targetMissed)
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

// MARK: - Rating line

struct RatingChart: View {
    var series: [DayStats]
    var interval: DateInterval

    var body: some View {
        let rated = series.compactMap { day in day.averageRating.map { (day.day, $0) } }
        Chart {
            ForEach(rated, id: \.0) { day, rating in
                LineMark(x: .value("Day", day, unit: .day), y: .value("Rating", rating))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.focusTint.opacity(0.6))
                PointMark(x: .value("Day", day, unit: .day), y: .value("Rating", rating))
                    .foregroundStyle(Color.focusTint)
                    .symbolSize(30)
            }
        }
        .chartXScale(domain: interval.start...interval.end)
        .chartYScale(domain: 1...5)
        .chartYAxis {
            AxisMarks(position: .leading, values: [1, 3, 5]) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartXAxis(.hidden)
        .frame(height: 110)
        .overlay {
            if rated.isEmpty {
                Text("No ratings yet").font(.callout).foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel("Average focus rating per day")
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
                        line("Avg score", "\(totals.score)")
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

/// GitHub-style grid: green = target met, orange = not met, darker = more focus time.
struct HeatmapView: View {
    var year: DateInterval
    var days: [Date: DayStats]
    var targetSeconds: (Date) -> Double
    var calendar = Calendar.current

    @State private var width: CGFloat = 700
    @State private var hovered: Date?

    private let gap: CGFloat = 3
    private let labelWidth: CGFloat = 30

    var body: some View {
        let weeks = columns
        let cell = max(7, min(16, floor((width - labelWidth) / CGFloat(max(1, weeks.count))) - gap))
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(hoverText)
                .font(.callout.monospacedDigit())
                .foregroundStyle(hovered == nil ? .secondary : .primary)
                .animation(nil, value: hovered)

            HStack(alignment: .top, spacing: 0) {
                weekdayLabels(cell: cell)
                VStack(alignment: .leading, spacing: 4) {
                    monthLabels(weeks: weeks, cell: cell)
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(weeks.indices, id: \.self) { column in
                            VStack(spacing: gap) {
                                ForEach(0..<7, id: \.self) { row in
                                    cellView(weeks[column][row], size: cell)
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
    private var columns: [[Date?]] {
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
    private func cellView(_ date: Date?, size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: max(2, size * 0.22), style: .continuous)
        if let date {
            let stats = days[date]
            let isToday = calendar.isDateInToday(date)
            let isFuture = date > .now
            shape
                .fill(fill(for: stats?.focusSeconds ?? 0, met: stats?.goalMet ?? false, future: isFuture))
                .overlay(shape.strokeBorder(isToday ? Color.primary.opacity(0.8) : .clear, lineWidth: 1.5))
                .frame(width: size, height: size)
                .onHover { inside in
                    if inside { hovered = date } else if hovered == date { hovered = nil }
                }
                .help(description(for: date))
                .accessibilityElement()
                .accessibilityLabel(description(for: date))
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }

    private func fill(for seconds: Double, met: Bool, future: Bool) -> Color {
        if future { return Color.primary.opacity(0.03) }
        guard seconds > 0 else { return Color.primary.opacity(0.07) }
        let opacity: Double = switch seconds / 3600 {
        case ..<1: 0.4
        case ..<2: 0.6
        case ..<3: 0.8
        default: 1
        }
        return (met ? Color.targetMet : Color.targetMissed).opacity(opacity)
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
            TargetLegend()
        }
    }

    private var hoverText: String {
        guard let hovered else { return "Hover a day to see details." }
        return description(for: hovered)
    }

    private func description(for date: Date) -> String {
        let label = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let target = "target \(Fmt.duration(targetSeconds(date)))"
        guard let stats = days[date], stats.focusSeconds > 0 else { return "\(label) · \(target) · no focus" }
        return "\(label) · \(target) (\(stats.goalMet ? "met" : "not met")) · \(Fmt.duration(stats.focusSeconds))"
            + " · score \(stats.score) · rating \(Fmt.rating(stats.averageRating))"
    }
}

// MARK: - Subject donut

struct SubjectDonut: View {
    var items: [(id: UUID?, name: String, color: Color, seconds: Double)]

    var body: some View {
        let total = items.map(\.seconds).reduce(0, +)
        Chart(items, id: \.name) { item in
            SectorMark(angle: .value("Time", item.seconds), innerRadius: .ratio(0.64), angularInset: 1.5)
                .foregroundStyle(item.color)
                .cornerRadius(4)
        }
        .chartBackground { _ in
            VStack(spacing: 0) {
                Text(Fmt.duration(total)).font(.title3.weight(.semibold).monospacedDigit())
                Text("total").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(width: 200, height: 200)
        .accessibilityLabel("Time per subject")
    }
}
