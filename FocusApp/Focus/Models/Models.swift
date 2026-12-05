import Foundation
import SwiftData

// MARK: - Versioned schema

/// Version 1 of the on-disk schema. Add `FocusSchemaV2` + a migration stage
/// to `FocusMigrationPlan` when the model changes; never edit V1 in place.
enum FocusSchemaV1: VersionedSchema {
    nonisolated static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    nonisolated static var models: [any PersistentModel.Type] {
        [StudySubject.self, FocusSession.self, SlipEvent.self]
    }

    @Model
    final class StudySubject {
        @Attribute(.unique) var id: UUID
        var name: String
        var colorName: String
        var sortIndex: Int
        var isArchived: Bool
        var createdAt: Date
        @Relationship(deleteRule: .nullify, inverse: \FocusSession.subject)
        var sessions: [FocusSession] = []

        init(id: UUID = UUID(), name: String, colorName: String, sortIndex: Int,
             isArchived: Bool = false, createdAt: Date = .now) {
            self.id = id
            self.name = name
            self.colorName = colorName
            self.sortIndex = sortIndex
            self.isArchived = isArchived
            self.createdAt = createdAt
        }
    }

    @Model
    final class FocusSession {
        @Attribute(.unique) var id: UUID
        var subject: StudySubject?
        var startedAt: Date
        var endedAt: Date
        var plannedMinutes: Int
        /// Focused time, excluding pauses.
        var focusedSeconds: Double
        var completed: Bool
        var rating: Int?
        @Relationship(deleteRule: .cascade, inverse: \SlipEvent.session)
        var slips: [SlipEvent] = []

        init(id: UUID, subject: StudySubject?, startedAt: Date, endedAt: Date,
             plannedMinutes: Int, focusedSeconds: Double, completed: Bool, rating: Int? = nil) {
            self.id = id
            self.subject = subject
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.plannedMinutes = plannedMinutes
            self.focusedSeconds = focusedSeconds
            self.completed = completed
            self.rating = rating
        }
    }

    @Model
    final class SlipEvent {
        @Attribute(.unique) var id: UUID
        var session: FocusSession?
        var at: Date
        var kindRaw: String
        /// Bundle identifier (apps) or domain (websites).
        var target: String
        /// `true` when the user chose "Continue anyway". Only these count toward scores.
        var continued: Bool

        init(id: UUID, at: Date, kindRaw: String, target: String, continued: Bool) {
            self.id = id
            self.at = at
            self.kindRaw = kindRaw
            self.target = target
            self.continued = continued
        }
    }
}

enum FocusMigrationPlan: SchemaMigrationPlan {
    nonisolated static var schemas: [any VersionedSchema.Type] { [FocusSchemaV1.self] }
    nonisolated static var stages: [MigrationStage] { [] }
}

typealias StudySubject = FocusSchemaV1.StudySubject
typealias FocusSession = FocusSchemaV1.FocusSession
typealias SlipEvent = FocusSchemaV1.SlipEvent

// MARK: - Value snapshots used by the UI and calculations

nonisolated struct SubjectInfo: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var color: SubjectColor
    var sortIndex: Int
    var isArchived: Bool
}

extension StudySubject {
    var info: SubjectInfo {
        SubjectInfo(id: id, name: name, color: SubjectColor(rawValue: colorName) ?? .blue,
                    sortIndex: sortIndex, isArchived: isArchived)
    }
}

extension FocusSession {
    var snapshot: SessionSnapshot {
        SessionSnapshot(id: id, subjectID: subject?.id, startedAt: startedAt, endedAt: endedAt,
                        plannedMinutes: plannedMinutes, focusedSeconds: focusedSeconds,
                        completed: completed, rating: rating,
                        continuedSlips: slips.filter(\.continued).count)
    }
}

// MARK: - Container

enum Persistence {
    static var supportDirectory: URL {
        let base = URL.applicationSupportDirectory.appending(path: "Focus", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: FocusSchemaV1.self)
        let config = inMemory
            ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            : ModelConfiguration(schema: schema, url: supportDirectory.appending(path: "Focus.store"))
        return try ModelContainer(for: schema, migrationPlan: FocusMigrationPlan.self, configurations: [config])
    }
}
