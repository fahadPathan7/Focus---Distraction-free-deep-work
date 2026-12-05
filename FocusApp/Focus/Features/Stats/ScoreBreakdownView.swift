import SwiftUI

/// Shows where each point of the day's score came from. Each row opens to show its calculation.
struct ScoreBreakdownView: View {
    enum Part: CaseIterable { case time, rating, deep, distraction, total }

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
                part(.time, "Focus time", "\(Fmt.duration(breakdown.focusSeconds)) of 4h for full points",
                     breakdown.timePoints, of: 40) { timeDetail }
                Divider()
                part(.rating, "Rating",
                     "\(number(breakdown.averageRating)) out of 5, longer sessions count more",
                     breakdown.ratingPoints, of: 30) { ratingDetail }
                Divider()
                part(.deep, "Deep focus",
                     "Typical unbroken stretch \(Fmt.duration(breakdown.deepSeconds)), full points at 45m",
                     breakdown.deepPoints, of: 20) { deepDetail }
                Divider()
                part(.distraction, "Distraction-free", slipText,
                     breakdown.distractionPoints, of: 10) { distractionDetail }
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
        note("Studying 4 hours in a day earns all 40 points. Less earns the same share of them.")
        formula("40 × \(minutes(breakdown.focusSeconds)) min ÷ \(minutes(Scoring.fullDaySeconds)) min = \(number(breakdown.timePoints, 1))")
        if breakdown.focusSeconds > Scoring.fullDaySeconds {
            note("You passed 4 hours, so this stays at 40.")
        }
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
        formula("30 × \(number(breakdown.averageRating)) ÷ 5 = \(number(breakdown.ratingPoints, 1))")
    }

    private struct Stretch: Identifiable {
        let id: Int
        let label: String
        let seconds: Double
        var counted: Double { min(seconds, Scoring.deepSessionSeconds) }
        var weighted: Double { counted / 60 * (seconds / 60) }
    }

    private var stretches: [Stretch] {
        let all = sessions.flatMap { session in
            let pieces = session.stretches
            return pieces.enumerated().map { index, seconds in
                (pieces.count > 1 ? "\(time(session)), part \(index + 1)" : time(session), seconds)
            }
        }
        return all.enumerated().map { Stretch(id: $0.offset, label: $0.element.0, seconds: $0.element.1) }
    }

    @ViewBuilder private var deepDetail: some View {
        let rows = stretches
        let weighted = rows.map(\.weighted).reduce(0, +)

        note("A pause of a minute or more splits a session into parts. Each part counts up to 45 minutes, and longer parts weigh more.")
        table(["Unbroken stretch", "Minutes", "Counted (max 45)", "Counted × minutes"]) {
            ForEach(rows) { row in
                GridRow {
                    Text(row.label)
                    Text(minutes(row.seconds))
                    Text(minutes(row.counted))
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
        formula("Typical stretch: \(number(weighted, 1)) ÷ \(minutes(breakdown.focusSeconds)) = \(minutes(breakdown.deepSeconds)) min")
        formula("20 × \(minutes(breakdown.deepSeconds)) ÷ 45 = \(number(breakdown.deepPoints, 1))")
    }

    @ViewBuilder private var distractionDetail: some View {
        note("A slip is choosing to continue to a distracting app or site. You start with 10 points and lose 1 per slip. Past 10 slips, each extra one takes 3 points off the score.")
        if breakdown.slips <= Scoring.freeSlips {
            formula("10 − \(breakdown.slips) = \(number(breakdown.distractionPoints, 1))")
        } else {
            formula("−3 × (\(breakdown.slips) − 10) = \(number(breakdown.distractionPoints, 1))")
        }
    }

    @ViewBuilder private var totalDetail: some View {
        let parts = [breakdown.timePoints, breakdown.ratingPoints, breakdown.deepPoints]
        let sum = parts.reduce(0, +) + breakdown.distractionPoints
        let distraction = breakdown.distractionPoints
        formula(parts.map { number($0, 1) }.joined(separator: " + ")
            + (distraction < 0 ? " − " : " + ") + number(abs(distraction), 1)
            + " = \(number(sum, 1))")
        note("Rounded to a whole number and kept between 0 and 100: \(breakdown.total).")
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
        switch breakdown.slips {
        case 0: "No slips"
        case 1...10: "\(breakdown.slips) slip\(breakdown.slips == 1 ? "" : "s"), minus 1 point each"
        default: "\(breakdown.slips) slips: each one over 10 costs 3 points"
        }
    }

    private func time(_ session: SessionSnapshot) -> String {
        session.startedAt.formatted(date: .omitted, time: .shortened)
    }

    private func number(_ value: Double, _ decimals: Int = 2) -> String {
        value.formatted(.number.precision(.fractionLength(0...decimals)))
    }

    private func minutes(_ seconds: Double) -> String { number(seconds / 60, 1) }
}
