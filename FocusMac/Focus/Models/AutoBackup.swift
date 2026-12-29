import Foundation

/// A weekly copy of the history database, kept next to it. Nothing leaves this Mac.
nonisolated enum AutoBackup {
    static let prefix = "auto-"
    static let interval: TimeInterval = 7 * 24 * 3600
    static let keep = 4
    /// The store's own file plus its write-ahead log and shared memory, which together make the database.
    static let suffixes = ["", "-wal", "-shm"]
    /// In the same folder: the daily goals and targets, which live outside the store.
    static let settingsFile = "settings.json"

    /// Copies the store when the newest automatic copy is a week old (or there is none), then trims old ones.
    /// Call it once the store has opened: a damaged one must never take the place of a good copy.
    /// Returns the new folder, or nil when nothing was due. Never throws: a failed backup must not stop the app.
    @discardableResult
    static func runIfDue(store: URL, backups: URL, settings: SettingsBackup? = nil, now: Date = .now,
                         fileManager fm: FileManager = .default) -> URL? {
        guard fm.fileExists(atPath: store.path) else { return nil }
        let existing = folders(in: backups, fileManager: fm)
        if let newest = existing.last, now.timeIntervalSince(newest.date) < interval { return nil }

        let destination = backups.appending(path: prefix + stampFormatter().string(from: now), directoryHint: .isDirectory)
        do {
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            for suffix in suffixes {
                let source = URL(filePath: store.path + suffix)
                guard fm.fileExists(atPath: source.path) else { continue }
                try fm.copyItem(at: source, to: destination.appending(path: source.lastPathComponent))
            }
            if let settings, let data = try? JSONEncoder().encode(settings) {
                try data.write(to: destination.appending(path: settingsFile), options: .atomic)
            }
        } catch {
            try? fm.removeItem(at: destination)
            return nil
        }

        let all = folders(in: backups, fileManager: fm)
        for old in all.dropLast(keep) { try? fm.removeItem(at: old.url) }
        return destination
    }

    /// Automatic copies, oldest first. Other folders in `backups` (made by hand) are never touched.
    static func folders(in backups: URL, fileManager fm: FileManager = .default) -> [(url: URL, date: Date)] {
        let urls = (try? fm.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)) ?? []
        let stamp = stampFormatter()
        return urls.compactMap { url -> (URL, Date)? in
            let name = url.lastPathComponent
            guard name.hasPrefix(prefix), let date = stamp.date(from: String(name.dropFirst(prefix.count))) else { return nil }
            return (url, date)
        }
        .sorted { $0.1 < $1.1 }
    }

    /// "20261208-193000": it sorts by date and reads the same in every locale.
    static func stampFormatter() -> DateFormatter {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        return stamp
    }
}

/// Puts an automatic copy back in place of the store.
nonisolated enum StoreRestore {
    /// Folders with this prefix keep what a restore replaced. They aren't copies, so trimming never removes them.
    static let replacedPrefix = "replaced-"

    /// The newest automatic copy, if there is one.
    static func newest(in backups: URL, fileManager fm: FileManager = .default) -> (url: URL, date: Date)? {
        AutoBackup.folders(in: backups, fileManager: fm).last
    }

    /// Replaces the store with `backup`. What was there is moved into a folder in `backups`, never deleted.
    /// Returns that folder. If the copy can't be completed, everything goes back as it was.
    static func restore(_ backup: URL, to store: URL, backups: URL, now: Date = .now,
                        fileManager fm: FileManager = .default) throws -> URL {
        let name = store.lastPathComponent
        guard fm.fileExists(atPath: backup.appending(path: name).path) else { throw CocoaError(.fileReadNoSuchFile) }
        let kept = try replacedFolder(in: backups, now: now, fileManager: fm)
        do {
            for suffix in AutoBackup.suffixes {
                let current = URL(filePath: store.path + suffix)
                guard fm.fileExists(atPath: current.path) else { continue }
                try fm.moveItem(at: current, to: kept.appending(path: name + suffix))
            }
            for suffix in AutoBackup.suffixes {
                let source = backup.appending(path: name + suffix)
                guard fm.fileExists(atPath: source.path) else { continue }
                try fm.copyItem(at: source, to: URL(filePath: store.path + suffix))
            }
        } catch {
            putBack(kept, to: store, fileManager: fm)
            throw error
        }
        return kept
    }

    /// Undoes a restore: the files it replaced come back, and the copy put in their place goes.
    static func putBack(_ kept: URL, to store: URL, fileManager fm: FileManager = .default) {
        let name = store.lastPathComponent
        for suffix in AutoBackup.suffixes {
            let current = URL(filePath: store.path + suffix)
            let original = kept.appending(path: name + suffix)
            try? fm.removeItem(at: current)
            if fm.fileExists(atPath: original.path) { try? fm.moveItem(at: original, to: current) }
        }
        // Anything still in there isn't the store's, so the folder stays.
        if ((try? fm.contentsOfDirectory(atPath: kept.path))?.isEmpty) == true { try? fm.removeItem(at: kept) }
    }

    /// A new folder in `backups` named after `now`, with a number added if that name is taken.
    private static func replacedFolder(in backups: URL, now: Date, fileManager fm: FileManager) throws -> URL {
        let base = backups.appending(path: replacedPrefix + AutoBackup.stampFormatter().string(from: now), directoryHint: .isDirectory)
        var url = base
        var count = 2
        while fm.fileExists(atPath: url.path) {
            url = base.deletingLastPathComponent().appending(path: base.lastPathComponent + "-\(count)", directoryHint: .isDirectory)
            count += 1
        }
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
