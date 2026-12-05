import Foundation
import Observation

nonisolated struct DistractingApp: Codable, Hashable, Identifiable, Sendable {
    var bundleID: String
    var name: String
    var id: String { bundleID }
}

/// A global shortcut in Carbon terms (key code + Carbon modifier flags).
nonisolated struct HotKeyCombo: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32
    var display: String

    /// ⌥⌘F  (kVK_ANSI_F = 3, cmdKey = 256, optionKey = 2048)
    static let standard = HotKeyCombo(keyCode: 3, modifiers: 256 | 2048, display: "⌥⌘F")
}

/// User settings, stored in UserDefaults.
@Observable
final class Preferences {
    @ObservationIgnored private let defaults: UserDefaults

    var dailyGoalMinutes: Int { didSet { defaults.set(dailyGoalMinutes, forKey: Keys.dailyGoal) } }
    /// The five focus-length boxes in Settings (each editable), shown as the popover's length buttons.
    var focusPresets: [Int] { didSet { defaults.set(focusPresets, forKey: Keys.focusPresets) } }
    /// Which focus box is the default (selected when the popover opens).
    var defaultFocusIndex: Int { didSet { defaults.set(defaultFocusIndex, forKey: Keys.defaultFocusIndex) } }
    /// The three break-length boxes in Settings.
    var breakPresets: [Int] { didSet { defaults.set(breakPresets, forKey: Keys.breakPresets) } }
    var defaultBreakIndex: Int { didSet { defaults.set(defaultBreakIndex, forKey: Keys.defaultBreakIndex) } }
    /// The length of the last session you started ("Start Next Session" repeats it).
    var lastSessionMinutes: Int { didSet { defaults.set(lastSessionMinutes, forKey: Keys.lastSessionMinutes) } }
    /// The break chosen for the last session started; used when that session's break begins.
    var lastBreakMinutes: Int { didSet { defaults.set(lastBreakMinutes, forKey: Keys.lastBreakMinutes) } }

    var defaultSessionMinutes: Int { focusPresets[min(max(0, defaultFocusIndex), focusPresets.count - 1)] }
    var defaultBreakMinutes: Int { breakPresets[min(max(0, defaultBreakIndex), breakPresets.count - 1)] }
    var lastSubjectID: UUID? { didSet { defaults.set(lastSubjectID?.uuidString, forKey: Keys.lastSubject) } }
    var soundsOn: Bool { didSet { defaults.set(soundsOn, forKey: Keys.sounds) } }
    var hotKeyEnabled: Bool { didSet { defaults.set(hotKeyEnabled, forKey: Keys.hotKeyEnabled) } }
    var hotKey: HotKeyCombo { didSet { store(hotKey, Keys.hotKey) } }
    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboarding) } }
    var goalCelebratedDay: Date? { didSet { defaults.set(goalCelebratedDay, forKey: Keys.celebrated) } }
    var distractingApps: [DistractingApp] { didSet { store(distractingApps, Keys.apps) } }
    var distractingSites: [String] { didSet { defaults.set(distractingSites, forKey: Keys.sites) } }

    var dailyGoalSeconds: Double { Double(dailyGoalMinutes * 60) }

    static let standardFocusPresets = [20, 30, 45, 50, 60]
    static let standardFocusIndex = 3 // 50
    static let standardBreakPresets = [5, 10, 15]
    static let standardBreakIndex = 1 // 10
    static let standardSessionMinutes = 50

    static let breakRange = 5...30
    /// Steppers move by this many minutes.
    static let lengthStep = 5

    /// The popover's buttons for a set of boxes: each length once, shortest first.
    static func menuOptions(_ presets: [Int]) -> [Int] { Array(Set(presets)).sorted() }

    private static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(range.upperBound, max(range.lowerBound, value))
    }

    /// Stored boxes if valid (right count, clamped), else the standard ones.
    private static func loadPresets(_ key: String, _ defaults: UserDefaults, standard: [Int],
                                    range: ClosedRange<Int>) -> [Int] {
        guard let stored = defaults.array(forKey: key) as? [Int], stored.count == standard.count else { return standard }
        return stored.map { clamp($0, range) }
    }

    /// Stored default box; otherwise the box matching an older single default setting; otherwise the standard one.
    private static func loadIndex(_ key: String, legacyKey: String, presets: [Int], standard: Int,
                                  _ defaults: UserDefaults) -> Int {
        if let index = defaults.object(forKey: key) as? Int, presets.indices.contains(index) { return index }
        if let legacy = defaults.object(forKey: legacyKey) as? Int, let index = presets.firstIndex(of: legacy) { return index }
        return standard
    }

    /// The next multiple of `step` in the direction of `delta`, kept inside `range` (47 → 50 up, 45 down).
    static func stepped(_ value: Int, by delta: Int, step: Int = lengthStep, in range: ClosedRange<Int>) -> Int {
        guard delta != 0 else { return value }
        let next = delta > 0 ? (value / step + 1) * step : ((value + step - 1) / step - 1) * step
        return min(range.upperBound, max(range.lowerBound, next))
    }

    /// Allowed focus session length, in minutes.
    static let sessionRange = 15...90

    static func clampSession(_ minutes: Int) -> Int { clamp(minutes, sessionRange) }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        dailyGoalMinutes = defaults.object(forKey: Keys.dailyGoal) as? Int ?? 180
        let focusPresets = Self.loadPresets(Keys.focusPresets, defaults, standard: Self.standardFocusPresets,
                                            range: Self.sessionRange)
        let breakPresets = Self.loadPresets(Keys.breakPresets, defaults, standard: Self.standardBreakPresets,
                                            range: Self.breakRange)
        self.focusPresets = focusPresets
        self.breakPresets = breakPresets
        defaultFocusIndex = Self.loadIndex(Keys.defaultFocusIndex, legacyKey: Keys.legacyDefaultSession,
                                           presets: focusPresets, standard: Self.standardFocusIndex, defaults)
        let breakIndex = Self.loadIndex(Keys.defaultBreakIndex, legacyKey: Keys.legacyBreak,
                                        presets: breakPresets, standard: Self.standardBreakIndex, defaults)
        defaultBreakIndex = breakIndex
        lastSessionMinutes = Self.clampSession(defaults.object(forKey: Keys.lastSessionMinutes) as? Int ?? Self.standardSessionMinutes)
        lastBreakMinutes = Self.clamp(defaults.object(forKey: Keys.lastBreakMinutes) as? Int
                                      ?? breakPresets[breakIndex], Self.breakRange)
        lastSubjectID = defaults.string(forKey: Keys.lastSubject).flatMap(UUID.init(uuidString:))
        soundsOn = defaults.object(forKey: Keys.sounds) as? Bool ?? true
        hotKeyEnabled = defaults.object(forKey: Keys.hotKeyEnabled) as? Bool ?? true
        hotKey = Self.load(HotKeyCombo.self, Keys.hotKey, defaults) ?? .standard
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboarding)
        goalCelebratedDay = defaults.object(forKey: Keys.celebrated) as? Date
        distractingApps = Self.load([DistractingApp].self, Keys.apps, defaults) ?? Self.defaultApps
        distractingSites = defaults.stringArray(forKey: Keys.sites) ?? Self.defaultSites
    }

    static let defaultApps: [DistractingApp] = [
        DistractingApp(bundleID: "net.whatsapp.WhatsApp", name: "WhatsApp"),
        DistractingApp(bundleID: "com.hnc.Discord", name: "Discord"),
        DistractingApp(bundleID: "ru.keepcoder.Telegram", name: "Telegram"),
        DistractingApp(bundleID: "com.apple.MobileSMS", name: "Messages"),
    ]

    static let defaultSites = [
        "facebook.com", "instagram.com", "x.com", "twitter.com", "reddit.com", "tiktok.com", "netflix.com",
    ]

    func isDistracting(bundleID: String) -> Bool {
        distractingApps.contains { $0.bundleID == bundleID }
    }

    private func store<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String, _ defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private enum Keys {
        static let dailyGoal = "pref.dailyGoalMinutes"
        static let lastSessionMinutes = "pref.lastSessionMinutes"
        static let lastBreakMinutes = "pref.lastBreakMinutes"
        static let focusPresets = "pref.focusPresets"
        static let defaultFocusIndex = "pref.defaultFocusIndex"
        static let breakPresets = "pref.breakPresets"
        static let defaultBreakIndex = "pref.defaultBreakIndex"
        static let legacyDefaultSession = "pref.defaultSessionMinutes"
        static let legacyBreak = "pref.breakMinutes"
        static let lastSubject = "pref.lastSubjectID"
        static let sounds = "pref.soundsOn"
        static let hotKeyEnabled = "pref.hotKeyEnabled"
        static let hotKey = "pref.hotKey"
        static let onboarding = "pref.hasCompletedOnboarding"
        static let celebrated = "pref.goalCelebratedDay"
        static let apps = "pref.distractingApps"
        static let sites = "pref.distractingSites"
    }
}
