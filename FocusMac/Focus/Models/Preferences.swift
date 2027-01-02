import Foundation
import Observation

nonisolated enum AmbientSoundMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case off
    case brownNoise
    case softRain
    case gamma40Hz

    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: "Off"
        case .brownNoise: "Brown Noise"
        case .softRain: "Soft Rain"
        case .gamma40Hz: "40 Hz Gamma"
        }
    }
    var symbol: String {
        switch self {
        case .off: "speaker.slash"
        case .brownNoise: "waveform"
        case .softRain: "cloud.drizzle"
        case .gamma40Hz: "brain.head.profile"
        }
    }
}

nonisolated struct DistractingApp: Codable, Hashable, Identifiable, Sendable {
    var bundleID: String
    var name: String
    var id: String { bundleID }
}

nonisolated enum DistractionStrictness: String, CaseIterable, Codable, Sendable, Identifiable {
    case gentle
    case friction
    case strict

    var id: String { rawValue }

    var label: String {
        switch self {
        case .gentle: "Gentle"
        case .friction: "Friction"
        case .strict: "Strict Lock"
        }
    }

    var summary: String {
        switch self {
        case .gentle:
            "One calm reminder per session. Continue or I Need This unlocks it for the rest of the session."
        case .friction:
            "Full-screen blur, 10-second wait before Continue (2-min pass), and a short reason required for I Need This."
        case .strict:
            "Full-screen blur with no Continue button. Only topic exceptions, pre-start exceptions, or 1 emergency study pass (15s wait + reason)."
        }
    }

    var waitSeconds: Int {
        switch self {
        case .gentle: 0
        case .friction: 10
        case .strict: 15
        }
    }

    var allowsContinue: Bool { self != .strict }
    var usesFullScreenOverlay: Bool { self != .gentle }

    /// Timed pass duration in seconds when clicking Continue (`nil` = rest of session).
    var continuePassSeconds: TimeInterval? {
        switch self {
        case .gentle: nil
        case .friction: 2 * 60
        case .strict: nil
        }
    }

    var continuePassMinutes: Int? {
        continuePassSeconds.map { Int($0 / 60) }
    }

    /// Maximum emergency "I Need This" passes per session (`nil` = unlimited).
    var maxPurposePasses: Int? {
        switch self {
        case .gentle, .friction: nil
        case .strict: 1
        }
    }
}

/// A global shortcut in Carbon terms (key code + Carbon modifier flags).
nonisolated struct HotKeyCombo: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32
    var display: String

    /// ⌥⌘F  (kVK_ANSI_F = 3, cmdKey = 256, optionKey = 2048)
    static let standard = HotKeyCombo(keyCode: 3, modifiers: 256 | 2048, display: "⌥⌘F")
}

/// The daily goals and targets as they were when a weekly copy was made, so the copy holds everything.
nonisolated struct SettingsBackup: Codable, Equatable, Sendable {
    var goals: HabitBook
    var targets: GoalHistory
    var weeklyTopics: WeeklyTargets?

    /// The settings kept in a weekly copy; nil for an older copy without them.
    static func read(from folder: URL) -> SettingsBackup? {
        guard let data = try? Data(contentsOf: folder.appending(path: AutoBackup.settingsFile)) else { return nil }
        return try? JSONDecoder().decode(SettingsBackup.self, from: data)
    }
}

/// User settings, stored in UserDefaults.
@Observable
final class Preferences {
    @ObservationIgnored private let defaults: UserDefaults

    var weeklyTopics: WeeklyTargets { didSet { store(weeklyTopics, Keys.weeklyTopics) } }
    private(set) var goalHistory: GoalHistory { didSet { store(goalHistory, Keys.goalHistory) } }
    /// The five focus-length boxes in Settings (each editable), shown as the popover's length buttons.
    var focusPresets: [Int] { didSet { defaults.set(focusPresets, forKey: Keys.focusPresets) } }
    /// The five break-length boxes in Settings.
    var breakPresets: [Int] { didSet { defaults.set(breakPresets, forKey: Keys.breakPresets) } }
    /// The focus length last picked, which the menu keeps selected.
    var lastSessionMinutes: Int { didSet { defaults.set(lastSessionMinutes, forKey: Keys.lastSessionMinutes) } }
    /// Whether it was picked through "Custom".
    var lastLengthIsCustom: Bool { didSet { defaults.set(lastLengthIsCustom, forKey: Keys.lastLengthIsCustom) } }
    /// The break last picked (`noBreak` for none); it follows the session being run.
    var lastBreakMinutes: Int { didSet { defaults.set(lastBreakMinutes, forKey: Keys.lastBreakMinutes) } }

    var lastSubjectID: UUID? { didSet { defaults.set(lastSubjectID?.uuidString, forKey: Keys.lastSubject) } }
    var soundsOn: Bool { didSet { defaults.set(soundsOn, forKey: Keys.sounds) } }
    var ambientSound: AmbientSoundMode { didSet { defaults.set(ambientSound.rawValue, forKey: Keys.ambientSound) } }
    var idleCheckEnabled: Bool { didSet { defaults.set(idleCheckEnabled, forKey: Keys.idleCheckEnabled) } }
    var showTopicInMenuBar: Bool { didSet { defaults.set(showTopicInMenuBar, forKey: Keys.showTopicInMenuBar) } }
    var hotKeyEnabled: Bool { didSet { defaults.set(hotKeyEnabled, forKey: Keys.hotKeyEnabled) } }
    var hotKey: HotKeyCombo { didSet { store(hotKey, Keys.hotKey) } }
    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboarding) } }
    var goalCelebratedDay: Date? { didSet { defaults.set(goalCelebratedDay, forKey: Keys.celebrated) } }
    /// The study day the last goal was ticked on, for the one-time glow.
    var goalsCelebratedDay: Date? { didSet { defaults.set(goalsCelebratedDay, forKey: Keys.goalsCelebrated) } }
    var distractingApps: [DistractingApp] { didSet { store(distractingApps, Keys.apps) } }
    var distractingSites: [String] { didSet { defaults.set(distractingSites, forKey: Keys.sites) } }
    var distractionStrictness: DistractionStrictness {
        didSet { defaults.set(distractionStrictness.rawValue, forKey: Keys.distractionStrictness) }
    }
    var lockDistractionsDuringSession: Bool {
        didSet { defaults.set(lockDistractionsDuringSession, forKey: Keys.lockDistractionsDuringSession) }
    }
    /// Per-topic allowed exceptions: maps a topic UUID string to allowed app bundleIDs / normalized domains.
    var topicAllowedTargets: [String: [String]] {
        didSet { store(topicAllowedTargets, Keys.topicAllowedTargets) }
    }
    /// Shared secret with the browser extension. The app writes it into the installed copy, and only
    /// a request that carries it reaches the bridge.
    let bridgeToken: String

    // MARK: Daily goals (habits)

    /// The goals list and ticks. Called `habitBook` to keep it apart from the focus-time targets.
    var habitBook: HabitBook { didSet { store(habitBook, Keys.habits) } }
    var goalReminderOn: Bool { didSet { defaults.set(goalReminderOn, forKey: Keys.goalReminderOn) } }
    /// Minutes after midnight.
    var goalReminderMinutes: Int { didSet { defaults.set(goalReminderMinutes, forKey: Keys.goalReminderMinutes) } }
    /// Whether the menu shows the checklist or only its count.
    var goalsExpanded: Bool { didSet { defaults.set(goalsExpanded, forKey: Keys.goalsExpanded) } }

    // MARK: Daily targets

    func targetMinutes(on date: Date = StudyDay.today) -> Int { goalHistory.minutes(on: date) }
    func targetSeconds(on date: Date = StudyDay.today) -> Double { Double(targetMinutes(on: date) * 60) }

    /// The default for a weekday (1 = Sunday), as it applies today.
    func weekdayTarget(_ weekday: Int) -> Int { goalHistory.defaultMinutes(weekday: weekday, asOf: StudyDay.today) }

    /// Applies from today; earlier days keep their own target.
    func setWeekdayTarget(_ minutes: Int, weekday: Int) {
        goalHistory.setDefault(clampTarget(minutes), weekday: weekday, from: StudyDay.today)
    }

    /// Changes today only.
    func setTodayTarget(_ minutes: Int) { goalHistory.setTarget(clampTarget(minutes), on: StudyDay.today) }

    /// Only the current study day can be marked, so past days stay as they were.
    var isRestToday: Bool { goalHistory.isRest(StudyDay.today) }
    func setRestToday(_ on: Bool) { goalHistory.setRest(on, on: StudyDay.today) }

    // MARK: Weekly copies

    /// The goals and targets for a weekly copy. They live here, outside the history file the copy takes.
    var settingsForBackup: SettingsBackup { SettingsBackup(goals: habitBook, targets: goalHistory, weeklyTopics: weeklyTopics) }

    /// Puts back the goals and targets of a weekly copy, each only where nothing recorded here would be lost:
    /// a copy is up to a week old, and the history file is what gets damaged.
    func restore(from backup: SettingsBackup?) {
        guard let backup else { return }
        if habitBook.isFresh() { habitBook = backup.goals }
        if weeklyTopics.isEmpty, let saved = backup.weeklyTopics { weeklyTopics = saved }
        if goalHistory.isFresh { goalHistory = backup.targets }
    }

    private func clampTarget(_ minutes: Int) -> Int {
        min(GoalHistory.range.upperBound, max(GoalHistory.range.lowerBound, minutes))
    }

    /// Today's weekday default. Setting it applies to every day of the week (used by onboarding).
    var dailyGoalMinutes: Int {
        get { weekdayTarget(Calendar.current.component(.weekday, from: StudyDay.today)) }
        set { for weekday in 1...7 { setWeekdayTarget(newValue, weekday: weekday) } }
    }
    var dailyGoalSeconds: Double { Double(dailyGoalMinutes * 60) }

    static let standardFocusPresets = [20, 30, 45, 50, 60]
    static let standardBreakPresets = [5, 10, 15, 20, 30]
    static let standardSessionMinutes = 50
    static let standardBreakMinutes = 10

    static let breakRange = 5...30
    static let noBreak = 0
    /// Steppers move by this many minutes.
    static let lengthStep = 5

    /// The popover's buttons for a set of boxes: each length once, shortest first.
    static func menuOptions(_ presets: [Int]) -> [Int] { Array(Set(presets)).sorted() }

    /// The box closest to a remembered length (its box may have been edited since).
    static func nearest(_ value: Int, in presets: [Int]) -> Int {
        presets.min { abs($0 - value) < abs($1 - value) } ?? value
    }

    private static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(range.upperBound, max(range.lowerBound, value))
    }

    /// Stored boxes (clamped), topped up with standard ones if boxes were added since they were saved.
    private static func loadPresets(_ key: String, _ defaults: UserDefaults, standard: [Int],
                                    range: ClosedRange<Int>) -> [Int] {
        guard let stored = defaults.array(forKey: key) as? [Int], !stored.isEmpty,
              stored.count <= standard.count else { return standard }
        return stored.map { clamp($0, range) } + standard.dropFirst(stored.count)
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
        weeklyTopics = Self.load(WeeklyTargets.self, Keys.weeklyTopics, defaults) ?? WeeklyTargets()
        let goal = defaults.object(forKey: Keys.dailyGoal) as? Int ?? 180
        // Days recorded before targets were kept per day get the current one.
        let history = Self.load(GoalHistory.self, Keys.goalHistory, defaults) ?? GoalHistory(minutes: goal)
        goalHistory = history
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: Keys.goalHistory) }
        if let book = Self.load(HabitBook.self, Keys.habits, defaults) {
            habitBook = book
        } else {
            let starter = HabitBook.starter(on: .now)
            habitBook = starter
            // Only written when nothing was there, so unreadable data is never overwritten at launch.
            if defaults.data(forKey: Keys.habits) == nil, let data = try? JSONEncoder().encode(starter) {
                defaults.set(data, forKey: Keys.habits)
            }
        }
        goalReminderOn = defaults.object(forKey: Keys.goalReminderOn) as? Bool ?? true
        goalReminderMinutes = defaults.object(forKey: Keys.goalReminderMinutes) as? Int ?? 22 * 60
        goalsExpanded = defaults.object(forKey: Keys.goalsExpanded) as? Bool ?? true
        let focusPresets = Self.loadPresets(Keys.focusPresets, defaults, standard: Self.standardFocusPresets,
                                            range: Self.sessionRange)
        let breakPresets = Self.loadPresets(Keys.breakPresets, defaults, standard: Self.standardBreakPresets,
                                            range: Self.breakRange)
        self.focusPresets = focusPresets
        self.breakPresets = breakPresets
        lastSessionMinutes = Self.clampSession(defaults.object(forKey: Keys.lastSessionMinutes) as? Int ?? Self.standardSessionMinutes)
        lastLengthIsCustom = defaults.bool(forKey: Keys.lastLengthIsCustom)
        let storedBreak = defaults.object(forKey: Keys.lastBreakMinutes) as? Int ?? Self.standardBreakMinutes
        lastBreakMinutes = storedBreak == Self.noBreak ? Self.noBreak : Self.clamp(storedBreak, Self.breakRange)
        lastSubjectID = defaults.string(forKey: Keys.lastSubject).flatMap(UUID.init(uuidString:))
        soundsOn = defaults.object(forKey: Keys.sounds) as? Bool ?? true
        ambientSound = defaults.string(forKey: Keys.ambientSound).flatMap(AmbientSoundMode.init(rawValue:)) ?? .off
        idleCheckEnabled = defaults.object(forKey: Keys.idleCheckEnabled) as? Bool ?? true
        showTopicInMenuBar = defaults.object(forKey: Keys.showTopicInMenuBar) as? Bool ?? false
        hotKeyEnabled = defaults.object(forKey: Keys.hotKeyEnabled) as? Bool ?? true
        hotKey = Self.load(HotKeyCombo.self, Keys.hotKey, defaults) ?? .standard
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboarding)
        goalCelebratedDay = defaults.object(forKey: Keys.celebrated) as? Date
        goalsCelebratedDay = defaults.object(forKey: Keys.goalsCelebrated) as? Date
        distractingApps = Self.load([DistractingApp].self, Keys.apps, defaults) ?? Self.defaultApps
        distractingSites = defaults.stringArray(forKey: Keys.sites) ?? Self.defaultSites
        distractionStrictness = defaults.string(forKey: Keys.distractionStrictness)
            .flatMap(DistractionStrictness.init(rawValue:)) ?? .gentle
        lockDistractionsDuringSession = defaults.object(forKey: Keys.lockDistractionsDuringSession) as? Bool ?? true
        topicAllowedTargets = Self.load([String: [String]].self, Keys.topicAllowedTargets, defaults) ?? [:]
        bridgeToken = defaults.string(forKey: Keys.bridgeToken) ?? UUID().uuidString + UUID().uuidString
        defaults.set(bridgeToken, forKey: Keys.bridgeToken)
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

    /// Targets (bundle IDs and domains) explicitly allowed during sessions for `subjectID`.
    func allowedTargets(for subjectID: UUID) -> Set<String> {
        Set(topicAllowedTargets[subjectID.uuidString] ?? [])
    }

    func isTargetAllowed(_ target: String, for subjectID: UUID) -> Bool {
        allowedTargets(for: subjectID).contains(target)
    }

    func setTargetAllowed(_ target: String, allowed: Bool, for subjectID: UUID) {
        let key = subjectID.uuidString
        var list = topicAllowedTargets[key] ?? []
        if allowed {
            if !list.contains(target) { list.append(target) }
            topicAllowedTargets[key] = list
        } else {
            list.removeAll { $0 == target }
            if list.isEmpty {
                topicAllowedTargets.removeValue(forKey: key)
            } else {
                topicAllowedTargets[key] = list
            }
        }
    }

    func toggleTargetAllowed(_ target: String, for subjectID: UUID) {
        setTargetAllowed(target, allowed: !isTargetAllowed(target, for: subjectID), for: subjectID)
    }

    /// Topic IDs that allow `target` (app bundleID or normalized website domain).
    func allowedTopicIDs(for target: String) -> Set<UUID> {
        var result: Set<UUID> = []
        for (key, list) in topicAllowedTargets where list.contains(target) {
            if let id = UUID(uuidString: key) { result.insert(id) }
        }
        return result
    }

    private func store<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String, _ defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private enum Keys {
        static let weeklyTopics = "pref.weeklyTopics"
        static let habits = "pref.habits"
        static let goalReminderOn = "pref.goalReminderOn"
        static let goalReminderMinutes = "pref.goalReminderMinutes"
        static let goalsExpanded = "pref.goalsExpanded"
        static let dailyGoal = "pref.dailyGoalMinutes"
        static let goalHistory = "pref.goalHistory"
        static let lastSessionMinutes = "pref.lastSessionMinutes"
        static let lastBreakMinutes = "pref.lastBreakMinutes"
        static let lastLengthIsCustom = "pref.lastLengthIsCustom"
        static let focusPresets = "pref.focusPresets"
        static let breakPresets = "pref.breakPresets"
        static let lastSubject = "pref.lastSubjectID"
        static let sounds = "pref.soundsOn"
        static let ambientSound = "pref.ambientSound"
        static let idleCheckEnabled = "pref.idleCheckEnabled"
        static let showTopicInMenuBar = "pref.showTopicInMenuBar"
        static let hotKeyEnabled = "pref.hotKeyEnabled"
        static let hotKey = "pref.hotKey"
        static let onboarding = "pref.hasCompletedOnboarding"
        static let celebrated = "pref.goalCelebratedDay"
        static let goalsCelebrated = "pref.goalsCelebratedDay"
        static let apps = "pref.distractingApps"
        static let sites = "pref.distractingSites"
        static let distractionStrictness = "pref.distractionStrictness"
        static let lockDistractionsDuringSession = "pref.lockDistractionsDuringSession"
        static let topicAllowedTargets = "pref.topicAllowedTargets"
        static let bridgeToken = "pref.bridgeToken"
    }
}
