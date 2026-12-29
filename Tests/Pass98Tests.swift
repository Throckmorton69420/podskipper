import XCTest
import SwiftData
@testable import PodSkipper

/// Pass 98: the history says how full it is, and an ad reader that once didn't open is not the end of an episode
/// (diagnostics of 29 Dec 2026).
@MainActor
final class Pass98Tests: XCTestCase {
    private var folder: URL!
    private var defaults: UserDefaults!
    private var suite = ""
    private var container: ModelContainer!

    override func setUpWithError() throws {
        suite = "pass98-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        folder = URL.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        container = try LibraryStore.openContainer(at: folder.appending(path: "library.store")).get()
        container.mainContext.autosaveEnabled = false
    }
    override func tearDownWithError() throws {
        ProcessingPipeline.readerRetryDelay = 60
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    private func episode(_ guid: String, played: Date? = nil, isPlayed: Bool = false) -> Episode {
        let e = Episode(guid: guid, title: guid, episodeDescription: "", audioURL: "https://example.invalid/a.mp3", publishedAt: .now, duration: 60)
        container.mainContext.insert(e)
        e.isPlayed = isPlayed; e.lastPlayedAt = played
        return e
    }

    // MARK: A slow save says what it held

    func testASlowSaveNamesItsRecords() throws {
        let c = container.mainContext
        let kept = episode("kept")
        XCTAssertTrue(c.saveOrReport())
        for n in 0..<3 { _ = episode("new\(n)") }
        kept.isPlayed = true
        let waiting = SlowSave.Waiting(c)
        XCTAssertEqual([waiting.new, waiting.changed, waiting.deleted], [3, 1, 0])
        XCTAssertEqual(waiting.kinds, ["Episode": 4])
        XCTAssertEqual(SlowSave.line(2.44, waiting, at: "PodSkipper/CloudSync.swift:276"),
                       "Saving took 2.4 s on the main thread (PodSkipper/CloudSync.swift:276): 3 new, 1 changed, 0 deleted · Episode 4")
        XCTAssertTrue(c.saveOrReport())
        XCTAssertEqual(SlowSave.Waiting(c), .init())
    }

    // MARK: How far back the history goes

    func testReachCountsPlayedEpisodesAndTheirFirstAndLastDay() throws {
        let c = container.mainContext
        XCTAssertEqual(try HistoryKeeper.reach(c), .init())
        XCTAssertEqual(HistoryKeeper.Reach().sentence, "0 episodes played")
        let june2017 = Date(timeIntervalSince1970: 1_498_800_000), dec2026 = Date(timeIntervalSince1970: 1_797_000_000)
        _ = episode("a", played: june2017, isPlayed: true)
        _ = episode("b", played: dec2026, isPlayed: true)
        _ = episode("undated", isPlayed: true)
        _ = episode("only started", played: dec2026.addingTimeInterval(864_000))
        c.insert(ListeningSession(startedAt: dec2026, seconds: 60, adSecondsSkipped: 0, showTitle: "", episodeTitle: "b"))
        try c.save()
        let reach = try HistoryKeeper.reach(c)
        XCTAssertEqual(reach, .init(played: 3, dated: 2, sessions: 1, first: june2017, last: dec2026))
        XCTAssertEqual(reach.sentence, "3 episodes played, June 2017 to December 2026")
        XCTAssertEqual(try HistoryLog.read(c).reach, reach, "the page's first line")
    }

    func testARestoreSaysWhereItCameFrom() async throws {
        let d = UserDefaults.standard, keys = [HistoryCare.restoredKey, HistoryCare.reachKey]
        let saved = keys.map { d.string(forKey: $0) }
        defer { for (k, v) in zip(keys, saved) { d.set(v, forKey: k) } }
        _ = episode("a", played: .now, isPlayed: true)
        try container.mainContext.save()
        var result = HistoryImport.Result()
        result.markedPlayed = 2_400; result.alreadyPlayed = 1_146
        await HistoryCare.shared.noteRestored(result, from: "Restore.json", rows: 3_628, container.mainContext)
        let facts = Dictionary(uniqueKeysWithValues: HistoryCare.facts.map { ($0.title, $0.value) })
        XCTAssertTrue(facts["Listening history last restored"]?.contains("from Restore.json (3628 episodes): Marked 2400 played, 1146 already were.") == true, "\(facts)")
        XCTAssertTrue(facts["Listening history"]?.hasPrefix("1 played (1 with a date), 0 sessions") == true, "\(facts)")
        XCTAssertNotNil(DeviceResources.measure().dictionary["Listening history"], "in Diagnostics")
    }

    // MARK: The ad reader

    func testAReaderThatDidNotOpenIsNotHeld() throws {
        let cache = ReaderCache()
        XCTAssertTrue(cache.readers(wanted: 1) { [] }.isEmpty)
        XCTAssertFalse(cache.isHolding, "the next reading tries again")
        let real = try XCTUnwrap(SentenceTagger.bundledURLs.first.flatMap(SentenceTagger.init(url:)))
        XCTAssertEqual(cache.readers(wanted: 2) { [real] }.count, 1, "read with the one there is")
        XCTAssertFalse(cache.isHolding)
        XCTAssertEqual(cache.readers(wanted: 1) { [real] }.count, 1)
        XCTAssertTrue(cache.isHolding)
        XCTAssertEqual(cache.loads, 3)
    }

    func testWhyAReaderDidNotOpen() throws {
        let missing = folder.appending(path: "Gone.bin")
        XCTAssertNil(SentenceTagger.open(missing))
        XCTAssertEqual(SentenceTagger.lastProblem, "Gone.bin isn't where the app looks for it")
        let broken = folder.appending(path: "Broken.bin")
        try Data("not a reader at all".utf8).write(to: broken)
        XCTAssertEqual(SentenceTagger.reason(broken), "Broken.bin (19 bytes) isn't a reader")
    }

    private func pipeline(_ worker: @escaping ProcessingPipeline.Worker) -> (ProcessingPipeline, ProcessingJobStore) {
        let store = ProcessingJobStore(file: folder.appending(path: "jobs.json"), defaults: defaults)
        let p = ProcessingPipeline(jobs: store, resources: HeavyWorkCoordinator(), worker: worker)
        p.configure(context: container.mainContext, settings: AppSettings())
        return (p, store)
    }
    private func wait(_ what: String, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(20)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), what)
    }

    func testAnUnopenedReaderIsTriedAgainAndThenTheEpisodeFinishes() async throws {
        ProcessingPipeline.readerRetryDelay = 0.2
        let e = episode("once")
        var runs = 0
        let (p, store) = pipeline { _, _ in
            runs += 1
            if runs == 1 { throw AdDetectorError.readerDidNotOpen("test") }
        }
        Task { await p.process(e) }
        try await wait("run again by itself") { store.record("once")?.status == .completed }
        XCTAssertEqual(runs, 2)
    }

    func testAnUnopenedReaderFailsAfterThreeTries() async throws {
        ProcessingPipeline.readerRetryDelay = 0.2
        let e = episode("never")
        var runs = 0
        let (p, store) = pipeline { _, _ in runs += 1; throw AdDetectorError.readerDidNotOpen("test") }
        Task { await p.process(e) }
        try await wait("fails in the end") { store.record("never")?.status == .failed }
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(runs, 3, "and is left alone")
        XCTAssertFalse(store.record("never")?.reason?.contains("Reinstall") ?? true)
    }

    func testAnEpisodeAnEarlierVersionFailedWaitsAgain() throws {
        let c = container.mainContext
        let mine = episode("old"), other = episode("other")
        mine.processingState = .failed; mine.processingError = "PodSkipper's ad reader didn't load. Reinstall the app."
        other.processingState = .failed; other.processingError = "The download was interrupted."
        try c.save()
        let (p, _) = pipeline { _, _ in }
        p.clearUnopenedReaderFailures(c)
        XCTAssertEqual(mine.processingState, .notStarted)
        XCTAssertNil(mine.processingError)
        XCTAssertEqual(other.processingState, .failed)
    }
}
