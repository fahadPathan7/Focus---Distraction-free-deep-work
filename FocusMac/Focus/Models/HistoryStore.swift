import Foundation
import Observation
import SwiftData
import os

/// Reads and writes saved sessions and subjects. Keeps value snapshots for the UI.
///
/// Changing one session or subject updates the lists in place, so saving never reads the whole
/// history again. `reload()` does that, and runs at launch, after a reset, and when a save fails.
@Observable
final class HistoryStore: SessionRecorder {
    private(set) var subjects: [SubjectInfo] = []
    private(set) var snapshots: [SessionSnapshot] = []
    /// Focus seconds per study day (by session start).
    private(set) var dayTotals: [Date: Double] = [:]
    /// Bumped on every change; observe it to refresh derived data.
    private(set) var revision = 0

    @ObservationIgnored let context: ModelContext
    @ObservationIgnored private let calendar: Calendar

    init(context: ModelContext, calendar: Calendar = .current) {
        self.context = context
        self.calendar = calendar
        reload()
    }

    var activeSubjects: [SubjectInfo] { subjects.filter { !$0.isArchived } }

    /// The subject for the next session: the preferred one if it's still active, else the first.
    func nextSubjectID(preferring id: UUID?) -> UUID? {
        if let id, activeSubjects.contains(where: { $0.id == id }) { return id }
        return activeSubjects.first?.id
    }

    func subject(_ id: UUID?) -> SubjectInfo? {
        guard let id else { return nil }
        return subjects.first { $0.id == id }
    }

    func subjectName(_ id: UUID?) -> String { subject(id)?.name ?? "No topic" }

    /// `day` is a calendar date; for "right now" pass `StudyDay.today`.
    func focusSeconds(onDay day: Date) -> Double { dayTotals[calendar.startOfDay(for: day)] ?? 0 }

    // MARK: - Loading

    /// Reads everything from the store.
    func reload() {
        do {
            let subjectModels = try context.fetch(FetchDescriptor<StudySubject>(sortBy: [SortDescriptor(\.sortIndex)]))
            subjects = subjectModels.map(\.info)
            snapshots = try context.fetch(FetchDescriptor<FocusSession>(sortBy: [SortDescriptor(\.startedAt)])).map(\.snapshot)
            dayTotals = Self.totalsByDay(snapshots, calendar: calendar)
            revision += 1
        } catch {
            Log.data.error("Reload failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Reads the subjects only: editing a topic never changes the sessions.
    private func reloadSubjects() {
        do {
            let models = try context.fetch(FetchDescriptor<StudySubject>(sortBy: [SortDescriptor(\.sortIndex)]))
            subjects = models.map(\.info)
            revision += 1
        } catch {
            Log.data.error("Reload failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Writes the pending changes, and says whether it worked. When it didn't, the lists are read
    /// again, since they hold whatever is still pending.
    @discardableResult
    private func save() -> Bool {
        do {
            try context.save()
            return true
        } catch {
            Log.data.error("Save failed: \(error.localizedDescription, privacy: .public)")
            reload()
            return false
        }
    }

    /// Sessions are kept in order of start, as a read gives them.
    private static func totalsByDay(_ snapshots: [SessionSnapshot], calendar: Calendar) -> [Date: Double] {
        var totals: [Date: Double] = [:]
        for s in snapshots { totals[StudyDay.of(s.startedAt, calendar: calendar), default: 0] += s.focusedSeconds }
        return totals
    }

    private func day(of snapshot: SessionSnapshot) -> Date { StudyDay.of(snapshot.startedAt, calendar: calendar) }

    /// Puts a session among the snapshots, in order of start, and adds its time to its day.
    private func insert(_ snapshot: SessionSnapshot) {
        // The store keeps ids unique, so a session saved again takes its own place.
        if let index = snapshots.firstIndex(where: { $0.id == snapshot.id }) { remove(at: index) }
        let index = snapshots.firstIndex { $0.startedAt > snapshot.startedAt } ?? snapshots.count
        snapshots.insert(snapshot, at: index)
        dayTotals[day(of: snapshot), default: 0] += snapshot.focusedSeconds
        revision += 1
    }

    private func remove(at index: Int) {
        let snapshot = snapshots.remove(at: index)
        let left = (dayTotals[day(of: snapshot)] ?? 0) - snapshot.focusedSeconds
        // No entry for a day without sessions, as after a full read.
        dayTotals[day(of: snapshot)] = left > 0.001 ? left : nil
    }

    private func subjectModel(_ id: UUID) -> StudySubject? {
        var descriptor = FetchDescriptor<StudySubject>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    private func sessionModel(_ id: UUID) -> FocusSession? {
        var descriptor = FetchDescriptor<FocusSession>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: - SessionRecorder

    func record(_ s: FinishedSession) {
        let session = FocusSession(id: s.id, subject: subjectModel(s.subjectID), startedAt: s.startedAt,
                                   endedAt: s.endedAt, plannedMinutes: s.plannedMinutes,
                                   focusedSeconds: s.focusedSeconds, completed: s.completed)
        session.intention = s.intention
        session.note = s.note
        if let gaps = s.gaps {
            session.pauseData = try? JSONEncoder().encode(PauseHistory(offsets: s.pauseOffsets, gaps: gaps))
        } else if !s.pauseOffsets.isEmpty {
            session.pauseData = try? JSONEncoder().encode(s.pauseOffsets)
        }
        if !s.topicChanges.isEmpty { session.topicData = try? JSONEncoder().encode(s.topicChanges) }
        context.insert(session)
        for slip in s.slips {
            let event = SlipEvent(id: slip.id, at: slip.at,
                                  kindRaw: (slip.needed == true ? "needed." : "") + slip.kind.rawValue,
                                  target: slip.target, continued: slip.continued)
            context.insert(event)
            event.session = session
        }
        guard save() else { return }
        insert(session.snapshot)
    }

    // Take the completed row out of stats until the extended run finishes.
    // Read the latest topics in case they were corrected in the rating window.
    func reopenSession(id: UUID) -> TopicTimeline? {
        guard let session = sessionModel(id), session.completed, session.rating == nil,
              let index = snapshots.firstIndex(where: { $0.id == id }) else { return nil }
        let topics = session.snapshot.topics
        context.delete(session)
        do { try context.save() } catch {
            context.rollback()
            return nil
        }
        remove(at: index)
        revision += 1
        return topics
    }

    func deleteSession(id: UUID) {
        guard let session = sessionModel(id) else { return }
        context.delete(session)
        guard save() else { return }
        if let index = snapshots.firstIndex(where: { $0.id == id }) {
            remove(at: index)
            revision += 1
        }
    }

    func setRating(_ rating: Int, sessionID: UUID) {
        guard let session = sessionModel(sessionID) else { return }
        session.rating = rating
        guard save() else { return }
        if let index = snapshots.firstIndex(where: { $0.id == sessionID }) {
            snapshots[index] = session.snapshot
            revision += 1
        }
    }

    func setNote(_ note: String?, sessionID: UUID) {
        guard let session = sessionModel(sessionID) else { return }
        let cleaned = note.map {
            String($0.replacingOccurrences(of: #"\R"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(SessionEngine.noteLimit))
        }
        session.note = (cleaned?.isEmpty == false) ? cleaned : nil
        guard save() else { return }
        if let index = snapshots.firstIndex(where: { $0.id == sessionID }) {
            snapshots[index] = session.snapshot
            revision += 1
        }
    }

    /// Most recent non-empty reflection note for `subjectID`.
    func latestNote(for subjectID: UUID) -> String? {
        for s in snapshots.reversed() {
            let latestTopic = s.topics.latestSubjectID ?? s.subjectID
            if latestTopic == subjectID, let note = s.note, !note.isEmpty {
                return note
            }
        }
        return nil
    }

    /// Manually logs an offline/paper study session.
    @discardableResult
    func logOfflineSession(subjectID: UUID, startedAt: Date, durationMinutes: Int,
                           rating: Int? = nil, note: String? = nil) -> UUID? {
        guard subject(subjectID) != nil else { return nil }
        let clamped = min(360, max(5, durationMinutes))
        let focused = Double(clamped * 60)
        let id = UUID()
        let cleanedNote = note.map {
            String($0.replacingOccurrences(of: #"\R"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(SessionEngine.noteLimit))
        }
        record(FinishedSession(id: id, subjectID: subjectID, startedAt: startedAt,
                               endedAt: startedAt.addingTimeInterval(focused),
                               plannedMinutes: clamped, focusedSeconds: focused,
                               completed: true, slips: [],
                               note: (cleanedNote?.isEmpty == false) ? cleanedNote : nil))
        if let rating { setRating(min(5, max(1, rating)), sessionID: id) }
        return id
    }

    func correctTopic(sessionID: UUID, expectedTopics: TopicTimeline, segment: Int, subjectID: UUID) -> Bool {
        guard let session = sessionModel(sessionID), let subject = subjectModel(subjectID),
              let index = snapshots.firstIndex(where: { $0.id == sessionID }) else { return false }
        var topics = session.snapshot.topics
        guard topics == expectedTopics,
              topics.correct(segment: segment, subjectID: subjectID),
              let data = try? JSONEncoder().encode(topics.changes) else { return false }

        if topics.initialSubjectID == subjectID { session.subject = subject }
        session.topicData = topics.changes.isEmpty ? nil : data
        do {
            try context.save()
        } catch {
            context.rollback()
            Log.data.error("Topic correction failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
        snapshots[index] = session.snapshot
        revision += 1
        return true
    }

    // MARK: - Subjects

    @discardableResult
    func addSubject(name: String, color: SubjectColor? = nil) -> SubjectInfo? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = activeSubjects.first(where: { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let used = Set(activeSubjects.map(\.color))
        let pick = color ?? SubjectColor.allCases.first { !used.contains($0) }
            ?? SubjectColor.allCases[subjects.count % SubjectColor.allCases.count]
        let model = StudySubject(name: String(trimmed.prefix(40)), colorName: pick.rawValue,
                                 sortIndex: (subjects.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(model)
        guard save() else { return model.info }
        reloadSubjects()
        return model.info
    }

    func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let model = subjectModel(id) else { return }
        model.name = String(trimmed.prefix(40))
        guard save() else { return }
        reloadSubjects()
    }

    func setColor(_ id: UUID, _ color: SubjectColor) {
        guard let model = subjectModel(id) else { return }
        model.colorName = color.rawValue
        guard save() else { return }
        reloadSubjects()
    }

    func setArchived(_ id: UUID, _ archived: Bool) {
        guard let model = subjectModel(id) else { return }
        model.isArchived = archived
        guard save() else { return }
        reloadSubjects()
    }

    /// Deletes a subject that has no sessions yet; otherwise archives it to keep its history.
    func remove(_ id: UUID) {
        guard let model = subjectModel(id) else { return }
        if model.sessions.isEmpty && !snapshots.contains(where: { $0.topicChanges.contains { $0.subjectID == id } }) {
            context.delete(model)
        } else {
            model.isArchived = true
        }
        guard save() else { return }
        reloadSubjects()
    }

    /// Reorders active subjects (indices refer to `activeSubjects`).
    func moveSubjects(from source: IndexSet, to destination: Int) {
        var ordered = activeSubjects
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, info) in ordered.enumerated() { subjectModel(info.id)?.sortIndex = index }
        guard save() else { return }
        reloadSubjects()
    }

    // MARK: - Data

    func exportCSV() -> String {
        let date = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        let time = Date.ISO8601FormatStyle(timeZone: .current).time(includingFractionalSeconds: false)
        var lines = ["date,start,end,topic,planned_min,focused_min,completed,rating,slips,pauses,topic_breakdown,note"]
        for s in snapshots {
            let topics = s.topics
            let breakdown = topics.subjectIDs.enumerated().map { index, id in
                let span = topics.bounds(for: index, focused: s.focusedSeconds)
                let minutes = (span.upperBound - span.lowerBound) / 60
                return "\(subjectName(id)) (\(String(format: "%.2f", minutes)) min)"
            }.joined(separator: " → ")
            let name = csvField(topicNames(topics))

            lines.append([
                s.startedAt.formatted(date), s.startedAt.formatted(time), s.endedAt.formatted(time),
                name, "\(s.plannedMinutes)", String(format: "%.1f", s.focusedSeconds / 60),
                s.completed ? "yes" : "no", s.rating.map(String.init) ?? "", "\(s.continuedSlips)",
                "\(s.pauseOffsets.count)", csvField(breakdown), csvField(s.note ?? ""),
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func topicNames(_ topics: TopicTimeline) -> String {
        topics.subjectIDs.map(subjectName).joined(separator: " → ")
    }

    private func csvField(_ text: String) -> String {
        "\"\(text.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    func resetAll() {
        do {
            // Deleting one by one avoids CoreData's batch-delete failure on the session/subject inverse.
            for slip in try context.fetch(FetchDescriptor<SlipEvent>()) { context.delete(slip) }
            for session in try context.fetch(FetchDescriptor<FocusSession>()) { context.delete(session) }
            for subject in try context.fetch(FetchDescriptor<StudySubject>()) { context.delete(subject) }
        } catch {
            Log.data.error("Reset failed: \(error.localizedDescription, privacy: .public)")
        }
        if save() { reload() }
    }
}

nonisolated enum Log {
    static let app = Logger(subsystem: "com.personal.Focus", category: "app")
    static let data = Logger(subsystem: "com.personal.Focus", category: "data")
    static let bridge = Logger(subsystem: "com.personal.Focus", category: "bridge")
}
