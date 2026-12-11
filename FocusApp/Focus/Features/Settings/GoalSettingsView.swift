import SwiftUI

struct GoalSettingsView: View {
    @Environment(Preferences.self) private var prefs
    @State private var newName = ""

    var body: some View {
        @Bindable var prefs = prefs
        let list = prefs.habitBook.standing
        let oneOffs = prefs.habitBook.oneOffs(on: StudyDay.today)
        Form {
            Section {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, habit in
                    GoalEditRow(habit: habit, index: index, count: list.count)
                }
                AddRow(label: "Add goal", placeholder: "Add a goal", text: $newName) {
                    prefs.habitBook.add(newName, on: StudyDay.today)
                    newName = ""
                }
                .labelsHidden()
                .multilineTextAlignment(.leading)
            } header: {
                Text("Daily goals")
            } footer: {
                Text("Each goal applies on the days picked under its name; a new goal is for every day. "
                     + "A day's goals close at 4 AM. Changes here apply from today and never alter earlier days. "
                     + "Goals are separate from your focus time and score.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !oneOffs.isEmpty {
                Section {
                    ForEach(oneOffs) { habit in
                        GoalForTodayRow(habit: habit)
                    }
                } header: {
                    Text("Only this day")
                } footer: {
                    Text("Added from the menu for today. They count for today only and stay on that day's record.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle("Evening reminder", isOn: $prefs.goalReminderOn)
                DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                    .disabled(!prefs.goalReminderOn)
            } header: {
                Text("Reminder")
            } footer: {
                Text("One notification on days that have a goal, only if one is still unticked. "
                     + "Allow notifications for Focus in System Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var reminderTime: Binding<Date> {
        let prefs = prefs
        return Binding {
            Calendar.current.date(bySettingHour: prefs.goalReminderMinutes / 60,
                                  minute: prefs.goalReminderMinutes % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            prefs.goalReminderMinutes = (parts.hour ?? 22) * 60 + (parts.minute ?? 0)
        }
    }
}

private struct GoalEditRow: View {
    @Environment(Preferences.self) private var prefs
    var habit: Habit
    var index: Int
    var count: Int
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        HStack(spacing: Spacing.s) {
            TextField("Name", text: $name)
                .labelsHidden()
                .multilineTextAlignment(.leading)
                .textFieldStyle(.plain)
                .focused($nameFocused)
                .onChange(of: name) { _, new in
                    if new != habit.latestName { prefs.habitBook.rename(habit.id, to: new, on: StudyDay.today) }
                }
                .onChange(of: nameFocused) { _, focused in
                    if !focused { name = prefs.habitBook.standing.first { $0.id == habit.id }?.latestName ?? name }
                }
                .help("Click to rename")

            WeekdayChips(habit: habit)

            HStack(spacing: 2) {
                arrow("chevron.up", offset: -1, disabled: index == 0, label: "Move up")
                arrow("chevron.down", offset: 1, disabled: index == count - 1, label: "Move down")
            }

            removeButton
        }
        .buttonStyle(.borderless)
        .handCursor()
        .foregroundStyle(.primary)
        .onAppear { name = habit.latestName }
    }

    private var removeButton: some View {
        Button {
            prefs.habitBook.remove(habit.id, on: StudyDay.today)
        } label: {
            Image(systemName: "minus.circle.fill")
        }
        .help("Remove from today on")
        .accessibilityLabel("Remove \(habit.latestName)")
    }

    private func arrow(_ symbol: String, offset: Int, disabled: Bool, label: String) -> some View {
        Button {
            withAnimation(Motion.quick) { prefs.habitBook.move(habit.id, by: offset) }
        } label: {
            Image(systemName: symbol).frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .disabled(disabled)
        .opacity(disabled ? 0.3 : 1)
        .help(label)
        .accessibilityLabel("\(label): \(habit.latestName)")
    }
}

/// The days a goal applies to: seven small chips in the system's week order.
private struct WeekdayChips: View {
    @Environment(Preferences.self) private var prefs
    var habit: Habit

    var body: some View {
        let calendar = Calendar.current
        let on = days
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        HStack(spacing: 3) {
            ForEach(order, id: \.self) { weekday in
                chip(weekday, isOn: on.contains(weekday), isLast: on.count == 1, calendar: calendar)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Days of the week")
    }

    private var days: Set<Int> { Set(prefs.habitBook.weekdays(habit.id, on: StudyDay.today)) }

    /// The last day on stays on: a goal always applies somewhere.
    private func chip(_ weekday: Int, isOn: Bool, isLast: Bool, calendar: Calendar) -> some View {
        let name = calendar.weekdaySymbols[weekday - 1]
        return Button {
            withAnimation(Motion.quick) {
                var days = days
                if isOn { days.remove(weekday) } else { days.insert(weekday) }
                prefs.habitBook.setWeekdays(days, for: habit.id, on: StudyDay.today)
            }
        } label: {
            Text(calendar.veryShortWeekdaySymbols[weekday - 1])
                .font(.caption.weight(isOn ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 22, height: 20)
                .foregroundStyle(isOn ? Color.focusTint : Color.secondary)
                .background(isOn ? Color.focusTint.opacity(0.18) : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .strokeBorder(isOn ? Color.focusTint.opacity(0.7) : .clear, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .disabled(isLast)
        .help(isLast ? "\(name). A goal needs at least one day" : "\(name)\(isOn ? "" : ": off")")
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A goal added from the menu for today only. It can come off here as well.
private struct GoalForTodayRow: View {
    @Environment(Preferences.self) private var prefs
    var habit: Habit

    var body: some View {
        HStack {
            Text(habit.latestName)
                .lineLimit(1)
            Spacer()
            Button {
                prefs.habitBook.remove(habit.id, on: StudyDay.today)
            } label: {
                Image(systemName: "minus.circle.fill")
            }
            .help("Remove from today")
            .accessibilityLabel("Remove \(habit.latestName)")
        }
        .buttonStyle(.borderless)
        .handCursor()
        .foregroundStyle(.primary)
    }
}
