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
            // Own rows rather than a List, so the whole highlighted row is clickable with a hand cursor.
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(StatsSection.allCases) { section in
                        SidebarRow(section: section, isSelected: model.section == section) {
                            model.section = section
                        }
                    }
                }
                .padding(.horizontal, 10)
            }
            .navigationSplitViewColumnWidth(190)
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
        .task(id: RefreshKey(revision: store.revision, targets: prefs.goalHistory)) {
            await model.refresh(snapshots: store.snapshots, goalSeconds: prefs.targetSeconds(),
                                goalHistory: prefs.goalHistory)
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
        if !model.showsNavigation {
            // An invisible item keeps the title bar the same height on every section,
            // so the window's close / minimise buttons never jump.
            ToolbarItem(placement: .primaryAction) {
                Color.clear.frame(width: 1, height: 28).accessibilityHidden(true)
            }
            .sharedBackgroundVisibility(.hidden)
        }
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
        var targets: GoalHistory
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

private struct SidebarRow: View {
    var section: StatsSection
    var isSelected: Bool
    var action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.s) {
                Image(systemName: section.systemImage)
                    .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                    .frame(width: 20)
                Text(section.title)
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.s)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(isSelected ? Color.accentColor : Color.primary.opacity(hovered ? 0.07 : 0),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .onHover { hovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SummaryCards: View {
    var summary: PeriodSummary
    var previous: PeriodSummary?
    var previousLabel: String
    var columns = 4
    var showsTargets = false
    /// Today only: pause count and longest unbroken stretch.
    var pauses: Int?
    var longestStretch: Double?

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.m), count: columns),
                  spacing: Spacing.m) {
            StatCard(title: "Focus time", value: Fmt.duration(summary.focusSeconds), systemImage: "clock",
                     delta: previous.flatMap { Comparison.time(summary.focusSeconds, $0.focusSeconds, label: previousLabel) })
            if showsTargets {
                StatCard(title: "Targets met", value: "\(summary.targetsMet) of \(summary.countedDays)",
                         systemImage: "target", delta: nil)
            }
            StatCard(title: "Score", value: "\(summary.score)", systemImage: "gauge.with.dots.needle.67percent",
                     delta: previous.flatMap { Comparison.points(summary.score, $0.score, label: previousLabel) })
            StatCard(title: "Avg rating", value: Fmt.rating(summary.averageRating), systemImage: "star", delta: nil)
            StatCard(title: "Slips", value: "\(summary.slips)", systemImage: "arrow.uturn.right",
                     delta: previous.flatMap { Comparison.slips(summary.slips, $0.slips, label: previousLabel) })
            if let pauses {
                StatCard(title: "Pauses", value: "\(pauses)", systemImage: "pause.circle",
                         delta: .init(text: "1 minute or longer", isPositive: false))
            }
            if let longestStretch {
                StatCard(title: "Longest stretch", value: Fmt.duration(longestStretch), systemImage: "timer",
                         delta: .init(text: "Without a pause", isPositive: false))
            }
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
