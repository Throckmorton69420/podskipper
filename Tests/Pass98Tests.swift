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

    // MARK: Older downloads get exact breaks too

    func testOlderDownloadsAreComparedOnceAndRelabelledOnlyForNewBreaks() async throws {
        let old = Date.now.addingTimeInterval(-86_400), c = container.mainContext
        func add(_ guid: String, _ change: (Episode) -> Void = { _ in }) -> Episode {
            let e = episode(guid)
            (e.duration, e.lastProcessedAt, e.localFilename) = (3_000, old, guid + ".mp3")
            e.detectorVersion = AdDetector.version
            change(e)
            return e
        }
        let audio = FileManager.default.temporaryDirectory.appending(path: "kept-\(UUID().uuidString).mp3")
        try Data([1]).write(to: audio)
        try FileManager.default.setAttributes([.creationDate: old.addingTimeInterval(-60), .modificationDate: old.addingTimeInterval(-60)], ofItemAtPath: audio.path)
        defer { try? FileManager.default.removeItem(at: audio) }
        let known = InsertedSpan(start: 100, end: 160), extra = InsertedSpan(start: 900, end: 960)
        _ = LaterComparison.since(defaults)
        let gains = add("gains")
        let same = add("same") { $0.insertedSpansData = try? JSONEncoder().encode([known]); $0.insertedSpansPolicyVersion = 2 }
        // Today's answers fill the known break with the same ad again, so they show only the other one.
        let kept = add("kept") { $0.insertedSpansData = try? JSONEncoder().encode([known]); $0.insertedSpansPolicyVersion = 3 }
        let nothing = add("nothing"), silent = add("silent"), stopped = add("stopped") { $0.lastProcessedAt = old.addingTimeInterval(-9) }
        _ = add("heard") { $0.isPlayed = true }
        _ = add("streamed") { $0.localFilename = nil }
        _ = add("newer") { $0.lastProcessedAt = .now.addingTimeInterval(60) }
        XCTAssertTrue(c.saveOrReport())

        var asked: [String] = [], relabelled: [String] = []
        func step(online: Bool = true) -> LaterComparison {
            LaterComparison(context: c, defaults: defaults) { episode, _ in
                asked.append(episode.guid)
                var o = AdFreeCopy.Outcome()
                (o.requests, o.bytes, o.policyVersion) = (100, episode.guid == "silent" ? 0 : 500_000, 3)
                if ["gains", "stopped"].contains(episode.guid) { o.inserted = [known, extra] }
                if episode.guid == "same" { o.inserted = [known] }
                if episode.guid == "kept" { (o.inserted, o.policyVersion) = ([extra], 2) }
                return o
            } relabel: { episode, found in
                XCTAssertEqual(found, [known, extra])
                if episode.guid == "stopped" { throw CancellationError() }
                relabelled.append(episode.guid)
            } mayGoOn: { online } file: { $0.guid == "kept" ? audio : URL(filePath: "/" + ($0.localFilename ?? "")) }
        }
        let offline = await step(online: false).run(limit: 9)
        XCTAssertEqual(offline.compared, 0)
        XCTAssertTrue(asked.isEmpty)

        let first = await step().run(limit: 9)
        XCTAssertEqual(Set(asked), ["gains", "same", "kept", "nothing", "silent", "stopped"])
        XCTAssertEqual(asked.last, "stopped", "newest first")
        XCTAssertEqual([first.compared, first.changed], [5, 2])
        XCTAssertEqual(Set(relabelled), ["gains", "kept"])
        XCTAssertEqual(kept.insertedSpans, [known, extra], "a break already known is never lost")
        XCTAssertEqual(kept.insertedSpansPolicyVersion, 3)
        // An answer that shows nothing (no connection) takes nothing away; a file downloaded since starts afresh.
        XCTAssertEqual(kept.keepBreaks([], policyVersion: nil, file: audio), [known, extra])
        try FileManager.default.setAttributes([.creationDate: Date.now, .modificationDate: Date.now], ofItemAtPath: audio.path)
        XCTAssertEqual(kept.keepBreaks([extra], policyVersion: 3, file: audio), [extra])
        XCTAssertEqual(gains.insertedSpans, [known, extra])
        XCTAssertEqual(same.insertedSpansPolicyVersion, 2)
        XCTAssertNil(nothing.insertedSpansData)
        XCTAssertEqual(stopped.insertedSpans, [known, extra], "what was found is kept")
        XCTAssertEqual(stopped.detectorVersion, AdDetector.version - 1, "the ordinary upkeep finds its ads again")
        XCTAssertEqual(gains.detectorVersion, AdDetector.version)

        // Only the one that had no answer is asked again.
        asked = []
        let second = await step().run(limit: 9)
        XCTAssertEqual(asked, ["silent"])
        XCTAssertEqual(second.changed, 0)
        XCTAssertNil(silent.insertedSpansData)
        XCTAssertEqual(silent.detectorVersion, AdDetector.version)
    }

    // MARK: A transcript's words are kept once

    func testTheTranscriptsTextLeavesTheRowOnceItsFileHoldsIt() async throws {
        let c = container.mainContext, run = UUID().uuidString
        let said = [TimedLine(text: "Welcome back to the Lighthouse", start: 0, end: 4, words: nil),
                    TimedLine(text: "we met at a café", start: 4, end: 8, words: nil)]
        let old = episode("old-" + run), new = episode("new-" + run), lost = episode("a-lost-" + run), inline = episode("inline-" + run)
        addTeardownBlock { for g in ["old-", "new-", "a-lost-", "inline-"] { try? FileManager.default.removeItem(at: TranscriptStore.url(g + run)) } }
        for e in [old, new, lost, inline] { e.transcriptText = said.map(\.text).joined(separator: " ") }
        new.storeTranscript(said)
        XCTAssertNil(new.transcriptText)
        let data = try JSONEncoder().encode(said)
        XCTAssertTrue(TranscriptStore.write(data, guid: old.guid))
        (old.transcriptOnDisk, lost.transcriptOnDisk, inline.transcriptData) = (true, true, data)
        XCTAssertTrue(c.saveOrReport())

        let index = LibraryIndex(modelContainer: container)
        var rounds = 0
        while await index.moveTranscriptsToFiles(batch: 1) > 0, rounds < 20 { rounds += 1 }
        XCTAssertLessThan(rounds, 20, "ends, though one row can't be moved")
        let after = ModelContext(container)
        let kept = Dictionary(uniqueKeysWithValues: try after.fetch(FetchDescriptor<Episode>()).map { ($0.guid, $0) })
        for g in [old.guid, new.guid, inline.guid] {
            XCTAssertNil(kept[g]?.transcriptText, g)
            XCTAssertEqual(kept[g]?.transcriptBlob(), g == new.guid ? kept[g]?.transcriptBlob() : data, g)
            XCTAssertNotNil(kept[g]?.transcriptBlob(), g)
        }
        XCTAssertNotNil(kept[lost.guid]?.transcriptText, "its file is gone, so the words stay")

        // Searching finds the same words without the text, whatever the case and accents.
        for term in ["lighthouse", "LIGHTHOUSE", "cafe", "café"] {
            let found = await index.searchTranscripts(term)
            XCTAssertEqual(found.count, 3, term)
        }
        let none = await index.searchTranscripts("submarine")
        XCTAssertTrue(none.isEmpty)
    }

    func testATranscriptIsRuledOutOnlyWhenItCannotHoldTheWords() {
        let plain = Data(#"[{"text":"Welcome to the Show"}]"#.utf8)
        XCTAssertTrue(LibraryIndex.mayContain("the show", plain))
        XCTAssertFalse(LibraryIndex.mayContain("the shop", plain))
        XCTAssertTrue(LibraryIndex.mayContain("café", plain), "not plain letters: read it")
        XCTAssertTrue(LibraryIndex.mayContain("cafe", Data(#"[{"text":"a café"}]"#.utf8)))
        XCTAssertTrue(LibraryIndex.mayContain("a/b", Data(#"[{"text":"a\/b"}]"#.utf8)))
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
