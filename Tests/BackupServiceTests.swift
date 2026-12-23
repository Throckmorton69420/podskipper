import XCTest
import SQLite3
@testable import PodSkipper

final class BackupServiceTests: XCTestCase {
    private var home: URL!
    private var suite: String!
    private var locations: BackupService.Locations!
    override func setUpWithError() throws {
        suite = "BackupTests." + UUID().uuidString
        home = URL.temporaryDirectory.appending(path: suite)
        locations = .init(appSupport: home.appending(path: "Support"), documents: home.appending(path: "Documents"),
                          restoreRoot: home.appending(path: "Library/Restore"), checkpoints: home.appending(path: "Checkpoints"),
                          defaults: UserDefaults(suiteName: suite)!, domain: suite)
        locations.defaults.set("original", forKey: "setting")
        try write("transcript", to: locations.appSupport.appending(path: "Transcripts/a.json"))
        try write("answers", to: locations.checkpoints.appending(path: "a.json"))
        try write("audio", to: locations.appSupport.appending(path: "Episodes/a.mp3"))
        try write("downloaded-model", to: locations.appSupport.appending(path: ModelStore.folderName + "/weights.bin"))
        try write("core-model", to: locations.appSupport.appending(path: "CoreAIKit/Models/weights.bin"))
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(locations.appSupport.appending(path: "default.store").path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, "CREATE TABLE history(value TEXT); INSERT INTO history VALUES('original');", nil, nil, nil), SQLITE_OK)
    }
    override func tearDown() {
        locations.defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: home)
        super.tearDown()
    }
    private func write(_ value: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(value.utf8).write(to: file)
    }
    private func manifest(audio: Bool = false) -> BackupService.Manifest {
        .init(createdAt: .now, build: "test", bundleID: suite, shows: 1, episodes: 1, includesAudio: audio)
    }

    func testArchiveStageRestoreRoundTripKeepsCheckpointsAndDownloadCaches() async throws {
        let backup = try await BackupService.make(manifest: manifest(audio: true), locations: locations) { _, _ in }
        XCTAssertTrue(BackupService.hasBackupName(backup))
        let staged = try await BackupService.stage(backup, locations: locations) { _, _ in }
        XCTAssertEqual(staged.formatVersion, 2)
        XCTAssertTrue(staged.files?.keys.contains("AppSupport/Episodes/a.mp3") == true)
        XCTAssertFalse(staged.files?.keys.contains(where: { $0.contains("weights.bin") }) == true)
        try write("changed", to: locations.appSupport.appending(path: "Transcripts/a.json"))
        try write("unrelated", to: locations.appSupport.appending(path: "extra.txt"))
        locations.defaults.set("changed", forKey: "setting")
        try BackupService.applyPendingRestore(locations: locations)
        XCTAssertEqual(try String(contentsOf: locations.appSupport.appending(path: "Transcripts/a.json"), encoding: .utf8), "transcript")
        XCTAssertFalse(FileManager.default.fileExists(atPath: locations.appSupport.appending(path: "extra.txt").path))
        XCTAssertEqual(try String(contentsOf: locations.checkpoints.appending(path: "a.json"), encoding: .utf8), "answers")
        XCTAssertEqual(locations.defaults.string(forKey: "setting"), "original")
        XCTAssertTrue(FileManager.default.fileExists(atPath: locations.appSupport.appending(path: ModelStore.folderName + "/weights.bin").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: locations.appSupport.appending(path: "CoreAIKit/Models/weights.bin").path))
        try BackupService.validateDatabase(locations.appSupport.appending(path: "default.store"))
    }

    /// Pass 35: his library lives in the App Group container. A backup
    /// must hold that library — not the stale copy in Application Support —
    /// and a restore must put it back where SwiftData opens it.
    func testBackupAndRestoreUseTheLibraryWhereSwiftDataKeepsIt() async throws {
        let group = home.appending(path: "Group/Library/Application Support")
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        func makeStore(_ url: URL, _ value: String) {
            var db: OpaquePointer?
            XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
            XCTAssertEqual(sqlite3_exec(db, "CREATE TABLE IF NOT EXISTS history(value TEXT); DELETE FROM history; INSERT INTO history VALUES('\(value)');", nil, nil, nil), SQLITE_OK)
            sqlite3_close(db)
        }
        func value(_ url: URL) -> String? {
            var db: OpaquePointer?, statement: OpaquePointer?
            guard sqlite3_open(url.path, &db) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(statement); sqlite3_close(db) }
            guard sqlite3_prepare_v2(db, "SELECT value FROM history", -1, &statement, nil) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) else { return nil }
            return String(cString: text)
        }
        makeStore(group.appending(path: "default.store"), "live")
        // setUp's Application Support store says "original": the stale copy.
        locations.storeDirectory = group
        let backup = try await BackupService.make(manifest: manifest(), locations: locations) { _, _ in }
        _ = try await BackupService.stage(backup, locations: locations) { _, _ in }
        makeStore(group.appending(path: "default.store"), "changed after the backup")
        try BackupService.applyPendingRestore(locations: locations)
        XCTAssertEqual(value(group.appending(path: "default.store")), "live", "the restored library is the backed-up live one")
        XCTAssertEqual(value(locations.restoreRoot.appending(path: "previous/LiveStore/default.store")), "changed after the backup")
    }

    /// Pass 35: a backup of chosen parts holds only those, says so, and
    /// unpacks without the parts it doesn't hold.
    func testChosenPartsBackupHoldsOnlyThoseAndStages() async throws {
        var chosen = manifest()
        chosen.categories = [.settings, .transcripts]
        let backup = try await BackupService.make(manifest: chosen, locations: locations) { _, _ in }
        let staged = try await BackupService.stage(backup, locations: locations) { _, _ in }
        XCTAssertEqual(staged.holds, [.settings, .transcripts])
        let files = Set(staged.files?.keys.map { $0 } ?? [])
        XCTAssertTrue(files.contains("AppSupport/Transcripts/a.json"))
        XCTAssertTrue(files.contains("defaults.plist"))
        XCTAssertFalse(files.contains { $0.hasSuffix(".store") }, "no library")
        XCTAssertFalse(files.contains { $0.hasPrefix("Checkpoints/") }, "no processing state")
        let summary = BackupCategory.summarize(staged.files ?? [:])
        XCTAssertEqual(summary[.transcripts]?.files, 1)
        // Restoring it keeps the phone's library and work.
        try BackupService.applyPendingRestore(locations: locations)
        try BackupService.validateDatabase(locations.appSupport.appending(path: "default.store"))
        XCTAssertEqual(try String(contentsOf: locations.checkpoints.appending(path: "a.json"), encoding: .utf8), "answers")
    }

    /// Pass 35: a live library is in WAL mode. iOS can't read a WAL copy
    /// read-only without its -shm, so the restore check failed on backups of
    /// a live library. The copy is now self-contained; old WAL copies still pass.
    func testWALLibraryCopiesAreSelfContainedAndOldOnesStillValidate() throws {
        let live = home.appending(path: "live.store")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(live.path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, "PRAGMA journal_mode=WAL; CREATE TABLE t(x); INSERT INTO t VALUES(1);", nil, nil, nil), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertTrue(BackupService.isWALMode(live))
        let copy = home.appending(path: "copy.store")
        try BackupService.copyDatabase(live, to: copy)
        XCTAssertFalse(BackupService.isWALMode(copy))
        try BackupService.validateDatabase(copy)
        // A pre-Pass 35 backup: the same database with WAL in its header and no -shm.
        let old = home.appending(path: "old/copy.store")
        try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        var oldDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open(old.path, &oldDB), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(oldDB, "PRAGMA journal_mode=WAL; CREATE TABLE t(x);", nil, nil, nil), SQLITE_OK)
        sqlite3_close(oldDB)
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: old.path + suffix) }
        XCTAssertTrue(BackupService.isWALMode(old))
        try BackupService.validateDatabase(old)
    }

    func testCorruptAndInsufficientSpaceLeaveExistingPendingRestoreIntact() async throws {
        let backup = try await BackupService.make(manifest: manifest(), locations: locations) { _, _ in }
        _ = try await BackupService.stage(backup, locations: locations) { _, _ in }
        let originalStage = try Data(contentsOf: locations.staged.appending(path: "manifest.json"))
        let corrupt = home.appending(path: "broken.podskipper")
        try write("not an archive", to: corrupt)
        for (file, capacity) in [(corrupt, Int64.max), (backup, Int64(0))] {
            do {
                _ = try await BackupService.stage(file, locations: locations, availableCapacity: capacity) { _, _ in }
                XCTFail("An invalid restore was staged")
            } catch {}
            XCTAssertEqual(try Data(contentsOf: locations.staged.appending(path: "manifest.json")), originalStage)
            XCTAssertTrue(FileManager.default.fileExists(atPath: locations.ready.path))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: locations.staged.appending(path: "AppSupport/Episodes/a.mp3").path))
    }

    func testRetentionKeepsNewestAndExternalCopyAndIndividualDeleteIsScoped() async throws {
        var made: [URL] = []
        for _ in 0..<3 { made.append(try await BackupService.make(manifest: manifest(), locations: locations) { _, _ in }) }
        XCTAssertEqual(Set(made).count, 3, "Making two backups in one minute cannot overwrite either one")
        let external = home.appending(path: "external-copy.podskipper")
        try FileManager.default.copyItem(at: made[0], to: external)
        let kept = BackupService.removeOldBackups(keeping: 2, justMade: made[2], locations: locations)
        XCTAssertEqual(kept.removed, 1)
        XCTAssertEqual(BackupService.existingBackups(locations: locations).count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: made[2].path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: external.path))
        XCTAssertThrowsError(try BackupService.deleteBackup(external, locations: locations))
        try BackupService.deleteBackup(made[2], locations: locations)
        XCTAssertEqual(BackupService.existingBackups(locations: locations).count, 1)
    }

    func testCorruptLedgerCannotAuthorizeRetentionOrBeOverwritten() async throws {
        let backup = try await BackupService.make(manifest: manifest(), locations: locations) { _, _ in }
        let corrupt = Data("broken ownership record".utf8)
        try corrupt.write(to: locations.ledger)
        let next = try await BackupService.make(manifest: manifest(), locations: locations) { _, _ in }
        XCTAssertEqual(BackupService.removeOldBackups(keeping: 1, justMade: next, locations: locations).removed, 0)
        XCTAssertEqual(try Data(contentsOf: locations.ledger), corrupt)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
    }

    func testLegacyArchiveWithoutInventoryStillRestores() async throws {
        let backup = try await BackupService.make(manifest: manifest(), locations: locations) { _, _ in }
        let tree = home.appending(path: "Legacy")
        try BackupService.extract(backup, into: tree, report: .init()) { _ in }
        let manifestFile = tree.appending(path: "manifest.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: manifestFile)) as? [String: Any])
        for key in ["formatVersion", "files", "checksums"] { json.removeValue(forKey: key) }
        try JSONSerialization.data(withJSONObject: json).write(to: manifestFile)
        let legacy = home.appending(path: "legacy.podskipper")
        try BackupService.archive(tree, to: legacy, compress: true) { _ in }
        let result = try await BackupService.stage(legacy, locations: locations) { _, _ in }
        XCTAssertNil(result.formatVersion)
        try BackupService.applyPendingRestore(locations: locations)
        try BackupService.validateDatabase(locations.appSupport.appending(path: "default.store"))
    }

    func testSameSizeCorruptionAndMissingFilesRejectWithoutReplacingPendingRestore() async throws {
        let backup = try await BackupService.make(manifest: manifest(), locations: locations) { _, _ in }
        _ = try await BackupService.stage(backup, locations: locations) { _, _ in }
        let oldManifest = try Data(contentsOf: locations.staged.appending(path: "manifest.json"))
        let tree = home.appending(path: "Damaged")
        try BackupService.extract(backup, into: tree, report: .init()) { _ in }
        let transcript = tree.appending(path: "AppSupport/Transcripts/a.json")
        try write("transcripx", to: transcript)
        for missing in [false, true] {
            if missing { try FileManager.default.removeItem(at: transcript) }
            let damaged = home.appending(path: "damaged-\(missing).podskipper")
            try BackupService.archive(tree, to: damaged, compress: true) { _ in }
            do {
                _ = try await BackupService.stage(damaged, locations: locations) { _, _ in }
                XCTFail("A damaged archive was staged")
            } catch {}
            XCTAssertEqual(try Data(contentsOf: locations.staged.appending(path: "manifest.json")), oldManifest)
            XCTAssertEqual(try String(contentsOf: locations.appSupport.appending(path: "Transcripts/a.json"), encoding: .utf8), "transcript")
        }
    }

    // MARK: The larger Ad Reader (757 MB, added from Files)

    private var readers: URL { locations.appSupport.appending(path: "Readers") }
    private func text(_ file: URL) -> String? { try? String(contentsOf: file, encoding: .utf8) }

    /// A reader as `NeuralReaderInstaller` leaves it, its three files marked with `mark`.
    private func writeReader(_ mark: String, in folder: URL, ready: Bool = true) throws {
        try write(mark + "-weights", to: folder.appending(path: "ReaderT400.bin"))
        try write(mark + "-model", to: folder.appending(path: "ReaderT400.mlmodelc/coremldata.bin"))
        if ready { try write(mark + "-ready", to: folder.appending(path: "ReaderT400.ready")) }
    }

    private func assertReader(_ mark: String, ready: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(text(readers.appending(path: "ReaderT400.bin")), mark + "-weights", file: file, line: line)
        XCTAssertEqual(text(readers.appending(path: "ReaderT400.mlmodelc/coremldata.bin")), mark + "-model", file: file, line: line)
        XCTAssertEqual(text(readers.appending(path: "ReaderT400.ready")), ready ? mark + "-ready" : nil, file: file, line: line)
    }

    /// A backup as builds before this change made it: the reader is inside, in its inventory and checksums.
    private func olderBackup(holding mark: String) async throws -> URL {
        let made = try await BackupService.make(manifest: manifest(), locations: locations) { _, _ in }
        let tree = home.appending(path: "Older-" + UUID().uuidString)
        try BackupService.extract(made, into: tree, report: .init()) { _ in }
        try? FileManager.default.removeItem(at: tree.appending(path: "AppSupport/Readers"))
        try writeReader(mark, in: tree.appending(path: "AppSupport/Readers"))
        let manifestFile = tree.appending(path: "manifest.json")
        let decoder = JSONDecoder(), encoder = JSONEncoder()
        decoder.dateDecodingStrategy = .iso8601
        encoder.dateEncodingStrategy = .iso8601
        var older = try decoder.decode(BackupService.Manifest.self, from: Data(contentsOf: manifestFile))
        try FileManager.default.removeItem(at: manifestFile)
        older.files = try BackupService.inventory(tree)
        older.checksums = try BackupService.checksums(tree, files: older.files ?? [:])
        try encoder.encode(older).write(to: manifestFile)
        let file = home.appending(path: "older-" + mark + ".podskipper")
        try BackupService.archive(tree, to: file, compress: true) { _ in }
        return file
    }

    /// 757 MB that can be added again from Files: not in a backup, nor in the sizes offered when choosing its parts.
    func testBackupLeavesTheLargerReaderOut() async throws {
        let before = BackupService.categorySizes(locations: locations)[.other] ?? 0
        try writeReader("mine", in: readers)
        XCTAssertEqual(BackupService.categorySizes(locations: locations)[.other] ?? 0, before, "the size offered leaves it out")
        try write("small", to: locations.appSupport.appending(path: "extra.txt"))
        let backup = try await BackupService.make(manifest: manifest(audio: true), locations: locations) { _, _ in }
        let staged = try await BackupService.stage(backup, locations: locations) { _, _ in }
        let files = staged.files ?? [:]
        XCTAssertEqual(files.keys.filter { $0.contains("Reader") }, [])
        XCTAssertNotNil(files["AppSupport/extra.txt"], "other app files are still backed up")
        XCTAssertEqual(BackupCategory.summarize(files)[.other], .init(files: 1, bytes: 5))
        assertReader("mine")
    }

    /// A backup without the reader, every part chosen: the installed reader stays, with its ready marker, and isn't also
    /// held in the copy kept from before the restore.
    func testRestoreWithoutTheReaderKeepsTheInstalledOne() async throws {
        let backup = try await BackupService.make(manifest: manifest(), locations: locations) { _, _ in }
        try writeReader("mine", in: readers)
        _ = try await BackupService.stage(backup, locations: locations) { _, _ in }
        try BackupService.applyPendingRestore(locations: locations)
        assertReader("mine")
        XCTAssertFalse(FileManager.default.fileExists(atPath: locations.restoreRoot.appending(path: "previous/AppSupport/Readers").path))
    }

    /// An older backup that holds a reader: the installed one stays whole, and nothing of the backup's is mixed in — not
    /// even a marker for a reader that isn't ready here.
    func testRestoreOfAnOlderBackupHoldingAReaderKeepsTheInstalledOne() async throws {
        for ready in [true, false] {
            let backup = try await olderBackup(holding: "backup")
            try? FileManager.default.removeItem(at: readers)
            try writeReader("mine", in: readers, ready: ready)
            let staged = try await BackupService.stage(backup, locations: locations) { _, _ in }
            XCTAssertNotNil(staged.files?["AppSupport/Readers/ReaderT400.bin"], "the older backup does hold one")
            try BackupService.applyPendingRestore(locations: locations)
            assertReader("mine", ready: ready)
            XCTAssertFalse(FileManager.default.fileExists(atPath: locations.staged.path), "the backup's copy goes")
        }
    }

    /// No reader installed: the older backup's is put in, to be got ready here. Its marker says a Neural Engine compiled
    /// it, which may have been another device's, so the marker stays behind; a background reading would compile it.
    func testOlderBackupsReaderComesInWithoutItsReadyMarker() async throws {
        for leftEmpty in [false, true] {
            let backup = try await olderBackup(holding: "backup")
            try? FileManager.default.removeItem(at: readers)
            // The folder stays behind when a reader is removed in Settings.
            if leftEmpty { try FileManager.default.createDirectory(at: readers, withIntermediateDirectories: true) }
            _ = try await BackupService.stage(backup, locations: locations) { _, _ in }
            try BackupService.applyPendingRestore(locations: locations)
            assertReader("backup", ready: false)
            XCTAssertEqual(try readers.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true,
                           "757 MB stays out of iCloud's device backup, as when it was added")
        }
    }

    /// What the restore screen says: the reader isn't counted as other app files, and has a line of its own.
    func testRestoreInventoryTellsTheReaderApart() {
        let files: [String: Int64] = ["AppSupport/extra.txt": 5, "AppSupport/Readers/ReaderT400.bin": 700_000_000,
                                      "AppSupport/Readers/ReaderT400.mlmodelc/coremldata.bin": 57_000_000]
        XCTAssertEqual(BackupCategory.summarize(files)[.other], .init(files: 1, bytes: 5))
        let kept = BackupCategory.readerNote(files, installed: true), added = BackupCategory.readerNote(files, installed: false)
        XCTAssertTrue(kept?.contains(formattedBytes(757_000_000)) == true && kept?.contains("is kept instead") == true, kept ?? "nil")
        XCTAssertTrue(added?.contains("goes in with Other app files") == true, added ?? "nil")
        XCTAssertNil(BackupCategory.readerNote(["AppSupport/extra.txt": 5], installed: true))
        XCTAssertTrue(BackupCategory.of(archivePath: "AppSupport/Readers/ReaderT400.bin") == .other, "the part that brings it in")
    }

    /// Other app files not chosen: an older backup's reader isn't put in.
    func testOlderBackupsReaderStaysOutWhenItsPartIsNotChosen() async throws {
        let backup = try await olderBackup(holding: "backup")
        _ = try await BackupService.stage(backup, locations: locations) { _, _ in }
        try RestorePlan(categories: [.settings, .transcripts]).save(to: locations.staged)
        try BackupService.applyPendingRestore(locations: locations)
        XCTAssertFalse(FileManager.default.fileExists(atPath: readers.path))
    }

    /// A restore stopped at any rename puts the installed reader and its marker back, and keeps the backup for a retry.
    func testRollbackAtEveryStepRestoresTheReader() async throws {
        enum Injected: Error { case stop }
        for installed in [true, false] {
            let backup = try await olderBackup(holding: "backup")
            try? FileManager.default.removeItem(at: readers)
            if installed { try writeReader("mine", in: readers) }
            _ = try await BackupService.stage(backup, locations: locations) { _, _ in }
            var steps = 0
            for step in 1...40 {
                do {
                    try BackupRestoreTransaction.apply(locations.transaction) { if $0 == step { throw Injected.stop } }
                    break
                } catch is Injected { steps = step }
                if installed { assertReader("mine") } else { XCTAssertFalse(FileManager.default.fileExists(atPath: readers.path), "step \(step)") }
                let held = locations.staged.appending(path: "AppSupport/Readers")
                XCTAssertEqual(text(held.appending(path: "ReaderT400.bin")), "backup-weights", "step \(step)")
                XCTAssertEqual(text(held.appending(path: "ReaderT400.ready")), "backup-ready", "step \(step)")
                XCTAssertTrue(FileManager.default.fileExists(atPath: locations.ready.path))
            }
            XCTAssertGreaterThan(steps, 6, "the reader's own renames were among those stopped")
            assertReader(installed ? "mine" : "backup", ready: installed)
        }
    }
}
