import AppKit

/// The menu bar item: a ring that fills as time passes, plus a fixed-width timer.
final class StatusItemController: NSObject {
    private let item: NSStatusItem
    private let engine: SessionEngine
    private var lastRender = ""
    private var ringCache: [String: NSImage] = [:]

    var onClick: (() -> Void)?
    var button: NSStatusBarButton? { item.button }

    init(engine: SessionEngine) {
        self.engine = engine
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        item.behavior = []
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked)
            button.imagePosition = .imageLeading
        }
        update()
    }

    @objc private func clicked() { onClick?() }

    func update() {
        guard let button = item.button else { return }
        let now = Date()
        let badge = engine.pendingRating != nil

        let image: NSImage
        let title: String
        let color: NSColor?
        let tint: NSColor?
        let spoken: String

        switch engine.phase {
        case .idle:
            image = ring(progress: nil, badge: badge)
            title = ""
            color = nil
            tint = nil
            spoken = badge ? "Focus, rating waiting" : "Focus"
        case .focusing(let run):
            let remaining = run.remaining(at: now)
            title = " " + Fmt.timer(remaining)
            if run.isPaused {
                image = symbol("pause.circle")
                color = .secondaryLabelColor
                spoken = "Focus paused, \(Fmt.spoken(remaining)) left"
            } else {
                image = ring(progress: run.progress(at: now), badge: badge)
                color = nil
                spoken = "Focusing, \(Fmt.spoken(remaining)) left"
            }
            tint = nil
        case .onBreak(let breakRun):
            let remaining = breakRun.remaining(at: now)
            image = symbol("cup.and.saucer.fill")
            title = " " + Fmt.timer(remaining)
            color = .systemGreen
            tint = .systemGreen
            spoken = "Break, \(Fmt.spoken(remaining)) left"
        }

        let key = "\(ObjectIdentifier(image).hashValue)|\(title)|\(color?.description ?? "")"
        guard key != lastRender else { return }
        lastRender = key

        button.image = image
        button.contentTintColor = tint
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium),
            .baselineOffset: 0.5,
        ]
        if let color { attributes[.foregroundColor] = color }
        button.attributedTitle = NSAttributedString(string: title, attributes: attributes)
        button.setAccessibilityLabel(spoken)
        button.toolTip = spoken
    }

    // MARK: - Images

    private func symbol(_ name: String) -> NSImage {
        if let cached = ringCache[name] { return cached }
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) ?? NSImage()
        image.isTemplate = true
        ringCache[name] = image
        return image
    }

    /// `nil` progress draws the idle ring (a plain circle).
    private func ring(progress: Double?, badge: Bool) -> NSImage {
        let step = progress.map { Int((min(max($0, 0), 1) * 48).rounded()) }
        let key = "ring|\(step.map(String.init) ?? "idle")|\(badge)"
        if let cached = ringCache[key] { return cached }
        let image = Self.renderRing(fraction: step.map { Double($0) / 48 }, badge: badge)
        ringCache[key] = image
        return image
    }

    static func renderRing(fraction: Double?, badge: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                         pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return NSImage() }
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: scale, y: scale) // Draw in points on the 2× (Retina) bitmap.
        let rect = NSRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5)
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let radius = rect.width / 2

        if let fraction {
            let track = NSBezierPath(ovalIn: rect)
            track.lineWidth = 2.4
            NSColor.black.withAlphaComponent(0.3).setStroke()
            track.stroke()
            if fraction > 0 {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                              endAngle: 90 - 360 * fraction, clockwise: true)
                arc.lineWidth = 2.4
                arc.lineCapStyle = .round
                NSColor.black.setStroke()
                arc.stroke()
            }
        } else {
            let circle = NSBezierPath(ovalIn: rect)
            circle.lineWidth = 2.2
            NSColor.black.setStroke()
            circle.stroke()
            let dot = NSBezierPath(ovalIn: NSRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6))
            NSColor.black.setFill()
            dot.fill()
        }

        if badge {
            NSColor.clear.setFill()
            let badgeRect = NSRect(x: size.width - 7, y: size.height - 7, width: 7, height: 7)
            context.cgContext.setBlendMode(.clear)
            NSBezierPath(ovalIn: badgeRect.insetBy(dx: -1, dy: -1)).fill()
            context.cgContext.setBlendMode(.normal)
            NSColor.black.setFill()
            NSBezierPath(ovalIn: badgeRect).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = true
        return image
    }
}
