import SwiftUI

// MARK: - Today

struct TodayStatsView: View {
    @Environment(StatsModel.self) private var model
    @Environment(HistoryStore.self) private var store

    var body: some View {
        let interval = model.interval
        let summary = model.summary(interval)
        let previous = model.previousInterval.map { model.summary($0) }
        let sessions = store.snapshots
            .filter { interval.contains($0.startedAt) }
            .sorted { $0.startedAt > $1.startedAt }

        let goal = model.calculator.goalSeconds(on: interval.start)
        let met = sessions.isEmpty ? false : model.calculator.goalMet(summary.focusSeconds, on: interval.start)

        VStack(alignment: .leading, spacing: Spacing.xl) {
            HStack(spacing: Spacing.xl) {
              VStack(spacing: Spacing.m) {
                ZStack {
                    ProgressRing(progress: goal > 0 ? summary.focusSeconds / goal : 0,
                                 lineWidth: 10)
                    VStack(spacing: 2) {
                        Text(Fmt.duration(summary.focusSeconds))
                            .font(.system(.title, design: .rounded, weight: .semibold).monospacedDigit())
                        Text("of \(Fmt.duration(goal))")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 150, height: 150)

                TargetFlag(met: met, isStillOpen: model.isAtToday)
                if model.isAtToday {
                    HStack(spacing: Spacing.s) {
                        Text("Today's target").font(.caption).foregroundStyle(.secondary)
                        TodayTargetStepper()
                    }
                }
              }

                SummaryCards(summary: summary, previous: previous, previousLabel: model.previousLabel, columns: 2)
            }

            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(title: "Sessions", subtitle: sessions.isEmpty ? nil : "\(sessions.count) session\(sessions.count == 1 ? "" : "s")")
                if sessions.isEmpty {
                    ContentUnavailableView("No sessions",
                                           systemImage: "sun.max",
                                           description: Text(model.isAtToday
                                                             ? "Your first one starts from the menu bar."
                                                             : "Nothing was recorded on this day."))
                        .frame(maxWidth: .infinity)
                        .card()
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                            SessionRow(session: session)
                            if index < sessions.count - 1 { Divider() }
                        }
                    }
                    .card()
                }
            }

            if let breakdown = Scoring.dayBreakdown(
                sessions: sessions.map { ScoredSession(seconds: $0.focusedSeconds, rating: $0.rating) },
                slips: summary.slips) {
                ScoreBreakdownView(breakdown: breakdown, hasUnrated: sessions.contains { $0.rating == nil })
            }
        }
    }
}

/// The daily target: a yes/no flag, separate from the score.
private struct TargetFlag: View {
    var met: Bool
    var isStillOpen: Bool

    var body: some View {
        let tint = met ? Color.targetMet : Color.targetMissed
        Label(met ? "Target met" : isStillOpen ? "Target not met yet" : "Target not met",
              systemImage: met ? "checkmark.circle.fill" : "circle.dashed")
            .font(.callout.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, 5)
            .background(tint.opacity(0.14), in: Capsule())
            .fixedSize()
    }
}

/// Shows where each point of the day's score came from.
private struct ScoreBreakdownView: View {
    var breakdown: Scoring.DayBreakdown
    var hasUnrated: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            SectionHeader(title: "How the score is calculated", subtitle: nil)
            VStack(spacing: 0) {
                row("Focus time", "\(Fmt.duration(breakdown.focusSeconds)) of 4h for full points",
                    breakdown.timePoints, of: 40)
                Divider()
                row("Rating",
                    "\(breakdown.averageRating.formatted(.number.precision(.fractionLength(0...1)))) out of 5, "
                        + "longer sessions count more" + (hasUnrated ? " (unrated = 3)" : ""),
                    breakdown.ratingPoints, of: 30)
                Divider()
                row("Deep focus",
                    "Typical session \(Fmt.duration(breakdown.deepSeconds)), full points at 45m",
                    breakdown.deepPoints, of: 20)
                Divider()
                row("Distraction-free", slipText, breakdown.distractionPoints, of: 10)
                Divider()
                HStack {
                    Text("Score").fontWeight(.semibold)
                    Spacer()
                    Text("\(breakdown.total) / 100").fontWeight(.semibold).monospacedDigit()
                }
                .padding(.vertical, Spacing.s)
            }
            .card()
        }
    }

    private var slipText: String {
        switch breakdown.slips {
        case 0: "No slips"
        case 1...10: "\(breakdown.slips) slip\(breakdown.slips == 1 ? "" : "s"), minus 1 point each"
        default: "\(breakdown.slips) slips: each one over 10 costs 3 points"
        }
    }

    private func row(_ title: String, _ detail: String, _ points: Double, of maximum: Int) -> some View {
        HStack(spacing: Spacing.m) {
            Text(title).frame(width: 150, alignment: .leading)
            Text(detail).font(.callout).foregroundStyle(.secondary)
            Spacer()
            ProgressView(value: min(1, max(0, points / Double(maximum))))
                .frame(width: 90)
                .accessibilityHidden(true)
            Text("\(points.formatted(.number.precision(.fractionLength(0...1)))) / \(maximum)")
                .font(.callout.monospacedDigit())
                .frame(width: 70, alignment: .trailing)
        }
        .padding(.vertical, Spacing.s)
        .accessibilityElement(children: .combine)
    }
}

private struct SessionRow: View {
    @Environment(HistoryStore.self) private var store
    var session: SessionSnapshot

    var body: some View {
        let legend = store.legend(for: session.subjectID)
        HStack(spacing: Spacing.m) {
            Text("\(session.startedAt.formatted(date: .omitted, time: .shortened)) – \(session.endedAt.formatted(date: .omitted, time: .shortened))")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .leading)
            SubjectDot(color: legend.color)
            Text(legend.name).lineLimit(1)
            Spacer()
            if !session.completed {
                Text("Stopped early").font(.caption).foregroundStyle(.secondary)
            }
            if session.continuedSlips > 0 {
                Label("\(session.continuedSlips)", systemImage: "arrow.uturn.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("\(session.continuedSlips) slip\(session.continuedSlips == 1 ? "" : "s")")
            }
            RatingDots(rating: session.rating)
            Text(Fmt.duration(session.focusedSeconds))
                .font(.callout.weight(.medium).monospacedDigit())
                .frame(width: 60, alignment: .trailing)
        }
        .padding(.vertical, Spacing.s)
        .accessibilityElement(children: .combine)
    }
}

private struct RatingDots: View {
    var rating: Int?

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { value in
                Circle()
                    .fill(value <= (rating ?? 0) ? Color.focusTint : Color.primary.opacity(0.12))
                    .frame(width: 6, height: 6)
            }
        }
        .help(rating.map { "Rated \($0) of 5" } ?? "Not rated")
        .accessibilityLabel(rating.map { "Rated \($0) of 5" } ?? "Not rated")
    }
}

// MARK: - Week / Month

struct PeriodStatsView: View {
    @Environment(StatsModel.self) private var model
    @Environment(HistoryStore.self) private var store

    var body: some View {
        let interval = model.interval
        let series = model.series(interval)
        let summary = model.summary(interval)
        let previous = model.previousInterval.map { model.summary($0) }

        VStack(alignment: .leading, spacing: Spacing.xl) {
            SummaryCards(summary: summary, previous: previous, previousLabel: model.previousLabel,
                         columns: 5, showsTargets: true)

            if summary.sessions == 0 {
                ContentUnavailableView("No sessions \(model.section == .week ? "this week" : "this month")",
                                       systemImage: "calendar",
                                       description: Text("Your first one starts from the menu bar."))
                    .frame(maxWidth: .infinity)
                    .card()
            } else {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    SectionHeader(title: "Focus per day", subtitle: "Colour shows whether that day's target was met")
                    DailyBarsChart(series: series, interval: interval)
                }
                .card()

                HStack(alignment: .top, spacing: Spacing.m) {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        SectionHeader(title: "Focus rating", subtitle: "Average per day, 1–5")
                        RatingChart(series: series, interval: interval)
                    }
                    .card()

                    VStack(alignment: .leading, spacing: Spacing.m) {
                        SectionHeader(title: "Days active", subtitle: "\(summary.activeDays) of \(series.filter { $0.day <= .now }.count)")
                        SubjectBreakdownList(bySubject: summary.bySubject, limit: 4)
                    }
                    .card()
                }
            }
        }
    }
}

// MARK: - Year

struct YearStatsView: View {
    @Environment(StatsModel.self) private var model

    var body: some View {
        let interval = model.interval
        let summary = model.summary(interval)
        let previous = model.previousInterval.map { model.summary($0) }
        let streak = model.streak

        VStack(alignment: .leading, spacing: Spacing.xl) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.m), count: 3), spacing: Spacing.m) {
                StatCard(title: "Focus time", value: Fmt.duration(summary.focusSeconds), systemImage: "clock",
                         delta: previous.flatMap { Comparison.time(summary.focusSeconds, $0.focusSeconds, label: model.previousLabel) })
                StatCard(title: "Targets met", value: "\(summary.targetsMet) of \(summary.countedDays)",
                         systemImage: "target", delta: nil)
                StatCard(title: "Avg score", value: "\(summary.score)", systemImage: "gauge.with.dots.needle.67percent", delta: nil)
                StatCard(title: "Avg rating", value: Fmt.rating(summary.averageRating), systemImage: "star", delta: nil)
                StatCard(title: "Active days", value: "\(summary.activeDays)", systemImage: "calendar", delta: nil)
                StatCard(title: "Best streak", value: "\(streak.best) days", systemImage: "flame", delta: nil)
            }

            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(title: "Every day of \(model.anchor.formatted(.dateTime.year()))",
                              subtitle: "Colour shows the target, darker means more focus time")
                HeatmapView(year: interval, days: model.days,
                            targetSeconds: { model.calculator.goalSeconds(on: $0) })
            }
            .card()

            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(title: "Focus per month")
                MonthlyChart(months: model.monthlyTotals()) { month in
                    model.summary(model.calculator.interval(.month, containing: month))
                }
            }
            .card()
        }
    }
}

// MARK: - Subjects

struct SubjectsStatsView: View {
    @Environment(StatsModel.self) private var model
    @Environment(HistoryStore.self) private var store

    var body: some View {
        @Bindable var model = model
        let summary = model.summary(model.interval)
        VStack(alignment: .leading, spacing: Spacing.xl) {
            Picker("Period", selection: $model.subjectScope) {
                ForEach(SubjectScope.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .handCursor()
            .labelsHidden()
            .fixedSize()

            if summary.focusSeconds <= 0 {
                ContentUnavailableView("No focus time in this period",
                                       systemImage: "books.vertical",
                                       description: Text("Pick another period or start a session."))
                    .frame(maxWidth: .infinity)
                    .card()
            } else {
                HStack(alignment: .center, spacing: Spacing.xxl) {
                    SubjectDonut(items: donutItems(summary.bySubject))
                    SubjectBreakdownList(bySubject: summary.bySubject, limit: nil)
                }
                .card()
            }
        }
    }

    private func donutItems(_ bySubject: [UUID?: Double]) -> [(id: UUID?, name: String, color: Color, seconds: Double)] {
        bySubject.sorted { $0.value > $1.value }.map { id, seconds in
            let legend = store.legend(for: id)
            return (id, legend.name, legend.color, seconds)
        }
    }
}

struct SubjectBreakdownList: View {
    @Environment(HistoryStore.self) private var store
    var bySubject: [UUID?: Double]
    var limit: Int?

    var body: some View {
        let total = max(1, bySubject.values.reduce(0, +))
        let sorted = bySubject.sorted { $0.value > $1.value }
        let rows = limit.map { Array(sorted.prefix($0)) } ?? sorted
        VStack(alignment: .leading, spacing: Spacing.m) {
            ForEach(rows, id: \.key) { id, seconds in
                let legend = store.legend(for: id)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        SubjectDot(color: legend.color)
                        Text(legend.name).lineLimit(1)
                        Spacer()
                        Text(Fmt.duration(seconds)).font(.callout.monospacedDigit())
                        Text("\(Int((seconds / total * 100).rounded()))%")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                    GeometryReader { geo in
                        Capsule()
                            .fill(legend.color.opacity(0.8))
                            .frame(width: max(4, geo.size.width * seconds / total))
                    }
                    .frame(height: 4)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Records

struct RecordsView: View {
    @Environment(StatsModel.self) private var model
    @Environment(HistoryStore.self) private var store

    var body: some View {
        let streak = model.streak
        let calculator = model.calculator
        let thisWeek = calculator.interval(.weekOfYear, containing: .now)
        let lastWeekAnchor = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: .now) ?? .now
        let lastWeek = calculator.interval(.weekOfYear, containing: lastWeekAnchor)
        let current = model.summary(thisWeek)
        let previous = model.summary(lastWeek)

        VStack(alignment: .leading, spacing: Spacing.xl) {
            if model.days.isEmpty {
                ContentUnavailableView("No records yet",
                                       systemImage: "trophy",
                                       description: Text("Finish a few sessions and your best days will show up here."))
                    .frame(maxWidth: .infinity)
                    .card()
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.m), count: 2), spacing: Spacing.m) {
                    RecordCard(title: "Best day", systemImage: "sun.max.fill",
                               value: model.bestDay.map { Fmt.duration($0.focusSeconds) } ?? "–",
                               detail: model.bestDay.map { $0.day.formatted(.dateTime.weekday(.wide).month().day().year()) })
                    RecordCard(title: "Best week", systemImage: "calendar",
                               value: model.bestWeek.map { Fmt.duration($0.seconds) } ?? "–",
                               detail: model.bestWeek.map { "Week of \($0.start.formatted(.dateTime.month().day().year()))" })
                    RecordCard(title: "Longest streak", systemImage: "flame.fill",
                               value: "\(streak.best) day\(streak.best == 1 ? "" : "s")",
                               detail: "Days in a row meeting that day's target")
                    RecordCard(title: "Current streak", systemImage: "flame",
                               value: "\(streak.current) day\(streak.current == 1 ? "" : "s")",
                               detail: streak.current > 0 ? "Keep it going" : "Meet today's target to start one")
                }
            }

            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(title: "This week vs last week")
                Grid(alignment: .leading, horizontalSpacing: Spacing.xl, verticalSpacing: Spacing.m) {
                    GridRow {
                        Text("")
                        Text("This week").font(.callout.weight(.semibold))
                        Text("Last week").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                        Text("Change").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    reportRow("Focus time", Fmt.duration(current.focusSeconds), Fmt.duration(previous.focusSeconds),
                              Comparison.time(current.focusSeconds, previous.focusSeconds, label: "last week"))
                    reportRow("Targets met", "\(current.targetsMet) of \(current.countedDays)",
                              "\(previous.targetsMet) of \(previous.countedDays)", nil)
                    reportRow("Score", "\(current.score)", "\(previous.score)",
                              Comparison.points(current.score, previous.score, label: "last week"))
                    reportRow("Sessions", "\(current.sessions)", "\(previous.sessions)", nil)
                    reportRow("Slips", "\(current.slips)", "\(previous.slips)",
                              Comparison.slips(current.slips, previous.slips, label: "last week"))
                    reportRow("Top subject", topSubject(current), topSubject(previous), nil)
                }
                .font(.callout.monospacedDigit())
            }
            .card()
        }
    }

    private func reportRow(_ title: String, _ now: String, _ before: String, _ delta: StatCard.Delta?) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(now)
            Text(before).foregroundStyle(.secondary)
            Text(delta.map { $0.text.replacingOccurrences(of: " vs last week", with: "") } ?? "")
                .foregroundStyle(delta?.isPositive == true ? Color.green : Color.secondary)
        }
    }

    private func topSubject(_ summary: PeriodSummary) -> String {
        guard let top = summary.bySubject.max(by: { $0.value < $1.value }), top.value > 0 else { return "–" }
        return store.legend(for: top.key).name
    }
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
