import Foundation

nonisolated enum SlipKind: String, Codable, Sendable {
    case app, website, youtubeShorts
}

/// A topic starts at an offset measured in focused time, excluding pauses.
nonisolated struct TopicChange: Codable, Hashable, Sendable {
    var offset: Double
    var subjectID: UUID
}

nonisolated struct TopicTimeline: Equatable, Sendable {
    var initialSubjectID: UUID?
    var changes: [TopicChange]

    var latestSubjectID: UUID? { changes.last?.subjectID ?? initialSubjectID }
    var subjectIDs: [UUID?] { [initialSubjectID] + changes.map { Optional($0.subjectID) } }

    func bounds(for segment: Int, focused: Double) -> Range<Double> {
        let start = segment == 0 ? 0 : changes[segment - 1].offset
        let end = segment == changes.count ? focused : changes[segment].offset
        return start..<max(start, end)
    }

    /// Relabels a whole session or one of its previously saved topic segments.
    mutating func correct(segment: Int, subjectID: UUID) -> Bool {
        guard subjectIDs.indices.contains(segment), subjectIDs[segment] != subjectID else { return false }
        if segment == 0 { initialSubjectID = subjectID }
        else { changes[segment - 1].subjectID = subjectID }

        // After a correction two neighboring intervals can have the same topic.
        var previous = initialSubjectID
        changes = changes.filter { change in
            defer { previous = change.subjectID }
            return change.subjectID != previous
        }
        return true
    }
}

nonisolated struct SlipDraft: Codable, Hashable, Sendable {
    var id = UUID()
    var at: Date
    var kind: SlipKind
    var target: String
    var continued: Bool
    /// "I need this": allowed for study, so it isn't a slip.
    var needed: Bool?
}

// Even a brief pause moves focused minutes into a different clock hour.
nonisolated struct FocusGap: Codable, Hashable, Sendable {
    var offset: Double
    var duration: Double
}

nonisolated struct PauseHistory: Codable {
    var offsets: [Double]
    var gaps: [FocusGap]
}

/// A focus session in progress. Time is derived from dates, never from counting ticks,
/// so it stays correct through sleep, App Nap and CPU load.
nonisolated struct FocusRun: Codable, Equatable, Sendable {
    var sessionID: UUID
    var subjectID: UUID
    var plannedSeconds: Double
    var startedAt: Date
    /// Start of the current running segment; `nil` while paused.
    var runningSince: Date?
    /// Focused seconds before the current segment.
    var accumulated: Double
    var slips: [SlipDraft] = []
    // Optional so a session saved by an earlier version still loads.
    var pausedAt: Date?
    var pauseOffsets: [Double]?
    var topicChanges: [TopicChange]?
    var intention: String?
    var linkedGoalID: UUID?
    var extendedMinutes: Int?
    var originalBreak: Int?
    var gaps: [FocusGap]?
    /// One-off targets (app bundleIDs / normalized domains) allowed before starting this session.
    var preAllowedTargets: [String]?
    /// Timed passes granted by "Continue" in Friction mode (`target -> expiresAt`).
    var temporaryPasses: [String: Date]?
    var topics: TopicTimeline { TopicTimeline(initialSubjectID: subjectID, changes: topicChanges ?? []) }
    var currentSubjectID: UUID { topics.latestSubjectID ?? subjectID }
    /// Pauses shorter than this don't break concentration (misclicks, a sip of water).
    static let pauseAllowance: TimeInterval = 60

    /// Notes a break in concentration after `focused` seconds, if the interruption was long enough.
    mutating func noteInterruption(from start: Date, to end: Date, at focused: Double) {
        let duration = end.timeIntervalSince(start)
        if duration > 0 { gaps?.append(FocusGap(offset: focused, duration: duration)) }
        guard duration >= Self.pauseAllowance, focused > 0 else { return }
        pauseOffsets = (pauseOffsets ?? []) + [focused]
    }

    var isPaused: Bool { runningSince == nil }
    var plannedMinutes: Int { Int((plannedSeconds / 60).rounded()) }

    func focused(at now: Date) -> Double {
        let running = runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return min(plannedSeconds, accumulated + running)
    }

    func remaining(at now: Date) -> Double { max(0, plannedSeconds - focused(at: now)) }

    func progress(at now: Date) -> Double {
        plannedSeconds > 0 ? focused(at: now) / plannedSeconds : 0
    }

    /// When the session will end if it keeps running; `nil` while paused.
    var endsAt: Date? { runningSince?.addingTimeInterval(plannedSeconds - accumulated) }

    /// Targets that shouldn't be warned about again this session (legacy gentle view).
    var continuedTargets: Set<String> {
        Set(slips.filter { $0.continued || $0.needed == true }.map(\.target))
            .union(preAllowedTargets ?? [])
    }

    /// Number of emergency/study "I Need This" passes used in this session.
    var purposePassCount: Int {
        slips.filter { $0.needed == true }.count
    }

    /// Whether another "I Need This" pass can be granted under `strictness`.
    func canUsePurposePass(strictness: DistractionStrictness) -> Bool {
        guard let limit = strictness.maxPurposePasses else { return true }
        return purposePassCount < limit
    }

    /// All targets currently allowed (won't trigger a warning) at `now`.
    func activeAllowedTargets(at now: Date, strictness: DistractionStrictness,
                              topicAllowed: Set<String> = []) -> Set<String> {
        var allowed = topicAllowed.union(preAllowedTargets ?? [])
        for slip in slips where slip.needed == true {
            allowed.insert(slip.target)
        }
        switch strictness {
        case .gentle:
            for slip in slips where slip.continued {
                allowed.insert(slip.target)
            }
        case .friction:
            for (target, expiresAt) in temporaryPasses ?? [:] where expiresAt > now {
                allowed.insert(target)
            }
        case .strict:
            break
        }
        return allowed
    }

    /// Earliest future timed-pass expiry, if any.
    func nextPassExpiry(after now: Date) -> Date? {
        (temporaryPasses?.values.filter { $0 > now })?.min()
    }

    func finished(endedAt: Date, focused: Double, completed: Bool) -> FinishedSession {
        FinishedSession(id: sessionID, subjectID: subjectID, startedAt: startedAt, endedAt: endedAt,
                        plannedMinutes: plannedMinutes, focusedSeconds: focused,
                        completed: completed, slips: slips, pauseOffsets: pauseOffsets ?? [],
                        topicChanges: topics.changes.filter { $0.offset < focused }, intention: intention, gaps: gaps)
    }
}

nonisolated struct BreakRun: Codable, Equatable, Sendable {
    var startedAt: Date
    var endsAt: Date
    /// Total extension minutes added during this break cycle (capped at `SessionEngine.maxBreakExtensionMinutes`).
    var extendedMinutes: Int?
    /// Break seconds already completed before an extension started from "Break's over".
    var priorSeconds: Double?

    var duration: Double { endsAt.timeIntervalSince(startedAt) }
    var totalDuration: Double { (priorSeconds ?? 0) + max(0, duration) }
    func remaining(at now: Date) -> Double { max(0, endsAt.timeIntervalSince(now)) }
    func elapsed(at now: Date) -> Double { max(0, min(duration, now.timeIntervalSince(startedAt))) }
    func totalElapsed(at now: Date) -> Double { (priorSeconds ?? 0) + elapsed(at: now) }
}

nonisolated enum EnginePhase: Codable, Equatable, Sendable {
    case idle
    case focusing(FocusRun)
    case onBreak(BreakRun)

    /// Coarse kind, handy for animations.
    var kind: Int {
        switch self {
        case .idle: 0
        case .focusing: 1
        case .onBreak: 2
        }
    }
}

nonisolated struct PendingRating: Codable, Equatable, Sendable {
    var sessionID: UUID
    var subjectID: UUID
    var focusedSeconds: Double
    var continuedSlips: Int
    var completed: Bool
    var resumable: FocusRun?
    var intention: String?
}

nonisolated struct UndoInfo: Equatable, Sendable {
    var run: FocusRun
    /// Whether the stopped session was saved (sessions under 5 minutes aren't).
    var recorded: Bool
    /// Whether stopping met the ≥ 80% threshold to count as completed and start the intended break.
    var completedEarly: Bool = false
    var focusedSeconds: Double
    var expiresAt: Date
}

nonisolated struct FinishedSession: Equatable, Sendable {
    var id: UUID
    var subjectID: UUID
    var startedAt: Date
    var endedAt: Date
    var plannedMinutes: Int
    var focusedSeconds: Double
    var completed: Bool
    var slips: [SlipDraft]
    var pauseOffsets: [Double] = []
    var topicChanges: [TopicChange] = []
    var intention: String?
    var gaps: [FocusGap]?
    var note: String? = nil
}

nonisolated struct PersistedEngineState: Codable, Equatable, Sendable {
    var phase: EnginePhase
    var pendingRating: PendingRating?
    var savedAt: Date
}

nonisolated struct RecoveryInfo: Equatable, Sendable {
    var subjectID: UUID
    var focusedSeconds: Double
    var plannedSeconds: Double
    var isPaused: Bool
    /// Paused runs have no periodic checkpoints, so this cannot estimate downtime for them.
    var savedAt: Date
}

enum EngineEvent: Equatable {
    case focusCompleted(PendingRating)
    case ratingRequested(PendingRating)
    case breakEnded(overdue: Bool)
    case stopped
}

// MARK: - Dependencies (injected so tests can fake them)

protocol AppClock: AnyObject {
    var now: Date { get }
}

final class SystemClock: AppClock {
    var now: Date { Date() }
}

protocol SessionRecorder: AnyObject {
    func record(_ session: FinishedSession)
    func reopenSession(id: UUID) -> TopicTimeline?
    func deleteSession(id: UUID)
    func setRating(_ rating: Int, sessionID: UUID)
    func setNote(_ note: String?, sessionID: UUID)
}

extension SessionRecorder {
    func setNote(_ note: String?, sessionID: UUID) {}
}

protocol EngineNotifying: AnyObject {
    func scheduleFocusEnd(at date: Date, run: FocusRun)
    func scheduleBreakEnd(at date: Date)
    func cancelAll()
}

protocol EngineStateStoring: AnyObject {
    func load() -> PersistedEngineState?
    func save(_ state: PersistedEngineState?)
}

final class DefaultsEngineStateStore: EngineStateStoring {
    private let defaults: UserDefaults
    private let key = "engine.state.v1"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load() -> PersistedEngineState? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PersistedEngineState.self, from: data)
    }

    func save(_ state: PersistedEngineState?) {
        guard let state, let data = try? JSONEncoder().encode(state) else {
            defaults.removeObject(forKey: key)
            return
        }
        defaults.set(data, forKey: key)
    }
}
