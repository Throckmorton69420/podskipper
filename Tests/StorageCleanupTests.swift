import XCTest
import SwiftData
@testable import PodSkipper

@MainActor
final class StorageCleanupTests: XCTestCase {
    private var home: URL!
    private var suite: String!
    private var defaults: UserDefaults!
    private var container: ModelContainer!

    override func setUpWithError() throws {
        suite = "CleanupTests." + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        home = URL.temporaryDirectory.appending(path: suite)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        container = try ModelContainer(for: Podcast.self, Episode.self, AdSegment.self, Chapter.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: home)
        container = nil
        super.tearDown()
    }

    private func write(_ contents: String, at file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: file)
    }

    private func episode() -> Episode {
        let episode = Episode(guid: UUID().uuidString, title: "Kept episode", episodeDescription: "Kept information",
                              audioURL: "https://example.invalid/audio.mp3", publishedAt: .now, duration: 60)
        container.mainContext.insert(episode)
        return episode
    }

    private var permissionFailure: NSError { NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError) }

    func testNamedDownloadDeletionCannotEscapeOrDeleteDirectoriesOrLinks() throws {
        let directory = home.appending(path: "Episodes")
        let outside = home.appending(path: "important.json")
        try write("keep", at: outside)
        try FileManager.default.createDirectory(at: directory.appending(path: "folder"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: directory.appending(path: "linked.mp3"), withDestinationURL: outside)
        var retired = Set<String>()
        let result = FileStore.deleteNamedFiles(["../important.json", outside.path, "folder", "linked.mp3", ".", ".."],
                                               in: directory, retire: { retired.insert($0) })
        XCTAssertEqual(result.failed.count, 6)
        XCTAssertTrue(retired.isEmpty)
        XCTAssertEqual(try String(contentsOf: outside, encoding: .utf8), "keep")
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appending(path: "folder").path))
        let linkedDirectory = home.appending(path: "linked-directory")
        try FileManager.default.createSymbolicLink(at: linkedDirectory, withDestinationURL: home)
        XCTAssertEqual(FileStore.deleteNamedFiles(["important.json"], in: linkedDirectory, retire: { _ in }).failed, ["important.json"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
    }

    /// Pass 93, A8: a removal that is refused or fails is said, not taken for done.
    @MainActor func testARefusedRemovalSaysWhy() throws {
        let busy = episode(), free = episode()
        busy.guid = "busy"; free.guid = "free"
        let notice = RemovalNotice()
        var asked: [String] = []
        XCTAssertEqual(notice.remove([busy, free], protectedGUIDs: ["busy"], using: { episode, _ in asked.append(episode.guid); return .init() }), 1)
        XCTAssertEqual(asked, ["free"])
        XCTAssertEqual(notice.text, "“\(busy.title)” is in use. Remove it when PodSkipper has finished with it.")
        XCTAssertEqual(notice.remove([free], protectedGUIDs: [], using: { _, _ in .init(failed: ["a.mp3"]) }), 0)
        XCTAssertEqual(notice.text, "“\(free.title)” couldn’t be removed. Try again.")
        XCTAssertEqual(notice.remove([free], protectedGUIDs: [], using: { _, _ in .init() }), 1)
        XCTAssertNil(notice.text)
    }

    /// Pass 93, A7: several threads through the caches at once. The caches without a lock crash under this (3 of 3, run by themselves).
    func testDerivedCachesTakeSeveralThreadsAtOnce() {
        DispatchQueue.concurrentPerform(iterations: 20_000) { i in
            let guid = "pass93-race-\(i % 40)"
            DerivedCache.notes[guid] = String(i)
            DerivedCache.silence[guid] = [0...Double(i)]
            DerivedCache.rememberTranscript([], for: guid)
            _ = DerivedCache.transcript[guid]
            if i % 7 == 0 { DerivedCache.clear(guid) }
        }
        let kept = (0..<40).filter { DerivedCache.transcript["pass93-race-\($0)"] != nil }.count
        XCTAssertLessThanOrEqual(kept, 4, "only the last few transcripts stay in memory")
        for i in 0..<40 { DerivedCache.clear("pass93-race-\(i)") }
    }

    func testFailedAudioAndCompanionDeletionKeepOnlyTheirIndexEntriesAndReferences() throws {
        let directory = home.appending(path: "Episodes")
        try write("video", at: directory.appending(path: "legacy.mp4"))
        try write("audio", at: directory.appending(path: "legacy-audio.m4a"))
        let episode = episode()
        episode.localFilename = "legacy.mp4"
        var index: Set<String> = ["legacy.mp4", "legacy-audio.m4a"]
        let failure = permissionFailure
        let result = DownloadManager.removeFiles(episode, protectedGUIDs: [], directory: directory,
            removeItem: { file in
                if file.lastPathComponent == "legacy-audio.m4a" { throw failure }
                try FileManager.default.removeItem(at: file)
            }, retire: { index.remove($0) })
        XCTAssertEqual(result.removed, ["legacy.mp4"])
        XCTAssertEqual(result.failed, ["legacy-audio.m4a"])
        XCTAssertEqual(result.bytes, 5)
        XCTAssertEqual(index, ["legacy-audio.m4a"])
        // Keep the source reference until its companion can also be removed.
        XCTAssertEqual(episode.localFilename, "legacy.mp4")
        let retry = DownloadManager.removeFiles(episode, protectedGUIDs: [], directory: directory, retire: { index.remove($0) })
        XCTAssertEqual(retry.absent, ["legacy.mp4"])
        XCTAssertEqual(retry.removed, ["legacy-audio.m4a"])
        XCTAssertNil(episode.localFilename)
        XCTAssertTrue(index.isEmpty)
    }

    func testRemovalKeepsFailedEpisodeReferenceAndTranscriptCorrections() {
        let episode = episode()
        episode.localFilename = "original.mp4"
        episode.extractedAudioFilename = "track.m4a"
        episode.transcriptData = Data("saved".utf8)
        episode.isPlayed = true
        episode.playbackPosition = 20
        let cut = AdSegment(start: 10, end: 15, confidence: 100)
        cut.episode = episode
        container.mainContext.insert(cut)
        XCTAssertEqual(DownloadManager.remove(episode, deleteFile: { $0 != "track.m4a" }, protectedGUIDs: []), 0)
        XCTAssertNil(episode.localFilename)
        XCTAssertEqual(episode.extractedAudioFilename, "track.m4a")
        XCTAssertEqual(episode.transcriptData, Data("saved".utf8))
        XCTAssertTrue(episode.isPlayed)
        XCTAssertEqual(episode.playbackPosition, 20)
        XCTAssertEqual(episode.adSegments.first?.start, 10)
    }

    func testStorageSelectionIncludesInlineAndExtractedOnlyEpisodes() throws {
        let inline = episode(), extracted = episode(), text = episode(), empty = episode()
        inline.transcriptData = Data("inline".utf8)
        extracted.extractedAudioFilename = "only.m4a"
        text.transcriptText = "legacy text"
        try container.mainContext.save()
        let selected = Set(try container.mainContext.fetch(StorageCleanup.descriptor()).map(\.guid))
        XCTAssertEqual(selected, [inline.guid, extracted.guid, text.guid])
        XCTAssertFalse(selected.contains(empty.guid))
        XCTAssertEqual(StorageCleanup.inlineTranscriptBytes(inline), 6)
        XCTAssertEqual(StorageCleanup.inlineTranscriptBytes(text), 11)
    }

    func testExplicitTranscriptDeletionClearsResumeDataAndKeepsOtherCategories() throws {
        let episode = episode()
        episode.transcriptOnDisk = true
        episode.transcriptData = Data("inline".utf8)
        episode.transcriptText = "text"
        episode.localFilename = "kept.mp3"
        episode.isPlayed = true
        let transcript = home.appending(path: "Transcripts/transcript.json")
        let checkpoints = [home.appending(path: "Resume/text.json"), home.appending(path: "Answers/answers.json")]
        let unrelated = home.appending(path: "Answers/other.json")
        try write("transcript", at: transcript)
        for file in checkpoints { try write("checkpoint", at: file) }
        try write("keep", at: unrelated)
        var invalidated = [String]()
        let result = StorageCleanup.deleteTranscript(episode, transcriptURL: transcript, checkpointURLs: checkpoints,
            protectedGUIDs: [], invalidate: { invalidated.append($0); return true })
        XCTAssertTrue(result.completed)
        XCTAssertEqual(result.failed, 0)
        XCTAssertEqual(invalidated, [episode.guid])
        XCTAssertFalse(episode.hasTranscript)
        XCTAssertNil(episode.transcriptText)
        XCTAssertEqual(episode.localFilename, "kept.mp3")
        XCTAssertTrue(episode.isPlayed)
        XCTAssertEqual(episode.title, "Kept episode")
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
        for file in [transcript] + checkpoints { XCTAssertFalse(FileManager.default.fileExists(atPath: file.path)) }
    }

    func testFailedCheckpointDeletionPreservesTranscriptAndProgress() throws {
        let episode = episode()
        episode.transcriptOnDisk = true
        episode.transcriptData = Data("inline".utf8)
        let transcript = home.appending(path: "transcript.json"), checkpoint = home.appending(path: "checkpoint.json")
        try write("keep transcript", at: transcript)
        try write("keep resume", at: checkpoint)
        var invalidated = false
        let failure = permissionFailure
        let result = StorageCleanup.deleteTranscript(episode, transcriptURL: transcript, checkpointURLs: [checkpoint],
            protectedGUIDs: [], removeItem: { _ in throw failure }, invalidate: { _ in invalidated = true; return true })
        XCTAssertFalse(result.completed)
        XCTAssertEqual(result.failed, 1)
        XCTAssertFalse(invalidated)
        XCTAssertTrue(episode.hasTranscript)
        XCTAssertEqual(try String(contentsOf: transcript, encoding: .utf8), "keep transcript")
    }

    func testLiveOrQueuedOwnershipPreventsAnyCategoryDeletion() {
        let episode = episode()
        episode.localFilename = "kept.mp3"
        episode.transcriptData = Data("keep".utf8)
        var deletions = 0
        XCTAssertEqual(DownloadManager.remove(episode, deleteFile: { _ in deletions += 1; return true },
                                             protectedGUIDs: [episode.guid]), 0)
        let result = StorageCleanup.deleteTranscript(episode, checkpointURLs: [], protectedGUIDs: [episode.guid],
                                                     removeItem: { _ in deletions += 1 })
        XCTAssertTrue(result.kept)
        XCTAssertEqual(deletions, 0)
        XCTAssertEqual(episode.localFilename, "kept.mp3")
        XCTAssertTrue(episode.hasTranscript)
        let owners = ProcessingPipeline.cleanupProtectedGUIDs(active: ["playing", nil], queued: ["waiting"],
            owners: ["catchup:feed:guid", "maintenance:m", "video:v", "styles:s", "benchmark:reader"])
        XCTAssertEqual(owners, ["playing", "waiting", "feed:guid", "m", "v", "s"])
    }

    func testGlobalCleanupRetainsFailedAndQueuedFilesAndRetiresMissingReference() async throws {
        let directory = home.appending(path: "Episodes")
        let good = episode(), failed = episode(), queued = episode(), absent = episode()
        good.localFilename = "good.mp3"; failed.localFilename = "failed.mp3"
        queued.extractedAudioFilename = "queued.m4a"; absent.localFilename = "absent.mp3"
        try write("good", at: directory.appending(path: "good.mp3"))
        try write("failed", at: directory.appending(path: "failed.mp3"))
        try write("queued", at: directory.appending(path: "queued.m4a"))
        let store = ProcessingJobStore(file: home.appending(path: "processing.json"), defaults: defaults)
        store.setWaitingOrder([queued.guid])
        let pipeline = ProcessingPipeline(jobs: store, resources: HeavyWorkCoordinator(), worker: { _, _ in })
        pipeline.configure(context: container.mainContext, settings: AppSettings())
        let result = await pipeline.clearDownloads(in: directory, removeItem: { file in
            if file.lastPathComponent == "failed.mp3" {
                throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
            }
            try FileManager.default.removeItem(at: file)
        }, retire: { _ in })
        XCTAssertEqual(result.files, 1)
        XCTAssertEqual(result.bytes, 4)
        XCTAssertEqual(result.failed, 1)
        XCTAssertEqual(result.kept, 1)
        XCTAssertNil(good.localFilename)
        XCTAssertNil(absent.localFilename)
        XCTAssertEqual(failed.localFilename, "failed.mp3")
        XCTAssertEqual(queued.extractedAudioFilename, "queued.m4a")
    }

    func testStoredBackupCleanupKeepsUnrelatedTrashAndExternalCopies() throws {
        let documents = home.appending(path: "Documents"), temporary = home.appending(path: "Temporary")
        let locations = BackupService.Locations(appSupport: home.appending(path: "Support"), documents: documents,
            restoreRoot: home.appending(path: "Library/Restore"), checkpoints: home.appending(path: "Checkpoints"),
            defaults: defaults, domain: suite)
        let backup = documents.appending(path: ".Trash/wrapper/deleted.podskipper")
        let history = documents.appending(path: ".Trashes/PodSkipper Listening History 2026-10-02.csv")
        let unrelated = documents.appending(path: ".Trash/wrapper/important.txt")
        let external = URL.temporaryDirectory.appending(path: "External-" + UUID().uuidString + ".podskipper")
        defer { try? FileManager.default.removeItem(at: external) }
        for file in [backup, history, unrelated, external] { try write("keep or delete", at: file) }
        let before = BackupService.stored(locations: locations, temporaryDirectory: temporary)
        XCTAssertEqual(Set(before.trashed), [backup, history])
        _ = BackupService.deleteStoredBackupData(locations: locations, temporaryDirectory: temporary, log: { _ in })
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: history.path))
        XCTAssertEqual(try String(contentsOf: unrelated, encoding: .utf8), "keep or delete")
        XCTAssertTrue(FileManager.default.fileExists(atPath: external.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.deletingLastPathComponent().path))
    }

    func testGlobalCleanupKeepsQueuedFilenameIntroducedAfterInitialSnapshot() async throws {
        let directory = home.appending(path: "Episodes")
        let trigger = episode(), prepared = episode()
        trigger.localFilename = "a-trigger.mp3"
        // A download completion has moved the bytes before its MainActor
        // continuation stores the filename. The initial episode fetch omits it.
        try write("trigger", at: directory.appending(path: "a-trigger.mp3"))
        try write("prepared audio", at: directory.appending(path: "z-prepared.mp3"))
        let store = ProcessingJobStore(file: home.appending(path: "processing.json"), defaults: defaults)
        store.setWaitingOrder([prepared.guid])
        let pipeline = ProcessingPipeline(jobs: store, resources: HeavyWorkCoordinator(), worker: { _, _ in })
        pipeline.configure(context: container.mainContext, settings: AppSettings())
        let completeDownload: @MainActor @Sendable () -> Void = { prepared.localFilename = "z-prepared.mp3" }
        let result = await pipeline.clearDownloads(in: directory, removeItem: { file in
            try FileManager.default.removeItem(at: file)
            if file.lastPathComponent == "a-trigger.mp3" {
                MainActor.assumeIsolated { completeDownload() }
            }
        }, retire: { _ in })
        XCTAssertEqual(result.files, 1)
        XCTAssertEqual(result.kept, 1)
        XCTAssertEqual(result.failed, 0)
        XCTAssertEqual(prepared.localFilename, "z-prepared.mp3")
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appending(path: "z-prepared.mp3").path))
    }

    func testStoredCleanupCannotRemoveAFileMarkedForBackupOrRestore() throws {
        let documents = home.appending(path: "Documents"), temporary = home.appending(path: "Temporary")
        let locations = BackupService.Locations(appSupport: home.appending(path: "Support"), documents: documents,
            restoreRoot: home.appending(path: "Library/Restore"), checkpoints: home.appending(path: "Checkpoints"),
            defaults: defaults, domain: suite)
        let backup = documents.appending(path: "copied.podskipper")
        try write("copied backup", at: backup)
        BackupService.markInUse(backup)
        BackupService.markInUse(backup)
        BackupService.unmarkInUse(backup) // a second reader still owns it
        XCTAssertEqual(BackupService.deleteStoredBackupData(locations: locations, temporaryDirectory: temporary, log: { _ in }), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
        BackupService.unmarkInUse(backup)
        _ = BackupService.deleteStoredBackupData(locations: locations, temporaryDirectory: temporary, log: { _ in })
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup.path))
    }

    // MARK: Pass 82: every kind of model, listed and deleted with nothing left behind

    private func sparse(_ url: URL, bytes: Int64) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(bytes))
        try handle.close()
    }

    /// The phone's layout: Models/<org>/<name> (MLX), Models/gguf (CPU), CoreAIKit/Models/<repo>/<rev>/<build>.
    private func phone() throws -> (ModelStorage.Locations, cpu: CPUModel, spec: LocalModelSpec, coreAI: String) {
        let locations = ModelStorage.Locations(mlxRoot: home.appending(path: "Models"), coreAIRoot: home.appending(path: "CoreAIKit/Models"),
                                               caches: home.appending(path: "Caches"), temporary: home.appending(path: "tmp"))
        let cpu = try XCTUnwrap(CPUReading.catalog.min { $0.bytes < $1.bytes })
        let spec = try XCTUnwrap(LocalModelSpec.all.first)
        let coreAI = "mlboydaisuke/qwen3-4b-CoreAI-official/e40878f/ios"
        // CPU: a complete catalog file, an unknown .gguf, resume data and an import's staging copy.
        try sparse(locations.cpuRoot.appending(path: cpu.file), bytes: cpu.bytes)
        try write("x", at: locations.cpuRoot.appending(path: "mystery.gguf"))
        try write("resume", at: locations.cpuRoot.appending(path: ".resume-" + cpu.id))
        try write("half", at: locations.cpuRoot.appending(path: ".import-" + cpu.file))
        // MLX: the model and a stopped import beside it.
        let mlx = locations.mlxRoot.appending(path: spec.id)
        try write("{}", at: mlx.appending(path: "config.json"))
        try write(String(repeating: "w", count: 9_000), at: mlx.appending(path: "model.safetensors"))
        try write("{}", at: mlx.deletingLastPathComponent().appending(path: ".import-" + mlx.lastPathComponent + "/config.json"))
        // Core AI: a compiled-only import and a stopped import beside it.
        let bundle = locations.coreAIRoot.appending(path: coreAI)
        try write(#"{"assets":{"main":"m.h17p.aimodelc"}}"#, at: bundle.appending(path: "metadata.json"))
        try write(String(repeating: "c", count: 7_000), at: bundle.appending(path: "m.h17p.aimodelc/main-h17p.mlirb"))
        try write(#"{"assets":{"main":"m.h17p.aimodelc"}}"#, at: bundle.deletingLastPathComponent().appending(path: ".import-ios/metadata.json"))
        return (locations, cpu, spec, coreAI)
    }

    func testEveryKindOfModelIsListedWithItsStoppedDownloads() throws {
        let (locations, cpu, spec, coreAI) = try phone()
        let known = ModelStorage.Known(mlxIDs: [spec.id], mlxReady: [spec.id], coreAIPaths: ["qwen3-4b": coreAI])
        let report = ModelStorage.measure(known, at: locations)
        // CPU models are their own section, not loose MLX files.
        XCTAssertEqual(report.models(.cpu).map(\.relativePath).sorted(), [cpu.file, "mystery.gguf"].sorted())
        XCTAssertEqual(report.models(.cpu).first { $0.relativePath == cpu.file }?.status, .installed)
        XCTAssertEqual(report.models(.cpu).first { $0.relativePath == cpu.file }?.catalogID, cpu.id)
        XCTAssertEqual(report.models(.cpu).first { $0.relativePath == "mystery.gguf" }?.status, .notInList)
        XCTAssertFalse(report.models(.mlx).contains { $0.relativePath.hasPrefix("gguf") }, "the CPU folder isn't an MLX model")
        XCTAssertEqual(report.models(.mlx).map(\.catalogID), [spec.id])
        XCTAssertEqual(report.models(.coreAI).map(\.relativePath), [coreAI])
        XCTAssertEqual(report.models(.coreAI).first?.status, .installed)
        // Every stopped download or import is listed (and Remove Stopped Downloads can take it).
        let partials = Set(report.partials.map(\.url.lastPathComponent))
        XCTAssertTrue(partials.isSuperset(of: [".resume-" + cpu.id, ".import-" + cpu.file, ".import-ios",
                                               ".import-" + spec.id.split(separator: "/").last!]), "\(partials)")
        XCTAssertGreaterThan(report.partialBytes, 0)
        // A complete CPU file counts its real (sparse) allocation, never more than its size.
        XCTAssertLessThanOrEqual(report.models(.cpu).first { $0.relativePath == cpu.file }!.bytes, cpu.bytes)
        // While a download runs, its files aren't "stopped".
        var busy = known; busy.downloadActive = true
        XCTAssertTrue(ModelStorage.measure(busy, at: locations).partials.isEmpty)
    }

    func testDeletingEachKindRemovesItsFilesAndLeftoversOnly() throws {
        let (locations, cpu, spec, coreAI) = try phone()
        let fm = FileManager.default
        let store = locations.coreAIRoot
        ModelDeletion.paths.withLock { $0 = ["qwen3-4b": coreAI] }
        addTeardownBlock { ModelDeletion.paths.withLock { $0 = [:] } }
        for target in [ModelDeletion.Target.cpu(id: cpu.id), .mlx(id: spec.id), .coreAI(id: "qwen3-4b")] {
            let files = ModelDeletion.files(of: target, store: store, mlxRoot: locations.mlxRoot, cpuFolder: locations.cpuRoot)
            XCTAssertGreaterThanOrEqual(files.count, 2, "\(target): the model and its staging copy")
            let result = ModelStorage.removeModelFiles(files, at: locations)
            XCTAssertEqual(result.failures, [], "\(target)")
            XCTAssertGreaterThan(result.freed, 0)
            XCTAssertTrue(ModelDeletion.files(of: target, store: store, mlxRoot: locations.mlxRoot, cpuFolder: locations.cpuRoot).isEmpty,
                          "\(target): nothing left")
        }
        // Each kind's files went; what wasn't its own stays.
        XCTAssertFalse(fm.fileExists(atPath: locations.cpuRoot.appending(path: cpu.file).path))
        XCTAssertFalse(fm.fileExists(atPath: locations.cpuRoot.appending(path: ".resume-" + cpu.id).path))
        XCTAssertTrue(fm.fileExists(atPath: locations.cpuRoot.appending(path: "mystery.gguf").path), "another file is kept")
        XCTAssertFalse(fm.fileExists(atPath: locations.mlxRoot.appending(path: spec.id).path))
        XCTAssertFalse(fm.fileExists(atPath: store.appending(path: coreAI).path))
        XCTAssertFalse(fm.fileExists(atPath: store.appending(path: coreAI).deletingLastPathComponent().appending(path: ".import-ios").path))
        // Empty folders left by the removal go too; the roots stay.
        XCTAssertFalse(fm.fileExists(atPath: store.appending(path: "mlboydaisuke").path))
        XCTAssertTrue(fm.fileExists(atPath: store.path))
        let after = ModelStorage.measure(.init(), at: locations)
        XCTAssertEqual(after.models.map(\.relativePath), ["mystery.gguf"])
        XCTAssertTrue(after.partials.isEmpty, "no hidden download or import files: \(after.partials.map(\.url.lastPathComponent))")
    }

    func testModelDeletionIsRefusedOutsideTheModelFolders() throws {
        let (locations, _, _, _) = try phone()
        let outside = home.appending(path: "Library.store")
        try write("keep", at: outside)
        XCTAssertEqual(ModelStorage.removeModelFiles([outside], at: locations).failures.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
    }

    func testDeleteSaysWhatItDidTheSameEverywhere() {
        var outcome = ModelDeletion.Outcome(deleted: ["Qwen3 4B"], freed: 2_000_000_000)
        XCTAssertTrue(outcome.text.hasPrefix("Deleted Qwen3 4B, freeing"))
        outcome.failures = ["x is in use"]
        XCTAssertTrue(outcome.failed)
        XCTAssertTrue(outcome.text.contains("Not done: x is in use"))
        for target in [ModelDeletion.Target.cpu(id: "a"), .mlx(id: "b"), .coreAI(id: "c")] {
            XCTAssertTrue(ModelDeletion.confirmation(for: target).contains("Test history and results are kept"))
        }
        XCTAssertTrue(ModelDeletion.confirmation(for: .coreAI(id: "c")).contains("prepared copy"))
        XCTAssertNotEqual(ModelDeletion.Target.cpu(id: "a").key, ModelDeletion.Target.mlx(id: "a").key)
    }

    /// A CPU model deleted through its owner: the file, resume data and staging copy go; the row says so.
    func testDeletingACPUModelThroughModelDeletion() async throws {
        let cpu = try XCTUnwrap(CPUReading.catalog.min { $0.bytes < $1.bytes })
        let fm = FileManager.default
        let staging = CPUReading.folder.appending(path: ".import-" + cpu.file)
        // Never touch a real download in the simulator's container.
        try XCTSkipIf(fm.fileExists(atPath: cpu.location.path), "a real \(cpu.file) is in this simulator")
        try sparse(cpu.location, bytes: cpu.bytes)
        try write("half", at: staging)
        let outcome = await ModelDeletion.shared.delete(.cpu(id: cpu.id))
        XCTAssertEqual(outcome.failures, [])
        XCTAssertEqual(outcome.deleted, [cpu.name])
        XCTAssertFalse(fm.fileExists(atPath: cpu.location.path))
        XCTAssertFalse(fm.fileExists(atPath: staging.path))
        XCTAssertEqual(ModelDeletion.shared.outcome(for: .cpu(id: cpu.id)), outcome)
        XCTAssertFalse(ModelDeletion.shared.isDeleting(.cpu(id: cpu.id)))
    }
}
