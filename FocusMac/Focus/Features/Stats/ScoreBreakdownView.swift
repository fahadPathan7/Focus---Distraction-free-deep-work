import SwiftUI

/// Shows where each point of the day's score came from. Each row opens to show its calculation.
struct ScoreBreakdownView: View {
    enum Part: CaseIterable { case time, rating, deep, distraction, completion, multiplier, total }

    var breakdown: Scoring.DayBreakdown
    /// The day's sessions, in the order the list above shows them.
    var sessions: [SessionSnapshot]
    @State private var expanded: Set<Part>

    init(breakdown: Scoring.DayBreakdown, sessions: [SessionSnapshot], expanded: Set<Part> = []) {
        self.breakdown = breakdown
        self.sessions = sessions
        _expanded = State(initialValue: expanded)
    }

    private static let timeColor = Color.focusTint
    private static let deepColor = Color.indigo
    private static let ratingColor = Color.orange
    private static let distractionColor = Color.green
    private static let completionColor = Color.teal
    private static let multiplierColor = Color.purple

    private var allExpanded: Bool { expanded.count == Part.allCases.count }
    private var scaledQuality: Double { breakdown.quality * breakdown.multiplier }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: "How the score is calculated", subtitle: "Click any row to see the math")
                Button(allExpanded ? "Collapse all" : "Expand all") {
                    withAnimation(Motion.standard) {
                        expanded = allExpanded ? [] : Set(Part.allCases)
                    }
                }
                .buttonStyle(.plain)
                .font(.callout.weight(.medium))
                .foregroundStyle(Color.focusTint)
                .handCursor()
            }

            VStack(spacing: 0) {
                scoreOverview
                    .padding(.bottom, Spacing.m)

                Divider()

                // Group 1: Duration (50 pts, unscaled)
                groupHeader(
                    title: "Duration",
                    detail: "Always counts in full",
                    value: "\(number(breakdown.timePoints, 1)) / 50"
                )
                partRow(
                    .time,
                    title: "Focus duration",
                    summary: "\(Fmt.duration(breakdown.focusSeconds)) · full points at 5h",
                    icon: "clock.fill",
                    color: Self.timeColor,
                    points: breakdown.timePoints,
                    of: 50
                ) { timeDetail }

                Divider().padding(.top, Spacing.xs)

                // Group 2: Quality (50 pts, scaled by multiplier)
                groupHeader(
                    title: "Quality",
                    detail: breakdown.multiplier < 1
                        ? "Scaled by \(number(100 * breakdown.multiplier, 1))% multiplier"
                        : "Full 100% quality credit unlocked",
                    value: breakdown.multiplier < 1
                        ? "\(number(breakdown.quality, 1)) × \(number(100 * breakdown.multiplier, 1))% = \(number(scaledQuality, 1)) / 50"
                        : "\(number(breakdown.quality, 1)) / 50"
                )

                partRow(
                    .deep,
                    title: "Deep focus",
                    summary: "\(number(breakdown.deepPoints * 5, 1))% credit across uninterrupted stretches",
                    icon: "timer",
                    color: Self.deepColor,
                    points: breakdown.deepPoints,
                    of: 20
                ) { deepDetail }
                rowDivider
                partRow(
                    .rating,
                    title: "Rating",
                    summary: "\(number(breakdown.averageRating)) out of 5, weighted by minutes",
                    icon: "star.fill",
                    color: Self.ratingColor,
                    points: breakdown.ratingPoints,
                    of: 15
                ) { ratingDetail }
                rowDivider
                partRow(
                    .distraction,
                    title: "Distraction-free",
                    summary: slipText,
                    icon: "checkmark.shield.fill",
                    color: Self.distractionColor,
                    points: breakdown.distractionPoints,
                    of: 10
                ) { distractionDetail }
                rowDivider
                partRow(
                    .completion,
                    title: "Completion",
                    summary: "\(Fmt.duration(breakdown.focusSeconds)) of \(Fmt.duration(breakdown.plannedSeconds)) planned",
                    icon: "checkmark.circle.fill",
                    color: Self.completionColor,
                    points: breakdown.completionPoints,
                    of: 5
                ) {
                    note("All saved sessions count, including early stops and extensions.")
                    formulaBox("5 × \(minutes(breakdown.focusSeconds)) ÷ \(minutes(breakdown.plannedSeconds)), capped at 5 ≈ \(number(breakdown.completionPoints))")
                }
                rowDivider
                multiplierRow

                Divider().padding(.top, Spacing.xs)

                totalRow
            }
            .card()
        }
    }

    // MARK: Overview header

    private var scoreOverview: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .center, spacing: Spacing.m) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                    Text(Fmt.score(breakdown.total))
                        .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                    Text("/ 100")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: Spacing.s)

                HStack(spacing: Spacing.xs) {
                    equationPill(label: "Duration", value: number(breakdown.timePoints, 1), color: Self.timeColor)
                    Text("+").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    equationPill(
                        label: "Quality",
                        value: breakdown.multiplier < 1
                            ? "\(number(breakdown.quality, 1)) × \(number(100 * breakdown.multiplier, 1))%"
                            : number(breakdown.quality, 1),
                        color: Self.deepColor
                    )
                    Text("=").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(Fmt.score(breakdown.total))
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, Spacing.s)
                        .padding(.vertical, Spacing.xs)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                }
            }

            // Stacked 0–100 composition bar
            VStack(alignment: .leading, spacing: Spacing.xs) {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let segments: [(Double, Color)] = [
                        (breakdown.timePoints, Self.timeColor),
                        (breakdown.deepPoints * breakdown.multiplier, Self.deepColor),
                        (breakdown.ratingPoints * breakdown.multiplier, Self.ratingColor),
                        (breakdown.distractionPoints * breakdown.multiplier, Self.distractionColor),
                        (breakdown.completionPoints * breakdown.multiplier, Self.completionColor)
                    ].filter { $0.0 / 100 > 0.002 }
                    let gap: CGFloat = 1.5
                    let available = max(0, width - CGFloat(max(0, segments.count - 1)) * gap)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.07))
                        HStack(spacing: gap) {
                            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                                let fraction = min(1, max(0, segment.0 / 100))
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(segment.1)
                                    .frame(width: max(3, available * fraction))
                            }
                        }
                        .clipShape(Capsule())

                        // 50-point midpoint marker
                        Rectangle()
                            .fill(Color.primary.opacity(0.18))
                            .frame(width: 1, height: 14)
                            .offset(x: width * 0.5 - 0.5)
                    }
                }
                .frame(height: 10)
                .accessibilityHidden(true)

                ZStack {
                    HStack {
                        Text("0")
                        Spacer()
                        Text("100")
                    }
                    Text("50")
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
            }
        }
    }

    private func equationPill(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).foregroundStyle(.secondary)
            Text(value).fontWeight(.medium).monospacedDigit()
        }
        .font(.caption)
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
    }

    private func groupHeader(title: String, detail: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("· \(detail)")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer()
            Text(value)
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.top, Spacing.m)
        .padding(.bottom, Spacing.xs)
    }

    private var rowDivider: some View {
        Divider().padding(.leading, 46)
    }

    // MARK: Rows

    private func partRow(
        _ part: Part,
        title: String,
        summary: String,
        icon: String,
        color: Color,
        points: Double,
        of maximum: Int,
        @ViewBuilder detail: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BreakdownToggleRow(isOpen: expanded.contains(part)) {
                toggle(part)
            } content: {
                iconBadge(icon, color: color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.callout.weight(.medium))
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: Spacing.m)
                MetricBar(fraction: points / Double(maximum), color: color)
                    .frame(width: 96)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(number(points, 1))
                        .font(.callout.weight(.medium).monospacedDigit())
                    Text("/ \(maximum)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(width: 72, alignment: .trailing)
            }
            if expanded.contains(part) {
                detailBox(accent: color, detail)
            }
        }
    }

    private var multiplierRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            BreakdownToggleRow(isOpen: expanded.contains(.multiplier)) {
                toggle(.multiplier)
            } content: {
                iconBadge("percent", color: Self.multiplierColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Quality multiplier").font(.callout.weight(.medium))
                    Text(breakdown.multiplier < 1
                         ? "Scales the four quality rows · full credit at 2h"
                         : "Full quality credit reached (2h+ focused)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: Spacing.m)
                MetricBar(fraction: breakdown.multiplier, color: Self.multiplierColor)
                    .frame(width: 96)
                Text("× \(number(100 * breakdown.multiplier, 1))%")
                    .font(.callout.weight(.medium).monospacedDigit())
                    .foregroundStyle(breakdown.multiplier < 1 ? Self.multiplierColor : Color.primary)
                    .frame(width: 72, alignment: .trailing)
            }
            if expanded.contains(.multiplier) {
                detailBox(accent: Self.multiplierColor) {
                    note("The four quality rows show raw points before scaling. Duration points always count in full.")
                    formulaBox("\(minutes(breakdown.focusSeconds)) min ÷ 120 min, capped at 100% ≈ \(number(100 * breakdown.multiplier))%")
                }
            }
        }
    }

    private var totalRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            BreakdownToggleRow(isOpen: expanded.contains(.total)) {
                toggle(.total)
            } content: {
                iconBadge("equal", color: Color.focusTint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total score").font(.callout.weight(.semibold))
                    Text("Duration + quality × multiplier")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: Spacing.m)
                Text("\(number(breakdown.timePoints, 1)) + \(number(breakdown.quality, 1)) × \(number(100 * breakdown.multiplier, 1))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(Fmt.score(breakdown.total))
                        .font(.callout.weight(.semibold).monospacedDigit())
                    Text("/ 100")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(width: 84, alignment: .trailing)
            }
            if expanded.contains(.total) {
                detailBox(accent: Color.focusTint) { totalDetail }
            }
        }
        .padding(.top, Spacing.xs)
    }

    private func iconBadge(_ systemImage: String, color: Color) -> some View {
        Image(systemName: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: 24, height: 24)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            .accessibilityHidden(true)
    }

    private func toggle(_ part: Part) {
        withAnimation(Motion.standard) { expanded.formSymmetricDifference([part]) }
    }

    private func detailBox(accent: Color, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) { content() }
            .font(.callout.monospacedDigit())
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(accent.opacity(0.18), lineWidth: 1)
            )
            .padding(.leading, 22)
            .padding(.bottom, Spacing.s)
    }

    // MARK: Calculations

    @ViewBuilder private var timeDetail: some View {
        note("Each hour adds fewer points. Every minute earns a proportional share, independent of your daily target.")
        let focusMinutes = breakdown.focusSeconds / 60
        milestoneStrip(
            items: [
                ("1h", "14 pts", focusMinutes >= 60),
                ("2h", "26 pts", focusMinutes >= 120),
                ("3h", "36 pts", focusMinutes >= 180),
                ("4h", "44 pts", focusMinutes >= 240),
                ("5h", "50 pts", focusMinutes >= 300)
            ],
            color: Self.timeColor
        )
        formulaBox("\(minutes(breakdown.focusSeconds)) min ≈ \(number(breakdown.timePoints)) points")
    }

    @ViewBuilder private var ratingDetail: some View {
        let rows = sessions.map { session in
            let rating = session.rating.map(Double.init) ?? Scoring.neutralRating
            return (session: session, rating: rating, weighted: session.focusedSeconds / 60 * rating)
        }
        let weighted = rows.map(\.weighted).reduce(0, +)

        note("Each rating is multiplied by the session's minutes, so a long session counts more.")
        table(["Session", "Minutes", "Rating", "Minutes × rating"]) {
            ForEach(rows, id: \.session.id) { row in
                GridRow {
                    Text(time(row.session))
                    Text(minutes(row.session.focusedSeconds))
                    Text(row.session.rating.map(String.init) ?? "3 (not rated)")
                        .foregroundStyle(row.session.rating == nil ? .secondary : .primary)
                    Text(number(row.weighted, 1))
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            GridRow {
                Text("Total")
                Text(minutes(breakdown.focusSeconds))
                Text("")
                Text(number(weighted, 1))
            }
            .fontWeight(.semibold)
        }
        formulaBox([
            "Average rating: \(number(weighted, 1)) ÷ \(minutes(breakdown.focusSeconds)) = \(number(breakdown.averageRating))",
            "15 × (\(number(breakdown.averageRating)) − 1) ÷ 4 ≈ \(number(breakdown.ratingPoints, 1))"
        ])
    }

    @ViewBuilder private var deepDetail: some View {
        note("A pause of one minute or more starts a new stretch. Points rise smoothly between these levels, and each focused minute carries the value of its stretch.")
        let longestMinutes = (sessions.flatMap(\.stretches).max() ?? 0) / 60
        milestoneStrip(
            items: [
                ("5m", "2", longestMinutes >= 5),
                ("10m", "5", longestMinutes >= 10),
                ("15m", "8", longestMinutes >= 15),
                ("20m", "11", longestMinutes >= 20),
                ("25m", "14", longestMinutes >= 25),
                ("30m", "16", longestMinutes >= 30),
                ("40m", "19", longestMinutes >= 40),
                ("45m+", "20", longestMinutes >= 45)
            ],
            color: Self.deepColor
        )
        table(["Session", "Stretch (min)", "Points", "Minutes × points"]) {
            ForEach(sessions) { session in
                ForEach(Array(session.stretches.enumerated()), id: \.offset) { _, seconds in
                    let points = Scoring.stretchPoints(seconds)
                    GridRow {
                        Text(time(session))
                        Text(minutes(seconds))
                        Text(number(points))
                        Text(number(points * seconds / 60))
                    }
                }
            }
        }
        formulaBox("\(number(breakdown.deepPoints * breakdown.focusSeconds / 60)) ÷ \(minutes(breakdown.focusSeconds)) ≈ \(number(breakdown.deepPoints))")
    }

    @ViewBuilder private var distractionDetail: some View {
        note("Only \"Continue anyway\" counts as a slip. The penalty depends on slips per focused hour.")
        formulaBox("10 ÷ (1 + \(number(breakdown.slipRate))) ≈ \(number(breakdown.distractionPoints))")
    }

    @ViewBuilder private var totalDetail: some View {
        note("Duration + quality × multiplier, rounded to 2 decimal places.")
        let parts = [breakdown.deepPoints, breakdown.ratingPoints, breakdown.distractionPoints, breakdown.completionPoints]
        formulaBox([
            "Quality ≈ " + parts.map { number($0) }.joined(separator: " + ") + " = \(number(breakdown.quality))",
            "\(number(breakdown.timePoints)) + \(number(breakdown.quality)) × \(number(breakdown.multiplier * 100))% ≈ \(Fmt.score(breakdown.total))"
        ])
    }

    // MARK: Pieces

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func milestoneStrip(items: [(label: String, points: String, reached: Bool)], color: Color) -> some View {
        HStack(spacing: Spacing.xs) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                VStack(spacing: 2) {
                    Text(item.label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(item.reached ? color : .secondary)
                    Text(item.points)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(item.reached ? .primary : .secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    (item.reached ? color.opacity(0.12) : Color.primary.opacity(0.04)),
                    in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                )
            }
        }
    }

    private func formulaBox(_ line: String) -> some View {
        formulaBox([line])
    }

    private func formulaBox(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line).textSelection(.enabled)
            }
        }
        .font(.callout.monospacedDigit())
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
    }

    private func table(_ headers: [String], @ViewBuilder rows: () -> some View) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: Spacing.xl, verticalSpacing: 6) {
            GridRow {
                ForEach(Array(headers.enumerated()), id: \.offset) { index, header in
                    Text(header)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(index == 0 ? .leading : .trailing)
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            rows()
        }
    }

    private var slipText: String {
        breakdown.slips == 0 ? "No slips" : "\(breakdown.slips) total · \(number(breakdown.slipRate)) per focused hour"
    }

    private func time(_ session: SessionSnapshot) -> String {
        session.startedAt.formatted(date: .omitted, time: .shortened)
    }

    private func number(_ value: Double, _ decimals: Int = 2) -> String {
        value.formatted(.number.precision(.fractionLength(0...decimals)))
    }

    private func minutes(_ seconds: Double) -> String { number(seconds / 60, 1) }
}

private struct BreakdownToggleRow<Content: View>: View {
    var isOpen: Bool
    var action: () -> Void
    @ViewBuilder var content: Content

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.m) {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 10)
                    .accessibilityHidden(true)
                content
            }
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, Spacing.s)
            .background(
                Color.primary.opacity(hovered ? 0.045 : 0),
                in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .onHover { hovered = $0 }
        .accessibilityHint(isOpen ? "Hides the calculation" : "Shows the calculation")
    }
}
