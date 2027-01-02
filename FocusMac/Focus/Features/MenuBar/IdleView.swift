import SwiftUI

/// Ready state: pick a subject and a length, press Return.
struct IdleView: View {
    @Environment(SessionEngine.self) private var engine
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs

    var body: some View {
        @Bindable var prefs = prefs
        VStack(alignment: .leading, spacing: Spacing.l) {
            Text("Ready to focus")
                .font(.title3.weight(.semibold))

            section("Topic") {
                SubjectPicker(selection: subjectSelection)
            }

            VStack(alignment: .leading, spacing: Spacing.xs) {
                IntentionField(onStart: start)
                if engine.nextIntention.isEmpty,
                   let subject = resolvedSubject,
                   let lastNote = store.latestNote(for: subject) {
                    Button {
                        engine.nextIntention = lastNote
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "note.text")
                                .font(.caption2)
                            Text("Last note: \(lastNote)")
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .handCursor()
                    .help("Click to use as today's note: \(lastNote)")
                }

                if !prefs.distractingApps.isEmpty || !prefs.distractingSites.isEmpty {
                    SessionExceptionsRow(subjectID: resolvedSubject)
                }
            }

            section("Length") {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    LengthPicker(selection: lengthSelection,
                                 presets: Preferences.menuOptions(prefs.focusPresets))

                    if prefs.lastLengthIsCustom {
                        HStack {
                            Text("Custom length")
                                .foregroundStyle(.secondary)
                            Spacer()
                            MinutesField(minutes: $prefs.lastSessionMinutes)
                        }
                        .transition(.opacity)
                    }
                }
            }

            section("Break") {
                LengthPicker(selection: breakSelection,
                             presets: Preferences.menuOptions(prefs.breakPresets),
                             showsCustom: false,
                             showsNone: true)
            }

            Button(action: start) {
                Label(resolvedSubject.map { "Start Focus · \(store.subjectName($0))" } ?? "Start Focus",
                      systemImage: "play.fill")
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.xs)
            }
            .buttonStyle(.glassProminent)
            .handCursor()
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(resolvedSubject == nil)
            .help(resolvedSubject == nil ? "Add a topic to start" : "Start a \(minutes)-minute session (Return)")

            Divider()
            TodaySummaryRow()
        }
        .padding(Spacing.l)
        .animation(Motion.quick, value: prefs.lastLengthIsCustom)
    }

    // Every pick is saved straight away, so the menu reopens as you left it.

    private var subjectSelection: Binding<UUID?> {
        Binding(get: { resolvedSubject }, set: { prefs.lastSubjectID = $0 })
    }

    private var lengthSelection: Binding<LengthSelection> {
        Binding {
            prefs.lastLengthIsCustom ? .custom : .preset(minutes)
        } set: { picked in
            switch picked {
            case .preset(let value):
                prefs.lastSessionMinutes = value
                prefs.lastLengthIsCustom = false
            case .custom:
                prefs.lastSessionMinutes = minutes
                prefs.lastLengthIsCustom = true
            }
        }
    }

    private var breakSelection: Binding<LengthSelection> {
        Binding(get: { .preset(breakMinutes) }, set: { picked in
            if case .preset(let value) = picked { prefs.lastBreakMinutes = value }
        })
    }

    private var minutes: Int {
        prefs.lastLengthIsCustom
            ? Preferences.clampSession(prefs.lastSessionMinutes)
            : Preferences.nearest(prefs.lastSessionMinutes, in: prefs.focusPresets)
    }

    private var breakMinutes: Int {
        prefs.lastBreakMinutes == Preferences.noBreak
            ? Preferences.noBreak
            : Preferences.nearest(prefs.lastBreakMinutes, in: prefs.breakPresets)
    }

    private var resolvedSubject: UUID? {
        store.nextSubjectID(preferring: prefs.lastSubjectID)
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

struct IntentionField: View {
    @Environment(SessionEngine.self) private var engine
    @State private var editing = false
    @State private var isHovered = false
    @FocusState private var focused: Bool
    var onStart: () -> Void

    var body: some View {
        @Bindable var engine = engine
        HStack(spacing: Spacing.s) {
            if editing {
                TextField("Session note (optional)", text: $engine.nextIntention)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onAppear { focused = true }
                    .onSubmit(onStart)
                    .onExitCommand { editing = false }
                Text("\(engine.nextIntention.count)/\(SessionEngine.intentionLimit)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            } else {
                let empty = engine.nextIntention.isEmpty
                Button { editing = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: empty ? "plus.circle" : "pencil")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(empty ? Color.focusTint.opacity(0.85) : Color.focusTint)
                        Text(empty ? "Add note" : engine.nextIntention)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        empty
                            ? Color.primary.opacity(isHovered ? 0.095 : 0.055)
                            : Color.focusTint.opacity(isHovered ? 0.18 : 0.12),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                empty
                                    ? Color.primary.opacity(isHovered ? 0.18 : 0.1)
                                    : Color.focusTint.opacity(isHovered ? 0.5 : 0.35),
                                lineWidth: 1
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .handCursor()
                .onHover { isHovered = $0 }
                .help(empty ? "Optional session note" : "Edit session note")
            }
        }
        .onChange(of: focused) { _, active in
            if !active { editing = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .popoverDidClose)) { _ in
            editing = false
        }
    }
}

/// Pre-start one-off exception picker: allows specific distracting apps or sites for just the next session.
private struct SessionExceptionsRow: View {
    @Environment(SessionEngine.self) private var engine
    @Environment(Preferences.self) private var prefs
    var subjectID: UUID?
    @State private var showingPicker = false
    @State private var isHovered = false

    private var topicAllowed: Set<String> {
        subjectID.map { prefs.allowedTargets(for: $0) } ?? []
    }

    private var summaryLabels: [String] {
        var names: [String] = []
        for app in prefs.distractingApps where engine.nextAllowedTargets.contains(app.bundleID) {
            names.append(app.name)
        }
        for site in prefs.distractingSites where engine.nextAllowedTargets.contains(site) {
            names.append(site)
        }
        return names
    }

    var body: some View {
        let labels = summaryLabels
        let hasSelection = !labels.isEmpty
        HStack(spacing: Spacing.xs) {
            Button {
                showingPicker.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: hasSelection ? "checkmark.shield.fill" : "checkmark.shield")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(hasSelection ? Color.focusTint : Color.focusTint.opacity(0.85))
                    Text(hasSelection
                         ? "Allowed: \(labels.joined(separator: ", "))"
                         : "Allow app or site for this session")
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
                    hasSelection
                        ? Color.focusTint.opacity(isHovered ? 0.18 : 0.12)
                        : Color.primary.opacity(isHovered ? 0.095 : 0.055),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            hasSelection
                                ? Color.focusTint.opacity(isHovered ? 0.5 : 0.35)
                                : Color.primary.opacity(isHovered ? 0.18 : 0.1),
                            lineWidth: 1
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .handCursor()
            .onHover { isHovered = $0 }
            .help("Temporarily allow distracting apps or websites for this session only")
            .popover(isPresented: $showingPicker, arrowEdge: .trailing) {
                SessionExceptionsPopover(topicAllowed: topicAllowed)
            }

            if hasSelection {
                Button {
                    engine.nextAllowedTargets.removeAll()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .handCursor()
                .help("Clear session exceptions")
            }
        }
        .padding(.top, 2)
    }
}

private struct SessionExceptionsPopover: View {
    @Environment(SessionEngine.self) private var engine
    @Environment(Preferences.self) private var prefs
    var topicAllowed: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Allow for this session")
                    .font(.headline)
                Text("Locked in once you click Start Focus.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    if !prefs.distractingApps.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("APPS")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(prefs.distractingApps) { app in
                                exceptionToggle(target: app.bundleID, label: app.name, icon: "app")
                            }
                        }
                    }
                    if !prefs.distractingSites.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("WEBSITES")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(prefs.distractingSites, id: \.self) { site in
                                exceptionToggle(target: site, label: site, icon: "globe")
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 240)
        }
        .padding(Spacing.l)
        .frame(width: 260)
    }

    private func exceptionToggle(target: String, label: String, icon: String) -> some View {
        let byTopic = topicAllowed.contains(target)
        let selected = engine.nextAllowedTargets.contains(target)
        return Button {
            guard !byTopic else { return }
            if selected {
                engine.nextAllowedTargets.remove(target)
            } else {
                engine.nextAllowedTargets.insert(target)
            }
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: (byTopic || selected) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(byTopic ? Color.secondary : (selected ? Color.focusTint : Color.secondary))
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(label)
                    .font(.callout)
                    .foregroundStyle(byTopic ? .secondary : .primary)
                    .lineLimit(1)
                Spacer()
                if byTopic {
                    Text("Topic")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .disabled(byTopic)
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
    var showsCustom = true
    /// Adds a "None" button (`Preferences.noBreak`), for a session with no break after it.
    var showsNone = false

    var body: some View {
        HStack(spacing: 6) {
            ForEach(presets, id: \.self) { value in
                option(.preset(value), title: "\(value)", flexible: true)
                    .help("\(value) minutes")
                    .accessibilityLabel("\(value) minutes")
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
    @Environment(Preferences.self) private var prefs
    @Environment(HistoryStore.self) private var store
    @Binding var selection: UUID?

    @State private var isAdding = false
    @State private var newName = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        let goals = prefs.weeklyTopics.seconds(on: StudyDay.today)
        let progress = goals.isEmpty ? [:] : WeeklyTargets.progress(store.snapshots, on: StudyDay.today)
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(store.activeSubjects) { subject in
                let target = goals[subject.id]
                let done = progress[subject.id] ?? 0
                let fraction = target.flatMap { $0 > 0 ? min(1, max(0, done / $0)) : nil }
                chip(subject, weeklyFraction: fraction)
                    .help(target.map {
                        "\(Fmt.duration(done)) of \(Fmt.duration($0)) this week"
                    } ?? subject.name)
            }
            if isAdding {
                TextField("New topic", text: $newName)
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
                .help("Add a topic")
                .accessibilityLabel("Add topic")
            }
        }
        .onChange(of: fieldFocused) { _, focused in
            if !focused, isAdding, newName.isEmpty { isAdding = false }
        }
    }

    private func chip(_ subject: SubjectInfo, weeklyFraction: Double? = nil) -> some View {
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
            .overlay(alignment: .bottomLeading) {
                if let weeklyFraction {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(subject.color.color.opacity(0.16))
                            Rectangle()
                                .fill(subject.color.color.opacity(0.85))
                                .frame(width: geo.size.width * weeklyFraction)
                        }
                        .frame(height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                    .allowsHitTesting(false)
                }
            }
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
