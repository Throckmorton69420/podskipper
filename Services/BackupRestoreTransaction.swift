import Foundation

/// A restore swaps directories before SwiftData opens. Every rename is
/// journaled first, so either a thrown error or termination between renames
/// can put the original library, checkpoints and settings back exactly.
struct BackupRestoreTransaction {
    struct Locations {
        var root: URL
        var appSupport: URL
        var checkpoints: URL
        var defaults: UserDefaults
        var domain: String
        /// Folders of `appSupport` whose copy on the device is kept whatever the backup holds.
        var preservedFolders: [String]
        /// Pass 35: where SwiftData actually keeps the library. On a signed
        /// install with an App Group (his), that is the group's container,
        /// not `appSupport`; nil or equal to `appSupport` = the same place.
        var storeDirectory: URL? = nil
        var separateStoreDirectory: URL? {
            guard let storeDirectory,
                  storeDirectory.standardizedFileURL.path != appSupport.standardizedFileURL.path else { return nil }
            return storeDirectory
        }
        var staged: URL { root.appending(path: "staged") }
        var previous: URL { root.appending(path: "previous") }
        var ready: URL { root.appending(path: "ready") }
        var transaction: URL { root.appending(path: "transaction") }
        var journal: URL { transaction.appending(path: "journal.json") }
    }
    private struct Move: Codable { var from: URL; var to: URL }
    private struct Journal: Codable {
        var version = 1
        var moves: [Move] = []
        var committed = false
        var oldDefaults: Data
    }
    enum Failure: LocalizedError {
        case invalid(String), recovery(String)
        var errorDescription: String? {
            switch self {
            case .invalid(let why): "The restore was not applied: " + why
            case .recovery(let why): "Restore recovery needs attention: " + why
            }
        }
    }

    /// `afterMove` is a fault-injection seam for disposable-data tests.
    static func apply(_ locations: Locations, afterMove: ((Int) throws -> Void)? = nil) throws {
        let fm = FileManager.default
        try recover(locations)
        guard fm.fileExists(atPath: locations.ready.path) else { return }
        let incoming = locations.staged.appending(path: "AppSupport")
        // Pass 35: only the parts he chose that the backup holds; every other
        // part keeps what is on the phone now.
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let holds = (try? Data(contentsOf: locations.staged.appending(path: "manifest.json")))
            .flatMap { try? decoder.decode(BackupService.Manifest.self, from: $0) }?.holds ?? Set(BackupCategory.allCases)
        let chosen = holds.intersection(RestorePlan.load(from: locations.staged)?.categories ?? Set(BackupCategory.allCases))
        let settingsData = try? Data(contentsOf: locations.staged.appending(path: "defaults.plist"))
        let savedSettings = settingsData.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        guard fm.fileExists(atPath: incoming.path), !chosen.contains(.settings) || savedSettings != nil else {
            throw Failure.invalid("the staged library or settings are missing")
        }
        let old = locations.transaction.appending(path: "previous")
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        let oldSettings = locations.defaults.persistentDomain(forName: locations.domain) ?? [:]
        var journal = Journal(oldDefaults: try PropertyListSerialization.data(fromPropertyList: oldSettings, format: .binary, options: 0))
        func save() throws {
            try JSONEncoder().encode(journal).write(to: locations.journal, options: .atomic)
        }
        func move(_ from: URL, _ to: URL) throws {
            guard fm.fileExists(atPath: from.path) else { return }
            guard !fm.fileExists(atPath: to.path) else { throw Failure.invalid("a restore destination already exists") }
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            journal.moves.append(Move(from: from, to: to))
            try save() // intent is durable before the rename
            try fm.moveItem(at: from, to: to)
            try afterMove?(journal.moves.count)
        }
        try save()
        try journal.oldDefaults.write(to: old.appending(path: "defaults.plist"), options: .atomic)
        do {
            try move(locations.appSupport, old.appending(path: "AppSupport"))
            try move(incoming, locations.appSupport)
            // Pass 35: parts not being restored keep what was on the phone:
            // the current entry goes back in; the backup's copy is set aside.
            let oldSupport = old.appending(path: "AppSupport")
            let preserved = Set(locations.preservedFolders.compactMap { $0.split(separator: "/").first.map(String.init) })
            let oldEntries = (try? fm.contentsOfDirectory(at: oldSupport, includingPropertiesForKeys: nil)) ?? []
            let oldNames = Set(oldEntries.map(\.lastPathComponent))
            for entry in oldEntries {
                let name = entry.lastPathComponent
                guard !preserved.contains(name), !chosen.contains(BackupCategory.of(appSupportEntry: name)) else { continue }
                try move(locations.appSupport.appending(path: name), locations.transaction.appending(path: "not-restored-" + name))
                try move(entry, locations.appSupport.appending(path: name))
            }
            for entry in (try? fm.contentsOfDirectory(at: locations.appSupport, includingPropertiesForKeys: nil)) ?? [] {
                let name = entry.lastPathComponent
                guard !preserved.contains(name), !chosen.contains(BackupCategory.of(appSupportEntry: name)),
                      !oldNames.contains(name) else { continue }
                try move(entry, locations.transaction.appending(path: "not-restored-" + name))
            }
            // Pass 35: the library goes where SwiftData opens it. The live
            // one (and its -wal/-shm) is set aside with the rest of the old
            // data; every rename is journaled like the others.
            if chosen.contains(.library), let storeDirectory = locations.separateStoreDirectory {
                let restoredStores = ((try? fm.contentsOfDirectory(at: locations.appSupport, includingPropertiesForKeys: nil)) ?? [])
                    .filter { ["store", "sqlite"].contains($0.pathExtension) }
                for restored in restoredStores {
                    let name = restored.lastPathComponent
                    for suffix in ["", "-wal", "-shm"] {
                        try move(storeDirectory.appending(path: name + suffix),
                                 old.appending(path: "LiveStore").appending(path: name + suffix))
                    }
                    try move(restored, storeDirectory.appending(path: name))
                }
            }
            for folder in locations.preservedFolders {
                let kept = old.appending(path: "AppSupport").appending(path: folder)
                let current = locations.appSupport.appending(path: folder)
                let aside = locations.transaction.appending(path: "backup-cache-" + folder)
                let isReaders = folder == NeuralReaderStore.folderName
                // A current model cache (or larger reader, its ready marker
                // with it) stays. A legacy backup containing the same cache
                // is moved aside rather than mixed with it.
                if isReaders ? NeuralReaderStore.holdsReader(in: kept) : fm.fileExists(atPath: kept.path) {
                    try move(current, aside)
                    try move(kept, current)
                } else if !chosen.contains(BackupCategory.of(appSupportEntry: folder.split(separator: "/").first.map(String.init) ?? folder)) {
                    // None here, and its part wasn't chosen: it stays out.
                    try move(current, aside)
                } else if isReaders, fm.fileExists(atPath: current.path) {
                    // An older backup's reader comes in, but not its ready
                    // markers: they say a Neural Engine compiled the model,
                    // perhaps another device's. Settings gets it ready again.
                    for name in try fm.contentsOfDirectory(atPath: current.path).sorted() where name.hasSuffix(".ready") {
                        try move(current.appending(path: name), locations.transaction.appending(path: "backup-ready-markers/" + name))
                    }
                    // As when it was added: out of the device's own backup.
                    var values = URLResourceValues(); values.isExcludedFromBackup = true
                    var readers = current; try? readers.setResourceValues(values)
                }
            }
            if chosen.contains(.processing) {
                try move(locations.checkpoints, old.appending(path: "Checkpoints"))
                try move(locations.staged.appending(path: "Checkpoints"), locations.checkpoints)
            }
            if chosen.contains(.settings), let savedSettings {
                locations.defaults.setPersistentDomain(savedSettings, forName: locations.domain)
            }
            journal.committed = true
            try save() // next launch finalizes, never rolls back committed data
        } catch {
            do { try recover(locations) }
            catch { throw Failure.recovery(error.localizedDescription) }
            throw error
        }
        try finalize(locations)
    }

    /// Call before opening the database, even when no ready marker remains.
    static func recover(_ locations: Locations) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: locations.journal.path) else { return }
        var journal: Journal
        do { journal = try JSONDecoder().decode(Journal.self, from: Data(contentsOf: locations.journal)) }
        catch { throw Failure.recovery("the journal cannot be read; all copies were preserved") }
        guard journal.version == 1 else { throw Failure.recovery("this journal requires a newer app") }
        // A journal is local bookkeeping, never a path supplied by an archive.
        let allowed = [locations.root, locations.appSupport, locations.checkpoints] + [locations.separateStoreDirectory].compactMap { $0 }
        func allowedPath(_ url: URL) -> Bool {
            let path = url.standardizedFileURL.path
            return allowed.contains { root in
                let base = root.standardizedFileURL.path
                return path == base || path.hasPrefix(base + "/")
            }
        }
        guard journal.moves.allSatisfy({ allowedPath($0.from) && allowedPath($0.to) }) else {
            throw Failure.recovery("the journal contains an unexpected path; all copies were preserved")
        }
        if journal.committed { try finalize(locations); return }
        while let move = journal.moves.last {
            let sourceExists = fm.fileExists(atPath: move.from.path)
            let destinationExists = fm.fileExists(atPath: move.to.path)
            // Both exist when an intended move failed before it happened.
            // Never delete either copy to guess what should be restored.
            if sourceExists && destinationExists { throw Failure.recovery("both copies exist at " + move.from.lastPathComponent) }
            if !sourceExists && destinationExists {
                try fm.createDirectory(at: move.from.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: move.to, to: move.from)
            }
            // Persist each reversal before reversing a parent directory.
            // Recovery is idempotent even if it too is interrupted.
            journal.moves.removeLast()
            try JSONEncoder().encode(journal).write(to: locations.journal, options: .atomic)
        }
        guard let settings = try PropertyListSerialization.propertyList(from: journal.oldDefaults, format: nil) as? [String: Any] else {
            throw Failure.recovery("the saved original settings could not be read")
        }
        locations.defaults.setPersistentDomain(settings, forName: locations.domain)
        try fm.removeItem(at: locations.transaction)
        // The ready marker and complete staged backup remain for an explicit retry.
    }

    private static func finalize(_ locations: Locations) throws {
        let fm = FileManager.default
        let old = locations.transaction.appending(path: "previous")
        let former = locations.transaction.appending(path: "former-previous")
        if fm.fileExists(atPath: old.path) {
            if fm.fileExists(atPath: locations.previous.path) {
                try fm.moveItem(at: locations.previous, to: former)
            }
            try fm.moveItem(at: old, to: locations.previous)
        }
        try Data().write(to: locations.previous.appending(path: "restored-transaction"), options: .atomic)
        if fm.fileExists(atPath: locations.ready.path) { try fm.removeItem(at: locations.ready) }
        if fm.fileExists(atPath: locations.staged.path) { try fm.removeItem(at: locations.staged) }
        try fm.removeItem(at: locations.transaction)
    }
}
