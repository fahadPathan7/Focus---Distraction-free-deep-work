import AppKit
import SwiftUI

/// 4-pt spacing grid. Use only these values.
enum Spacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum Radius {
    static let chip: CGFloat = 6
    static let card: CGFloat = 10
    static let panel: CGFloat = 22
}

enum Motion {
    static let standard = Animation.smooth(duration: 0.3)
    static let quick = Animation.smooth(duration: 0.2)
}

/// The curated subject palette. System colors, so they adapt to light and dark mode.
nonisolated enum SubjectColor: String, CaseIterable, Codable, Sendable, Identifiable {
    case blue, indigo, purple, pink, orange, yellow, green, teal

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        }
    }
}

extension Font {
    /// The big popover timer: SF Pro Rounded with fixed-width digits.
    static let timerLarge = Font.system(size: 56, weight: .medium, design: .rounded).monospacedDigit()
    static let statValue = Font.system(.title2, design: .rounded, weight: .semibold).monospacedDigit()
}

extension Color {
    static let focusTint = Color.accentColor
    static let breakTint = Color.green
    static let warningTint = Color.orange
    static let targetMet = Color.green
    static let targetMissed = Color.red
}

/// Formatting helpers shared by every screen.
nonisolated enum Fmt {
    /// "32:14", or "1:02:03" past an hour. Rounds up so it reads 45:00 at the start and 00:00 at the end.
    static func timer(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    /// "2h 10m", "45m", "3h", "0m".
    static func duration(_ seconds: Double) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    /// "32 minutes 14 seconds" for VoiceOver.
    static func spoken(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        var parts: [String] = []
        if h > 0 { parts.append("\(h) hour\(h == 1 ? "" : "s")") }
        if m > 0 { parts.append("\(m) minute\(m == 1 ? "" : "s")") }
        if s > 0 || parts.isEmpty { parts.append("\(s) second\(s == 1 ? "" : "s")") }
        return parts.joined(separator: " ")
    }

    /// "3.5" hours with at most one decimal.
    static func hours(_ seconds: Double) -> String {
        let h = seconds / 3600
        return h.formatted(.number.precision(.fractionLength(0...1)))
    }

    static func rating(_ value: Double?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–"
    }

    /// Score with up to two decimal places ("56", "55.6", "55.59").
    static func score(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
}
