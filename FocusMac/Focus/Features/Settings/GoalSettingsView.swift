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
                     + "You can optionally link a focus preset to a goal; finishing that session checks it. "
                     + "Goals otherwise stay separate from your focus time and score.")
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
    @State private var editingPreset = false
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

            Button {
                editingPreset = true
            } label: {
                Image(systemName: habit.focusPreset == nil ? "play.square" : "play.square.fill")
                    .frame(width: 20, height: 20)
            }
            .help(habit.focusPreset == nil ? "Add focus preset" : "Edit focus preset")
            .accessibilityLabel("Focus preset for \(habit.latestName)")
            .popover(isPresented: $editingPreset) {
                GoalFocusPresetEditor(habit: habit)
            }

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

private struct GoalFocusPresetEditor: View {
    @Environment(Preferences.self) private var prefs
    @Environment(HistoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var habit: Habit
    @State private var subjectID: UUID?
    @State private var minutes: Int
    @State private var breakMinutes: Int
    @State private var intention: String
    @State private var allowedTargets: Set<String>

    init(habit: Habit) {
        self.habit = habit
        _subjectID = State(initialValue: habit.focusPreset?.subjectID)
        _minutes = State(initialValue: habit.focusPreset?.minutes ?? 45)
        _breakMinutes = State(initialValue: habit.focusPreset?.breakMinutes ?? 10)
        _intention = State(initialValue: habit.focusPreset?.intention ?? "")
        _allowedTargets = State(initialValue: Set(habit.focusPreset?.allowedTargets ?? []))
    }

    private var allowedSummary: [String] {
        var names: [String] = []
        for app in prefs.distractingApps where allowedTargets.contains(app.bundleID) {
            names.append(app.name)
        }
        for site in prefs.distractingSites where allowedTargets.contains(site) {
            names.append(site)
        }
        return names
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Focus for \(habit.latestName)").font(.headline)
            if store.activeSubjects.isEmpty {
                Text("Add a topic in Settings → Topics first.")
                    .foregroundStyle(.secondary)
            } else {
                Picker("Topic", selection: $subjectID) {
                    Text("Choose a topic").tag(nil as UUID?)
                    ForEach(store.activeSubjects) { subject in
                        Text(subject.name).tag(subject.id as UUID?)
                    }
                }
            }
            HStack {
                Text("Focus")
                Spacer()
                MinutesField(minutes: $minutes)
            }
            HStack {
                Text("Break")
                Spacer()
                Stepper("\(breakMinutes) min", value: $breakMinutes, in: 0...30, step: 5)
                    .fixedSize()
            }
            TextField("Note (optional)", text: $intention)
                .onChange(of: intention) { _, value in
                    if value.count > SessionEngine.intentionLimit {
                        intention = String(value.prefix(SessionEngine.intentionLimit))
                    }
                }

            if !prefs.distractingApps.isEmpty || !prefs.distractingSites.isEmpty {
                let labels = allowedSummary
                let hasAllowed = !labels.isEmpty
                HStack(spacing: Spacing.xs) {
                    Menu {
                        if !prefs.distractingApps.isEmpty {
                            Section("Apps") {
                                ForEach(prefs.distractingApps) { app in
                                    let on = allowedTargets.contains(app.bundleID)
                                    Button {
                                        if on { allowedTargets.remove(app.bundleID) } else { allowedTargets.insert(app.bundleID) }
                                    } label: {
                                        Label(app.name, systemImage: on ? "checkmark.circle.fill" : "circle")
                                    }
                                }
                            }
                        }
                        if !prefs.distractingSites.isEmpty {
                            Section("Websites") {
                                ForEach(prefs.distractingSites, id: \.self) { site in
                                    let on = allowedTargets.contains(site)
                                    Button {
                                        if on { allowedTargets.remove(site) } else { allowedTargets.insert(site) }
                                    } label: {
                                        Label(site, systemImage: on ? "checkmark.circle.fill" : "circle")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: hasAllowed ? "checkmark.shield.fill" : "checkmark.shield")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.focusTint.opacity(hasAllowed ? 1 : 0.85))
                            Text(hasAllowed
                                 ? "Allowed: \(labels.joined(separator: ", "))"
                                 : "Allow app or site for this goal")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            hasAllowed ? Color.focusTint.opacity(0.12) : Color.primary.opacity(0.055),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    hasAllowed ? Color.focusTint.opacity(0.35) : Color.primary.opacity(0.1),
                                    lineWidth: 1
                                )
                        )
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .handCursor()
                    .help("Allow specific distracting apps or websites whenever you start this goal")

                    if hasAllowed {
                        Button {
                            allowedTargets.removeAll()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .handCursor()
                        .help("Clear allowed items")
                    }
                }
            }

            HStack {
                if habit.focusPreset != nil {
                    Button("Remove preset") {
                        prefs.habitBook.setFocusPreset(nil, for: habit.id)
                        dismiss()
                    }
                }
                Spacer()
                Button("Save") {
                    guard let subjectID else { return }
                    prefs.habitBook.setFocusPreset(
                        GoalFocusPreset(subjectID: subjectID, minutes: Preferences.clampSession(minutes),
                                        breakMinutes: breakMinutes,
                                        intention: String(intention.trimmingCharacters(in: .whitespacesAndNewlines)
                                            .prefix(SessionEngine.intentionLimit)),
                                        allowedTargets: allowedTargets.isEmpty ? nil : Array(allowedTargets).sorted()),
                        for: habit.id)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(subjectID == nil || !store.activeSubjects.contains(where: { $0.id == subjectID }))
            }
        }
        .padding(Spacing.l)
        .frame(width: 320)
        .onAppear {
            if subjectID == nil { subjectID = store.nextSubjectID(preferring: prefs.lastSubjectID) }
        }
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
