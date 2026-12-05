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
}
