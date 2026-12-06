import Foundation
import Observation
import SwiftData
import os

/// Reads and writes saved sessions and subjects. Keeps value snapshots for the UI.
@Observable
final class HistoryStore: SessionRecorder {
    private(set) var subjects: [SubjectInfo] = []
    private(set) var snapshots: [SessionSnapshot] = []
    /// Focus seconds per study day (by session start).
    private(set) var dayTotals: [Date: Double] = [:]
    /// Bumped on every reload; observe it to refresh derived data.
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

    func reload() {
        do {
            let subjectModels = try context.fetch(FetchDescriptor<StudySubject>(sortBy: [SortDescriptor(\.sortIndex)]))
            subjects = subjectModels.map(\.info)
            let sessions = try context.fetch(FetchDescriptor<FocusSession>(sortBy: [SortDescriptor(\.startedAt)]))
            snapshots = sessions.map(\.snapshot)
            var totals: [Date: Double] = [:]
            for s in snapshots { totals[StudyDay.of(s.startedAt, calendar: calendar), default: 0] += s.focusedSeconds }
            dayTotals = totals
            revision += 1
        } catch {
            Log.data.error("Reload failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func save() {
        do {
            try context.save()
        } catch {
            Log.data.error("Save failed: \(error.localizedDescription, privacy: .public)")
        }
        reload()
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
        if !s.pauseOffsets.isEmpty { session.pauseData = try? JSONEncoder().encode(s.pauseOffsets) }
        context.insert(session)
        for slip in s.slips {
            let event = SlipEvent(id: slip.id, at: slip.at,
                                  kindRaw: (slip.needed == true ? "needed." : "") + slip.kind.rawValue,
                                  target: slip.target, continued: slip.continued)
            context.insert(event)
            event.session = session
        }
        save()
    }

    func deleteSession(id: UUID) {
        guard let session = sessionModel(id) else { return }
        context.delete(session)
        save()
    }

    func setRating(_ rating: Int, sessionID: UUID) {
        guard let session = sessionModel(sessionID) else { return }
        session.rating = rating
        save()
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
        save()
        return model.info
    }

    func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let model = subjectModel(id) else { return }
        model.name = String(trimmed.prefix(40))
        save()
    }

    func setColor(_ id: UUID, _ color: SubjectColor) {
        guard let model = subjectModel(id) else { return }
        model.colorName = color.rawValue
        save()
    }

    func setArchived(_ id: UUID, _ archived: Bool) {
        guard let model = subjectModel(id) else { return }
        model.isArchived = archived
        save()
    }

    /// Deletes a subject that has no sessions yet; otherwise archives it to keep its history.
    func remove(_ id: UUID) {
        guard let model = subjectModel(id) else { return }
        if model.sessions.isEmpty {
            context.delete(model)
        } else {
            model.isArchived = true
        }
        save()
    }

    /// Reorders active subjects (indices refer to `activeSubjects`).
    func moveSubjects(from source: IndexSet, to destination: Int) {
        var ordered = activeSubjects
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, info) in ordered.enumerated() { subjectModel(info.id)?.sortIndex = index }
        save()
    }

    // MARK: - Data

    func exportCSV() -> String {
        let date = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        let time = Date.ISO8601FormatStyle(timeZone: .current).time(includingFractionalSeconds: false)
        var lines = ["date,start,end,topic,planned_min,focused_min,completed,rating,slips,pauses"]
        for s in snapshots {
            let name = subjectName(s.subjectID).replacingOccurrences(of: "\"", with: "\"\"")
            lines.append([
                s.startedAt.formatted(date), s.startedAt.formatted(time), s.endedAt.formatted(time),
                "\"\(name)\"", "\(s.plannedMinutes)", String(format: "%.1f", s.focusedSeconds / 60),
                s.completed ? "yes" : "no", s.rating.map(String.init) ?? "", "\(s.continuedSlips)",
                "\(s.pauseOffsets.count)",
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func resetAll() {
        do {
            try context.delete(model: SlipEvent.self)
            try context.delete(model: FocusSession.self)
            try context.delete(model: StudySubject.self)
        } catch {
            Log.data.error("Reset failed: \(error.localizedDescription, privacy: .public)")
        }
        save()
    }
}

nonisolated enum Log {
    static let app = Logger(subsystem: "com.personal.Focus", category: "app")
    static let data = Logger(subsystem: "com.personal.Focus", category: "data")
    static let bridge = Logger(subsystem: "com.personal.Focus", category: "bridge")
}
