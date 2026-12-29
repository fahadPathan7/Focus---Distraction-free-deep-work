#!/usr/bin/env swift
// Draws the app icon (macOS rounded-square grid) and the browser extension icons.
// Usage: swift scripts/make_icons.swift
import AppKit
import CoreGraphics

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let appIconDir = root.appending(path: "FocusMac/Focus/Resources/Assets.xcassets/AppIcon.appiconset")
let extIconDir = root.appending(path: "extension/icons")

func render(_ px: Int, _ draw: (CGContext, CGFloat) -> Void) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    draw(ctx, CGFloat(px))
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// A ring: soft track + progress arc starting at 12 o'clock, clockwise.
func ring(_ ctx: CGContext, center: CGPoint, radius: CGFloat, width: CGFloat,
          track: CGColor, arc: CGColor, fraction: CGFloat) {
    ctx.setLineWidth(width)
    ctx.setLineCap(.round)
    ctx.setStrokeColor(track)
    ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()
    ctx.setStrokeColor(arc)
    ctx.addArc(center: center, radius: radius, startAngle: .pi / 2,
               endAngle: .pi / 2 - .pi * 2 * fraction, clockwise: true)
    ctx.strokePath()
}

// MARK: - App icon

func appIcon(_ ctx: CGContext, _ s: CGFloat) {
    let scale = s / 1024
    let inset = 100 * scale
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let shape = CGPath(roundedRect: rect, cornerWidth: 185 * scale, cornerHeight: 185 * scale, transform: nil)

    // Soft drop shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 28 * scale, color: color(0x000000, 0.28))
    ctx.addPath(shape)
    ctx.setFillColor(color(0x4B5BD6))
    ctx.fillPath()
    ctx.restoreGState()

    // Calm indigo → blue gradient.
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [color(0x6F7BF7), color(0x3B5BDB), color(0x2D4BC4)] as CFArray,
                              locations: [0, 0.6, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: rect.minX, y: rect.maxY),
                           end: CGPoint(x: rect.maxX, y: rect.minY), options: [])
    // Gentle top highlight.
    let highlight = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                               colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)] as CFArray,
                               locations: [0, 1])!
    ctx.drawLinearGradient(highlight, start: CGPoint(x: rect.midX, y: rect.maxY),
                           end: CGPoint(x: rect.midX, y: rect.midY), options: [])
    ctx.restoreGState()

    // The focus ring.
    let center = CGPoint(x: s / 2, y: s / 2)
    ring(ctx, center: center, radius: 250 * scale, width: 64 * scale,
         track: color(0xFFFFFF, 0.24), arc: color(0xFFFFFF), fraction: 0.72)
    // Center dot.
    ctx.setFillColor(color(0xFFFFFF, 0.95))
    let dot = 44 * scale
    ctx.fillEllipse(in: CGRect(x: center.x - dot / 2, y: center.y - dot / 2, width: dot, height: dot))
}

let appSizes: [(points: Int, scale: Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2),
                                              (256, 1), (256, 2), (512, 1), (512, 2)]
var images: [[String: String]] = []
for (points, scale) in appSizes {
    let px = points * scale
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try render(px, appIcon).write(to: appIconDir.appending(path: name))
    images.append(["idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)", "filename": name])
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: appIconDir.appending(path: "Contents.json"))
print("App icon written")

// MARK: - Extension icons

try FileManager.default.createDirectory(at: extIconDir, withIntermediateDirectories: true)
for size in [16, 32, 48, 128] {
    for (variant, arcColor, fraction) in [("idle", color(0x8E8E93), CGFloat(0)), ("active", color(0x3B5BDB), CGFloat(0.72))] {
        let data = render(size) { ctx, s in
            let width = max(2, s * 0.13)
            ring(ctx, center: CGPoint(x: s / 2, y: s / 2), radius: s / 2 - width / 2 - s * 0.06, width: width,
                 track: variant == "idle" ? color(0x8E8E93) : color(0x3B5BDB, 0.25),
                 arc: arcColor, fraction: fraction)
            let dot = s * 0.18
            ctx.setFillColor(variant == "idle" ? color(0x8E8E93) : color(0x3B5BDB))
            ctx.fillEllipse(in: CGRect(x: s / 2 - dot / 2, y: s / 2 - dot / 2, width: dot, height: dot))
        }
        try data.write(to: extIconDir.appending(path: "\(variant)-\(size).png"))
    }
}
print("Extension icons written")
