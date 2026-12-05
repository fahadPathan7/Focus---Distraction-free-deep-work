import SwiftUI

struct FocusingView: View {
    @Environment(SessionEngine.self) private var engine
    @Environment(HistoryStore.self) private var store
    var run: FocusRun

    var body: some View {
        let subject = store.subject(run.subjectID)
        VStack(spacing: Spacing.l) {
            HStack(spacing: Spacing.s) {
                SubjectDot(color: subject?.color.color ?? .secondary, size: 10)
                Text(subject?.name ?? "Focus")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                StatePill(text: run.isPaused ? "Paused" : "Focus",
                          tint: run.isPaused ? .secondary : .focusTint)
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                TimerDial(remaining: run.remaining(at: context.date),
                          progress: run.progress(at: context.date),
                          caption: "of \(run.plannedMinutes) min",
                          tint: .focusTint,
                          dimmed: run.isPaused)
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
                .keyboardShortcut(.space, modifiers: [])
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
        .padding(Spacing.l)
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

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = breakRun.remaining(at: context.date)
                TimerDial(remaining: remaining,
                          progress: breakRun.duration > 0 ? 1 - remaining / breakRun.duration : 1,
                          caption: "break",
                          tint: .breakTint)
            }
            .padding(.vertical, Spacing.xs)

            Text(suggestion)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: Spacing.m) {
                Button("Skip Break") { engine.skipBreak() }
                    .buttonStyle(.glass)
                    .handCursor()
                Button(action: startNext) {
                    Text("Start Next Session").frame(maxWidth: .infinity)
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
        engine.startFocus(subjectID: subject, minutes: prefs.lastSessionMinutes)
    }
}
