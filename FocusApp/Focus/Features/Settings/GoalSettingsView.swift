import SwiftUI

struct GoalSettingsView: View {
    @Environment(Preferences.self) private var prefs
    @State private var newName = ""

    var body: some View {
        @Bindable var prefs = prefs
        let list = prefs.habitBook.current
        Form {
            Section {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, habit in
                    GoalEditRow(habit: habit, index: index, count: list.count)
                }
                AddRow(label: "Add goal", placeholder: "e.g. Read 10 pages", text: $newName) {
                    prefs.habitBook.add(newName, on: StudyDay.today)
                    newName = ""
                }
            } header: {
                Text("Daily goals")
            } footer: {
                Text("The same list every day. A day's goals close at 4 AM; changes here apply from today and never alter earlier days. Goals are separate from your focus time and score.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Evening reminder", isOn: $prefs.goalReminderOn)
                DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                    .disabled(!prefs.goalReminderOn)
            } header: {
                Text("Reminder")
            } footer: {
                Text("One notification, only if a goal is still unticked. Allow notifications for Focus in System Settings.")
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
                    if !focused { name = prefs.habitBook.current.first { $0.id == habit.id }?.latestName ?? name }
                }
                .help("Click to rename")

            HStack(spacing: 2) {
                arrow("chevron.up", offset: -1, disabled: index == 0, label: "Move up")
                arrow("chevron.down", offset: 1, disabled: index == count - 1, label: "Move down")
            }

            Button {
                prefs.habitBook.remove(habit.id, on: StudyDay.today)
            } label: {
                Image(systemName: "minus.circle.fill")
            }
            .help("Remove from today on")
            .accessibilityLabel("Remove \(habit.latestName)")
        }
        .buttonStyle(.borderless)
        .handCursor()
        .foregroundStyle(.primary)
        .onAppear { name = habit.latestName }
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
