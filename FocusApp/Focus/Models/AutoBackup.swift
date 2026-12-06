import Foundation

/// A weekly copy of the history database, kept next to it. Nothing leaves this Mac.
nonisolated enum AutoBackup {
    static let prefix = "auto-"
    static let interval: TimeInterval = 7 * 24 * 3600
    static let keep = 4
    /// The store's own file plus its write-ahead log and shared memory, which together make the database.
    private static let suffixes = ["", "-wal", "-shm"]

    /// Copies the store when the newest automatic copy is a week old (or there is none), then trims old ones.
    /// Returns the new folder, or nil when nothing was due. Never throws: a failed backup must not stop the app.
    @discardableResult
    static func runIfDue(store: URL, backups: URL, now: Date = .now, fileManager fm: FileManager = .default) -> URL? {
        guard fm.fileExists(atPath: store.path) else { return nil }
        let existing = folders(in: backups, fileManager: fm)
        if let newest = existing.last, now.timeIntervalSince(newest.date) < interval { return nil }

        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let destination = backups.appending(path: prefix + stamp.string(from: now), directoryHint: .isDirectory)
        do {
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            for suffix in suffixes {
                let source = URL(filePath: store.path + suffix)
                guard fm.fileExists(atPath: source.path) else { continue }
                try fm.copyItem(at: source, to: destination.appending(path: source.lastPathComponent))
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
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        return urls.compactMap { url -> (URL, Date)? in
            let name = url.lastPathComponent
            guard name.hasPrefix(prefix), let date = stamp.date(from: String(name.dropFirst(prefix.count))) else { return nil }
            return (url, date)
        }
        .sorted { $0.1 < $1.1 }
    }
}
