import SwiftUI

/// One day's goals: the standing ones, then any added for that day only. Today's can be ticked; earlier days are
/// final. Used by the menu and the Goals tab.
struct GoalChecklist: View {
    @Environment(Preferences.self) private var prefs
    @Environment(HistoryStore.self) private var store
    @Environment(SessionEngine.self) private var engine
    var day: Date
    /// The current study day, so a day that has just closed stops taking ticks.
    var today = StudyDay.today
    /// More standing goals than this scroll instead of making the menu too tall. The goals for this day only stay
    /// in view below them, so one just added is never out of sight.
    var visibleStandingRows: Int?

    /// Rows have a fixed height, so the list can tell beforehand whether it needs to scroll.
    static let rowHeight: CGFloat = 26
    private static let rowSpacing: CGFloat = 2
    private static let oneOffLabelHeight: CGFloat = 20

    /// The height of this many rows, without the "Only this day" label.
    static func height(standing: Int) -> CGFloat {
        CGFloat(standing) * (rowHeight + rowSpacing) - rowSpacing
    }

    var body: some View {
        let list = prefs.habitBook.habits(on: day)
        let standing = list.filter { !$0.isOneOff }
        let oneOffs = list.filter(\.isOneOff)
        VStack(alignment: .leading, spacing: Self.rowSpacing) {
            if let visibleStandingRows, standing.count > visibleStandingRows {
                // Half a row more, so the cut-off one shows there's more above.
                ScrollView(.vertical) { rows(standing) }
                    .frame(height: Self.height(standing: visibleStandingRows) + Self.rowHeight / 2)
            } else {
                rows(standing)
            }
            if !oneOffs.isEmpty {
                Text("Only this day")
                    .font(.caption2.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .padding(.leading, Spacing.s + 4)
                    .frame(height: Self.oneOffLabelHeight - Self.rowSpacing, alignment: .bottom)
                rows(oneOffs)
            } else if standing.isEmpty {
                Text("No goals on this day.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .frame(height: Self.rowHeight, alignment: .leading)
            }
        }
    }

    private func rows(_ habits: [Habit]) -> some View {
        ForEach(habits) { habit in
            row(habit)
        }
    }

    private func row(_ habit: Habit) -> some View {
        let isOpen = Calendar.current.isDate(day, inSameDayAs: today)
        let preset = habit.focusPreset
        let canStart = preset.map { configured in
            store.activeSubjects.contains(where: { $0.id == configured.subjectID })
        } ?? false
        return GoalRow(name: prefs.habitBook.name(of: habit, on: day),
                       isOpen: isOpen,
                       isDone: prefs.habitBook.isDone(habit, on: day),
                       canRemove: isOpen && habit.isOneOff,
                       hasPreset: preset != nil,
                       canStart: canStart && engine.focusRun == nil,
                       toggle: { prefs.habitBook.toggle(habit.id, on: day) },
                       start: preset.map { preset in
                           { engine.startFocus(subjectID: preset.subjectID, minutes: preset.minutes,
                                               goalID: habit.id, preset: preset) }
                       },
                       remove: { prefs.habitBook.remove(habit.id, on: day) })
    }
}

private struct GoalRow: View {
    var name: String
    var isOpen: Bool
    var isDone: Bool
    /// A goal added today for today only: its row gets a button that takes it off the list again.
    var canRemove = false
    var hasPreset = false
    var canStart = false
    var toggle: () -> Void
    var start: (() -> Void)? = nil
    var remove: (() -> Void)? = nil

    @State private var hovered = false
    /// A ticked goal was clicked once; a second click unticks it.
    @State private var confirmingUntick = false

    var body: some View {
        if !isOpen {
            chrome(label).help("This day is closed")
        } else {
            chrome(
                HStack(spacing: Spacing.xs) {
                    tickButton
                    if !isDone, hasPreset, let start {
                        Button(action: start) {
                            Image(systemName: "play.fill")
                                .font(.caption)
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .handCursor()
                        .disabled(!canStart)
                        .help(canStart ? "Start focus for \(name)" : "Finish your current session or choose an active topic")
                        .accessibilityLabel("Start focus for \(name)")
                    }
                    if canRemove, let remove {
                        removeButton(remove)
                    }
                }
                .onHover { hovered = $0 }
            )
        }
    }

    private var tickButton: some View {
        Button(action: click) { label.contentShape(Rectangle()) }
            .help(isDone ? "Click twice to untick" : "Click to tick")
            // The question goes away if the second click doesn't come.
            .task(id: confirmingUntick) {
                guard confirmingUntick else { return }
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { confirmingUntick = false }
            }
            .buttonStyle(.plain)
            .handCursor()
            .accessibilityAddTraits(isDone ? .isSelected : [])
    }

    private func removeButton(_ remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .help("Remove from today")
        .accessibilityLabel("Remove \(name)")
    }

    private func click() {
        if isDone && !confirmingUntick {
            confirmingUntick = true
        } else {
            confirmingUntick = false
            toggle()
        }
    }

    private var label: some View {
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
    }

    /// The row's height, hover highlight and click area.
    private func chrome<V: View>(_ content: V) -> some View {
        content
            .font(.callout)
            .padding(.horizontal, 6)
            .frame(height: GoalChecklist.rowHeight)
            .background(Color.primary.opacity(hovered ? 0.07 : 0),
                        in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// "Daily goals 50%" in the menu, with today's checklist under it. Can be folded away; the + adds a goal for today
/// only.
struct DailyGoalsSection: View {
    @Environment(Preferences.self) private var prefs
    @State private var isAdding = false
    @State private var newName = ""
    @FocusState private var fieldFocused: Bool
    /// The one-time glow when the last goal is ticked.
    @State private var glow = false

    /// Standing goals shown before the list scrolls.
    private static let visibleStandingRows = 10

    var body: some View {
        TimelineView(.everyMinute) { context in
            // Goals close at 4 AM, like the study day.
            let today = StudyDay.of(context.date)
            let progress = prefs.habitBook.progress(on: today)
            if progress.total > 0 || !prefs.habitBook.standing.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    header(today: today, done: progress.done, total: progress.total)
                    if isAdding {
                        addField
                    }
                    if prefs.goalsExpanded {
                        GoalChecklist(day: today, visibleStandingRows: Self.visibleStandingRows)
                    }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.m)
            }
        }
        // The popover keeps its views when it closes: without this the field came back on the next opening,
        // with its text and the keyboard.
        .onReceive(NotificationCenter.default.publisher(for: .popoverDidClose)) { _ in cancel() }
    }

    private func header(today: Date, done: Int, total: Int) -> some View {
        let run = streak(at: today)
        return HStack(spacing: Spacing.xs) {
            Button {
                withAnimation(Motion.quick) { prefs.goalsExpanded.toggle() }
            } label: {
                HStack(spacing: Spacing.s) {
                    Text("Daily goals")
                        .font(.caption.weight(.medium))
                        .textCase(.uppercase)
                        .fixedSize()
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(prefs.goalsExpanded ? 90 : 0))
                    StreakBadge(days: run, help: "Goals: \(run) day\(run == 1 ? "" : "s") in a row with every goal done",
                                compact: true)
                    Spacer(minLength: Spacing.xs)
                    status(done: done, total: total, today: today)
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .handCursor()
            .help(prefs.goalsExpanded ? "Hide the list" : "Show the list")

            addButton
        }
    }

    /// Out of the way while the field is open, since Cancel closes it. Its tooltip would cover the Add button.
    @ViewBuilder private var addButton: some View {
        let button = Button {
            withAnimation(Motion.quick) { isAdding = true }
            fieldFocused = true
        } label: {
            Image(systemName: "plus")
                .font(.callout.weight(.medium))
                .frame(width: 24, height: 20)
                .background(Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .foregroundStyle(.secondary)
        .help("Add a goal for today only")
        .accessibilityLabel("Add a goal for today only")

        if isAdding {
            button.hidden()
        } else {
            button
        }
    }

    @ViewBuilder private func status(done: Int, total: Int, today: Date) -> some View {
        let complete = total > 0 && done == total
        HStack(spacing: Spacing.xs) {
            if complete {
                Image(systemName: "checkmark.circle.fill")
            }
            Text(total == 0 ? "No goals" : complete ? "All done" : "\(HabitBook.percent(done: done, total: total))%")
        }
        .font(.caption.weight(.medium).monospacedDigit())
        .foregroundStyle(complete ? Color.targetMet : Color.secondary)
        .fixedSize()
        .shadow(color: Color.targetMet.opacity(glow ? 0.7 : 0), radius: glow ? 8 : 0)
        .onChange(of: complete, initial: true) { _, isComplete in
            celebrateIfNeeded(isComplete, today: today)
        }
    }

    private var addField: some View {
        HStack(spacing: Spacing.s) {
            TextField("A goal for today only", text: $newName)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .onSubmit(add)
                .onExitCommand(perform: cancel)
            // Icons only, so the field keeps its width. A visible way out, beside the keyboard ones: Esc, or
            // leaving the field while it's empty.
            Button(action: cancel) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(.cancelAction)
            .handCursor()
            .help("Cancel (Esc)")
            .accessibilityLabel("Cancel")
            Button(action: add) {
                Image(systemName: "plus")
            }
            .buttonStyle(.borderedProminent)
            .handCursor()
            .disabled(isEmpty)
            .help(isEmpty ? "Type something first" : "Add (Return)")
            .accessibilityLabel("Add")
        }
        .onChange(of: fieldFocused) { _, focused in
            if !focused, isAdding, isEmpty { isAdding = false }
        }
    }

    private var isEmpty: Bool { newName.trimmingCharacters(in: .whitespaces).isEmpty }

    private func cancel() {
        isAdding = false
        newName = ""
    }

    private func add() {
        guard !isEmpty else { return }
        prefs.habitBook.addOneOff(newName, on: StudyDay.today)
        cancel()
        if !prefs.goalsExpanded { withAnimation(Motion.quick) { prefs.goalsExpanded = true } }
    }

    private func streak(at date: Date) -> Int {
        prefs.habitBook.perfectStreak(today: date, isRest: { prefs.goalHistory.isRest($0) }).current
    }

    /// Once a day, when the last goal is ticked. The same glow the target ring gets.
    private func celebrateIfNeeded(_ complete: Bool, today: Date) {
        guard complete else { return }
        if let last = prefs.goalsCelebratedDay, Calendar.current.isDate(last, inSameDayAs: today) { return }
        prefs.goalsCelebratedDay = today
        withAnimation(.easeInOut(duration: 0.8)) { glow = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation(.easeInOut(duration: 1.2)) { glow = false }
        }
    }
}
