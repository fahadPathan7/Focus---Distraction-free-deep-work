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

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            SectionHeader(title: "How the score is calculated", subtitle: "Click a row to see the calculation")
            VStack(spacing: 0) {
                part(.time, "Focus duration", "\(Fmt.duration(breakdown.focusSeconds)) · full points at 5h",
                     breakdown.timePoints, of: 50) { timeDetail }
                Divider()
                part(.deep, "Deep focus", "\(number(breakdown.deepPoints * 5, 1))% credit across uninterrupted stretches",
                     breakdown.deepPoints, of: 20) { deepDetail }
                Divider()
                part(.rating, "Rating", "\(number(breakdown.averageRating)) out of 5, weighted by minutes",
                     breakdown.ratingPoints, of: 15) { ratingDetail }
                Divider()
                part(.distraction, "Distraction-free", slipText,
                     breakdown.distractionPoints, of: 10) { distractionDetail }
                Divider()
                part(.completion, "Completion", "\(Fmt.duration(breakdown.focusSeconds)) of \(Fmt.duration(breakdown.plannedSeconds)) planned",
                     breakdown.completionPoints, of: 5) {
                    note("All saved sessions count, including early stops and extensions.")
                    formula("5 × \(minutes(breakdown.focusSeconds)) ÷ \(minutes(breakdown.plannedSeconds)), capped at 5 ≈ \(number(breakdown.completionPoints))")
                }
                Divider()
                toggleRow(.multiplier) {
                    Text("Quality multiplier").frame(width: 130, alignment: .leading)
                    Text("Full quality credit at 2h").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(number(100 * breakdown.multiplier, 1))%").monospacedDigit()
                }
                if expanded.contains(.multiplier) {
                    detailBox {
                        note("The four quality rows show points before scaling. Duration points always count in full.")
                        formula("\(minutes(breakdown.focusSeconds)) min ÷ 120 min, capped at 100% ≈ \(number(100 * breakdown.multiplier))%")
                    }
                }
                Divider()
                totalRow
            }
            .card()
        }
    }

    // MARK: Rows

    private func part(_ part: Part, _ title: String, _ summary: String, _ points: Double, of maximum: Int,
                      @ViewBuilder detail: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            toggleRow(part) {
                Text(title).frame(width: 130, alignment: .leading)
                Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                ProgressView(value: min(1, max(0, points / Double(maximum))))
                    .frame(width: 90)
                    .accessibilityHidden(true)
                Text("\(number(points, 1)) / \(maximum)")
                    .font(.callout.monospacedDigit())
                    .frame(width: 70, alignment: .trailing)
            }
            if expanded.contains(part) {
                detailBox(detail)
            }
        }
    }

    private var totalRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            toggleRow(.total) {
                Text("Score").fontWeight(.semibold)
                Spacer()
                Text("\(breakdown.total) / 100").fontWeight(.semibold).monospacedDigit()
            }
            if expanded.contains(.total) {
                detailBox { totalDetail }
            }
        }
    }

    private func toggleRow(_ part: Part, @ViewBuilder content: () -> some View) -> some View {
        let isOpen = expanded.contains(part)
        return Button {
            withAnimation(Motion.standard) { expanded.formSymmetricDifference([part]) }
        } label: {
            HStack(spacing: Spacing.m) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 12)
                    .accessibilityHidden(true)
                content()
            }
            .padding(.vertical, Spacing.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .accessibilityHint(isOpen ? "Hides the calculation" : "Shows the calculation")
    }

    private func detailBox(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) { content() }
            .font(.callout.monospacedDigit())
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.bottom, Spacing.s)
    }

    // MARK: Calculations

    @ViewBuilder private var timeDetail: some View {
        note("Each hour adds fewer points. Every minute earns a proportional share, independent of your daily target.")
        formula("1h → 14    2h → 26    3h → 36    4h → 44    5h → 50")
        formula("\(minutes(breakdown.focusSeconds)) min ≈ \(number(breakdown.timePoints)) points")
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
                    Text(number(row.weighted, 1))
                }
            }
            GridRow {
                Text("Total")
                Text(minutes(breakdown.focusSeconds))
                Text("")
                Text(number(weighted, 1))
            }
            .fontWeight(.semibold)
        }
        formula("Average rating: \(number(weighted, 1)) ÷ \(minutes(breakdown.focusSeconds)) = \(number(breakdown.averageRating))")
        formula("15 × (\(number(breakdown.averageRating)) − 1) ÷ 4 ≈ \(number(breakdown.ratingPoints, 1))")
    }

    @ViewBuilder private var deepDetail: some View {
        note("A pause of one minute or more starts a new stretch. Points rise between these levels. Each focused minute carries the value of its stretch.")
        formula("5m → 2    10m → 5    15m → 8    20m → 11    25m → 14")
        formula("30m → 16    40m → 19    45m or longer → 20")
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
        formula("\(number(breakdown.deepPoints * breakdown.focusSeconds / 60)) ÷ \(minutes(breakdown.focusSeconds)) ≈ \(number(breakdown.deepPoints))")
    }

    @ViewBuilder private var distractionDetail: some View {
        note("Only Continue anyway counts as a slip. The penalty depends on slips per focused hour.")
        formula("10 ÷ (1 + \(number(breakdown.slipRate))) ≈ \(number(breakdown.distractionPoints))")
    }

    @ViewBuilder private var totalDetail: some View {
        note("Duration + quality × multiplier. Only the final score is rounded.")
        let parts = [breakdown.deepPoints, breakdown.ratingPoints, breakdown.distractionPoints, breakdown.completionPoints]
        formula("Quality ≈ " + parts.map { number($0) }.joined(separator: " + "))
        formula("\(number(breakdown.timePoints)) + \(number(breakdown.quality)) × \(number(breakdown.multiplier * 100))% ≈ \(breakdown.total)")
    }

    // MARK: Pieces

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func formula(_ text: String) -> some View {
        Text(text).textSelection(.enabled)
    }

    private func table(_ headers: [String], @ViewBuilder rows: () -> some View) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: Spacing.xl, verticalSpacing: 4) {
            GridRow {
                ForEach(Array(headers.enumerated()), id: \.offset) { index, header in
                    Text(header)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(index == 0 ? .leading : .trailing)
                }
            }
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
