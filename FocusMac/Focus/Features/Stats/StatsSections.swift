import SwiftUI

// MARK: - Today

struct TodayStatsView: View {
    @Environment(StatsModel.self) private var model
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var showingOfflineLog = false

    var body: some View {
        let interval = model.interval
        let summary = model.summary(interval)
        let previous = model.previousInterval.map { model.summary($0) }
        let sessions = store.snapshots
            .filter { StudyDay.of($0.startedAt, calendar: model.calendar) == interval.start }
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

                TargetFlag(met: met, isStillOpen: model.isAtToday, isRest: model.calculator.isRest(interval.start))
                if model.isAtToday {
                    VStack(spacing: Spacing.s) {
                        HStack(spacing: Spacing.s) {
                            Text("Today's target").foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(Fmt.duration(prefs.targetSeconds()))
                                .font(.callout.weight(.semibold).monospacedDigit())
                                .contentTransition(.numericText())
                            TodayTargetStepper()
                        }
                        HStack(spacing: Spacing.s) {
                            Text("Rest day").foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Toggle("Rest day", isOn: Binding(get: { prefs.isRestToday }, set: { prefs.setRestToday($0) }))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .handCursor()
                                .help("Skip today: it won't count for targets, averages or streaks")
                        }
                    }
                    .font(.caption)
                    .padding(Spacing.m)
                    .frame(width: 190)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                }
              }

                SummaryCards(summary: summary, previous: previous, previousLabel: model.previousLabel,
                             pauses: sessions.map(\.pauseOffsets.count).reduce(0, +),
                             longestStretch: sessions.flatMap(\.stretches).max() ?? 0)
            }

            if summary.focusSeconds > 0 {
                TopicTimeCard(bySubject: summary.bySubject)
            }

            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack {
                    SectionHeader(title: "Sessions")
                    Spacer()
                    if !store.activeSubjects.isEmpty {
                        Button {
                            showingOfflineLog = true
                        } label: {
                            Label("Log Offline Study…", systemImage: "plus")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .handCursor()
                        .help("Record textbook or paper study done away from your Mac")
                        .popover(isPresented: $showingOfflineLog) {
                            OfflineSessionForm(dayStart: interval.start, isToday: model.isAtToday) {
                                showingOfflineLog = false
                            }
                            .padding(Spacing.l)
                            .frame(width: 320)
                        }
                    }
                }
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
                sessions: sessions.map(\.scored),
                slips: summary.slips) {
                ScoreBreakdownView(breakdown: breakdown, sessions: sessions)
            }
        }
    }
}

/// The daily target: a yes/no flag, separate from the score.
private struct TargetFlag: View {
    var met: Bool
    var isStillOpen: Bool
    var isRest = false

    var body: some View {
        // Until the day is over it isn't a miss, so it stays neutral.
        let tint = isRest ? Color.gray : met ? Color.targetMet : isStillOpen ? Color.secondary : Color.targetMissed
        Label(isRest ? "Rest day" : met ? "Target met" : isStillOpen ? "Target not met yet" : "Target not met",
              systemImage: isRest ? "moon.zzz.fill" : met ? "checkmark.circle.fill" : "circle.dashed")
            .font(.callout.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, 5)
            .background(tint.opacity(0.14), in: Capsule())
            .fixedSize()
    }
}

private struct SessionRow: View {
    @Environment(HistoryStore.self) private var store
    @State private var editing = false
    var session: SessionSnapshot

    var body: some View {
        let legend = store.legend(for: session.subjectID)
        HStack(spacing: Spacing.m) {
            Text("\(session.startedAt.formatted(date: .omitted, time: .shortened)) – \(session.endedAt.formatted(date: .omitted, time: .shortened))")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .leading)
            Button {
                editing.toggle()
            } label: {
                HStack(spacing: Spacing.s) {
                    SubjectDot(color: legend.color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.topicNames(session.topics)).lineLimit(1)
                        if let intention = session.intention {
                            Text(intention).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        if let note = session.note {
                            HStack(spacing: 4) {
                                Image(systemName: "note.text").font(.caption2)
                                Text(note).font(.caption).lineLimit(2)
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .handCursor()
            .help("Edit session topics")
            .accessibilityLabel("Edit session topics, \(store.topicNames(session.topics))")
            .popover(isPresented: $editing) {
                TopicEditForm(topics: session.topics, focused: session.focusedSeconds,
                              onCancel: { editing = false }) { segment, subject in
                    let saved = store.correctTopic(sessionID: session.id, expectedTopics: session.topics,
                                                  segment: segment, subjectID: subject)
                    if saved { editing = false }
                    return saved
                }
                .padding(Spacing.l)
                .frame(width: 320)
            }
            if session.neededCount > 0 {
                Text("\(session.neededCount) needed for study")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                    .help("Apps or sites you chose \"I need this\" for. Not slips.")
            }
            Spacer()
            if !session.completed {
                Text("Stopped early").font(.caption).foregroundStyle(.secondary)
            }
            let pauses = session.pauseOffsets.count
            Label("\(pauses) pause\(pauses == 1 ? "" : "s")", systemImage: "pause.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
                .help("Pauses of a minute or more")
            let slips = session.continuedSlips
            Label("\(slips) slip\(slips == 1 ? "" : "s")", systemImage: "arrow.uturn.right")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 65, alignment: .leading)
                .help("Times you continued to a distracting app or site")
            RatingDots(rating: session.rating)
            Text(Fmt.duration(session.focusedSeconds))
                .font(.callout.weight(.medium).monospacedDigit())
                .frame(width: 60, alignment: .trailing)
        }
        .padding(.vertical, Spacing.s)
        .accessibilityElement(children: .contain)
    }
}

private struct OfflineSessionForm: View {
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs
    var dayStart: Date
    var isToday: Bool
    var onDone: () -> Void

    @State private var subjectID: UUID?
    @State private var durationMinutes = 45
    @State private var startedAt = Date.now
    @State private var rating: Int? = 4
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Log offline study")
                .font(.headline)

            TopicMenu(title: "Topic", subjects: store.activeSubjects,
                      selection: Binding(get: { resolvedSubject }, set: { subjectID = $0 }))

            HStack {
                Text("Duration")
                    .foregroundStyle(.secondary)
                Spacer()
                MinutesField(minutes: $durationMinutes, range: 5...240)
            }

            DatePicker("Started at", selection: $startedAt, displayedComponents: [.hourAndMinute])

            HStack {
                Text("Focus rating")
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Rating", selection: $rating) {
                    Text("Skip").tag(nil as Int?)
                    ForEach(1...5, id: \.self) { r in
                        Text("\(r) ★").tag(Optional(r))
                    }
                }
                .labelsHidden()
                .frame(width: 90)
            }

            TextField("Where did you leave off? (optional)", text: $note)
                .textFieldStyle(.roundedBorder)

            Divider()

            HStack {
                Spacer()
                Button("Cancel", action: onDone)
                    .keyboardShortcut(.cancelAction)
                    .handCursor()
                Button("Save Session") {
                    if let topic = resolvedSubject {
                        store.logOfflineSession(subjectID: topic, startedAt: normalizedStart,
                                                durationMinutes: durationMinutes, rating: rating, note: note)
                    }
                    onDone()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(resolvedSubject == nil)
                .handCursor()
            }
        }
        .onAppear {
            subjectID = store.nextSubjectID(preferring: prefs.lastSubjectID)
            if isToday {
                startedAt = Date.now.addingTimeInterval(-Double(durationMinutes * 60))
            } else {
                startedAt = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: dayStart) ?? dayStart
            }
        }
    }

    private var resolvedSubject: UUID? {
        store.nextSubjectID(preferring: subjectID ?? prefs.lastSubjectID)
    }

    private var normalizedStart: Date {
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: startedAt)
        let hour = comps.hour ?? 10
        let minute = comps.minute ?? 0
        // Hours 0..3 belong to the study day's post-midnight window (next calendar day).
        let baseDay = hour < StudyDay.resetHour ? (cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart) : dayStart
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: baseDay) ?? dayStart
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
    @Environment(Preferences.self) private var prefs
    @Environment(StatsModel.self) private var model
    @Environment(HistoryStore.self) private var store

    var body: some View {
        let interval = model.interval
        let series = model.series(interval)
        let summary = model.summary(interval)
        let weekly = model.section == .week
        let targets = weekly ? prefs.weeklyTopics.seconds(on: interval.start) : [:]
        let previous = model.previousInterval.map { prior in
            if weekly, interval.start <= StudyDay.today, StudyDay.today < interval.end {
                return model.calculator.previousWeekToDate(store.snapshots, now: .now)
            }
            return model.summary(prior)
        }

        VStack(alignment: .leading, spacing: Spacing.xl) {
            HeroSummary(summary: summary,
                        delta: previous.flatMap { Comparison.time(summary.focusSeconds, $0.focusSeconds, label: model.previousLabel) }) {
                GridRow {
                    StatCard(title: "Targets met", value: "\(summary.targetsMet) of \(summary.countedDays)",
                             systemImage: "target", delta: nil)
                    StatCard(title: "Avg score", value: Fmt.score(summary.score), systemImage: "gauge.with.dots.needle.67percent",
                             delta: previous.flatMap { Comparison.points(summary.score, $0.score, label: model.previousLabel) })
                }
                GridRow {
                    StatCard(title: "Avg rating", value: Fmt.rating(summary.averageRating), systemImage: "star", delta: nil)
                    StatCard(title: "Total slips", value: "\(summary.slips)", systemImage: "arrow.uturn.right",
                             delta: previous.flatMap { Comparison.slips(summary.slips, $0.slips, label: model.previousLabel) })
                }
            }

            if !targets.isEmpty {
                WeeklyTopicCard(targets: targets, actual: summary.bySubject, canEdit: model.isAtToday)
            }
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

                if targets.isEmpty {
                    TopicTimeCard(bySubject: summary.bySubject,
                                  note: "active \(summary.activeDays) of \(series.filter { $0.day <= StudyDay.today }.count) days")
                }

                VStack(alignment: .leading, spacing: Spacing.m) {
                    SectionHeader(title: "Score per day",
                                  subtitle: summary.countedDays > 0 ? "Average \(Fmt.score(summary.score)) out of 100" : nil)
                    DailyScoreChart(series: series,
                                    interval: interval,
                                    firstDay: model.days.keys.min() ?? StudyDay.today,
                                    average: summary.countedDays > 0 ? summary.score : nil)
                }
                .card()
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
            HeroSummary(summary: summary,
                        delta: previous.flatMap { Comparison.time(summary.focusSeconds, $0.focusSeconds, label: model.previousLabel) }) {
                GridRow {
                    StatCard(title: "Targets met", value: "\(summary.targetsMet) of \(summary.countedDays)",
                             systemImage: "target", delta: nil)
                    StatCard(title: "Avg score", value: Fmt.score(summary.score), systemImage: "gauge.with.dots.needle.67percent", delta: nil)
                }
                GridRow {
                    StatCard(title: "Avg rating", value: Fmt.rating(summary.averageRating), systemImage: "star", delta: nil)
                    StatCard(title: "Best streak", value: "\(streak.best) days", systemImage: "flame", delta: nil)
                }
            }

            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(title: "Every day of \(model.anchor.formatted(.dateTime.year()))",
                              subtitle: "Colour shows the target, darker means more focus time")
                HeatmapView(year: interval, days: model.days,
                            targetSeconds: { model.calculator.goalSeconds(on: $0) },
                            isRest: { model.calculator.isRest($0) })
            }
            .card()

            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(title: "Focus per month")
                MonthlyChart(months: model.monthlyTotals()) { month in
                    model.summary(model.calculator.interval(.month, containing: month))
                }
            }
            .card()

            if summary.focusSeconds > 0 {
                TopicTimeCard(bySubject: summary.bySubject)
            }

            let monthlyScores = model.monthlyTotals().map { item in
                (month: item.month, summary: model.summary(model.calculator.interval(.month, containing: item.month)))
            }
            if monthlyScores.contains(where: { $0.summary.countedDays > 0 }) {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    SectionHeader(title: "Score per month",
                                  subtitle: summary.countedDays > 0 ? "Average \(Fmt.score(summary.score)) out of 100" : nil)
                    MonthlyScoreChart(months: monthlyScores,
                                      average: summary.countedDays > 0 ? summary.score : nil)
                }
                .card()
            }
        }
    }
}

// MARK: - Summary

/// Focus time as a large tinted panel, beside two rows of two cards. Week, Month and Year.
private struct HeroSummary<Rows: View>: View {
    var summary: PeriodSummary
    var delta: StatCard.Delta?
    @ViewBuilder var rows: Rows

    var body: some View {
        HStack(spacing: Spacing.m) {
            VStack(spacing: Spacing.s) {
                Label("Total focus time", systemImage: "clock")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Color.focusTint)
                Text(Fmt.duration(summary.focusSeconds))
                    .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("\(Fmt.duration(summary.focusSecondsPerDay)) a day on average")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let delta {
                    Text(delta.text)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(delta.isPositive ? Color.green : Color.secondary)
                        .padding(.horizontal, Spacing.s)
                        .padding(.vertical, 3)
                        .background((delta.isPositive ? Color.green : Color.primary).opacity(delta.isPositive ? 0.14 : 0.07),
                                    in: Capsule())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(Spacing.l)
            .background(Color.focusTint.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Color.focusTint.opacity(0.25)))
            .frame(width: 260)
            .accessibilityElement(children: .combine)

            Grid(horizontalSpacing: Spacing.m, verticalSpacing: Spacing.m) { rows }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Time per topic

/// A bar per topic with the total, used by every period page and by Records.
struct TopicTimeCard: View {
    @Environment(HistoryStore.self) private var store
    var title = "Time per topic"
    var bySubject: [UUID?: Double]
    /// Added after the total.
    var note: String?

    var body: some View {
        let total = bySubject.values.reduce(0, +)
        let items = bySubject.sorted { $0.value > $1.value }.map { id, seconds in
            let legend = store.legend(for: id)
            return (id: id, name: legend.name, color: legend.color, seconds: seconds)
        }
        VStack(alignment: .leading, spacing: Spacing.m) {
            SectionHeader(title: title,
                          subtitle: (["Total \(Fmt.duration(total))"] + [note].compactMap { $0 }).joined(separator: " · "))
            SubjectBarChart(items: items)
        }
        .card()
    }
}
