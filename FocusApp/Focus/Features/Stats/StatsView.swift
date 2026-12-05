import SwiftUI

struct StatsView: View {
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var model: StatsModel

    init(initialSection: StatsSection = .today) {
        let model = StatsModel()
        model.section = initialSection
        _model = State(initialValue: model)
    }

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(StatsSection.allCases, selection: Binding(
                get: { model.section },
                set: { if let section = $0 { model.section = section } }
            )) { section in
                Label(section.title, systemImage: section.systemImage)
                    .tag(section)
                    .handCursor()
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
            .background(sectionShortcuts)
        } detail: {
            ScrollView {
                content
                    .padding(Spacing.xl)
                    .frame(maxWidth: 1100, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .navigationTitle(model.section.title)
            .navigationSubtitle(model.showsNavigation ? model.periodTitle : "")
            .toolbar { toolbar }
        }
        .environment(model)
        .task(id: RefreshKey(revision: store.revision, goal: prefs.dailyGoalMinutes)) {
            await model.refresh(snapshots: store.snapshots, goalSeconds: prefs.dailyGoalSeconds)
        }
    }

    @ViewBuilder private var content: some View {
        if !model.isLoaded {
            ProgressView().frame(maxWidth: .infinity, minHeight: 300)
        } else {
            switch model.section {
            case .today: TodayStatsView()
            case .week, .month: PeriodStatsView()
            case .year: YearStatsView()
            case .subjects: SubjectsStatsView()
            case .records: RecordsView()
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if model.showsNavigation {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.move(-1) } label: { Label("Previous", systemImage: "chevron.left") }
                    .handCursor()
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .help("Previous (←)")
                Button("Today") { model.goToToday() }
                    .handCursor()
                    .disabled(model.isAtToday)
                    .help("Jump to the current period")
                Button { model.move(1) } label: { Label("Next", systemImage: "chevron.right") }
                    .handCursor()
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(!model.canGoForward)
                    .help("Next (→)")
            }
        }
    }

    /// ⌘1…⌘6 switch sections.
    private var sectionShortcuts: some View {
        ZStack {
            ForEach(Array(StatsSection.allCases.enumerated()), id: \.element) { index, section in
                Button("") { model.section = section }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private struct RefreshKey: Hashable {
        var revision: Int
        var goal: Int
    }
}

// MARK: - Shared section pieces

struct SectionHeader: View {
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            if let subtitle {
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SummaryCards: View {
    var summary: PeriodSummary
    var previous: PeriodSummary?
    var previousLabel: String
    var columns = 4

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.m), count: columns),
                  spacing: Spacing.m) {
            StatCard(title: "Focus time", value: Fmt.duration(summary.focusSeconds), systemImage: "clock",
                     delta: previous.flatMap { Comparison.time(summary.focusSeconds, $0.focusSeconds, label: previousLabel) })
            StatCard(title: "Score", value: "\(summary.score)", systemImage: "gauge.with.dots.needle.67percent",
                     delta: previous.flatMap { Comparison.points(summary.score, $0.score, label: previousLabel) })
            StatCard(title: "Avg rating", value: Fmt.rating(summary.averageRating), systemImage: "star", delta: nil)
            StatCard(title: "Slips", value: "\(summary.slips)", systemImage: "arrow.uturn.right",
                     delta: previous.flatMap { Comparison.slips(summary.slips, $0.slips, label: previousLabel) })
        }
    }
}

extension HistoryStore {
    /// Name + color for chart legends, including "No subject".
    func legend(for id: UUID?) -> (name: String, color: Color) {
        guard let subject = subject(id) else { return ("No subject", .gray) }
        return (subject.name, subject.color.color)
    }
}
