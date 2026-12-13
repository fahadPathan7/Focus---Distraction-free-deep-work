import SwiftUI
import Charts

struct InsightsView: View {
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var range = 30
    @State private var filter = ResponseFilter.all

    var body: some View {
        let calendar = Calendar.current
        let today = StudyDay.today
        let first = store.snapshots.first.map { StudyDay.of($0.startedAt) } ?? today
        let start = range == 0 ? first : calendar.date(byAdding: .day, value: 1 - range, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let rows = store.snapshots.during(DateInterval(start: min(start,today), end: end))
        let report = DistractionReport(rows, filter: filter, start: start, through: today)
        let previous = priorReport(start: start, calendar: calendar)
        VStack(alignment: .leading, spacing: Spacing.xl) {
            HStack {
                SectionHeader(title: "Best focus hours", subtitle: "\(rows.count) sessions · weighted by focused minutes")
                Picker("Period", selection: $range) {
                    ForEach([7, 30, 90], id: \.self) { Text("Last \($0) days").tag($0) }
                    Text("All time").tag(0)
                }.labelsHidden().fixedSize()
            }
            if rows.isEmpty {
                ContentUnavailableView("No sessions in this period", systemImage: "calendar",
                                       description: Text("Choose a longer period or finish a session.")).card()
            } else {
                HourChart(hours: FocusHour.buckets(rows))
                HStack {
                    SectionHeader(title: "Distractions", subtitle: "Recorded responses during focus")
                    Picker("Sources", selection: $filter) {
                        ForEach(ResponseFilter.allCases, id: \.self) { Text($0.rawValue) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 235)
                }
                HStack(spacing: Spacing.m) {
                    StatCard(title: "Slips", value: "\(report.slips)", systemImage: "arrow.uturn.right",
                             delta: previous.flatMap { Comparison.slips(report.slips, $0.slips, label: "prior period") }
                                ?? .init(text: "Continue anyway", isPositive: false))
                    StatCard(title: "Slips per hour", value: report.rate?.formatted(.number.precision(.fractionLength(2))) ?? "–",
                             systemImage: "clock", delta: rateChange(report.rate, previous?.rate))
                    StatCard(title: "Went back", value: "\(report.returned)", systemImage: "arrow.backward",
                             delta: .init(text: "Dismissed distractions", isPositive: false))
                    StatCard(title: "Needed", value: "\(report.needed)", systemImage: "book",
                             delta: .init(text: "Allowed for study", isPositive: false))
                }
                VStack(alignment: .leading, spacing: Spacing.m) {
                    SectionHeader(title: "Slips by source", subtitle: "Repeat visits after a site or app is allowed are not counted.")
                    if report.sources.isEmpty {
                        Text("No slips in this selection.").foregroundStyle(.secondary)
                    }
                    ForEach(report.sources) { source in
                        HStack(spacing: Spacing.m) {
                            Label(source.displayName(prefs), systemImage: source.kind == .app ? "app" : "globe")
                                .lineLimit(1).frame(width: 190, alignment: .leading).help(source.target)
                            MetricBar(fraction: Double(source.count) / Double(report.sources.first?.count ?? 1), color: .orange)
                            Text("\(source.count)").monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                    Divider()
                    Text("Weekly slips").font(.headline)
                    Chart(report.weeks) { week in
                        BarMark(x: .value("Week", week.id, unit: .weekOfYear), y: .value("Slips", week.count))
                            .foregroundStyle(Color.orange.gradient).cornerRadius(4)
                            .annotation(position: .top) {
                                if report.weeks.count <= 15 { Text("\(week.count)").font(.caption) }
                            }
                    }
                    .chartYScale(domain: 0...max(1, (report.weeks.map(\.count).max() ?? 0) + 1))
                    .chartXAxis {
                        AxisMarks(values: report.weeks.enumerated().compactMap { index, week in
                            index % max(1, (report.weeks.count + 6) / 7) == 0 ? week.id : nil
                        }) { AxisValueLabel(format: .dateTime.month(.abbreviated).day()) }
                    }
                    .frame(height: 135)
                    Text("Weeks are labelled by start date. Only days in the selected period count.")
                        .font(.caption).foregroundStyle(.secondary)
                }.card()
            }
        }
    }

    private func priorReport(start: Date, calendar: Calendar) -> DistractionReport? {
        guard range > 0, let prior = calendar.date(byAdding: .day, value: -range, to: start),
              let cutoff = calendar.date(byAdding: .day, value: -range, to: Date.now) else { return nil }
        let rows = store.snapshots.during(DateInterval(start: prior, end: start)).filter { $0.endedAt <= cutoff }
        guard !rows.isEmpty else { return nil }
        return DistractionReport(rows, filter: filter, start: prior, through: StudyDay.of(cutoff))
    }

    private func rateChange(_ value: Double?, _ previous: Double?) -> StatCard.Delta {
        guard let value, let previous else { return .init(text: "Per focused hour", isPositive: false) }
        let delta = ((value - previous) * 100).rounded() / 100
        let label = delta == 0 ? "Same as" : "\(delta > 0 ? "▲" : "▼") \(abs(delta).formatted()) vs"
        return .init(text: "\(label) prior period", isPositive: delta < 0)
    }
}

extension DistractionReport.Source {
    func displayName(_ prefs: Preferences) -> String {
        switch kind {
        case .app: prefs.distractingApps.first { $0.bundleID == target }?.name ?? target
        case .youtubeShorts: "YouTube Shorts"
        case .website: target
        }
    }
}

extension FocusHour {
    var label: String { String(format: "%02d:00–%02d:00", id, (id + 1) % 24) }
}

private struct HourChart: View {
    let hours: [FocusHour]
    @State private var selected: Int?

    var body: some View {
        let best = hours.filter(\.eligible).max { $0.quality < $1.quality }
        let detail = hours.first { $0.id == selected } ?? best ?? hours.max { $0.count < $1.count }
        VStack(alignment: .leading, spacing: Spacing.m) {
            if let best {
                HStack {
                    Label(best.label, systemImage: "clock").font(.title2.weight(.semibold))
                    Text("Best focus hour · \(best.count) sessions over \(best.days) days").foregroundStyle(.secondary)
                }
            } else {
                Text("An hour needs 60 focused minutes across 2 days, including 30 minutes from at least 2 rated sessions.")
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<24, id: \.self) { hour in
                    let item = hours.first { $0.id == hour }
                    VStack(spacing: 5) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.045))
                            if let item {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(item.id == best?.id ? Color.green : Color.focusTint.opacity(item.eligible ? 0.8 : 0.45))
                                    .frame(height: CGFloat(item.quality) * 11.5)
                            }
                        }
                        .frame(height: 115)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(hour == selected ? Color.primary : .clear))
                        Text(String(format: "%02d", hour)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside && item != nil { selected = hour } else if selected == hour { selected = nil }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.map { "\($0.label), focus \(Fmt.rating($0.quality)) out of 10, \($0.count) sessions" } ?? "\(hour), no sessions")
                }
            }
            if let h = detail {
                HStack {
                    Text(h.label).bold()
                    Text("Focus \(Fmt.rating(h.quality))/10")
                    Spacer()
                    Text("\(h.count) sessions · \(h.rated) rated · \(Fmt.rating(h.rating)) ★")
                }
                Text("\(Fmt.duration(h.seconds)) focused  ·  \(Fmt.duration(h.dailyMinutes * 60)) per active day  ·  \(Int((h.continuity * 100).rounded()))% continuity  ·  \(h.slips) \(h.slips == 1 ? "slip" : "slips")")
                    .foregroundStyle(.secondary)
            }
            if hours.contains(where: \.estimated) {
                Text("Some earlier sessions have estimated hour splits because pause durations were unavailable.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            DisclosureGroup("How the hourly score works") {
                Text("Each minute counts in the hour you focused. Rating earns up to 4 points (unrated minutes use 3/5), continuity 2, completed sessions 1, and low slips per hour 1. Average time in this hour earns up to 2 points at 45 minutes per active day. Pale bars have limited data.")
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            }.font(.caption).foregroundStyle(.secondary)
        }.card()
    }
}
