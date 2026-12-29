import SwiftUI

/// Bests, streaks, and week and month reports, in a Focus tab and a Goals tab.
struct RecordsView: View {
    @Environment(StatsModel.self) private var model
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: Spacing.xl) {
            Picker("Records for", selection: $model.recordsTab) {
                ForEach(RecordsTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .handCursor()
            .labelsHidden()
            .fixedSize()

            switch model.recordsTab {
            case .focus:
                focusRecords
                allTimeTopics
                report(.week, focusRows(.week))
                report(.month, focusRows(.month))
            case .goals:
                goalRecords
                report(.week, goalRows(.week))
                report(.month, goalRows(.month))
            }
        }
    }

    @ViewBuilder private var focusRecords: some View {
        let streak = model.streak
        if model.days.isEmpty {
            ContentUnavailableView("No records yet",
                                   systemImage: "trophy",
                                   description: Text("Finish a few sessions and your best days will show up here."))
                .frame(maxWidth: .infinity)
                .card()
        } else {
            grid {
                RecordCard(title: "Best day", systemImage: "sun.max.fill",
                           value: model.bestDay.map { Fmt.duration($0.focusSeconds) } ?? "–",
                           detail: model.bestDay.map { longDate($0.day) })
                RecordCard(title: "Best week", systemImage: "calendar",
                           value: model.bestWeek.map { Fmt.duration($0.seconds) } ?? "–",
                           detail: model.bestWeek.map { weekOf($0.start) })
                RecordCard(title: "Longest streak", systemImage: "flame.fill",
                           value: days(streak.best),
                           detail: "Days in a row meeting that day's target")
                RecordCard(title: "Current streak", systemImage: "flame",
                           value: days(streak.current),
                           detail: streak.current > 0 ? "Keep it going" : "Meet today's target to start one")
            }
        }
    }

    @ViewBuilder private var allTimeTopics: some View {
        let totals = model.days.values.reduce(into: [UUID?: Double]()) { result, day in
            for (topic, seconds) in day.bySubject { result[topic, default: 0] += seconds }
        }
        if !totals.isEmpty {
            TopicTimeCard(title: "Time per topic, all time", bySubject: totals)
        }
    }

    private var goalRecords: some View {
        let book = prefs.habitBook
        let calendar = model.calendar
        let isRest: (Date) -> Bool = { prefs.goalHistory.isRest($0, calendar: calendar) }
        let all = book.tally(book.trackedDays(today: StudyDay.today, calendar: calendar), calendar: calendar, isRest: isRest)
        let weeks = book.perfectWeeks(today: StudyDay.today, calendar: calendar, isRest: isRest)
        let streak = book.perfectStreak(today: StudyDay.today, calendar: calendar, isRest: isRest)
        return grid {
            RecordCard(title: "Perfect days", systemImage: "checklist",
                       value: "\(all.perfectDays)",
                       detail: "Days at 100%")
            RecordCard(title: "Perfect weeks", systemImage: "calendar.badge.checkmark",
                       value: "\(weeks)",
                       detail: "Finished weeks with every goal ticked")
            RecordCard(title: "Longest perfect streak", systemImage: "star.fill",
                       value: days(streak.best),
                       detail: "Days in a row at 100%")
            RecordCard(title: "Current perfect streak", systemImage: "star",
                       value: days(streak.current),
                       detail: streak.current > 0 ? "Keep it going" : "Reach 100% today to start one")
        }
    }

    private func report(_ period: ReportPeriod, _ rows: [ReportGroup.Item]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            SectionHeader(title: "This \(period.name) vs last \(period.name)")
            ReportRow(title: "", now: "This \(period.name)", before: "Last \(period.name)", change: "Change")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ReportGroup(rows: rows)
        }
        .card()
    }

    private func focusRows(_ period: ReportPeriod) -> [ReportGroup.Item] {
        let calculator = model.calculator
        let anchor = StudyDay.today
        let lastAnchor = model.calendar.date(byAdding: period.component, value: -1, to: anchor) ?? anchor
        let current = model.summary(calculator.interval(period.component, containing: anchor))
        let previous = model.summary(calculator.interval(period.component, containing: lastAnchor))
        let label = "last \(period.name)"
        var rows: [ReportGroup.Item] = [
            .init("Focus time", Fmt.duration(current.focusSeconds), Fmt.duration(previous.focusSeconds),
                  Comparison.time(current.focusSeconds, previous.focusSeconds, label: label)),
            .init("Targets met", "\(current.targetsMet) of \(current.countedDays)",
                  "\(previous.targetsMet) of \(previous.countedDays)"),
            .init("Score", Fmt.score(current.score), Fmt.score(previous.score),
                  Comparison.points(current.score, previous.score, label: label)),
            .init("Sessions", "\(current.sessions)", "\(previous.sessions)"),
            .init("Slips", "\(current.slips)", "\(previous.slips)",
                  Comparison.slips(current.slips, previous.slips, label: label)),
            .init("Top topic", topSubject(current), topSubject(previous)),
        ]
        // A month in progress has far fewer days than the last one, so compare per day too.
        if period == .month {
            rows.insert(.init("Daily average", Fmt.duration(current.focusSecondsPerDay),
                              Fmt.duration(previous.focusSecondsPerDay),
                              Comparison.time(current.focusSecondsPerDay, previous.focusSecondsPerDay, label: label)),
                        at: 1)
        }
        return rows
    }

    private func goalRows(_ period: ReportPeriod) -> [ReportGroup.Item] {
        let goals = goalTally(period, offset: 0)
        let lastGoals = goalTally(period, offset: -1)
        return [
            .init("Average per day", goals.percentText, lastGoals.percentText,
                  completionChange(goals, lastGoals, label: "last \(period.name)")),
            .init("Perfect days", "\(goals.perfectDays)", "\(lastGoals.perfectDays)"),
        ]
    }

    // MARK: - Pieces

    /// Goals follow the study day, like everything else (they close at 4 AM).
    private func goalTally(_ period: ReportPeriod, offset: Int) -> GoalTally {
        let calendar = model.calendar
        let anchor = calendar.date(byAdding: period.component, value: offset, to: StudyDay.today) ?? StudyDay.today
        let interval = model.calculator.interval(period.component, containing: anchor)
        return prefs.habitBook.tally(in: interval, today: StudyDay.today, calendar: calendar,
                                     isRest: { prefs.goalHistory.isRest($0, calendar: calendar) })
    }

    private func completionChange(_ now: GoalTally, _ before: GoalTally, label: String) -> StatCard.Delta? {
        guard let a = now.percent, let b = before.percent else { return nil }
        return Comparison.points(a, b, label: label)
    }

    private func grid(@ViewBuilder _ cards: () -> some View) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.m), count: 2),
                  spacing: Spacing.m, content: cards)
    }

    private func topSubject(_ summary: PeriodSummary) -> String {
        guard let top = summary.bySubject.max(by: { $0.value < $1.value }), top.value > 0 else { return "–" }
        return store.legend(for: top.key).name
    }

    private func days(_ count: Int) -> String { "\(count) day\(count == 1 ? "" : "s")" }
    private func longDate(_ date: Date) -> String { date.formatted(.dateTime.weekday(.wide).month().day().year()) }
    private func weekOf(_ date: Date) -> String { "Week of \(date.formatted(.dateTime.month().day().year()))" }
}

private struct RecordCard: View {
    var title: String
    var systemImage: String
    var value: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label(title, systemImage: systemImage)
                .font(.callout)
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.hierarchical)
            Text(value).font(.statValue)
            Text(detail ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Reports

private enum ReportPeriod {
    case week, month

    var component: Calendar.Component { self == .week ? .weekOfYear : .month }
    var name: String { self == .week ? "week" : "month" }
}

/// Name on the left, then three right-aligned columns that line up across every row.
private struct ReportRow: View {
    var title: String
    var now: String
    var before: String
    var change: String
    var isPositive = false
    var isHeader: Bool { title.isEmpty }

    var body: some View {
        HStack(spacing: Spacing.m) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            column(Text(now).fontWeight(.semibold))
            column(Text(before).foregroundStyle(.secondary))
            Group {
                if isHeader || change.isEmpty {
                    Text(change)
                } else {
                    Text(change)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isPositive ? Color.green : Color.secondary)
                        .padding(.horizontal, Spacing.s)
                        .padding(.vertical, 2)
                        .background((isPositive ? Color.green : Color.primary).opacity(isPositive ? 0.14 : 0.07),
                                    in: Capsule())
                }
            }
            .frame(width: 100, alignment: .trailing)
        }
        .lineLimit(1)
        .padding(.horizontal, Spacing.m)
        .accessibilityElement(children: .combine)
    }

    private func column(_ text: some View) -> some View {
        text.frame(width: 130, alignment: .trailing)
    }
}

/// Rows with alternating shading.
private struct ReportGroup: View {
    struct Item {
        var title: String
        var now: String
        var before: String
        var delta: StatCard.Delta?

        init(_ title: String, _ now: String, _ before: String, _ delta: StatCard.Delta? = nil) {
            self.title = title
            self.now = now
            self.before = before
            self.delta = delta
        }

        /// The table already says what it's compared with.
        var change: String {
            guard let delta else { return "" }
            if delta.text.hasPrefix("Same as") { return "No change" }
            return delta.text.replacingOccurrences(of: " vs last (week|month)", with: "",
                                                   options: .regularExpression)
        }
    }

    var rows: [Item]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                ReportRow(title: row.title, now: row.now, before: row.before, change: row.change,
                          isPositive: row.delta?.isPositive == true)
                    .font(.callout.monospacedDigit())
                    .frame(height: 30)
                    .background(Color.primary.opacity(index.isMultiple(of: 2) ? 0.045 : 0),
                                in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            }
        }
    }
}
