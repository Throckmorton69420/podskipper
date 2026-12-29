import Foundation
import SwiftData

/// Pass 97: once, on a device whose history was lost on 28 Dec 2026: every older copy of the library still in PodSkipper's
/// own space is read, and what it knows of the listening is put back. Those are backups made by hand (also one deleted in the
/// Files app within the month), the data kept from before a restore, and a library set aside when it moved.
///
/// The shared file itself holds nothing more: SwiftData gives the emptied pages back to iOS as it saves (tried on a copy,
/// 29 Dec: 0 of 1,500 sessions left after the other app's first save).
enum HistoryRescue {
    static let doneKey = "history.rescued.v1"

    /// Episodes were played before that day and no session from before it is left: they went with the library.
    static func isNeeded(_ context: ModelContext) -> Bool {
        let day = Date(timeIntervalSince1970: LostLibrary.since)
        guard let sessions = try? context.fetchCount(FetchDescriptor<ListeningSession>(predicate: #Predicate { $0.startedAt < day })),
              let played = try? context.fetchCount(FetchDescriptor<Episode>(predicate: #Predicate { $0.isPlayed })) else { return false }
        return sessions == 0 && played > 0
    }

    struct Found: Sendable {
        var files: [HistoryImport.File] = []
        /// Said in the log, readable or not, so a Diagnostics export shows what there was.
        var notes: [String] = []
    }

    static func search(locations: BackupService.Locations = .live, setAside: URL = LibraryStore.home.setAside,
                       temporary: URL = FileManager.default.temporaryDirectory) -> Found {
        let fm = FileManager.default
        var found = Found()
        let work = temporary.appending(path: "HistoryRescue-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: work) }
        func take(_ library: URL, _ what: String) {
            do {
                let copy = work.appending(path: UUID().uuidString + ".store")
                try fm.createDirectory(at: work, withIntermediateDirectories: true)
                // With what is still in its write-ahead log. The original is never opened by SwiftData, which would change it.
                for end in ["", "-wal", "-shm"] where fm.fileExists(atPath: library.path + end) {
                    try fm.copyItem(atPath: library.path + end, toPath: copy.path + end)
                }
                let file = try autoreleasepool {
                    let context = ModelContext(try LibraryStore.openContainer(at: copy).get())
                    context.autosaveEnabled = false
                    return try HistoryKeeper.make(context, device: what)
                }
                let counts = HistoryKeeper.counts(file)
                found.notes.append("\(what): \(counts.played) played, \(counts.sessions) sessions")
                if counts.played + counts.sessions > 0 { found.files.append(file.followingNothing) }
            } catch { found.notes.append("\(what): couldn't be read (\(error.localizedDescription))") }
        }
        for (root, what) in [(setAside, "library set aside"), (locations.restoreRoot, "data from before a restore")] {
            guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in walker where url.lastPathComponent == "default.store" { take(url, what) }
        }
        let stored = BackupService.stored(locations: locations)
        for backup in stored.backups + stored.trashed + stored.strays where backup.pathExtension == BackupService.fileExtension {
            let what = "backup of \(BackupService.backupDate(backup).formatted(date: .abbreviated, time: .omitted))"
            let folder = work.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            do {
                try BackupService.extract(backup, into: folder, report: BackupService.ExtractReport(), only: "AppSupport/default.store") { _ in }
                let library = folder.appending(path: "AppSupport/default.store")
                if fm.fileExists(atPath: library.path) { take(library, what) } else { found.notes.append("\(what): holds no library") }
            } catch { found.notes.append("\(what): couldn't be read (\(error.localizedDescription))") }
            try? fm.removeItem(at: folder)
        }
        return found
    }

    @MainActor
    static func runIfNeeded(_ context: ModelContext, defaults: UserDefaults = .standard) async {
        guard !DemoData.isEnabled, !defaults.bool(forKey: doneKey) else { return }
        guard isNeeded(context) else { defaults.set(true, forKey: doneKey); return }
        let found = await Task.detached(priority: .utility) { search() }.value
        BackgroundLog.shared.note("History: older copies on this device: " + (found.notes.isEmpty ? "none" : found.notes.joined(separator: "; ")))
        do {
            for file in found.files {
                let result = try await HistoryImport.importFile(file, into: context)
                await HistoryCare.shared.noteRestored(result, from: file.device ?? "a copy", rows: file.episodes.count, context)
            }
            // The stations every library starts with went too, and are only made once.
            if (try context.fetchCount(FetchDescriptor<SmartFilter>())) == 0 {
                defaults.removeObject(forKey: "seededFilters")
                SmartFilterSeeder.seedIfNeeded(context: context)
            }
            defaults.set(true, forKey: doneKey)
        } catch {
            BackgroundLog.shared.note("History: an older copy couldn't be put back, tried again at the next launch: \(error.localizedDescription)")
        }
    }
}
