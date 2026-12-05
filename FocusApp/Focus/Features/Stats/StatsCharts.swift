import Charts
import SwiftUI

// MARK: - Daily bars (stacked by subject)

struct DailyBarsChart: View {
    @Environment(HistoryStore.self) private var store
    var series: [DayStats]
    var interval: DateInterval
    var goalHours: Double

    @State private var selected: Date?

    private struct Entry: Identifiable {
        var id: String
        var day: Date
        var subject: String
        var hours: Double
    }

    var body: some View {
        let entries = makeEntries()
        let legend = legendItems
        Chart {
            ForEach(entries) { entry in
                BarMark(x: .value("Day", entry.day, unit: .day),
                        y: .value("Hours", entry.hours))
                    .foregroundStyle(by: .value("Subject", entry.subject))
                    .cornerRadius(3)
                    .opacity(selectedDay == nil || selectedDay == entry.day ? 1 : 0.45)
            }
            if goalHours > 0 {
                RuleMark(y: .value("Goal", goalHours))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Goal").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            if let day = selectedDay, let stats = series.first(where: { $0.day == day }) {
                RuleMark(x: .value("Selected", day, unit: .day))
                    .foregroundStyle(Color.primary.opacity(0.08))
                    .lineStyle(StrokeStyle(lineWidth: 18))
                    .zIndex(-1)
                    .annotation(position: .top, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        DayTooltip(stats: stats)
                    }
            }
        }
        .chartForegroundStyleScale(domain: legend.map(\.name), range: legend.map(\.color))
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
        .chartLegend(position: .bottom, alignment: .leading, spacing: Spacing.m)
        .frame(height: 240)
        .accessibilityLabel("Focus hours per day")
    }

    private var selectedDay: Date? {
        selected.map { Calendar.current.startOfDay(for: $0) }
    }

    private func makeEntries() -> [Entry] {
        series.flatMap { day in
            day.bySubject.map { subjectID, seconds in
                let name = store.legend(for: subjectID).name
                return Entry(id: "\(day.day.timeIntervalSince1970)-\(subjectID?.uuidString ?? "none")",
                             day: day.day, subject: name, hours: seconds / 3600)
            }
        }
        .sorted { $0.subject < $1.subject }
    }

    /// Every subject that appears, in a stable order, with its color.
    private var legendItems: [(name: String, color: Color)] {
        var seen = Set<String>()
        var items: [(String, Color)] = []
        let ids = Set(series.flatMap { $0.bySubject.keys })
        let ordered = store.subjects.map(\.id).filter { ids.contains($0) }.map { Optional($0) }
            + (ids.contains(nil) ? [nil] : [])
        for id in ordered {
            let item = store.legend(for: id)
            if seen.insert(item.name).inserted { items.append(item) }
        }
        return items.isEmpty ? [("No sessions", .gray)] : items
    }
}

struct DayTooltip: View {
    @Environment(HistoryStore.self) private var store
    var stats: DayStats

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(stats.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .font(.caption.weight(.semibold))
            Text("\(Fmt.duration(stats.focusSeconds)) · score \(stats.score)")
                .font(.caption.monospacedDigit())
            ForEach(stats.bySubject.sorted { $0.value > $1.value }, id: \.key) { id, seconds in
                let legend = store.legend(for: id)
                HStack(spacing: 4) {
                    SubjectDot(color: legend.color, size: 6)
                    Text("\(legend.name) \(Fmt.duration(seconds))").font(.caption2)
                }
            }
        }
        .padding(Spacing.s)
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

    var body: some View {
        Chart {
            ForEach(months, id: \.month) { item in
                BarMark(x: .value("Month", item.month, unit: .month),
                        y: .value("Hours", item.seconds / 3600))
                    .foregroundStyle(Color.focusTint.gradient)
                    .cornerRadius(4)
            }
        }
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
}

// MARK: - Year heatmap

/// GitHub-style grid: one column per week, darker = closer to the daily goal.
struct HeatmapView: View {
    var year: DateInterval
    var days: [Date: DayStats]
    var goalSeconds: Double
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
                .fill(fill(for: stats?.focusSeconds ?? 0, future: isFuture))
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

    private func fill(for seconds: Double, future: Bool) -> Color {
        if future { return Color.primary.opacity(0.03) }
        guard seconds > 0 else { return Color.primary.opacity(0.07) }
        let ratio = goalSeconds > 0 ? seconds / goalSeconds : 1
        let opacity: Double = switch ratio {
        case ..<0.25: 0.28
        case ..<0.5: 0.48
        case ..<1: 0.72
        default: 1
        }
        return Color.focusTint.opacity(opacity)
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
        HStack(spacing: 4) {
            Spacer()
            Text("Less").font(.caption2).foregroundStyle(.secondary)
            ForEach([0.0, 0.2, 0.4, 0.8, 1.2], id: \.self) { ratio in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(fill(for: ratio * max(goalSeconds, 1), future: false))
                    .frame(width: cell, height: cell)
            }
            Text("Goal met").font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }

    private var hoverText: String {
        guard let hovered else { return "Hover a day to see details." }
        return description(for: hovered)
    }

    private func description(for date: Date) -> String {
        let label = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        guard let stats = days[date], stats.focusSeconds > 0 else { return "\(label) · no focus" }
        return "\(label) · \(Fmt.duration(stats.focusSeconds)) · score \(stats.score)"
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
