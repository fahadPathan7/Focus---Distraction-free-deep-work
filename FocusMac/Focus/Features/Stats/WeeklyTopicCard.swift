import SwiftUI

struct WeeklyTopicCard: View {
    @Environment(HistoryStore.self) private var store
    @Environment(AppRouter.self) private var router
    let targets: [UUID: Double]
    let actual: [UUID?: Double]
    let canEdit: Bool

    var body: some View {
        let ids = Set(actual.keys).union(targets.keys.map(Optional.some)).sorted {
            let a = $0.flatMap { targets[$0] } ?? 0, b = $1.flatMap { targets[$0] } ?? 0
            return a == b ? store.legend(for: $0).name < store.legend(for: $1).name : a > b
        }
        let earned = targets.reduce(0.0) { $0 + min($1.value, actual[$1.key] ?? 0) }
        let total = targets.values.reduce(0,+)
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack {
                SectionHeader(title: "Weekly topic progress",
                              subtitle: "\(Fmt.duration(earned)) of \(Fmt.duration(total)) toward targets · \(Fmt.duration(actual.values.reduce(0,+))) total focus")
                if canEdit {
                    Button("Edit targets…") { router.openSettings(.subjects) }
                        .controlSize(.small).handCursor()
                }
            }
            ForEach(ids, id: \.self) { id in
                let topic = store.legend(for: id)
                let seconds = actual[id] ?? 0
                let goal = id.flatMap { targets[$0] }
                HStack(spacing: Spacing.m) {
                    SubjectDot(color: topic.color)
                    Text(topic.name).lineLimit(1).frame(width: 158, alignment: .leading).help(topic.name)
                    if let goal {
                        MetricBar(fraction: seconds / goal, color: topic.color)
                    } else {
                        Text("No target").foregroundStyle(.secondary).font(.caption)
                        Spacer()
                    }
                    if let goal, seconds >= goal {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Met")
                    }
                    Text(Fmt.duration(seconds) + (goal.map { " / " + Fmt.duration($0) } ?? ""))
                        .monospacedDigit().frame(width: 155, alignment: .trailing)
                }
            }
        }.card()
    }
}
