import SwiftUI

/// Ready state: pick a subject and a length, press Return.
struct IdleView: View {
    @Environment(SessionEngine.self) private var engine
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs

    @State private var selectedSubject: UUID?
    @State private var length: LengthSelection = .preset(Preferences.standardSessionMinutes)
    @State private var customMinutes = Preferences.standardSessionMinutes
    @State private var breakLength: LengthSelection = .preset(10)

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Text("Ready to focus")
                .font(.title3.weight(.semibold))

            section("Subject") {
                SubjectPicker(selection: $selectedSubject)
            }

            section("Length") {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    LengthPicker(selection: $length,
                                 presets: Preferences.menuOptions(prefs.focusPresets),
                                 defaultMinutes: prefs.defaultSessionMinutes)

                    if length == .custom {
                        HStack {
                            Text("Custom length")
                                .foregroundStyle(.secondary)
                            Spacer()
                            MinutesField(minutes: $customMinutes)
                        }
                        .transition(.opacity)
                    }
                }
            }

            section("Break") {
                LengthPicker(selection: $breakLength,
                             presets: Preferences.menuOptions(prefs.breakPresets),
                             defaultMinutes: prefs.defaultBreakMinutes,
                             showsCustom: false,
                             showsNone: true)
            }

            Button(action: start) {
                Label("Start Focus", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.xs)
            }
            .buttonStyle(.glassProminent)
            .handCursor()
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(resolvedSubject == nil)
            .help(resolvedSubject == nil ? "Add a subject to start" : "Start a \(minutes)-minute session (Return)")

            Divider()
            TodaySummaryRow()
        }
        .padding(Spacing.l)
        .animation(Motion.quick, value: length)
        .onAppear(perform: restoreChoices)
        .onChange(of: prefs.defaultSessionMinutes) { _, newDefault in
            length = .preset(newDefault)
            customMinutes = newDefault
        }
        .onChange(of: prefs.defaultBreakMinutes) { _, newDefault in
            breakLength = .preset(newDefault)
        }
        .onChange(of: prefs.focusPresets) { _, presets in
            if case .preset(let value) = length, !presets.contains(value) { length = .preset(prefs.defaultSessionMinutes) }
        }
        .onChange(of: prefs.breakPresets) { _, presets in
            if case .preset(let value) = breakLength, value != Preferences.noBreak, !presets.contains(value) { breakLength = .preset(prefs.defaultBreakMinutes) }
        }
    }

    private var breakMinutes: Int {
        if case .preset(let value) = breakLength { return value }
        return prefs.defaultBreakMinutes
    }

    private var minutes: Int {
        switch length {
        case .preset(let value): Preferences.clampSession(value)
        case .custom: Preferences.clampSession(customMinutes)
        }
    }

    private var resolvedSubject: UUID? {
        if let selectedSubject, store.activeSubjects.contains(where: { $0.id == selectedSubject }) {
            return selectedSubject
        }
        return store.activeSubjects.first?.id
    }

    /// Subject: the last one used. Length and break: your defaults from Settings.
    private func restoreChoices() {
        selectedSubject = prefs.lastSubjectID ?? store.activeSubjects.first?.id
        length = .preset(prefs.defaultSessionMinutes)
        customMinutes = prefs.defaultSessionMinutes
        breakLength = .preset(prefs.defaultBreakMinutes)
    }

    private func start() {
        guard let subject = resolvedSubject else { return }
        prefs.lastSubjectID = subject
        prefs.lastSessionMinutes = minutes
        prefs.lastBreakMinutes = breakMinutes
        engine.startFocus(subjectID: subject, minutes: minutes)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content()
        }
    }
}

enum LengthSelection: Hashable {
    case preset(Int)
    case custom
}

/// Length buttons that always fit the popover: the numbers share the width, Custom keeps its own.
struct LengthPicker: View {
    @Binding var selection: LengthSelection
    var presets: [Int]
    var defaultMinutes: Int
    var showsCustom = true
    var defaultLabel = "your default"
    /// Adds a "None" button (`Preferences.noBreak`), for a session with no break after it.
    var showsNone = false

    var body: some View {
        HStack(spacing: 6) {
            ForEach(presets, id: \.self) { value in
                option(.preset(value), title: "\(value)", flexible: true)
                    .help(value == defaultMinutes ? "\(value) minutes (\(defaultLabel))" : "\(value) minutes")
                    .accessibilityLabel(value == defaultMinutes ? "\(value) minutes, \(defaultLabel)" : "\(value) minutes")
            }
            if showsNone {
                option(.preset(Preferences.noBreak), title: "None", flexible: true)
                    .help("No break: use this for your last session")
                    .accessibilityLabel("No break")
            }
            if showsCustom {
                option(.custom, title: "Custom", flexible: false)
                    .help("Pick any length, 15–90 minutes")
            }
        }
    }

    private func option(_ value: LengthSelection, title: String, flexible: Bool) -> some View {
        let isSelected = selection == value
        return Button {
            withAnimation(Motion.quick) { selection = value }
        } label: {
            Text(title)
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, flexible ? 0 : 10)
                .frame(maxWidth: flexible ? .infinity : nil)
                .padding(.vertical, 5)
                .background(isSelected ? Color.focusTint.opacity(0.18) : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                        .strokeBorder(isSelected ? Color.focusTint.opacity(0.7) : .clear, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Subject chips that wrap, plus an inline "+" to add one.
struct SubjectPicker: View {
    @Environment(HistoryStore.self) private var store
    @Binding var selection: UUID?

    @State private var isAdding = false
    @State private var newName = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(store.activeSubjects) { subject in
                chip(subject)
            }
            if isAdding {
                TextField("New subject", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                    .focused($fieldFocused)
                    .onSubmit(add)
                    .onExitCommand { isAdding = false; newName = "" }
            } else {
                Button {
                    isAdding = true
                    fieldFocused = true
                } label: {
                    Image(systemName: "plus")
                        .font(.callout.weight(.medium))
                        .frame(width: 26, height: 24)
                        .background(Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                }
                .buttonStyle(.plain)
                .handCursor()
                .help("Add a subject")
                .accessibilityLabel("Add subject")
            }
        }
        .onChange(of: fieldFocused) { _, focused in
            if !focused, isAdding, newName.isEmpty { isAdding = false }
        }
    }

    private func chip(_ subject: SubjectInfo) -> some View {
        let isSelected = (selection ?? store.activeSubjects.first?.id) == subject.id
        return Button {
            selection = subject.id
        } label: {
            HStack(spacing: 6) {
                SubjectDot(color: subject.color.color)
                Text(subject.name)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 140, alignment: .leading)
                    .fixedSize()
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(isSelected ? subject.color.color.opacity(0.18) : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                    .strokeBorder(isSelected ? subject.color.color.opacity(0.7) : .clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .accessibilityLabel(subject.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func add() {
        if let created = store.addSubject(name: newName) { selection = created.id }
        newName = ""
        isAdding = false
    }
}
