import AppKit
import SwiftUI

/// Watches which app comes to the front. During an active focus session, a distracting app
/// gets reminded (or locked behind a full-screen blurred overlay in Friction / Strict Lock mode),
/// unless allowed by the active topic, pre-start exceptions, a study pass, or an active timed pass.
final class AppWatcher {
    private let engine: SessionEngine
    private let prefs: Preferences
    private let store: HistoryStore
    private let panel: WarningPanelController
    private var lastCalmApp: NSRunningApplication?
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

    /// Called after every state change and timer tick. Catches apps already in front when a session starts,
    /// when a timed 2-min pass expires, or when the user switches to a topic that doesn't allow the app.
    func sessionChanged() {
        guard engine.isActivelyFocusing else {
            if panel.currentTarget != nil { panel.dismiss() }
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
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

    /// Shows the reminder/lock for a distracting app in front, unless currently allowed.
    private func warn(_ app: NSRunningApplication, bundleID: String) {
        guard engine.isActivelyFocusing, let run = engine.focusRun else { return }
        let topicAllowed = prefs.allowedTargets(for: run.currentSubjectID)
        if engine.isTargetAllowed(bundleID, topicAllowed: topicAllowed) {
            if panel.currentTarget == bundleID { panel.dismiss() }
            return
        }
        guard panel.currentTarget != bundleID else { return }

        let strictness = prefs.distractionStrictness
        let name = prefs.distractingApps.first { $0.bundleID == bundleID }?.name ?? app.localizedName ?? "This app"
        let subtitle = "\(Int((run.remaining(at: .now) / 60).rounded(.up))) min left · \(store.subjectName(run.currentSubjectID))"
        panel.show(target: bundleID,
                   appName: name,
                   subtitle: subtitle,
                   strictness: strictness,
                   canUsePurposePass: engine.canUsePurposePass,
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
                       guard let self, self.engine.allowTarget(bundleID, kind: .app) else { return }
                       app.activate()
                   })
    }
}

/// Full-screen blurred panel covering one display for Friction / Strict Lock app warnings.
private final class WarningOverlayPanel: NSPanel {
    init(screen: NSScreen, rootView: some View) {
        super.init(contentRect: screen.frame,
                   styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: rootView)
        host.frame = NSRect(origin: .zero, size: screen.frame.size)
        contentView = host
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func fadeIn() {
        alphaValue = 0
        orderFrontRegardless()
        makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.1 : 0.24
            animator().alphaValue = 1
        }
    }

    func fadeOut() {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.1 : 0.18
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.orderOut(nil) }
        })
    }
}

private struct WarningBlurBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .fullScreenUI
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

final class WarningPanelController {
    private var panel: FloatingPanel?
    private var fullScreenPanels: [WarningOverlayPanel] = []
    private(set) var currentTarget: String?

    func show(target: String,
              appName: String,
              subtitle: String,
              strictness: DistractionStrictness = .gentle,
              canUsePurposePass: Bool = true,
              onGoBack: @escaping () -> Void,
              onContinue: @escaping () -> Void,
              onPurpose: @escaping () -> Void) {
        clearWindows(animated: false)
        currentTarget = target

        let makeCard = { [weak self] in
            WarningView(appName: appName,
                        subtitle: subtitle,
                        strictness: strictness,
                        canUsePurposePass: canUsePurposePass,
                        onGoBack: { self?.dismiss(); onGoBack() },
                        onContinue: { self?.dismiss(); onContinue() },
                        onPurpose: { self?.dismiss(); onPurpose() })
        }

        if strictness.usesFullScreenOverlay {
            let screens = NSScreen.screens.isEmpty ? [NSScreen.main].compactMap { $0 } : NSScreen.screens
            fullScreenPanels = screens.map { screen in
                let overlay = ZStack {
                    WarningBlurBackdrop().ignoresSafeArea()
                    Color.black.opacity(0.24).ignoresSafeArea()
                    makeCard()
                }
                let panel = WarningOverlayPanel(screen: screen, rootView: overlay)
                panel.fadeIn()
                return panel
            }
        } else {
            let panel = FloatingPanel(rootView: makeCard())
            self.panel = panel
            panel.present(at: .center)
        }
    }

    func dismiss() {
        currentTarget = nil
        clearWindows(animated: true)
    }

    private func clearWindows(animated: Bool) {
        if let existing = panel {
            panel = nil
            animated ? existing.dismiss() : existing.orderOut(nil)
        }
        if !fullScreenPanels.isEmpty {
            let current = fullScreenPanels
            fullScreenPanels = []
            for p in current { animated ? p.fadeOut() : p.orderOut(nil) }
        }
    }
}

struct WarningView: View {
    var appName: String
    var subtitle: String
    var strictness: DistractionStrictness = .gentle
    var canUsePurposePass: Bool = true
    var onGoBack: () -> Void
    var onContinue: () -> Void
    var onPurpose: () -> Void

    @State private var hoveredBack = false
    @State private var hoveredPurpose = false
    @State private var hoveredContinue = false
    @State private var shownAt = Date()
    @State private var showReasonForm = false
    @State private var reason = ""
    @FocusState private var reasonFocused: Bool

    private var iconName: String {
        strictness == .strict ? "lock.shield.fill" : "hourglass"
    }

    private var badgeTint: Color {
        strictness == .strict ? .focusTint : .warningTint
    }

    private var trimmedReason: String {
        reason.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func secondsRemaining(at now: Date) -> Int {
        guard strictness.waitSeconds > 0 else { return 0 }
        let elapsed = max(0, now.timeIntervalSince(shownAt))
        return max(0, Int((Double(strictness.waitSeconds) - elapsed).rounded(.up)))
    }

    var body: some View {
        TimelineView(.periodic(from: shownAt, by: 0.5)) { context in
            let waitLeft = secondsRemaining(at: context.date)
            VStack(spacing: Spacing.l) {
                VStack(spacing: Spacing.m) {
                    ZStack {
                        Circle()
                            .fill(badgeTint.opacity(0.14))
                            .frame(width: 48, height: 48)
                        Image(systemName: iconName)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(badgeTint)
                    }
                    .accessibilityHidden(true)

                    VStack(spacing: Spacing.s) {
                        Text(strictness == .strict ? "Strict Lock · Focus session" : "You're in a focus session")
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

                    switch strictness {
                    case .gentle:
                        gentleActions
                    case .friction:
                        frictionActions(waitLeft: waitLeft)
                    case .strict:
                        strictActions(waitLeft: waitLeft)
                    }
                }
            }
            .padding(Spacing.xl)
            .frame(width: 400)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
            .floatingPanelShadow()
        }
    }

    // MARK: - Mode-specific actions

    private var gentleActions: some View {
        VStack(spacing: Spacing.m) {
            orDivider
            HStack(spacing: Spacing.s) {
                secondaryChoice(
                    title: "I Need This",
                    hint: "For study · no slip",
                    icon: "book.closed",
                    hovered: hoveredPurpose,
                    hoverTint: .focusTint,
                    disabled: false,
                    action: onPurpose
                )
                .onHover { hoveredPurpose = $0 }

                secondaryChoice(
                    title: "Continue",
                    hint: "Counts as 1 slip",
                    icon: "arrow.uturn.right",
                    hovered: hoveredContinue,
                    hoverTint: .warningTint,
                    disabled: false,
                    action: onContinue
                )
                .onHover { hoveredContinue = $0 }
            }
        }
    }

    private func frictionActions(waitLeft: Int) -> some View {
        VStack(spacing: Spacing.m) {
            orDivider
            if showReasonForm {
                reasonEntry(waitLeft: 0, buttonTitle: "Allow for this session")
            } else {
                HStack(spacing: Spacing.s) {
                    secondaryChoice(
                        title: "I Need This",
                        hint: "Requires short reason",
                        icon: "book.closed",
                        hovered: hoveredPurpose,
                        hoverTint: .focusTint,
                        disabled: false,
                        action: {
                            withAnimation(Motion.quick) { showReasonForm = true }
                            reasonFocused = true
                        }
                    )
                    .onHover { hoveredPurpose = $0 }

                    let passMins = strictness.continuePassMinutes ?? 2
                    secondaryChoice(
                        title: waitLeft > 0 ? "Wait \(waitLeft)s…" : "Continue",
                        hint: "\(passMins)-min pass · 1 slip",
                        icon: waitLeft > 0 ? "clock" : "arrow.uturn.right",
                        hovered: hoveredContinue && waitLeft == 0,
                        hoverTint: .warningTint,
                        disabled: waitLeft > 0,
                        action: onContinue
                    )
                    .onHover { hoveredContinue = $0 }
                }
            }
        }
    }

    private func strictActions(waitLeft: Int) -> some View {
        VStack(spacing: Spacing.s) {
            if canUsePurposePass {
                if showReasonForm {
                    orDivider
                    reasonEntry(waitLeft: waitLeft, buttonTitle: "Use emergency pass")
                } else {
                    Button {
                        withAnimation(Motion.quick) { showReasonForm = true }
                        reasonFocused = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "book.closed")
                                .font(.caption2)
                            Text("Need this for study? Emergency pass (1 left)")
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    }
                    .buttonStyle(.plain)
                    .handCursor()
                }
            } else {
                Text("Emergency study pass already used this session. Finish your session or wait for your break.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
        }
    }

    private func reasonEntry(waitLeft: Int, buttonTitle: String) -> some View {
        let ready = waitLeft == 0 && trimmedReason.count >= 2
        return VStack(spacing: Spacing.s) {
            TextField("Why do you need \(appName)? (e.g. group project)", text: $reason)
                .textFieldStyle(.plain)
                .font(.callout)
                .focused($reasonFocused)
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.focusTint.opacity(0.45), lineWidth: 1)
                )
                .onSubmit { if ready { onPurpose() } }

            HStack(spacing: Spacing.s) {
                Button("Cancel") {
                    withAnimation(Motion.quick) { showReasonForm = false; reason = "" }
                }
                .buttonStyle(.plain)
                .handCursor()
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)

                Spacer()

                Button {
                    if ready { onPurpose() }
                } label: {
                    Text(waitLeft > 0 ? "Wait \(waitLeft)s…" : buttonTitle)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(ready ? .white : .secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            ready ? Color.focusTint : Color.primary.opacity(0.08),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .handCursor()
                .disabled(!ready)
            }
        }
    }

    private var orDivider: some View {
        HStack(spacing: Spacing.s) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
            Text("or").font(.caption2.weight(.medium)).foregroundStyle(.tertiary)
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
        }
    }

    private func secondaryChoice(
        title: String,
        hint: String,
        icon: String,
        hovered: Bool,
        hoverTint: Color,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(hovered ? hoverTint : .secondary)
                    Text(title)
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(disabled ? .secondary : .primary)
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
            .opacity(disabled ? 0.65 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .disabled(disabled)
    }
}
