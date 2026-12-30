import AppKit
import CoreGraphics
import SwiftUI

/// Watches system input idle time during an active focus session.
/// When the user returns from 10+ minutes of zero keyboard/mouse activity, gently asks
/// whether to keep the time (offline/paper study) or trim the idle minutes.
final class IdleMonitor {
    static let idleThreshold: TimeInterval = 10 * 60
    static let activeReturnThreshold: TimeInterval = 8

    private let engine: SessionEngine
    private let prefs: Preferences
    private let store: HistoryStore
    private let idleSecondsProvider: () -> TimeInterval
    private let onPrompt: (_ idleSeconds: TimeInterval, _ subjectName: String) -> Void

    private var trackedSessionID: UUID?
    private var peakIdleSeconds: TimeInterval = 0
    private var wasOverThreshold = false
    private var timer: Timer?

    init(
        engine: SessionEngine,
        prefs: Preferences,
        store: HistoryStore,
        idleSecondsProvider: @escaping () -> TimeInterval = IdleMonitor.systemIdleSeconds,
        onPrompt: @escaping (_ idleSeconds: TimeInterval, _ subjectName: String) -> Void
    ) {
        self.engine = engine
        self.prefs = prefs
        self.store = store
        self.idleSecondsProvider = idleSecondsProvider
        self.onPrompt = onPrompt
    }

    nonisolated static func systemIdleSeconds() -> TimeInterval {
        guard let anyEvent = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
    }

    func sessionChanged() {
        guard prefs.idleCheckEnabled, engine.isActivelyFocusing, let run = engine.focusRun else {
            resetTracking()
            stopTimer()
            return
        }
        if trackedSessionID != run.sessionID {
            resetTracking()
            trackedSessionID = run.sessionID
        }
        startTimerIfNeeded()
    }

    /// Evaluates current system idle time; exposed for deterministic unit testing.
    func checkNow() {
        guard prefs.idleCheckEnabled, engine.isActivelyFocusing, let run = engine.focusRun else {
            resetTracking()
            return
        }
        if trackedSessionID != run.sessionID {
            resetTracking()
            trackedSessionID = run.sessionID
        }

        let idle = max(0, idleSecondsProvider())
        if idle >= Self.idleThreshold {
            wasOverThreshold = true
            peakIdleSeconds = max(peakIdleSeconds, idle)
        } else if wasOverThreshold, idle <= Self.activeReturnThreshold {
            let captured = min(peakIdleSeconds, run.focused(at: .now))
            wasOverThreshold = false
            peakIdleSeconds = 0
            if captured >= 60 {
                onPrompt(captured, store.subjectName(run.currentSubjectID))
            }
        }
    }

    private func resetTracking() {
        trackedSessionID = nil
        peakIdleSeconds = 0
        wasOverThreshold = false
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkNow() }
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

final class IdleReturnPanelController {
    private let panels = FloatingPanelGroup()

    func show(idleSeconds: TimeInterval, subjectName: String,
              onKeep: @escaping () -> Void, onTrim: @escaping () -> Void) {
        panels.show {
            IdleReturnView(idleSeconds: idleSeconds, subjectName: subjectName,
                           onKeep: { [weak self] in
                               guard let self, self.panels.isVisible else { return }
                               self.dismiss()
                               onKeep()
                           },
                           onTrim: { [weak self] in
                               guard let self, self.panels.isVisible else { return }
                               self.dismiss()
                               onTrim()
                           })
        }
    }

    func dismiss() {
        panels.dismiss()
    }
}

struct IdleReturnView: View {
    var idleSeconds: TimeInterval
    var subjectName: String
    var onKeep: () -> Void
    var onTrim: () -> Void

    var body: some View {
        let idleLabel = Fmt.duration(idleSeconds)
        VStack(spacing: Spacing.l) {
            ZStack {
                Circle()
                    .fill(Color.focusTint.opacity(0.14))
                    .frame(width: 48, height: 48)
                Image(systemName: "book.pages")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.focusTint)
            }
            .accessibilityHidden(true)

            VStack(spacing: Spacing.xs) {
                Text("Welcome back")
                    .font(.title3.weight(.semibold))
                Text("No Mac activity for \(idleLabel) · \(subjectName)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text("Were you studying offline (reading or paper notes)?")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
            .multilineTextAlignment(.center)

            VStack(spacing: Spacing.s) {
                Button(action: onKeep) {
                    VStack(spacing: 1) {
                        Text("Keep \(idleLabel) as Study")
                            .fontWeight(.semibold)
                        Text("I was studying away from the screen")
                            .font(.caption2)
                            .opacity(0.85)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .handCursor()
                .keyboardShortcut(.defaultAction)

                Button(action: onTrim) {
                    VStack(spacing: 1) {
                        Text("Trim \(idleLabel) Idle Time")
                        Text("Subtract away time from this session")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .handCursor()
            }
            .controlSize(.large)
        }
        .padding(Spacing.xl)
        .frame(width: 380)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .floatingPanelShadow()
    }
}
