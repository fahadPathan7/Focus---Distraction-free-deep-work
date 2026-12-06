import SwiftUI

/// One day's goals. Today's can be ticked; earlier days are final. Used by the menu and the Goals tab.
struct GoalChecklist: View {
    @Environment(Preferences.self) private var prefs
    var day: Date

    var body: some View {
        let list = prefs.habitBook.habits(on: day)
        let isOpen = Calendar.current.isDate(day, inSameDayAs: StudyDay.today)
        VStack(alignment: .leading, spacing: 2) {
            ForEach(list) { habit in
                GoalRow(name: prefs.habitBook.name(of: habit, on: day),
                        isOpen: isOpen,
                        isDone: prefs.habitBook.isDone(habit, on: day)) {
                    prefs.habitBook.toggle(habit.id, on: day)
                }
            }
        }
    }
}

private struct GoalRow: View {
    var name: String
    var isOpen: Bool
    var isDone: Bool
    var toggle: () -> Void

    @State private var hovered = false
    /// A ticked goal was clicked once; a second click unticks it.
    @State private var confirmingUntick = false

    var body: some View {
        if !isOpen {
            row.help("This day is closed")
        } else {
            Button(action: click) { row }
                .help(isDone ? "Click twice to untick" : "Click to tick")
                // The question goes away if the second click doesn't come.
                .task(id: confirmingUntick) {
                    guard confirmingUntick else { return }
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { confirmingUntick = false }
                }
                .buttonStyle(.plain)
                .handCursor()
                .onHover { hovered = $0 }
                .accessibilityAddTraits(isDone ? .isSelected : [])
        }
    }

    private func click() {
        if isDone && !confirmingUntick {
            confirmingUntick = true
        } else {
            confirmingUntick = false
            toggle()
        }
    }

    private var row: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isDone ? Color.targetMet : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            Text(name)
                .foregroundStyle(isDone ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: Spacing.s)
            if confirmingUntick {
                Text("Click again to untick")
                    .font(.caption)
                    .foregroundStyle(Color.warningTint)
                    .fixedSize()
            }
        }
        .font(.callout)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(hovered ? 0.07 : 0),
                    in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// "Daily goals 50%" in the menu, with today's checklist under it. Can be folded away.
struct DailyGoalsSection: View {
    @Environment(Preferences.self) private var prefs

    var body: some View {
        TimelineView(.everyMinute) { context in
            // Goals close at 4 AM, like the study day.
            let today = StudyDay.of(context.date)
            let progress = prefs.habitBook.progress(on: today)
            if progress.total > 0 {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    header(done: progress.done, total: progress.total)
                    if prefs.goalsExpanded {
                        GoalChecklist(day: today)
                    }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.m)
            }
        }
    }

    private func header(done: Int, total: Int) -> some View {
        Button {
            withAnimation(Motion.quick) { prefs.goalsExpanded.toggle() }
        } label: {
            HStack(spacing: Spacing.s) {
                Text("Daily goals")
                    .font(.caption.weight(.medium))
                    .textCase(.uppercase)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(prefs.goalsExpanded ? 90 : 0))
                Spacer()
                Text("\(HabitBook.percent(done: done, total: total))%")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(done == total ? Color.targetMet : Color.secondary)
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .help(prefs.goalsExpanded ? "Hide the list" : "Show the list")
    }
}
