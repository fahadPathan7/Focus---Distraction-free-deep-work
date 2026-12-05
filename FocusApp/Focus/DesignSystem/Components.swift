import SwiftUI

/// A circular progress ring with a soft track.
struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 6
    var tint: Color = .focusTint

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(Motion.standard, value: progress)
        }
        .padding(lineWidth / 2)
        .accessibilityElement()
        .accessibilityValue("\(Int((min(max(progress, 0), 1) * 100).rounded())) percent")
    }
}

struct SubjectDot: View {
    var color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// A rounded "card" surface used across the Stats window.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Spacing.l)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
            )
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }

    /// Pointing-hand cursor on hover, for anything clickable.
    func handCursor() -> some View { pointerStyle(.link) }
}

/// A small headline + value + optional delta.
struct StatCard: View {
    var title: String
    var value: String
    var systemImage: String
    var delta: Delta?

    struct Delta {
        var text: String
        var isPositive: Bool
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label(title, systemImage: systemImage)
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.statValue)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let delta {
                Text(delta.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .help(delta.text)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(delta.isPositive ? Color.green : Color.secondary)
            } else {
                Text(" ").font(.caption).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// Wraps children onto new lines, like text.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.indices.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

/// A small pill showing the current state ("Focus", "Paused", "Break").
struct StatePill: View {
    var text: String
    var tint: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

/// Minutes stepper: ▲ adds 1 minute, ▼ removes 1, kept within `range`.
struct MinutesField: View {
    @Binding var minutes: Int
    var range: ClosedRange<Int> = Preferences.sessionRange

    var body: some View {
        HStack(spacing: 6) {
            Text("\(minutes) min")
                .monospacedDigit()
                .contentTransition(.numericText())
            Stepper("Minutes", value: $minutes.snapping(in: range), in: range, step: Preferences.lengthStep)
                .labelsHidden()
                .handCursor()
        }
        .help("\(range.lowerBound)–\(range.upperBound) minutes")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Session length")
        .accessibilityValue("\(minutes) minutes")
    }
}

extension Binding where Value == Int {
    /// For steppers: each press moves to the next multiple of 5 (47 → 50 → 55), within `range`.
    func snapping(in range: ClosedRange<Int>) -> Binding<Int> {
        Binding(get: { wrappedValue }, set: { new in
            let old = wrappedValue
            wrappedValue = Preferences.stepped(old, by: new - old, in: range)
        })
    }
}

/// "Today's target" with −/+ in 30-minute steps. Changes today only.
struct TodayTargetStepper: View {
    @Environment(Preferences.self) private var prefs

    var body: some View {
        Stepper("Today's target",
                value: Binding(get: { prefs.targetMinutes() }, set: { prefs.setTodayTarget($0) }),
                in: GoalHistory.range, step: GoalHistory.step)
            .labelsHidden()
            .controlSize(.small)
            .handCursor()
            .help("Change today's target only (weekly defaults are in Settings)")
            .accessibilityValue(Fmt.duration(prefs.targetSeconds()))
    }
}
