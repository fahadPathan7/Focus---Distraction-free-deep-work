import AppKit
import SwiftUI

/// Urgency phase for the floating break countdown based on remaining time.
nonisolated enum BreakCountdownUrgency: Equatable, Sendable {
    /// More than 2 minutes left.
    case calm
    /// 2 minutes or less left (and more than 1 minute).
    case soon
    /// 1 minute or less left.
    case final

    init(remainingSeconds: Double) {
        if remainingSeconds <= 60 {
            self = .final
        } else if remainingSeconds <= 120 {
            self = .soon
        } else {
            self = .calm
        }
    }

    @MainActor var tint: Color {
        switch self {
        case .calm: .breakTint
        case .soon: .warningTint
        case .final: .targetMissed
        }
    }
}

/// Floats a calm break countdown on every connected screen after the rating panel closes.
final class BreakCountdownPanelController {
    private let panels = FloatingPanelGroup()

    var isVisible: Bool { panels.isVisible }

    func show(engine: SessionEngine) {
        guard engine.breakRun != nil else {
            dismiss()
            return
        }
        panels.show(placement: { _ in .topCenter }) {
            BreakCountdownView(engine: engine) { [weak self] in
                self?.dismiss()
            }
        }
    }

    func dismiss() {
        panels.dismiss()
    }
}

struct BreakCountdownView: View {
    var engine: SessionEngine
    var onHide: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let breakRun = engine.breakRun {
                let remaining = breakRun.remaining(at: context.date)
                let progress = breakRun.duration > 0 ? min(1, max(0, 1 - remaining / breakRun.duration)) : 1
                let urgency = BreakCountdownUrgency(remainingSeconds: remaining)
                let tint = urgency.tint

                VStack(spacing: Spacing.m) {
                    HStack(spacing: Spacing.s) {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(tint)
                        Text("Break")
                            .font(.callout.weight(.semibold))
                        Spacer()
                        Button("Hide", action: onHide)
                            .buttonStyle(.glass)
                            .controlSize(.small)
                            .handCursor()
                            .keyboardShortcut(.cancelAction)
                            .help("Hide countdown (Esc). Break keeps running in the menu bar.")
                    }

                    VStack(spacing: 4) {
                        Text(Fmt.timer(remaining))
                            .font(.system(size: 46, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(tint)
                            .contentTransition(.numericText(countsDown: true))
                            .lineLimit(1)
                            .accessibilityLabel("\(Fmt.spoken(remaining)) left in break")
                        Text("Ends at \(breakRun.endsAt.formatted(date: .omitted, time: .shortened))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(tint.opacity(0.18))
                            Capsule()
                                .fill(tint)
                                .frame(width: geo.size.width * progress)
                                .animation(reduceMotion ? nil : Motion.standard, value: progress)
                        }
                    }
                    .frame(height: 5)
                }
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.m)
                .frame(width: 260)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                        .strokeBorder(tint.opacity(urgency == .calm ? 0.18 : 0.42), lineWidth: 1)
                )
                .floatingPanelShadow()
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: urgency)
            }
        }
    }
}
