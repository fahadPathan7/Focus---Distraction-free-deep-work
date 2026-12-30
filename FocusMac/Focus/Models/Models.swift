import Foundation
import SwiftData

// MARK: - Versioned schema

/// Version 1: frozen. Kept so existing stores can be migrated.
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

/// Version 2 (current) adds `FocusSession.pauseData`. For the next change add V3 and a stage
/// to `FocusMigrationPlan`; never edit a released version in place.
enum FocusSchemaV2: VersionedSchema {
    nonisolated static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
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
        /// New in V2. JSON array of focused-seconds offsets where a real pause happened.
        var pauseData: Data?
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

enum FocusSchemaV3: VersionedSchema {
    nonisolated static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }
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
        /// New in V2. JSON array of focused-seconds offsets where a real pause happened.
        var pauseData: Data?
        var topicData: Data?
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

enum FocusSchemaV4: VersionedSchema {
    nonisolated static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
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
        /// New in V2. JSON array of focused-seconds offsets where a real pause happened.
        var pauseData: Data?
        var topicData: Data?
        var intention: String?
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

enum FocusSchemaV5: VersionedSchema {
    nonisolated static var versionIdentifier: Schema.Version { Schema.Version(5, 0, 0) }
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
        var pauseData: Data?
        var topicData: Data?
        var intention: String?
        /// Post-session reflection note ("where I left off"), added in V5.
        var note: String?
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
        var target: String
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
    nonisolated static var schemas: [any VersionedSchema.Type] {
        [FocusSchemaV1.self, FocusSchemaV2.self, FocusSchemaV3.self, FocusSchemaV4.self, FocusSchemaV5.self]
    }
    nonisolated static var stages: [MigrationStage] {
        [.lightweight(fromVersion: FocusSchemaV1.self, toVersion: FocusSchemaV2.self),
         .lightweight(fromVersion: FocusSchemaV2.self, toVersion: FocusSchemaV3.self),
         .lightweight(fromVersion: FocusSchemaV3.self, toVersion: FocusSchemaV4.self),
         .lightweight(fromVersion: FocusSchemaV4.self, toVersion: FocusSchemaV5.self)]
    }
}

typealias StudySubject = FocusSchemaV5.StudySubject
typealias FocusSession = FocusSchemaV5.FocusSession
typealias SlipEvent = FocusSchemaV5.SlipEvent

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
        let history = pauseData.flatMap { try? JSONDecoder().decode(PauseHistory.self, from: $0) }
        return SessionSnapshot(id: id, subjectID: subject?.id, startedAt: startedAt, endedAt: endedAt,
                        plannedMinutes: plannedMinutes, focusedSeconds: focusedSeconds,
                        completed: completed, rating: rating,
                        continuedSlips: slips.filter(\.continued).count,
                        pauseOffsets: history?.offsets ?? pauseData.flatMap { try? JSONDecoder().decode([Double].self, from: $0) } ?? [],
                        neededCount: slips.filter { $0.kindRaw.hasPrefix("needed.") }.count,
                        topicChanges: topicData.flatMap { try? JSONDecoder().decode([TopicChange].self, from: $0) } ?? [],
                        intention: intention, responses: slips.compactMap { slip in
                            let needed = slip.kindRaw.hasPrefix("needed.")
                            let raw = needed ? String(slip.kindRaw.dropFirst(7)) : slip.kindRaw
                            guard let kind = SlipKind(rawValue: raw) else { return nil }
                            return SlipDraft(id: slip.id, at: slip.at, kind: kind, target: slip.target,
                                             continued: slip.continued, needed: needed)
                        }.sorted { $0.id.uuidString < $1.id.uuidString }, gaps: history?.gaps, note: note)
    }
}

// MARK: - Container

enum Persistence {
    static var supportDirectory: URL {
        let base = URL.applicationSupportDirectory.appending(path: "Focus", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static var storeURL: URL { supportDirectory.appending(path: "Focus.store") }
    static var backupsDirectory: URL { supportDirectory.appending(path: "Backups", directoryHint: .isDirectory) }

    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: FocusSchemaV5.self)
        let config = inMemory
            ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            : ModelConfiguration(schema: schema, url: url ?? storeURL)
        return try ModelContainer(for: schema, migrationPlan: FocusMigrationPlan.self, configurations: [config])
    }
}
