import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: CaseIterable {
    case general, goals, subjects, distractions, data

    var title: String {
        switch self {
        case .general: "General"
        case .goals: "Goals"
        case .subjects: "Topics"
        case .distractions: "Distractions"
        case .data: "Data"
        }
    }

    /// Fixed content height per tab, so the window can animate to it before the tab draws.
    var height: CGFloat {
        switch self {
        case .general: 900
        case .goals: 720
        case .subjects: 460
        case .distractions: 580
        case .data: 490
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .goals: "checklist"
        case .subjects: "books.vertical"
        case .distractions: "hourglass"
        case .data: "externaldrive"
        }
    }

    @ViewBuilder var view: some View {
        switch self {
        case .general: GeneralSettingsView()
        case .goals: GoalSettingsView()
        case .subjects: SubjectsSettingsView()
        case .distractions: DistractionsSettingsView()
        case .data: DataSettingsView()
        }
    }
}

/// A row of editable length boxes (minutes), offered as the menu's buttons.
struct PresetBoxes: View {
    var title: String
    @Binding var values: [Int]
    var range: ClosedRange<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title)
            HStack(spacing: Spacing.s) {
                ForEach(values.indices, id: \.self) { index in
                    LengthBox(value: $values[index], range: range)
                }
            }
        }
        .padding(.vertical, Spacing.xs)
        .animation(Motion.quick, value: values)
    }
}

/// One box; the arrows on its edge change it by 5.
private struct LengthBox: View {
    @Binding var value: Int
    var range: ClosedRange<Int>

    @State private var hovered = false

    var body: some View {
        HStack(spacing: 0) {
            Text("\(value)")
                .font(.system(.body, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity)

            VStack(spacing: 0) {
                arrow("chevron.up", delta: Preferences.lengthStep, enabled: value < range.upperBound)
                arrow("chevron.down", delta: -Preferences.lengthStep, enabled: value > range.lowerBound)
            }
            .frame(width: 20)
            .padding(.trailing, 2)
        }
        .frame(width: 72, height: 34)
        .background(Color.primary.opacity(hovered ? 0.09 : 0.06),
                    in: RoundedRectangle(cornerRadius: Radius.chip + 2, style: .continuous))
        .onHover { hovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) minutes")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(Preferences.lengthStep)
            case .decrement: step(-Preferences.lengthStep)
            @unknown default: break
            }
        }
    }

    private func step(_ delta: Int) {
        value = Preferences.stepped(value, by: delta, in: range)
    }

    private func arrow(_ symbol: String, delta: Int, enabled: Bool) -> some View {
        Button {
            withAnimation(Motion.quick) { step(delta) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 8, weight: .bold))
                .frame(width: 20, height: 15)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .opacity(enabled ? (hovered ? 1 : 0.6) : 0.2)
        .disabled(!enabled)
        .handCursor()
        .help(delta > 0 ? "Add 5 minutes" : "Remove 5 minutes")
    }
}

/// Seven boxes, one per weekday, in the system's week order.
struct WeekTargets: View {
    @Environment(Preferences.self) private var prefs

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.component(.weekday, from: StudyDay.today)
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        HStack(spacing: 6) {
            ForEach(order, id: \.self) { weekday in
                box(weekday, name: calendar.shortWeekdaySymbols[weekday - 1], isToday: weekday == today)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.xs)
    }

    private func box(_ weekday: Int, name: String, isToday: Bool) -> some View {
        let minutes = prefs.weekdayTarget(weekday)
        return VStack(spacing: 4) {
            Text(name)
                .font(.caption.weight(isToday ? .bold : .medium))
                .foregroundStyle(isToday ? Color.focusTint : .secondary)
            Text(Fmt.duration(Double(minutes * 60)))
                .font(.system(.callout, design: .rounded, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Stepper("\(name) target",
                    value: Binding(get: { prefs.weekdayTarget(weekday) },
                                   set: { prefs.setWeekdayTarget($0, weekday: weekday) }),
                    in: GoalHistory.range, step: GoalHistory.step)
                .labelsHidden()
                .controlSize(.small)
                .handCursor()
        }
        .frame(width: 62)
        .padding(.vertical, 6)
        .background(isToday ? Color.focusTint.opacity(0.12) : Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(name), \(Fmt.duration(Double(minutes * 60)))")
    }
}

// MARK: - General

struct GeneralSettingsView: View {
    @Environment(Preferences.self) private var prefs
    @Environment(LaunchAtLogin.self) private var launchAtLogin

    var body: some View {
        @Bindable var prefs = prefs
        Form {
            Section {
                WeekTargets()
            } header: {
                Text("Daily targets")
            } footer: {
                Text("Your usual target for each weekday. Changes apply from today. To change only today, "
                     + "use the arrows next to Today in the menu.\n"
                     + "A day resets at 4 AM: a session started before then counts for the day before, and the daily goals close then too.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                PresetBoxes(title: "Focus lengths", values: $prefs.focusPresets, range: Preferences.sessionRange)
                PresetBoxes(title: "Break lengths", values: $prefs.breakPresets, range: Preferences.breakRange)
            } header: {
                Text("Lengths")
            } footer: {
                Text("The menu's buttons, in minutes; the arrows change a box by 5. The menu remembers what you picked last.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("Behavior") {
                Toggle("Play soft chimes", isOn: $prefs.soundsOn)
                Picker("Ambient focus sound", selection: $prefs.ambientSound) {
                    ForEach(AmbientSoundMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                Toggle("Show topic in menu bar", isOn: $prefs.showTopicInMenuBar)
                Toggle("Ask about long idle time (10+ min)", isOn: $prefs.idleCheckEnabled)
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.set($0) }
                ))
                if let error = launchAtLogin.lastError {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle("Global shortcut", isOn: $prefs.hotKeyEnabled)
                    .onChange(of: prefs.hotKeyEnabled) { applyHotKey() }
                LabeledContent("Open Focus") {
                    ShortcutRecorder(combo: $prefs.hotKey)
                        .handCursor()
                        .disabled(!prefs.hotKeyEnabled)
                        .onChange(of: prefs.hotKey) { applyHotKey() }
                }
            } header: {
                Text("Keyboard")
            } footer: {
                Text("Opens the Focus menu from anywhere, with at least two of ⌘, ⌥ and ⌃.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func applyHotKey() {
        if prefs.hotKeyEnabled {
            HotKeyCenter.shared.register(prefs.hotKey)
        } else {
            HotKeyCenter.shared.unregister()
        }
    }
}

/// Click, then press a key combination with at least two of ⌘, ⌥ and ⌃. Esc cancels.
struct ShortcutRecorder: View {
    @Binding var combo: HotKeyCombo
    @State private var isRecording = false
    /// The last key had one modifier or none (⌘Q, ⌥F): nothing was taken, and the label asks for another.
    @State private var needsAnotherModifier = false
    @State private var monitor: Any?

    var body: some View {
        Button(isRecording ? (needsAnotherModifier ? "Use two of ⌘ ⌥ ⌃…" : "Type shortcut…") : combo.display) {
            isRecording ? stop() : startRecording()
        }
        .monospaced()
        .frame(minWidth: 110)
        .onDisappear(perform: stop)
        .accessibilityLabel(isRecording ? "Recording shortcut" : "Shortcut \(combo.display)")
    }

    private func startRecording() {
        isRecording = true
        HotKeyCenter.shared.unregister()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                if event.keyCode == 53 { // Esc
                    stop()
                } else if let newCombo = HotKeyCenter.combo(from: event) {
                    combo = newCombo
                    stop()
                } else {
                    needsAnotherModifier = true
                }
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        needsAnotherModifier = false
        if isRecording { HotKeyCenter.shared.register(combo) }
        isRecording = false
    }
}

// MARK: - Subjects

struct SubjectsSettingsView: View {
    @Environment(Preferences.self) private var prefs
    @Environment(HistoryStore.self) private var store
    @State private var newName = ""

    var body: some View {
        Form {
            Section {
                if store.activeSubjects.isEmpty {
                    Text("No topics yet. Add the things you study.")
                        .foregroundStyle(.secondary)
                }
                let subjects = store.activeSubjects
                ForEach(Array(subjects.enumerated()), id: \.element.id) { index, subject in
                    SubjectRow(subject: subject, index: index, count: subjects.count)
                }
                AddRow(label: "Add topic", placeholder: "Add a topic", text: $newName, onAdd: add)
                    .labelsHidden()
                    .multilineTextAlignment(.leading)
            } header: {
                HStack {
                    Text("Topics")
                    Spacer()
                    let total = prefs.weeklyTopics.seconds(on: StudyDay.today).values.reduce(0, +)
                    Text(total > 0 ? "Weekly targets · \(Fmt.duration(total))" : "Weekly targets")
                }
            } footer: {
                Text("Weekly targets change in 30-minute steps and carry forward from this week. Step down to None to turn one off. Archiving keeps earlier weeks.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            let archived = store.subjects.filter(\.isArchived)
            if !archived.isEmpty {
                Section("Archived") {
                    ForEach(archived) { subject in
                        HStack {
                            SubjectDot(color: subject.color.color)
                            Text(subject.name).foregroundStyle(.secondary)
                            Spacer()
                            Button("Restore") { store.setArchived(subject.id, false) }
                                .handCursor()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        store.addSubject(name: newName)
        newName = ""
    }
}

private struct SubjectRow: View {
    @Environment(Preferences.self) private var prefs
    @Environment(HistoryStore.self) private var store
    var subject: SubjectInfo
    var index: Int
    var count: Int
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        HStack(spacing: Spacing.s) {
            Menu {
                ForEach(SubjectColor.allCases) { color in
                    Button {
                        store.setColor(subject.id, color)
                    } label: {
                        Label(color.label, systemImage: color == subject.color ? "checkmark.circle.fill" : "circle.fill")
                    }
                }
            } label: {
                Circle()
                    .fill(subject.color.color)
                    .frame(width: 14, height: 14)
                    .padding(3)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .handCursor()
            .buttonStyle(.plain)
            .handCursor()
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Change color")
            .accessibilityLabel("Color, \(subject.color.label)")

            TextField("Name", text: $name)
                .labelsHidden()
                .multilineTextAlignment(.leading)
                .textFieldStyle(.plain)
                .focused($nameFocused)
                // Saved as you type, so clicking away or closing the window never loses a rename.
                .onChange(of: name) { _, new in
                    if new != subject.name { store.rename(subject.id, to: new) }
                }
                // Leaving the field shows what was saved (trimmed; an empty name keeps the previous one).
                .onChange(of: nameFocused) { _, focused in
                    if !focused { name = store.subject(subject.id)?.name ?? name }
                }
                .help("Click to rename")

            let minutes = prefs.weeklyTopics.minutes(subject.id, on: StudyDay.today)
            HStack(spacing: 5) {
                Text(minutes == 0 ? "None" : Fmt.duration(Double(minutes * 60)))
                    .monospacedDigit().foregroundStyle(minutes == 0 ? Color.secondary : Color.primary)
                Stepper("Weekly target for \(subject.name)", value: Binding(
                    get: { prefs.weeklyTopics.minutes(subject.id, on: StudyDay.today) },
                    set: { prefs.weeklyTopics.set(subject.id, minutes: $0, on: StudyDay.today) }
                ), in: 0...10080, step: 30)
                .labelsHidden()
            }
            .fixedSize()
            .help("Weekly target · 30-minute steps")

            HStack(spacing: 2) {
                Button {
                    withAnimation(Motion.quick) { store.moveSubjects(from: [index], to: index - 1) }
                } label: {
                    Image(systemName: "chevron.up").frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .disabled(index == 0)
                .opacity(index == 0 ? 0.3 : 1)
                .help("Move up")
                .accessibilityLabel("Move \(subject.name) up")

                Button {
                    withAnimation(Motion.quick) { store.moveSubjects(from: [index], to: index + 2) }
                } label: {
                    Image(systemName: "chevron.down").frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .disabled(index == count - 1)
                .opacity(index == count - 1 ? 0.3 : 1)
                .help("Move down")
                .accessibilityLabel("Move \(subject.name) down")
            }
            .buttonStyle(.borderless)
            .handCursor()
            .foregroundStyle(.secondary)

            Button {
                prefs.weeklyTopics.set(subject.id, minutes: 0, on: StudyDay.today)
                store.setArchived(subject.id, true)
            } label: {
                Image(systemName: "archivebox")
            }
            .buttonStyle(.borderless)
            .handCursor()
            .help("Archive")
            .accessibilityLabel("Archive \(subject.name)")
        }
        .onAppear { name = subject.name }
        .onChange(of: subject.name) { _, newValue in name = newValue }
    }
}

// MARK: - Distractions

struct DistractionsSettingsView: View {
    @Environment(Preferences.self) private var prefs
    @Environment(HistoryStore.self) private var store
    @Environment(SessionEngine.self) private var engine
    @Environment(LocalServer.self) private var server
    @Environment(AppRouter.self) private var router
    @State private var newSite = ""
    @State private var siteError: String?

    private var isLocked: Bool {
        engine.focusRun != nil && prefs.lockDistractionsDuringSession && prefs.distractionStrictness != .gentle
    }

    var body: some View {
        @Bindable var prefs = prefs
        Form {
            Section {
                Picker("Protection", selection: $prefs.distractionStrictness) {
                    ForEach(DistractionStrictness.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(isLocked)

                Text(prefs.distractionStrictness.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Lock distraction settings during focus sessions", isOn: $prefs.lockDistractionsDuringSession)
                    .disabled(isLocked)

                if isLocked {
                    Label("Locked while focusing — unlocks when your session ends.", systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(Color.focusTint)
                }
            } header: {
                Text("Strictness")
            }

            Section {
                ForEach(prefs.distractingApps) { app in
                    HStack(spacing: Spacing.s) {
                        AppIcon(bundleID: app.bundleID)
                        Text(app.name)
                        Spacer()
                        TopicExceptionsMenu(target: app.bundleID, disabled: isLocked)
                        removeButton { prefs.distractingApps.removeAll { $0.bundleID == app.bundleID } }
                            .disabled(isLocked)
                            .opacity(isLocked ? 0.35 : 1)
                    }
                }
                Menu("Add App…") {
                    ForEach(runningCandidates, id: \.bundleID) { candidate in
                        Button(candidate.name) { prefs.distractingApps.append(candidate) }
                    }
                    if !runningCandidates.isEmpty { Divider() }
                    Button("Choose from Applications…", action: chooseApp)
                }
                .fixedSize()
                .handCursor()
            } header: {
                Text("Apps")
            } footer: {
                Text("Use \"Allow for…\" on any app or site to permit it automatically during specific topics (for example, WhatsApp for Projects or linkedin.com for Career).")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Websites") {
                ForEach(prefs.distractingSites, id: \.self) { site in
                    HStack(spacing: Spacing.s) {
                        Image(systemName: "globe").foregroundStyle(.secondary)
                        Text(site)
                        Spacer()
                        TopicExceptionsMenu(target: site, disabled: isLocked)
                        removeButton { prefs.distractingSites.removeAll { $0 == site } }
                            .disabled(isLocked)
                            .opacity(isLocked ? 0.35 : 1)
                    }
                }
                AddRow(label: "Add website", placeholder: "reddit.com", text: $newSite, onAdd: addSite)
                if let siteError {
                    Text(siteError).font(.caption).foregroundStyle(.secondary)
                }
                if !missingDefaultSites.isEmpty {
                    Button("Restore Default Sites") {
                        prefs.distractingSites.append(contentsOf: missingDefaultSites)
                    }
                    .help("Adds back: \(missingDefaultSites.joined(separator: ", "))")
                    .handCursor()
                }
            }

            Section {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    let connected = server.isExtensionConnected(at: context.date)
                    LabeledContent("Edge extension") {
                        Label(connected ? "Connected" : "Not connected",
                              systemImage: connected ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(connected ? Color.green : Color.secondary)
                    }
                }
                if let error = server.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                }
                DisclosureGroup("How to install") {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        Text("1. Click **Show Extension Folder** below. This also copies the folder's location.")
                        Text("2. In Edge, open **edge://extensions**.")
                        Text("3. Turn on **Developer mode** (left sidebar).")
                        Text("4. Click **Load unpacked**, press **⇧⌘G**, paste (**⌘V**), press Return, then click **Select**.")
                        Text("YouTube study mode and website reminders then work during sessions.")
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .padding(.vertical, Spacing.xs)
                }
                Button("Show Extension Folder") { router.revealExtension() }
                    .handCursor()
            } header: {
                Text("Browser")
            }
        }
        .formStyle(.grouped)
    }

    private func removeButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .handCursor()
        .accessibilityLabel("Remove")
    }

    private var runningCandidates: [DistractingApp] {
        let existing = Set(prefs.distractingApps.map(\.bundleID))
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> DistractingApp? in
                guard let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                      !existing.contains(id), let name = app.localizedName else { return nil }
                return DistractingApp(bundleID: id, name: name)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  !prefs.isDistracting(bundleID: id) else { continue }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            prefs.distractingApps.append(DistractingApp(bundleID: id, name: name))
        }
    }

    private var missingDefaultSites: [String] {
        Preferences.defaultSites.filter { !prefs.distractingSites.contains($0) }
    }

    private func addSite() {
        guard let domain = DomainRules.normalize(newSite) else {
            siteError = "That doesn't look like a website. Try something like reddit.com."
            return
        }
        siteError = nil
        if !prefs.distractingSites.contains(domain) { prefs.distractingSites.append(domain) }
        newSite = ""
    }
}

private struct TopicExceptionsMenu: View {
    @Environment(Preferences.self) private var prefs
    @Environment(HistoryStore.self) private var store
    var target: String
    var disabled: Bool

    private var activeSubjects: [SubjectInfo] { store.activeSubjects }

    private var allowedNames: [String] {
        let allowed = prefs.allowedTopicIDs(for: target)
        return activeSubjects.filter { allowed.contains($0.id) }.map(\.name)
    }

    private var labelText: String {
        let names = allowedNames
        if names.isEmpty { return "Allow for…" }
        if names.count == 1 { return "Allowed: \(names[0])" }
        return "Allowed: \(names.count) topics"
    }

    var body: some View {
        Menu {
            if activeSubjects.isEmpty {
                Text("Add a topic first")
            } else {
                ForEach(activeSubjects) { subject in
                    let isAllowed = prefs.isTargetAllowed(target, for: subject.id)
                    Button {
                        prefs.toggleTargetAllowed(target, for: subject.id)
                    } label: {
                        Label(subject.name, systemImage: isAllowed ? "checkmark.circle.fill" : "circle")
                    }
                }
            }
        } label: {
            Text(labelText)
                .font(.caption.weight(.medium))
                .foregroundStyle(allowedNames.isEmpty ? Color.secondary : Color.focusTint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    (allowedNames.isEmpty ? Color.primary.opacity(0.05) : Color.focusTint.opacity(0.12)),
                    in: Capsule()
                )
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .handCursor()
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .help("Allow this item automatically during selected topics")
    }
}

private struct AppIcon: View {
    var bundleID: String

    var body: some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }
}

// MARK: - Data

struct DataSettingsView: View {
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var showingReset = false
    @State private var confirmation = ""

    var body: some View {
        let backups = Persistence.backupsDirectory
        Form {
            Section {
                LabeledContent("Saved sessions", value: "\(store.snapshots.count)")
                LabeledContent("Stored at") {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Persistence.supportDirectory])
                    }
                    .handCursor()
                }
                Button("Export Sessions CSV…", action: export)
                    .handCursor()
                Button("Export Goals CSV…", action: exportGoals)
                    .handCursor()
            } header: {
                Text("Your data")
            } footer: {
                Text("Everything stays on this Mac. Nothing is uploaded.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Weekly copies") {
                    if FileManager.default.fileExists(atPath: backups.path) {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([backups]) }
                            .handCursor()
                    } else {
                        Text("None yet").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Backups")
            } footer: {
                Text(backupNote)
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Button("Reset All Data…", role: .destructive) { showingReset = true }
                    .handCursor()
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingReset) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Reset all data?").font(.headline)
                Text("This deletes every session, topic and daily goal tick. It can't be undone. Type RESET to confirm.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("RESET", text: $confirmation)
                HStack {
                    Spacer()
                    Button("Cancel") { showingReset = false; confirmation = "" }
                        .keyboardShortcut(.cancelAction)
                        .handCursor()
                    Button("Delete Everything", role: .destructive) {
                        store.resetAll()
                        prefs.weeklyTopics = WeeklyTargets()
                        prefs.habitBook.clearTicks()
                        showingReset = false
                        confirmation = ""
                    }
                    .disabled(confirmation != "RESET")
                    .handCursor()
                }
            }
            .padding(Spacing.xl)
            .frame(width: 380)
        }
    }

    /// Where the weekly copies are, and when the last one was made.
    private var backupNote: String {
        let copies = "Once a week Focus copies its history and daily goals to its Backups folder and keeps the four newest."
        guard let newest = StoreRestore.newest(in: Persistence.backupsDirectory) else {
            return copies + " The first comes after a week of use."
        }
        return copies + " The newest is from \(newest.date.formatted(.dateTime.month().day().year()))."
            + " If the history is ever damaged, Focus offers to put it back."
    }

    private func export() {
        save(store.exportCSV(), named: "Focus sessions \(Date.now.formatted(.iso8601.year().month().day())).csv")
    }

    /// Each day with its ticked goals, for a spreadsheet.
    private func exportGoals() {
        save(prefs.habitBook.exportCSV(today: StudyDay.today),
             named: "Focus goals \(Date.now.formatted(.iso8601.year().month().day())).csv")
    }

    private func save(_ text: String, named name: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// A clearly-labelled input row with an Add button that lights up once you type.
struct AddRow: View {
    var label: String
    var placeholder: String
    @Binding var text: String
    var onAdd: () -> Void

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        HStack(spacing: Spacing.s) {
            TextField(label, text: $text, prompt: Text(placeholder))
                .onSubmit { if !isEmpty { onAdd() } }
            Button(action: onAdd) {
                Label("Add", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .handCursor()
            .disabled(isEmpty)
            .help(isEmpty ? "Type something first" : "Add (Return)")
        }
    }
}
