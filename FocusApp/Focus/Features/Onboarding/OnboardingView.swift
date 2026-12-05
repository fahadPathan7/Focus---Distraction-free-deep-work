import SwiftUI

/// A short, skippable three-step welcome.
struct OnboardingView: View {
    var onFinish: () -> Void

    @Environment(Preferences.self) private var prefs
    @Environment(HistoryStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var step = 0
    @State private var newSubject = ""

    private let stepCount = 4

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch step {
                case 0: goalStep
                case 1: subjectsStep
                case 2: distractionsStep
                default: readyStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, Spacing.xxl)
            .padding(.top, Spacing.xxl + Spacing.l)
            .transition(.opacity)
            .id(step)

            HStack {
                if step < stepCount - 1 {
                    Button("Skip") { finish() }
                        .buttonStyle(.borderless)
                        .handCursor()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                pageDots
                Spacer()
                if step > 0, step < stepCount - 1 {
                    Button("Back") { withAnimation(Motion.standard) { step -= 1 } }
                        .handCursor()
                }
                Button(step == stepCount - 1 ? "Start Using Focus" : "Continue") {
                    if step == stepCount - 1 { finish() } else { withAnimation(Motion.standard) { step += 1 } }
                }
                .buttonStyle(.glassProminent)
                .handCursor()
                .keyboardShortcut(.defaultAction)
                .disabled(step == 1 && store.activeSubjects.isEmpty)
            }
            .controlSize(.large)
            .padding(Spacing.xl)
        }
        .frame(width: 520, height: 460)
    }

    // MARK: - Steps

    private var goalStep: some View {
        @Bindable var prefs = prefs
        return VStack(spacing: Spacing.l) {
            header("target", "Set your daily goal",
                   "How many hours do you want to focus each day? Start realistic. You can change it anytime.")
            HStack(spacing: Spacing.l) {
                Button { adjustGoal(-30) } label: { Image(systemName: "minus") }
                    .buttonStyle(.glass)
                    .handCursor()
                    .accessibilityLabel("Decrease goal")
                Text(Fmt.duration(prefs.dailyGoalSeconds))
                    .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .frame(minWidth: 140)
                Button { adjustGoal(30) } label: { Image(systemName: "plus") }
                    .buttonStyle(.glass)
                    .handCursor()
                    .accessibilityLabel("Increase goal")
            }
            .controlSize(.large)
            .padding(.top, Spacing.s)
        }
    }

    private var subjectsStep: some View {
        VStack(spacing: Spacing.l) {
            header("books.vertical", "What are you studying?",
                   "Add one to five subjects. Each session is tagged with one, so you can see where your time goes.")
            HStack {
                TextField("e.g. Math", text: $newSubject)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addSubject)
                Button("Add", action: addSubject)
                    .handCursor()
                    .disabled(newSubject.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .frame(width: 320)
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(store.activeSubjects) { subject in
                    HStack(spacing: 6) {
                        SubjectDot(color: subject.color.color)
                        Text(subject.name)
                        Button {
                            store.remove(subject.id)
                        } label: {
                            Image(systemName: "xmark").font(.caption2.weight(.bold))
                        }
                        .buttonStyle(.plain)
                        .handCursor()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Remove \(subject.name)")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(subject.color.color.opacity(0.15),
                                in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                }
            }
            .frame(width: 400)
        }
    }

    private var distractionsStep: some View {
        VStack(spacing: Spacing.l) {
            header("hourglass", "Optional: catch distractions",
                   "During a session, Focus gently reminds you when you open a distracting app or website. Nothing is blocked.")
            VStack(alignment: .leading, spacing: Spacing.s) {
                Label("Apps: \(prefs.distractingApps.map(\.name).joined(separator: ", "))", systemImage: "app")
                Label("Sites: \(prefs.distractingSites.prefix(4).joined(separator: ", "))…", systemImage: "globe")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            HStack {
                Button("Edit Lists…") { router.openSettings(.distractions) }
                Button("Set Up Edge Extension…") { router.revealExtension() }
            }
            .handCursor()
            Text("For Edge: open edge://extensions, turn on Developer mode, click Load unpacked, and pick the folder that opens.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var readyStep: some View {
        VStack(spacing: Spacing.l) {
            header("checkmark.circle", "You're ready",
                   "Focus lives in your menu bar. Click it (or press \(prefs.hotKey.display)), pick a subject, and press Return.")
            Image(systemName: "arrow.up")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Color.focusTint)
                .symbolEffect(.bounce, options: .repeat(2))
        }
    }

    // MARK: - Pieces

    private func header(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: Spacing.m) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(Color.focusTint)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)
            Text(title)
                .font(.title.weight(.semibold))
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var pageDots: some View {
        HStack(spacing: 6) {
            ForEach(0..<stepCount, id: \.self) { index in
                Circle()
                    .fill(index == step ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(step + 1) of \(stepCount)")
    }

    private func adjustGoal(_ delta: Int) {
        withAnimation(Motion.quick) {
            prefs.dailyGoalMinutes = min(720, max(30, prefs.dailyGoalMinutes + delta))
        }
    }

    private func addSubject() {
        store.addSubject(name: newSubject)
        newSubject = ""
    }

    private func finish() {
        if store.activeSubjects.isEmpty { store.addSubject(name: "General") }
        onFinish()
    }
}
