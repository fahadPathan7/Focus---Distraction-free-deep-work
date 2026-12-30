import SwiftUI

struct FocusingView: View {
    @Environment(SessionEngine.self) private var engine
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsTopicChoices: Bool
    @State private var hoveredTopic: UUID?
    @FocusState private var focusedTopic: UUID?
    var run: FocusRun

    private let topicRowHeight: CGFloat = 28

    init(run: FocusRun, showsTopicChoices: Bool = false) {
        self.run = run
        _showsTopicChoices = State(initialValue: showsTopicChoices)
    }

    var body: some View {
        VStack(spacing: Spacing.l) {
            HStack(spacing: Spacing.s) {
                topicMenu
                Spacer()
                ambientMenu
                StatePill(text: run.isPaused ? "Paused" : "Focus",
                          tint: run.isPaused ? .secondary : .focusTint)
            }

            if let intention = run.intention {
                Text(intention)
                    .font(.callout.weight(.medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            timerControls
                .overlay {
                    if showsTopicChoices {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { closeTopics() }
                            .accessibilityHidden(true)
                    }
                }
        }
        .overlay(alignment: .topLeading) {
            let choices = store.activeSubjects
            if showsTopicChoices, !choices.isEmpty {
                topicChoices(choices)
                    .padding(.top, Spacing.xxl)
                    .transition(.opacity)
            }
        }
        .padding(Spacing.l)
        .animation(reduceMotion ? nil : Motion.quick, value: showsTopicChoices)
        .onExitCommand { closeTopics() }
        .onReceive(NotificationCenter.default.publisher(for: .popoverDidClose)) { _ in closeTopics() }
        .onChange(of: run.sessionID) { _, _ in closeTopics() }
    }

    private var ambientMenu: some View {
        Menu {
            ForEach(AmbientSoundMode.allCases) { mode in
                Button {
                    prefs.ambientSound = mode
                } label: {
                    Label(mode.label, systemImage: prefs.ambientSound == mode ? "checkmark" : mode.symbol)
                }
            }
        } label: {
            Image(systemName: prefs.ambientSound.symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(prefs.ambientSound == .off ? Color.secondary : Color.focusTint)
                .frame(width: 24, height: 22)
                .background(
                    (prefs.ambientSound == .off ? Color.primary.opacity(0.06) : Color.focusTint.opacity(0.14)),
                    in: Capsule()
                )
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .handCursor()
        .help("Ambient sound: \(prefs.ambientSound.label)")
        .accessibilityLabel("Ambient sound, \(prefs.ambientSound.label)")
    }

    private func dial(at date: Date) -> some View {
        TimerDial(remaining: run.remaining(at: date),
                  progress: run.progress(at: date),
                  caption: "of \(run.plannedMinutes) min",
                  tint: .focusTint,
                  dimmed: run.isPaused,
                  endsAt: run.endsAt)
    }

    private var timerControls: some View {
        VStack(spacing: Spacing.l) {
            Group {
                if run.isPaused {
                    dial(at: .now)
                } else {
                    CountdownContent { dial(at: $0) }
                }
            }
            .padding(.vertical, Spacing.xs)

            if run.isPaused {
                Text("A pause over 1 minute lowers your deep focus score.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: Spacing.m) {
                Button {
                    engine.togglePause()
                } label: {
                    Label(run.isPaused ? "Resume" : "Pause",
                          systemImage: run.isPaused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .keyboardShortcut(showsTopicChoices ? nil : KeyboardShortcut(.space, modifiers: []))
                .help(run.isPaused ? "Resume (Space)" : "Pause (Space)")

                Button {
                    engine.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .keyboardShortcut(".", modifiers: .command)
                .help("Stop early (⌘.)")
            }
            .buttonStyle(.glass)
            .handCursor()
            .controlSize(.large)

            Divider()
            TodaySummaryRow()
        }
    }

    private var topicMenu: some View {
        let subject = store.subject(run.currentSubjectID)
        let hasChoices = !store.activeSubjects.isEmpty

        return Button {
            if showsTopicChoices { closeTopics() }
            else { showsTopicChoices = true }
        } label: {
            HStack(spacing: Spacing.s) {
                SubjectDot(color: subject?.color.color ?? .secondary, size: 10)
                Text(subject?.name ?? "Focus")
                    .font(.headline)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(showsTopicChoices ? 180 : 0))
            }
            .padding(.horizontal, Spacing.s)
            .frame(height: 28)
            .background(Color.primary.opacity(showsTopicChoices ? 0.1 : 0.06), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pointerStyle(hasChoices ? .link : .default)
        .disabled(!hasChoices)
        .accessibilityLabel("Correct topic, \(subject?.name ?? "Focus")")
        .accessibilityValue(showsTopicChoices ? "Expanded" : "Collapsed")
        .help("Choose the topic for this session")
    }

    private func topicChoices(_ choices: [SubjectInfo]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(choices) { choice in
                        topicChoice(choice)
                            .id(choice.id)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(choices.count, 8)) * topicRowHeight)
            .onAppear {
                focusedTopic = choices.contains { $0.id == run.currentSubjectID } ? run.currentSubjectID : choices.first?.id
                if let focusedTopic { scroll.scrollTo(focusedTopic) }
            }
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                guard let current = choices.firstIndex(where: { $0.id == focusedTopic }) else { return .ignored }
                let next = current + (press.key == .downArrow ? 1 : -1)
                if choices.indices.contains(next) { focusedTopic = choices[next].id }
                return .handled
            }
            .onChange(of: focusedTopic) { _, topic in
                if let topic { scroll.scrollTo(topic) }
            }
        }
        .padding(Spacing.xs)
        .frame(width: 224)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.card))
        .background(.background, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(.separator, lineWidth: 0.5)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Topics")
    }

    private func topicChoice(_ choice: SubjectInfo) -> some View {
        let selected = choice.id == run.currentSubjectID
        let highlighted = hoveredTopic == choice.id || focusedTopic == choice.id
        return Button {
            if engine.correctTopic(sessionID: run.sessionID, expectedTopics: run.topics,
                                   segment: run.topics.changes.count, subjectID: choice.id) {
                prefs.lastSubjectID = choice.id
            }
            closeTopics()
        } label: {
            HStack(spacing: Spacing.s) {
                SubjectDot(color: choice.color.color)
                Text(choice.name)
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: Spacing.xs)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(choice.color.color)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, Spacing.s)
            .frame(height: topicRowHeight)
            .background {
                if selected || highlighted {
                    RoundedRectangle(cornerRadius: Radius.chip)
                        .fill(selected ? choice.color.color.opacity(highlighted ? 0.23 : 0.15) : Color.primary.opacity(0.08))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .focused($focusedTopic, equals: choice.id)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { inside in
            if inside { hoveredTopic = choice.id }
            else if hoveredTopic == choice.id { hoveredTopic = nil }
        }
    }

    private func closeTopics() {
        showsTopicChoices = false
        hoveredTopic = nil
        focusedTopic = nil
    }
}

struct BreakView: View {
    @Environment(SessionEngine.self) private var engine
    @Environment(HistoryStore.self) private var store
    @Environment(Preferences.self) private var prefs
    var breakRun: BreakRun

    private static let suggestions = [
        "Stand up and stretch.",
        "Drink some water.",
        "Look at something far away.",
        "Take a few slow, deep breaths.",
        "Walk around for a minute.",
        "Rest your eyes. No screens.",
    ]

    var body: some View {
        VStack(spacing: Spacing.l) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "cup.and.saucer.fill")
                    .foregroundStyle(Color.breakTint)
                Text("Break")
                    .font(.headline)
                Spacer()
                StatePill(text: "Break", tint: .breakTint)
            }

            CountdownContent { date in
                let remaining = breakRun.remaining(at: date)
                TimerDial(remaining: remaining,
                          progress: breakRun.duration > 0 ? 1 - remaining / breakRun.duration : 1,
                          caption: "break",
                          tint: .breakTint,
                          endsAt: breakRun.endsAt)
            }
            .padding(.vertical, Spacing.xs)

            let extOptions = engine.breakExtensionOptions
            if !extOptions.isEmpty {
                HStack(spacing: Spacing.s) {
                    ForEach(extOptions, id: \.self) { extra in
                        Button {
                            _ = engine.extendBreak(minutes: extra)
                        } label: {
                            Text("+\(extra)m break")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Color.breakTint)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.breakTint.opacity(0.13), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .handCursor()
                        .help("Add \(extra) minutes to this break")
                    }
                }
            }

            Text(suggestion)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            TopicMenu(title: "Next topic", subjects: store.activeSubjects,
                      selection: Binding(get: { nextSubject }, set: { prefs.lastSubjectID = $0 }))

            IntentionField(onStart: startNext)

            HStack(spacing: Spacing.m) {
                Button("Skip Break") { engine.skipBreak() }
                    .buttonStyle(.glass)
                    .handCursor()
                Button(action: startNext) {
                    Text("Start \(nextSubject.map(store.subjectName) ?? "Next Session")")
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .handCursor()
                .keyboardShortcut(.defaultAction)
                .disabled(nextSubject == nil)
            }
            .controlSize(.large)

            Divider()
            TodaySummaryRow()
        }
        .padding(Spacing.l)
    }

    private var suggestion: String {
        let index = Int(breakRun.startedAt.timeIntervalSinceReferenceDate / 60) % Self.suggestions.count
        return Self.suggestions[abs(index)]
    }

    private var nextSubject: UUID? { store.nextSubjectID(preferring: prefs.lastSubjectID) }

    private func startNext() {
        guard let subject = nextSubject else { return }
        prefs.lastSubjectID = subject
        engine.startFocus(subjectID: subject, minutes: prefs.lastSessionMinutes)
    }
}


struct TopicMenu: View {
    var title: String
    var subjects: [SubjectInfo]
    @Binding var selection: UUID?

    var body: some View {
        Picker(title, selection: $selection) {
            if selection == nil { Text("Select a topic").tag(nil as UUID?) }
            ForEach(subjects) { subject in
                Text(subject.isArchived ? "\(subject.name) (archived)" : subject.name)
                    .tag(Optional(subject.id))
            }
        }
        .pickerStyle(.menu)
        .pointerStyle(subjects.isEmpty ? .default : .link)
        .disabled(subjects.isEmpty)
    }
}

/// Edits attribution on the focus clock so breaks and pauses never count toward either topic.
struct TopicEditForm: View {
    @Environment(HistoryStore.self) private var store
    let topics: TopicTimeline
    let focused: Double
    var onCancel: () -> Void
    var onSave: (_ segment: Int, _ subject: UUID) -> Bool

    @State private var segment: Int
    @State private var destination: UUID?
    @State private var failed = false

    init(topics: TopicTimeline, focused: Double, onCancel: @escaping () -> Void,
         onSave: @escaping (Int, UUID) -> Bool) {
        self.topics = topics
        self.focused = focused
        self.onCancel = onCancel
        self.onSave = onSave
        _segment = State(initialValue: topics.changes.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if topics.subjectIDs.count > 1 {
                field("Segment") {
                    Picker("Segment", selection: $segment) {
                        ForEach(topics.subjectIDs.indices, id: \.self) { index in
                            Text(segmentLabel(index)).tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .handCursor()
                }
            } else {
                let current = store.subject(topics.initialSubjectID)
                HStack(spacing: Spacing.s) {
                    Text("Current topic")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: Spacing.xs)
                    SubjectDot(color: current?.color.color ?? .secondary)
                    Text(current?.name ?? "No topic")
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }

            let destinations = store.subjects
                .filter { $0.id != topics.subjectIDs[segment] }
            field("New topic") {
                if destinations.isEmpty {
                    Text("No other topics")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    TopicMenu(title: "New topic", subjects: destinations, selection: $destination)
                        .labelsHidden()
                }
            }

            if failed {
                Text("Couldn’t save the topic change. Close and reopen the editor to try again.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Divider()

            HStack(spacing: Spacing.s) {
                Spacer()
                Button(action: onCancel) {
                    Text("Cancel")
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.bordered)
                .handCursor()
                .keyboardShortcut(.cancelAction)
                Button("Save correction") {
                    guard let destination else { return }
                    failed = !onSave(segment, destination)
                }
                .buttonStyle(.borderedProminent)
                .pointerStyle(destination == nil ? .default : .link)
                .disabled(destination == nil)
            }
            .controlSize(.regular)
        }
        .onChange(of: segment) { _, _ in
            if destination == topics.subjectIDs[segment] { destination = nil }
            failed = false
        }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func segmentLabel(_ index: Int) -> String {
        let interval = topics.bounds(for: index, focused: focused)
        return "\(store.subjectName(topics.subjectIDs[index])) · \(offsetLabel(interval.lowerBound))–\(offsetLabel(interval.upperBound))"
    }

    private func offsetLabel(_ offset: Double) -> String {
        let seconds = Int(offset.rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
