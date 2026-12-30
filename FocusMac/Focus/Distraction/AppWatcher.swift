import AppKit
import SwiftUI

/// Watches which app comes to the front. During an active focus session, a distracting app
/// gets one calm reminder. After "Continue anyway" (a slip) or "I need this" (not a slip)
/// it isn't warned again that session.
final class AppWatcher {
    private let engine: SessionEngine
    private let prefs: Preferences
    private let store: HistoryStore
    private let panel: WarningPanelController
    private var lastCalmApp: NSRunningApplication?
    /// Whether the session was running at the last change (see `sessionChanged`).
    private var wasFocusing = false
    private var observer: NSObjectProtocol?

    init(engine: SessionEngine, prefs: Preferences, store: HistoryStore, panel: WarningPanelController) {
        self.engine = engine
        self.prefs = prefs
        self.store = store
        self.panel = panel
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.activated(app) }
        }
    }

    /// Called after every state change. Nothing announces an app that is already in front, so a session
    /// that starts running over one (from the "Break's over" panel, say) is reminded straight away.
    func sessionChanged() {
        let focusing = engine.isActivelyFocusing
        defer { wasFocusing = focusing }
        guard focusing, !wasFocusing,
              let app = NSWorkspace.shared.frontmostApplication,
              let bundleID = app.bundleIdentifier, bundleID != Bundle.main.bundleIdentifier else { return }
        guard prefs.isDistracting(bundleID: bundleID) else {
            lastCalmApp = app
            return
        }
        warn(app, bundleID: bundleID)
    }

    private func activated(_ app: NSRunningApplication?) {
        guard let app, let bundleID = app.bundleIdentifier, bundleID != Bundle.main.bundleIdentifier else { return }

        guard prefs.isDistracting(bundleID: bundleID) else {
            // Switched away by themselves: that counts as going back.
            if let warned = panel.currentTarget {
                engine.recordSlip(kind: .app, target: warned, continued: false)
                panel.dismiss()
            }
            lastCalmApp = app
            return
        }

        warn(app, bundleID: bundleID)
    }

    /// Shows the reminder for a distracting app in front, unless this session already let it through.
    private func warn(_ app: NSRunningApplication, bundleID: String) {
        guard engine.isActivelyFocusing, !engine.hasContinued(bundleID), panel.currentTarget != bundleID,
              let run = engine.focusRun else { return }

        let name = prefs.distractingApps.first { $0.bundleID == bundleID }?.name ?? app.localizedName ?? "This app"
        let subtitle = "\(Int((run.remaining(at: .now) / 60).rounded(.up))) min left · \(store.subjectName(run.currentSubjectID))"
        panel.show(target: bundleID, appName: name, subtitle: subtitle,
                   onGoBack: { [weak self] in
                       guard let self else { return }
                       self.engine.recordSlip(kind: .app, target: bundleID, continued: false)
                       if let calm = self.lastCalmApp, !calm.isTerminated {
                           calm.activate()
                       } else {
                           app.hide()
                       }
                   },
                   onContinue: { [weak self] in
                       self?.engine.recordSlip(kind: .app, target: bundleID, continued: true)
                       app.activate()
                   },
                   onPurpose: { [weak self] in
                       self?.engine.allowTarget(bundleID, kind: .app)
                       app.activate()
                   })
    }
}

final class WarningPanelController {
    private var panel: FloatingPanel?
    private(set) var currentTarget: String?

    func show(target: String, appName: String, subtitle: String,
              onGoBack: @escaping () -> Void, onContinue: @escaping () -> Void,
              onPurpose: @escaping () -> Void) {
        panel?.orderOut(nil)
        currentTarget = target
        let view = WarningView(appName: appName, subtitle: subtitle,
                               onGoBack: { [weak self] in self?.dismiss(); onGoBack() },
                               onContinue: { [weak self] in self?.dismiss(); onContinue() },
                               onPurpose: { [weak self] in self?.dismiss(); onPurpose() })
        let panel = FloatingPanel(rootView: view)
        self.panel = panel
        panel.present(at: .center)
    }

    func dismiss() {
        currentTarget = nil
        panel?.dismiss()
        panel = nil
    }
}

struct WarningView: View {
    var appName: String
    var subtitle: String
    var onGoBack: () -> Void
    var onContinue: () -> Void
    var onPurpose: () -> Void

    @State private var hoveredBack = false
    @State private var hoveredPurpose = false
    @State private var hoveredContinue = false

    var body: some View {
        VStack(spacing: Spacing.l) {
            VStack(spacing: Spacing.m) {
                ZStack {
                    Circle()
                        .fill(Color.warningTint.opacity(0.14))
                        .frame(width: 48, height: 48)
                    Image(systemName: "hourglass")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.warningTint)
                }
                .accessibilityHidden(true)

                VStack(spacing: Spacing.s) {
                    Text("You're in a focus session")
                        .font(.title3.weight(.semibold))

                    Text(subtitle)
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Spacing.m)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.055), in: Capsule())

                    Text("\(appName) can wait until your break.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                .multilineTextAlignment(.center)
            }

            VStack(spacing: Spacing.m) {
                Button(action: onGoBack) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left")
                            .font(.caption.weight(.semibold))
                        Text("Go Back")
                    }
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(
                        Color.focusTint.opacity(hoveredBack ? 0.88 : 1),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .handCursor()
                .keyboardShortcut(.defaultAction)
                .onHover { hoveredBack = $0 }

                HStack(spacing: Spacing.s) {
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                    Text("or").font(.caption2.weight(.medium)).foregroundStyle(.tertiary)
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                }

                HStack(spacing: Spacing.s) {
                    secondaryChoice(
                        title: "I Need This",
                        hint: "For study · no slip",
                        icon: "book.closed",
                        hovered: hoveredPurpose,
                        hoverTint: .focusTint,
                        action: onPurpose
                    )
                    .onHover { hoveredPurpose = $0 }

                    secondaryChoice(
                        title: "Continue",
                        hint: "Counts as 1 slip",
                        icon: "arrow.uturn.right",
                        hovered: hoveredContinue,
                        hoverTint: .warningTint,
                        action: onContinue
                    )
                    .onHover { hoveredContinue = $0 }
                }
            }
        }
        .padding(Spacing.xl)
        .frame(width: 388)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .floatingPanelShadow()
    }

    private func secondaryChoice(
        title: String,
        hint: String,
        icon: String,
        hovered: Bool,
        hoverTint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(hovered ? hoverTint : .secondary)
                    Text(title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 8)
            .background(
                hovered ? hoverTint.opacity(0.13) : Color.primary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        hovered ? hoverTint.opacity(0.42) : Color.primary.opacity(0.1),
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
    }
}
