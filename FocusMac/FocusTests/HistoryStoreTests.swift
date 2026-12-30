import Foundation
import SwiftData
import Testing
@testable import Focus

@Suite("History store")
struct HistoryStoreTests {
    /// The container must outlive the store's context, as it does in the app.
    let container = try? Persistence.makeContainer(inMemory: true)

    private func makeStore(_ names: [String]) throws -> HistoryStore {
        let store = HistoryStore(context: try #require(container).mainContext)
        for name in names { store.addSubject(name: name) }
        return store
    }

    @Test func movesSubjectUpAndDown() throws {
        let store = try makeStore(["AWS", "ML", "Job", "Random", "Academic"])
        store.moveSubjects(from: [4], to: 3) // Academic up
        #expect(store.activeSubjects.map(\.name) == ["AWS", "ML", "Job", "Academic", "Random"])
        store.moveSubjects(from: [0], to: 2) // AWS down
        #expect(store.activeSubjects.map(\.name) == ["ML", "AWS", "Job", "Academic", "Random"])
    }

    @Test func orderSurvivesReload() throws {
        let store = try makeStore(["A", "B", "C"])
        store.moveSubjects(from: [2], to: 0)
        store.reload()
        #expect(store.activeSubjects.map(\.name) == ["C", "A", "B"])
    }

    @Test func nextSubjectFallsBackWhenPreferredIsArchived() throws {
        let store = try makeStore(["Math", "English"])
        let english = try #require(store.activeSubjects.last?.id)
        #expect(store.nextSubjectID(preferring: english) == english)
        #expect(store.nextSubjectID(preferring: UUID()) == store.activeSubjects.first?.id)
        #expect(store.nextSubjectID(preferring: nil) == store.activeSubjects.first?.id)
    }

    @Test func duplicateNamesAreNotAdded() throws {
        let store = try makeStore(["Math", "math "])
        #expect(store.activeSubjects.count == 1)
    }

    @Test func version1StoreMigratesAndKeepsSessions() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Focus.store")
        let id = UUID()
        do {
            let schema = Schema(versionedSchema: FocusSchemaV1.self)
            let old = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            old.mainContext.insert(FocusSchemaV1.FocusSession(id: id, subject: nil, startedAt: .now, endedAt: .now,
                                                              plannedMinutes: 45, focusedSeconds: 2700,
                                                              completed: true, rating: 4))
            try old.mainContext.save()
        }
        let migrated = try Persistence.makeContainer(url: url)
        let store = HistoryStore(context: migrated.mainContext)
        #expect(store.snapshots.map(\.id) == [id])
        #expect(store.snapshots.first?.rating == 4)
        #expect(store.snapshots.first?.pauseOffsets == [])
    }

    @Test func version2StoreMigratesWithExistingTopicsAndPauses() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Focus.store")
        let subjectID = UUID()
        do {
            let schema = Schema(versionedSchema: FocusSchemaV2.self)
            let old = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let subject = FocusSchemaV2.StudySubject(id: subjectID, name: "Academic", colorName: "blue", sortIndex: 0)
            let session = FocusSchemaV2.FocusSession(id: UUID(), subject: subject, startedAt: .now, endedAt: .now,
                                                    plannedMinutes: 45, focusedSeconds: 2700, completed: true, rating: 4)
            session.pauseData = try JSONEncoder().encode([600.0])
            old.mainContext.insert(session)
            try old.mainContext.save()
        }
        let migrated = try Persistence.makeContainer(url: url)
        let store = HistoryStore(context: migrated.mainContext)
        let saved = try #require(store.snapshots.first)
        #expect(saved.subjectID == subjectID)
        #expect(saved.rating == 4)
        #expect(saved.pauseOffsets == [600])
        #expect(saved.topicChanges.isEmpty)
    }

    @Test func preservesPriorTopicSegmentsUntilCorrected() throws {
        let store = try makeStore(["Academic", "Cloud"])
        let academic = try #require(store.activeSubjects.first?.id)
        let cloud = try #require(store.activeSubjects.last?.id)
        let id = UUID()
        let start = Date.now
        store.record(FinishedSession(id: id, subjectID: academic, startedAt: start, endedAt: start.addingTimeInterval(3000),
                                     plannedMinutes: 45, focusedSeconds: 2700, completed: true,
                                     slips: [SlipDraft(at: start, kind: .website, target: "test.example", continued: true)],
                                     pauseOffsets: [600], topicChanges: [TopicChange(offset: 1200, subjectID: cloud)],
                                     intention: "Review notes"))
        store.reload()
        #expect(store.snapshots.first?.intention == "Review notes")
        store.setRating(4, sessionID: id)
        let before = try #require(store.snapshots.first)
        store.reload()
        let after = try #require(store.snapshots.first)
        #expect(after == before)
        let calculator = StatsCalculator(calendar: .current, goalSeconds: 2700)
        let day = StudyDay.of(start)
        let stats = try #require(calculator.dayMap([after])[day])
        #expect(stats.bySubject == [academic: 1200, cloud: 1500])
        #expect(stats.focusSeconds == 2700 && stats.sessionCount == 1 && stats.completedCount == 1)
        store.remove(cloud)
        #expect(store.subject(cloud)?.isArchived == true)
        let corrected = store.correctTopic(sessionID: id, expectedTopics: after.topics, segment: 0, subjectID: cloud)
        #expect(corrected)
        try expectSameAsFullRead(store)
        #expect(store.snapshots.first?.subjectID == cloud)
        #expect(store.snapshots.first?.topicChanges.isEmpty == true)
        let stale = store.correctTopic(sessionID: id, expectedTopics: after.topics, segment: 0, subjectID: academic)
        #expect(!stale)
        let correctedSession = try #require(store.snapshots.first)
        let correctedStats = try #require(calculator.dayMap([correctedSession])[day])
        #expect(correctedStats.bySubject == [cloud: 2700])
        #expect(correctedStats.score == stats.score)
        #expect(correctedSession.rating == before.rating)
        #expect(correctedSession.pauseOffsets == before.pauseOffsets)
        #expect(correctedSession.continuedSlips == 1)
        #expect(store.focusSeconds(onDay: day) == 2700)
    }

    @Test func changesMadeInPlaceMatchAFullRead() throws {
        let store = try makeStore(["Math"])
        let math = try #require(store.activeSubjects.first?.id)
        let start = Calendar.current.startOfDay(for: .now).addingTimeInterval(9 * 3600) // This morning, in every time zone.
        let early = UUID(), late = UUID()
        store.record(FinishedSession(id: late, subjectID: math, startedAt: start.addingTimeInterval(7200),
                                     endedAt: start.addingTimeInterval(9900), plannedMinutes: 45,
                                     focusedSeconds: 2700, completed: true, slips: []))
        // Saved after a later one, as a session stopped before a relaunch can be.
        store.record(FinishedSession(id: early, subjectID: math, startedAt: start, endedAt: start.addingTimeInterval(1800),
                                     plannedMinutes: 45, focusedSeconds: 1800, completed: false,
                                     slips: [SlipDraft(at: start, kind: .website, target: "reddit.com", continued: true),
                                             SlipDraft(at: start, kind: .website, target: "x.com", continued: false, needed: true)],
                                     pauseOffsets: [600]))
        store.setRating(4, sessionID: early)
        #expect(store.snapshots.map(\.id) == [early, late])
        #expect(Array(store.dayTotals.values) == [4500])
        try expectSameAsFullRead(store)

        store.deleteSession(id: late)
        #expect(store.snapshots.map(\.id) == [early])
        let kept = try #require(store.snapshots.first)
        #expect(kept.rating == 4 && kept.continuedSlips == 1 && kept.neededCount == 1 && kept.pauseOffsets == [600])
        try expectSameAsFullRead(store)

        store.deleteSession(id: early)
        #expect(store.snapshots.isEmpty && store.dayTotals.isEmpty)
        try expectSameAsFullRead(store)
    }

    @Test func editingTopicsLeavesTheSessionsAlone() throws {
        let store = try makeStore(["Math"])
        let math = try #require(store.activeSubjects.first?.id)
        let now = Date.now
        store.record(FinishedSession(id: UUID(), subjectID: math, startedAt: now, endedAt: now.addingTimeInterval(1800),
                                     plannedMinutes: 45, focusedSeconds: 1800, completed: false, slips: []))
        try expectSameAsFullRead(store)

        store.rename(math, to: "Algebra")
        store.setColor(math, .pink)
        store.addSubject(name: "Physics")
        #expect(store.subject(math)?.name == "Algebra" && store.subject(math)?.color == .pink)
        #expect(store.activeSubjects.map(\.name) == ["Algebra", "Physics"])
        try expectSameAsFullRead(store)

        store.resetAll()
        #expect(store.snapshots.isEmpty && store.subjects.isEmpty && store.dayTotals.isEmpty)
    }

    @Test func logsOfflineSessionAndTracksLatestTopicNoteAndMigratesV4() throws {
        let store = try makeStore(["Math", "Physics"])
        let math = try #require(store.activeSubjects.first?.id)
        let start = Date.now.addingTimeInterval(-3600)
        let id = try #require(store.logOfflineSession(subjectID: math, startedAt: start,
                                                      durationMinutes: 40, rating: 5,
                                                      note: "Read Chapter 5 on paper"))
        #expect(store.snapshots.first?.id == id)
        #expect(store.snapshots.first?.focusedSeconds == 2400)
        #expect(store.snapshots.first?.rating == 5)
        #expect(store.latestNote(for: math) == "Read Chapter 5 on paper")
        try expectSameAsFullRead(store)

        // Verify V4 -> V5 lightweight migration
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Focus.store")
        let oldID = UUID()
        do {
            let schema = Schema(versionedSchema: FocusSchemaV4.self)
            let old = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let s = FocusSchemaV4.FocusSession(id: oldID, subject: nil, startedAt: .now, endedAt: .now,
                                               plannedMinutes: 30, focusedSeconds: 1800, completed: true, rating: 4)
            s.intention = "Practice problems"
            old.mainContext.insert(s)
            try old.mainContext.save()
        }
        let migrated = try Persistence.makeContainer(url: url)
        let migratedStore = HistoryStore(context: migrated.mainContext)
        #expect(migratedStore.snapshots.first?.id == oldID)
        #expect(migratedStore.snapshots.first?.intention == "Practice problems")
        #expect(migratedStore.snapshots.first?.note == nil)
    }

    /// What the lists hold after a change must be what reading the store again gives.
    private func expectSameAsFullRead(_ store: HistoryStore) throws {
        let snapshots = store.snapshots, totals = store.dayTotals
        store.reload()
        #expect(store.snapshots == snapshots)
        #expect(store.dayTotals == totals)
    }
}
