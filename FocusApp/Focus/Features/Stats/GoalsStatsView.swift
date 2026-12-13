import SwiftUI

/// The Goals tab: average completion, one month of daily goals and the selected day's checklist.
struct GoalsStatsView: View {
    @Environment(StatsModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(AppRouter.self) private var router
    @State private var picked: Date?

    private var calendar: Calendar { model.calendar }

    var body: some View {
        // The study day turns over at 4 AM while the window may be open.
        TimelineView(.everyMinute) { context in
            if prefs.habitBook.habits.isEmpty {
                ContentUnavailableView {
                    Label("No goals yet", systemImage: "checklist")
                } description: {
                    Text("Tick off the things you want to do each day, or only on some days. They're kept apart from your focus time.")
                } actions: {
                    Button("Add Goals…") { router.openSettings(.goals) }
                        .handCursor()
                }
            } else {
                content(today: StudyDay.of(context.date, calendar: calendar))
            }
        }
    }

    @ViewBuilder private func content(today: Date) -> some View {
        let book = prefs.habitBook
        let interval = model.interval
        let first = book.firstDay(calendar: calendar) ?? today
        let monthDays = model.series(interval).map(\.day)
        let tracked = monthDays.filter { $0 >= first && $0 <= today }
        let isRest: (Date) -> Bool = { prefs.goalHistory.isRest($0, calendar: calendar) }
        let month = book.tally(tracked, calendar: calendar, isRest: isRest)
        let todayProgress = book.progress(on: today, calendar: calendar)
        let week = book.tally(in: model.calculator.interval(.weekOfYear, containing: today), today: today,
                              calendar: calendar, isRest: isRest)
        let year = book.tally(in: model.calculator.interval(.year, containing: interval.start), today: today,
                              calendar: calendar, isRest: isRest)
        let monthName = interval.start.formatted(.dateTime.month(.wide))
        let yearName = interval.start.formatted(.dateTime.year())
        // The picked day while it's in the shown month; otherwise today or the month's last tracked day.
        let selected = picked.flatMap { tracked.contains($0) ? $0 : nil }
            ?? (tracked.contains(today) ? today : tracked.last)

        VStack(alignment: .leading, spacing: Spacing.xl) {
            HStack(spacing: Spacing.m) {
                StatCard(title: "Today", value: todayProgress.total > 0 ? "\(HabitBook.percent(done: todayProgress.done, total: todayProgress.total))%" : "–",
                         systemImage: "checklist", delta: nil)
                StatCard(title: "This week", value: week.percentText, systemImage: "calendar.day.timeline.left",
                         delta: .init(text: "Average per day", isPositive: false))
                StatCard(title: monthName, value: month.percentText, systemImage: "calendar",
                         delta: .init(text: "\(month.perfectDays) perfect day\(month.perfectDays == 1 ? "" : "s")",
                                      isPositive: month.perfectDays > 0))
                StatCard(title: yearName, value: year.percentText, systemImage: "square.grid.4x3.fill",
                         delta: .init(text: "Average per day", isPositive: false))
            }
            .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    SectionHeader(title: "Month", subtitle: "Click a day to see it. Past days are final.")
                    GoalMonthGrid(days: monthDays, tracked: Set(tracked), selected: selected, today: today) { picked = $0 }
                    GoalColorLegend()
                }
                .card()

                VStack(alignment: .leading, spacing: Spacing.m) {
                    if let selected {
                        SectionHeader(title: title(for: selected, today: today),
                                      subtitle: prefs.goalHistory.isRest(selected, calendar: calendar)
                                          ? "Rest day: not counted in averages" : nil)
                        GoalChecklist(day: selected, today: today)
                    } else {
                        SectionHeader(title: "Nothing to show", subtitle: "No goals were tracked in this month.")
                    }
                }
                .card()
            }

            let completionPoints: [GoalDayPoint] = tracked.compactMap { day in
                guard !isRest(day) else { return nil }
                let progress = book.progress(on: day, calendar: calendar)
                guard progress.total > 0 else { return nil }
                return GoalDayPoint(day: day,
                                    done: progress.done,
                                    total: progress.total,
                                    percent: HabitBook.percent(done: progress.done, total: progress.total))
            }
            if !completionPoints.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    SectionHeader(title: "Daily completion",
                                  subtitle: month.percent.map { "Average \($0)% across \(month.days) day\(month.days == 1 ? "" : "s")" }
                                      ?? "Percentage of goals completed each day")
                    GoalCompletionChart(points: completionPoints, interval: interval, average: month.percent)
                }
                .card()
            }
        }
    }

    private func title(for day: Date, today: Date) -> String {
        if calendar.isDate(day, inSameDayAs: today) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
           calendar.isDate(day, inSameDayAs: yesterday) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

/// A calendar month; each tracked day shows its percentage, coloured by `GoalDayStatus`.
private struct GoalMonthGrid: View {
    @Environment(Preferences.self) private var prefs
    var days: [Date]
    var tracked: Set<Date>
    var selected: Date?
    var today: Date
    var onSelect: (Date) -> Void

    var body: some View {
        let calendar = Calendar.current
        let symbols = calendar.shortWeekdaySymbols
        let leading = days.first.map { (calendar.component(.weekday, from: $0) - calendar.firstWeekday + 7) % 7 } ?? 0
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(0..<7, id: \.self) { column in
                Text(symbols[(calendar.firstWeekday - 1 + column) % 7])
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(0..<leading, id: \.self) { _ in Color.clear.frame(height: 38) }
            ForEach(days, id: \.self) { day in
                cell(day, calendar: calendar)
            }
        }
    }

    @ViewBuilder private func cell(_ day: Date, calendar: Calendar) -> some View {
        let isTracked = tracked.contains(day)
        let isToday = calendar.isDate(day, inSameDayAs: today)
        let progress = prefs.habitBook.progress(on: day, calendar: calendar)
        // A day its goals don't apply to has nothing to tick: it isn't missed, and shows no percentage.
        let hasGoals = progress.total > 0
        let percent = HabitBook.percent(done: progress.done, total: progress.total)
        let status = prefs.goalHistory.isRest(day, calendar: calendar)
            ? GoalDayStatus.rest
            : GoalDayStatus(done: progress.done, total: progress.total, isClosed: !isToday)
        let fill = isTracked ? status.color : GoalDayStatus.open.color
        let content = VStack(spacing: 1) {
            Text("\(calendar.component(.day, from: day))")
                .font(.callout.weight(isToday ? .bold : .regular))
            Text(isTracked ? (hasGoals ? "\(percent)%" : "–") : " ")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity)
        .frame(height: 38)
        .background(fill, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                .strokeBorder(day == selected ? Color.focusTint : .clear, lineWidth: 2)
        )
        .opacity(isTracked ? (hasGoals ? 1 : 0.6) : 0.4)

        if isTracked {
            Button { onSelect(day) } label: { content.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .handCursor()
                .accessibilityLabel("\(day.formatted(.dateTime.month().day())), "
                                    + (hasGoals ? "\(percent) percent done" : "no goals"))
        } else {
            content
        }
    }
}

private extension GoalDayStatus {
    var color: Color {
        switch self {
        case .all: Color.targetMet.opacity(0.45)
        case .most: Color.orange.opacity(0.45)
        case .missed: Color.red.opacity(0.32)
        case .open: Color.primary.opacity(0.05)
        case .rest: Color.gray.opacity(0.3)
        }
    }
}

private struct GoalColorLegend: View {
    var body: some View {
        FlowLayout(spacing: Spacing.m, lineSpacing: Spacing.xs) {
            item(.all, "100%")
            item(.most, "Over 50%")
            item(.missed, "50% or less")
        }
    }

    private func item(_ status: GoalDayStatus, _ label: String) -> some View {
        HStack(spacing: Spacing.xs) {
            RoundedRectangle(cornerRadius: 3).fill(status.color).frame(width: 10, height: 10)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}
