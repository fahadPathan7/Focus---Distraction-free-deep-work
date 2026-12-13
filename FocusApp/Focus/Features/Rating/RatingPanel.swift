import AppKit
import SwiftUI

final class RatingPanelController {
    private var panel: FloatingPanel?

    /// The visible rating panel, if any (other panels stack below it).
    var visibleWindow: NSWindow? { panel }

    func show(engine: SessionEngine, pending: PendingRating, subjectName: String, breakMinutes: Int?, onRate: @escaping (Int?) -> Void) {
        panel?.orderOut(nil)
        let view = RatingView(pending: pending, subjectName: subjectName, breakMinutes: breakMinutes,
                              engine: engine, onExtend: { [weak self] minutes in
            if engine.extend(sessionID: pending.sessionID, minutes: minutes) { self?.close() }
        }) { [weak self] rating in
            onRate(rating)
            self?.close()
        }
        let panel = FloatingPanel(rootView: view)
        self.panel = panel
        panel.present(at: .center)
    }

    func close() {
        panel?.dismiss()
        panel = nil
    }
}

struct RatingView: View {
    var pending: PendingRating
    var subjectName: String
    /// Set when a break started as this session ended.
    var breakMinutes: Int? = nil
    var engine: SessionEngine
    var onExtend: (Int) -> Void = { _ in }
    var onRate: (Int?) -> Void

    @State private var hovered: Int?

    private static let labels = [1: "Scattered", 3: "Okay", 5: "Deep focus"]

    var body: some View {
        VStack(spacing: Spacing.l) {
            if let breakMinutes {
                Label("Your \(breakMinutes)-min break has started", systemImage: "cup.and.saucer.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Color.breakTint)
                    .padding(.horizontal, Spacing.m)
                    .padding(.vertical, 6)
                    .background(Color.breakTint.opacity(0.14), in: Capsule())
            }
            VStack(spacing: Spacing.xs) {
                Text(pending.completed ? "Session complete" : "Session stopped")
                    .font(.title3.weight(.semibold))
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let intention = pending.intention {
                Text(intention).font(.callout.weight(.medium))
            }
            if let end = pending.resumable?.endsAt {
                TimelineView(.explicit([end, end.addingTimeInterval(SessionEngine.extensionWindow)])) { context in
                    let options = engine.extensionOptions(for: pending.sessionID, at: max(context.date, Date.now))
                    if !options.isEmpty {
                        HStack(spacing: Spacing.s) {
                            Text("Continue focusing?").font(.callout).foregroundStyle(.secondary)
                            ForEach(options, id: \.self) { minutes in
                                Button("+\(minutes) min") { onExtend(minutes) }
                                    .buttonStyle(.glass)
                                    .handCursor()
                            }
                        }
                    }
                }
            }

            Text("How focused were you?").font(.headline)
            HStack(spacing: Spacing.s) {
                ForEach(1...5, id: \.self) { value in
                    option(value)
                }
            }

            Button("Skip") { onRate(nil) }
                .buttonStyle(.plain)
                .handCursor()
                .font(.callout)
                .foregroundStyle(.secondary)
                .keyboardShortcut(.cancelAction)
                .help("Skip rating (Esc)")
        }
        .padding(Spacing.xl)
        .frame(width: 440)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .floatingPanelShadow()
    }

    private var subtitle: String {
        var parts = ["\(Fmt.duration(pending.focusedSeconds))", subjectName]
        if !pending.completed { parts.append("stopped early") }
        switch pending.continuedSlips {
        case 0: parts.append("no slips")
        case 1: parts.append("1 slip")
        default: parts.append("\(pending.continuedSlips) slips")
        }
        return parts.joined(separator: " · ")
    }

    private func option(_ value: Int) -> some View {
        let isHovered = hovered == value
        return Button {
            onRate(value)
        } label: {
            VStack(spacing: Spacing.xs) {
                Text("\(value)")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                Text(Self.labels[value] ?? " ")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(width: 68, height: 70)
            .background(isHovered ? Color.focusTint.opacity(0.2) : Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .scaleEffect(isHovered ? 1.04 : 1)
            .animation(Motion.quick, value: isHovered)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handCursor()
        .keyboardShortcut(KeyEquivalent(Character("\(value)")), modifiers: [])
        .onHover { hovered = $0 ? value : (hovered == value ? nil : hovered) }
        .accessibilityLabel("\(value) out of 5\(Self.labels[value].map { ", \($0)" } ?? "")")
        .help("Rate \(value) (press \(value))")
    }
}
