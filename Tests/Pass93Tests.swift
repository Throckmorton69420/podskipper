import AVFoundation
import XCTest
import SwiftUI
import Synchronization
import SwiftData
@testable import PodSkipper

/// Pass 93, A1: a background window that starts the app does its work.
@MainActor
final class Pass93BackgroundWindowTests: XCTestCase {
    private var folder: URL!
    private var defaults: UserDefaults!
    private var suite: String!
    private var container: ModelContainer!
    private var store: ProcessingJobStore!
    private var notes: [String] = []

    override func setUpWithError() throws {
        suite = "Pass93." + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        folder = URL.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
        container = try ModelContainer(for: LibraryStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        store = ProcessingJobStore(file: folder.appending(path: "jobs.json"), defaults: defaults)
        notes = []
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
        container = nil
        super.tearDown()
    }

    private func log() -> BackgroundWindowLog {
        BackgroundWindowLog(url: folder.appending(path: "windows.json")) { self.notes.append($0) }
    }

    /// His job, left unfinished by an earlier launch.
    private func leaveAnUnfinishedJob(_ guid: String) {
        container.mainContext.insert(Episode(guid: guid, title: guid, episodeDescription: "", audioURL: "https://example.invalid/a.mp3",
                                             publishedAt: .now, duration: 60))
        store.setWaitingOrder([guid])
        _ = store.begin(guid, title: guid, origin: "user",
                        selection: ProcessingEngineSelection(engine: "reader", modelID: nil, modelName: nil))
        store = ProcessingJobStore(file: folder.appending(path: "jobs.json"), defaults: defaults)
    }

    /// The window opens before any screen has given the pipeline its library: it waits for the library, then
    /// carries on with the job. Before Pass 93 it returned at once and told iOS it had succeeded.
    func testAWindowThatStartsTheAppCarriesOnWithTheJob() async throws {
        leaveAnUnfinishedJob("a")
        var worked: [String] = []
        let pipeline = ProcessingPipeline(jobs: store, resources: HeavyWorkCoordinator()) { episode, _ in worked.append(episode.guid) }
        pipeline.windowLog = log()
        pipeline.prepareLibrary = { [container] in
            try? await Task.sleep(for: .milliseconds(50))
            pipeline.configure(context: container!.mainContext, settings: AppSettings())
            return nil
        }
        await pipeline.backgroundWindow()
        XCTAssertEqual(worked, ["a"])
        let window = try XCTUnwrap(pipeline.windowLog.windows.first)
        XCTAssertEqual(window.ending, .finished)
        XCTAssertTrue(window.startedApp)
        XCTAssertEqual(window.work.finished, 1)
        XCTAssertTrue(try XCTUnwrap(notes.last).contains("found ads in 1 episode"), notes.last ?? "")
    }

    func testALibraryThatWontOpenIsSaidNotReportedAsWork() async throws {
        leaveAnUnfinishedJob("a")
        let pipeline = ProcessingPipeline(jobs: store, resources: HeavyWorkCoordinator()) { _, _ in XCTFail("nothing to work on") }
        pipeline.windowLog = log()
        pipeline.prepareLibrary = { "Opening the library failed." }
        let before = ProcessingPipeline.lastFeedRefresh
        await pipeline.backgroundWindow()
        await pipeline.refreshWindow()
        XCTAssertEqual(pipeline.windowLog.windows.map(\.ending), [.notReady, .notReady])
        XCTAssertTrue(notes.allSatisfy { $0.contains("nothing done — Opening the library failed.") }, "\(notes)")
        XCTAssertEqual(ProcessingPipeline.lastFeedRefresh, before, "a check that never happened isn't stamped as one")
        XCTAssertEqual(store.record("a")?.status, .interrupted, "his job is still there for the next window")
    }

    /// iOS takes its time back while the library is still opening.
    func testAWindowThatExpiresDuringSetUpIsRecordedOnce() async throws {
        let pipeline = ProcessingPipeline(jobs: store, resources: HeavyWorkCoordinator()) { _, _ in }
        pipeline.windowLog = log()
        pipeline.prepareLibrary = { [container] in
            try? await Task.sleep(for: .milliseconds(300))
            pipeline.configure(context: container!.mainContext, settings: AppSettings())
            return nil
        }
        let work = Task { await pipeline.backgroundWindow() }
        try await Task.sleep(for: .milliseconds(80))
        work.cancel()
        pipeline.windowExpired()
        await work.value
        XCTAssertEqual(pipeline.windowLog.windows.map(\.ending), [.expired])
        XCTAssertEqual(notes.count, 1)
        XCTAssertTrue(notes[0].hasSuffix("; iOS ended it"), notes[0])
    }

    /// The first screen and a window ask at once: one set-up, and a failure can be tried again.
    func testSetUpRunsOnceForEveryoneAndRetriesAfterAFailure() async throws {
        struct Locked: Error {}
        var opens = 0
        let setup = LaunchSetup(open: { [container] in
            opens += 1
            try await Task.sleep(for: .milliseconds(30))
            if opens == 1 { throw Locked() }
            return container!
        }, services: { _, _ in try? await Task.sleep(for: .milliseconds(30)) })
        async let a = setup.problem()
        async let b = setup.problem()
        let first = await [a, b]
        XCTAssertTrue(first.allSatisfy { $0 != nil })
        XCTAssertEqual(opens, 1, "asked together, tried once")
        XCTAssertEqual(setup.starts, 0)
        async let c = setup.problem()
        async let d = setup.problem()
        let second = await [c, d]
        XCTAssertEqual(second, [nil, nil])
        XCTAssertEqual(setup.starts, 1)
        _ = try await setup.ready()
        XCTAssertEqual(opens, 2)
        XCTAssertEqual(setup.starts, 1)
    }

    /// A window the app didn't live to finish is counted at the next launch.
    func testAWindowCutShortByTheAppClosingIsNotLost() {
        let first = log()
        first.open(BackgroundWindow(kind: .processing, opened: .now, startedApp: true, charging: true))
        let next = log()
        XCTAssertEqual(next.windows.map(\.ending), [.closed])
        XCTAssertTrue(notes.last?.contains("the app was closed during it") == true)
    }

    func testIOSIsAnsweredOnce() {
        var answers: [Bool] = []
        let finish = FinishOnce { answers.append($0) }
        XCTAssertTrue(finish(success: false))
        XCTAssertFalse(finish(success: true))
        XCTAssertEqual(answers, [false])
    }

    /// The next request is made while a window is open; it must not change what this window may do.
    func testTheNextRequestDoesNotChangeThisWindowsSpeed() {
        defer { OvernightWindow.ended() }
        OvernightWindow.noteRequest(needsPower: false)
        OvernightWindow.began()
        OvernightWindow.noteRequest(needsPower: true)
        XCTAssertFalse(OvernightWindow.allowsFullSpeed, "opened on battery: paced, whatever is asked for next")
        XCTAssertFalse(OvernightWindow.waitedForPower)
        OvernightWindow.began()
        OvernightWindow.noteRequest(needsPower: false)
        XCTAssertTrue(OvernightWindow.waitedForPower)
    }

    /// Opening Diagnostics used to turn battery readings off for the rest of the launch, so nothing that waits for
    /// a charger ran.
    func testDiagnosticsLeavesBatteryReadingsOn() throws {
        UIDevice.current.isBatteryMonitoringEnabled = true
        try XCTSkipUnless(UIDevice.current.isBatteryMonitoringEnabled, "the simulator has no battery to read; checked on a device")
        _ = DeviceResources.measure()
        XCTAssertTrue(UIDevice.current.isBatteryMonitoringEnabled)
    }
}

/// Pass 93, A2: adding a larger reader leaves the learner's lab check on.
final class Pass93LearnerTests: XCTestCase {
    private var folder: URL!

    /// A second reader with an identity of its own: the bundled one with a byte added at the end.
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "pass93-reader-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bundled = try XCTUnwrap(SentenceTagger.bundledURLs.first)
        let source = bundled.deletingLastPathComponent()
        for name in try FileManager.default.contentsOfDirectory(atPath: source.path) where name.hasPrefix("TaggerWeights.") && name != "TaggerWeights.bin" {
            try FileManager.default.createSymbolicLink(at: folder.appending(path: name), withDestinationURL: source.appending(path: name))
        }
        let copy = folder.appending(path: "Larger.bin")
        try (Data(contentsOf: bundled) + Data([0])).write(to: copy)
        SentenceTagger.addedURLs = [copy]
        ReaderCache.shared.releaseNow()
    }

    override func tearDown() {
        SentenceTagger.addedURLs = []
        ReaderCache.shared.releaseNow()
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    func testOnlyTheReaderWithLabSentencesLearnsAndItIsChecked() async throws {
        let readers = SentenceTagger.ensemble
        XCTAssertEqual(readers.count, 2)
        XCTAssertNotEqual(readers[0].identity, readers[1].identity)
        XCTAssertEqual(ReaderAnchor.learnable(readers).map(\.identity), [readers[0].identity])
        XCTAssertTrue(ReaderAnchor.load(readers: readers).isEmpty, "never half checked")

        let learner = OnDeviceReaderLearner(folder: folder.appending(path: "learner"), applies: false)
        let request = try XCTUnwrap(OnDeviceReaderLearner.demoCorrection())
        await learner.rebuild(gold: [request], silver: [])
        let status = await learner.trainNow()
        XCTAssertNotNil(status.anchorLossBefore, "checked against the lab's sentences: \(status.lastDecision)")
        XCTAssertEqual(status.examplesReaders, [readers[0].identity])
        let kept = await learner.keptHeads
        if status.inUse { XCTAssertEqual(kept?.map(\.base), [readers[0].identity]) }
        XCTAssertTrue(status.lastDecision.hasPrefix("Kept") || status.lastDecision.hasPrefix("Rolled back"), status.lastDecision)
    }

    /// What was learned for the built-in reader survives a reader being added in front of it or after it.
    func testALearnedHeadIsFoundByItsReader() {
        let head = ReaderHead(inputs: 1, mid: 1, outputs: 1, midWeight: [1], midBias: [0], outWeight: [1], outBias: [0])
        let heads = LearnedReaderHeads.Heads(heads: [("built-in", head)])
        XCTAssertEqual(heads.head(base: "built-in"), head)
        XCTAssertNil(heads.head(base: "larger"))
    }

    func testAddingAReaderDoesNotStartLearningAgain() {
        let with = OnDeviceReaderLearner.rebuildKey()
        SentenceTagger.addedURLs = []
        XCTAssertEqual(with, OnDeviceReaderLearner.rebuildKey())
    }
}

/// Pass 93: the unit suite doesn't depend on what is installed in the simulator (`PodSkipperTestSetup`).
final class Pass93TestSetupTests: XCTestCase {
    func testTestsReadOnlyWithTheShippedReaders() {
        XCTAssertEqual(SentenceTagger.addedURLs, [])
        XCTAssertEqual(SentenceTagger.weightURLs, SentenceTagger.bundledURLs)
    }
}

/// Pass 93, A5: time iOS had the app suspended is never a frozen screen.
@MainActor
final class Pass93StallWatchTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ s: Double) -> Date { start.addingTimeInterval(s) }

    /// Pass 93, B6: an idle app isn't woken to ask whether it answers; the main thread's next turn starts the question again.
    func testTheQuestionStopsWhileTheMainThreadRests() {
        let resting = Mutex(true)
        let watch = MainThreadWatch(rests: { resting.withLock { $0 } })
        let start = Date.now
        watch.noteState(true, now: start)
        watch.ask()
        XCTAssertTrue(watch.isAsking)
        watch.tick(now: start.addingTimeInterval(1))
        XCTAssertFalse(watch.isAsking)
        // Awake again an hour later: the rest wasn't silence, and a freeze from here on counts.
        resting.withLock { $0 = false }
        watch.ask()
        XCTAssertTrue(watch.isAsking)
        XCTAssertEqual(watch.silentSeconds, 0)
        let woke = Date.now
        for second in 1...4 { watch.tick(now: woke.addingTimeInterval(Double(second))) }
        XCTAssertGreaterThan(watch.silentSeconds, 3)
        watch.noteState(false)
    }

    /// His iPad overnight: launched for a window, suspended for half an hour, woken for the next.
    func testALaunchInTheBackgroundThenASuspensionIsNotAStall() {
        let watch = MainThreadWatch()
        watch.tick(now: at(0))
        watch.tick(now: at(1))
        watch.tick(now: at(1_817))
        XCTAssertEqual(watch.silentSeconds, 0)
    }

    /// He opens the app after it was suspended, and iOS says so before the timer runs.
    func testComingBackToTheFrontStartsTheCountAgain() {
        let watch = MainThreadWatch()
        watch.noteState(false)
        watch.tick(now: at(0))
        watch.noteState(true, now: at(1_525))
        watch.tick(now: at(1_526))
        XCTAssertEqual(watch.silentSeconds, 1, accuracy: 0.01)
    }

    func testAFrozenScreenInFrontStillCounts() {
        let watch = MainThreadWatch()
        watch.noteState(true, now: at(0))
        watch.tick(now: at(1))
        watch.tick(now: at(5))
        XCTAssertEqual(watch.silentSeconds, 5, accuracy: 0.01)
    }
}

/// Pass 93, A3: what a window worked out is there for the next one.
@MainActor
final class Pass93StageResultTests: XCTestCase {
    private var folder: URL!
    private var audio: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "pass93-stages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        audio = folder.appending(path: "a.mp3")
        try Data(repeating: 1, count: 100).write(to: audio)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder); super.tearDown() }

    func testEachStageIsKeptForTheSameFileOnly() throws {
        XCTAssertNil(StageResults.load("g", audio: audio, in: folder))
        StageResults.keep("g", audio: audio, in: folder) { $0.produced = [.init(start: 1, end: 2, acrossEpisodes: true)] }
        StageResults.keep("g", audio: audio, in: folder) { $0.adFree = AdFreeCopy.Outcome() }
        let kept = try XCTUnwrap(StageResults.load("g", audio: audio, in: folder))
        XCTAssertEqual(kept.produced?.count, 1)
        XCTAssertNotNil(kept.adFree, "the second stage didn't replace the first")
        XCTAssertNil(StageResults.load("g", audio: audio, in: folder, now: .now.addingTimeInterval(StageResults.maxAge + 1)))
        // The same name with other bytes: downloaded again.
        try Data(repeating: 2, count: 101).write(to: audio)
        XCTAssertNil(StageResults.load("g", audio: audio, in: folder))
        StageResults.remove("g", in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: StageResults.url("g", in: folder).path))
    }

    func testTheEpisodeNearestToDoneGoesFirst() throws {
        func episode(_ guid: String) -> Episode {
            Episode(guid: guid, title: guid, episodeDescription: "", audioURL: "", publishedAt: .now, duration: 60)
        }
        let id = UUID().uuidString
        let fresh = episode("fresh" + id), transcribed = episode("transcribed" + id), answered = episode("answered" + id), other = episode("other" + id)
        transcribed.transcriptData = Data("[]".utf8)
        let checkpoint = DetectionCheckpoint(guid: answered.guid, cacheDirectory: folder)
        checkpoint.cache.set("question", "answer")
        checkpoint.save()
        XCTAssertEqual(ProcessingPipeline.nearestToDoneFirst([fresh, transcribed, other, answered], cacheDirectory: folder).map(\.guid),
                       [answered, transcribed, fresh, other].map(\.guid))
    }
}

/// Pass 93, A4: an exception from AVFAudio is an error to answer, not the end of the app.
final class Pass93AudioExceptionTests: XCTestCase {
    private func tone(seconds: Double) throws -> AVAudioFile {
        let url = FileManager.default.temporaryDirectory.appending(path: "Pass93-\(UUID().uuidString).caf")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(44_100 * seconds))!
        buffer.frameLength = buffer.frameCapacity
        do { try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer) }
        return try AVAudioFile(forReading: url)
    }

    /// Thrown once: the second is given again and nothing is heard.
    func testAThrownHandOverIsTriedAgain() async throws {
        let engine = AudioEngine(aheadSeconds: 6)
        engine.reopenDelaysForTesting = [0.05, 0.1, 0.2, 0.3]
        defer { engine.stop() }
        engine.adopt(try tone(seconds: 60))
        try engine.play(from: 2)
        try await Task.sleep(for: .milliseconds(400))
        engine.wrongBuffersForTesting = 2
        try await Task.sleep(for: .milliseconds(2_500))
        XCTAssertEqual(engine.wrongBuffersForTesting, 0, "both were given to AVFAudio")
        XCTAssertEqual(engine.health(), .fine, engine.stateDescription)
        XCTAssertFalse(engine.readingStopped)
        XCTAssertGreaterThan(engine.currentTime, 4.4)
    }

    /// Thrown every time: it gives up after the tries, says so, and plays again once asked afresh.
    func testAHandOverThatAlwaysThrowsGivesUp() async throws {
        let engine = AudioEngine(aheadSeconds: 2)
        engine.reopenDelaysForTesting = [0.05, 0.05, 0.05, 0.05]
        defer { engine.stop() }
        engine.adopt(try tone(seconds: 60))
        try engine.play(from: 5)
        try await Task.sleep(for: .milliseconds(300))
        engine.wrongBuffersForTesting = 1_000
        for _ in 0..<60 where !engine.readingStopped { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(engine.readingStopped, engine.stateDescription)
        XCTAssertEqual(engine.wrongBuffersForTesting, 1_000 - 5, "the first try and one after each delay, then no more")
        engine.wrongBuffersForTesting = 0
        try engine.play(from: 6)
        try await Task.sleep(for: .milliseconds(1_200))
        XCTAssertEqual(engine.health(), .fine, engine.stateDescription)
        XCTAssertGreaterThan(engine.currentTime, 6.4)
    }
}

/// Pass 93, A6: the notice that iOS won't open PodSkipper on its own.
@MainActor
final class Pass93RefreshNoticeTests: XCTestCase {
    func testItShowsOnceUntilTheSettingHasBeenOnAgain() throws {
        let suite = "Pass93.refresh." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let notice = RefreshNotice(defaults: defaults)
        XCTAssertFalse(notice.shows)
        notice.note(.denied, lowPower: true)
        XCTAssertFalse(notice.shows, "Low Power Mode turns it off for a while: no notice")
        notice.note(.restricted, lowPower: false)
        XCTAssertFalse(notice.shows, "he can't change a restriction, so there is nothing to ask")
        notice.note(.denied, lowPower: false)
        XCTAssertTrue(notice.shows)
        notice.dismiss()
        XCTAssertFalse(notice.shows)
        XCTAssertTrue(notice.isOff, "Settings still says so")
        let relaunched = RefreshNotice(defaults: defaults)
        relaunched.note(.denied, lowPower: false)
        XCTAssertFalse(relaunched.shows, "dismissed stays dismissed after a relaunch")
        relaunched.note(.available, lowPower: false)
        relaunched.note(.denied, lowPower: false)
        XCTAssertTrue(relaunched.shows, "turned off anew: said again")
    }
}

/// Pass 93, A5: a stall says where the main thread was, and nothing asks while the app is away.
@MainActor
final class Pass93StallPlaceTests: XCTestCase {
    func testTheSampleNamesWhatTheMainThreadWaitsOn() throws {
        let sampler = try XCTUnwrap(MainThreadSample())
        nonisolated(unsafe) var frames: [UInt]?
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
            frames = sampler.read()
            done.signal()
        }
        done.wait()   // The main thread waits here while it is read.
        let words = MainThreadSample.words(try XCTUnwrap(frames))
        XCTAssertTrue(words.contains("semaphore_wait"), words)
        XCTAssertGreaterThan(try XCTUnwrap(frames).count, 5)
        XCTAssertNil(sampler.read(), "never stops the thread it runs on")
    }

    func testItStopsAskingOnceTheAppHasBeenAway() async throws {
        let watch = MainThreadWatch()
        watch.start()
        XCTAssertTrue(watch.isAsking)
        watch.noteState(false)
        for i in 0...MainThreadWatch.awayTicks { watch.tick(now: .now.addingTimeInterval(Double(i))); await Task.yield() }
        for i in 0..<5 where watch.isAsking { try await Task.sleep(for: .milliseconds(20)); watch.tick(now: .now.addingTimeInterval(20 + Double(i))) }
        XCTAssertFalse(watch.isAsking)
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        XCTAssertTrue(watch.isAsking)
        watch.noteState(false)
    }
}

/// Pass 93, A8: a failure that would lose his data is kept out of it or said.
@MainActor
final class Pass93HiddenFailureTests: XCTestCase {
    func testAFailedEncodeKeepsTheEarlierVersion() {
        let old = Data("[1]".utf8)
        XCTAssertEqual(KeptData.encode([Double.nan], else: old, what: "Test"), old, "a number JSON can't hold used to erase the history")
        XCTAssertEqual(KeptData.encode([2], else: old, what: "Test"), Data("[2]".utf8))
    }

    /// "Cancel Restore" said cancelled whatever happened; the next launch then replaced the library.
    func testCancellingARestoreThatCannotBeCancelledSaysSo() throws {
        let fm = FileManager.default
        let folder = URL.temporaryDirectory.appending(path: "Pass93-restore-" + UUID().uuidString, directoryHint: .isDirectory)
        let locked = folder.appending(path: "locked", directoryHint: .isDirectory), staged = folder.appending(path: "staged", directoryHint: .isDirectory)
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        try fm.createDirectory(at: staged, withIntermediateDirectories: true)
        let ready = locked.appending(path: "ready")
        try Data().write(to: ready)
        addTeardownBlock {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? fm.removeItem(at: folder)
        }
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        XCTAssertThrowsError(try BackupService.cancelStaged(ready: ready, staged: staged))
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        XCTAssertNoThrow(try BackupService.cancelStaged(ready: ready, staged: staged))
        XCTAssertFalse(fm.fileExists(atPath: ready.path))
        XCTAssertNoThrow(try BackupService.cancelStaged(ready: ready, staged: staged), "nothing staged: nothing to do")
    }
}

/// Pass 93, A8: a pattern compiled once finds what a new one finds, from many threads at once.
final class Pass93PatternTests: XCTestCase {
    func testAKeptPatternFindsTheSameAsANewOne() throws {
        let patterns = [#"[A-Z][a-z]+ [A-Z][a-z]+"#, #"(\d+)\s*[\.:=\-]?\s*([A-Za-z])\b"#,
                        #"brought to you by ([A-Z][\w'&\-]*(?: [A-Z][\w'&\-]*){0,2})"#,
                        #"(?:go to|visit|at) ([a-z0-9\-]+)\s?(?:\.|dot )com"#]
        let texts = (0..<200).map { "Line \($0): brought to you by Mountain Dew and Blue Apron. 1C 2A 3a, go to better\($0) dot com, said Tom Segura." }
        func found(_ regex: Regex<AnyRegexOutput>, _ text: String) -> [String] { text.matches(of: regex).map { String(text[$0.range]) } }
        let fresh = try patterns.map { p in try texts.map { found(try Regex(p), $0) } }
        nonisolated(unsafe) var wrong = 0
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: 800) { i in
            let p = i % patterns.count, t = i / patterns.count
            if found(CompiledPattern.of(patterns[p]), texts[t]) != fresh[p][t] { lock.withLock { wrong += 1 } }
        }
        XCTAssertEqual(wrong, 0)
        XCTAssertTrue(fresh.allSatisfy { $0.allSatisfy { !$0.isEmpty } })
    }
}

/// "inf" in a feed reads as a number, and `Int(infinity)` stops the app.
final class Pass93InfiniteTimeTests: XCTestCase {
    func testAFeedCannotGiveAnEpisodeAnInfiniteLength() throws {
        func duration(_ text: String) throws -> Double? {
            let xml = """
            <?xml version="1.0"?><rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel><title>S</title>
            <item><title>E</title><guid>e</guid><enclosure url="https://example.com/e.mp3" type="audio/mpeg"/>
            <itunes:duration>\(text)</itunes:duration></item></channel></rss>
            """
            return try XCTUnwrap(FeedParser.parse(Data(xml.utf8)).items.first).duration
        }
        XCTAssertEqual(try duration("1:02:03"), 3723)
        XCTAssertEqual(try duration("90"), 90)
        for bad in ["inf", "nan", "infinity", "-inf"] { XCTAssertEqual(try duration(bad), 0, bad) }
    }

    func testTimeLabelsTakeAnyNumber() {
        XCTAssertEqual(Double.infinity.wholeSeconds, 0)
        XCTAssertEqual(Double.nan.wholeSeconds, 0)
        XCTAssertEqual((-1e300).wholeSeconds, -1_000_000_000_000)
        XCTAssertEqual(83.9.wholeSeconds, 83)
        XCTAssertEqual(ClipExporter.stamp(83.9), "1:23")
        XCTAssertEqual(JudgePrompt.clock(.infinity), "0 min")
        XCTAssertFalse(ClipExporter.stamp(.infinity).isEmpty)
    }
}

/// B1: what a long job writes to storage while it works.
@MainActor
final class Pass93DiskWriteTests: XCTestCase {
    private final class Disk: @unchecked Sendable {
        let lock = NSLock(); var writes = 0, bytes = 0; var time = Date(timeIntervalSince1970: 1_800_000_000)
    }

    func testAnHoursProgressDoesNotRewriteEveryJobEverRun() throws {
        let disk = Disk()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = "Pass93." + UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var persistence = ProcessingJobStore.Persistence.live
        persistence.writeArchive = { data, url in
            disk.lock.withLock { disk.writes += 1; disk.bytes += data.count }
            try data.write(to: url, options: .atomic)
        }
        persistence.now = { disk.lock.withLock { disk.time } }
        let file = folder.appending(path: "jobs.json")
        let store = ProcessingJobStore(file: file, defaults: defaults, persistence: persistence)
        store.pause((0..<600).map { "https://feeds.example.com/show/episode-\($0)" })
        let id = try XCTUnwrap(startedJob(store, "long"))
        disk.lock.withLock { disk.writes = 0; disk.bytes = 0 }
        for tick in 0..<7_200 {
            disk.lock.withLock { disk.time += 0.5 }
            store.progress("long", id: id, stage: tick < 3_600 ? "transcribing" : "detecting", fraction: Double(tick % 3_600) / 3_600)
        }
        print("PASS93 job file: \(disk.writes) writes, \(disk.bytes / 1_000_000) MB in an hour of work with 600 earlier jobs")
        XCTAssertLessThanOrEqual(disk.writes, 63)
        XCTAssertLessThan(disk.bytes, 20_000_000)
        // The stage reached is on disk at once, and a finish is too.
        store.progress("long", id: id, stage: "cutting", fraction: 0)
        XCTAssertEqual(ProcessingJobStore(file: file, defaults: defaults).record("long")?.stage, "cutting")
    }

    private func startedJob(_ store: ProcessingJobStore, _ guid: String) -> UUID? {
        store.begin(guid, title: "Long", origin: "user", selection: ProcessingEngineSelection(engine: "reader"))?.id
    }

    func testAFastTranscriptionSavesItsPlaceByTheClock() {
        // Three hours of audio heard in three minutes, a line every 5 s of audio.
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var pace = CheckpointPace(reached: 0, now: start), saves = 0
        for line in 1...2_160 {
            let now = start.addingTimeInterval(Double(line) / 12), reached = Double(line) * 5
            if pace.isDue(reached: reached, now: now) { saves += 1; pace.saved(reached: reached, now: now) }
        }
        XCTAssertTrue((8...9).contains(saves), "\(saves) saves (180 before)")
        // A slow one still saves once a minute of audio, and no more often.
        pace = CheckpointPace(reached: 0, now: start)
        XCTAssertFalse(pace.isDue(reached: 59, now: start.addingTimeInterval(600)))
        XCTAssertTrue(pace.isDue(reached: 60, now: start.addingTimeInterval(20)))
    }
}

/// B2: two devices with nothing new must stop talking.
@MainActor
final class Pass93QuietSyncTests: XCTestCase {
    private final class CountingStore: CloudRecords.Store {
        var values: [String: Data] = [:], writes = 0
        func data(forKey key: String) -> Data? { values[key] }
        func setData(_ data: Data?, forKey key: String) { values[key] = data; writes += 1 }
    }

    private actor Bucket: RelayTransport {
        var files: [String: Data] = [:], tags: [String: Int] = [:], downloads = 0
        func put(_ data: Data, name: String) { files[name] = data; tags[name, default: 0] += 1 }
        func get(name: String) -> Data? { downloads += 1; return files[name] }
        func names() -> [String] { Array(files.keys) }
        func versions() -> [(name: String, version: String?)] { files.keys.map { ($0, "\(tags[$0] ?? 0)") } }
    }

    private var suites: [String] = []
    override func tearDown() { for s in suites { UserDefaults().removePersistentDomain(forName: s) }; super.tearDown() }

    /// One episode searched here, one not, a bookmark, a station, a show setting and a correction.
    private func device(_ searched: Int) throws -> (ModelContainer, UserDefaults) {
        let container = try ModelContainer(for: Podcast.self, Episode.self, AdSegment.self, Chapter.self, Bookmark.self, SmartFilter.self,
                                           ListeningSession.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let c = container.mainContext
        let show = Podcast(feedURL: "https://example.invalid/feed.xml", title: "Show")
        c.insert(show)
        for n in 0..<2 {
            let e = Episode(guid: "ep-\(n)", title: "Episode \(n)", episodeDescription: "", audioURL: "https://example.invalid/\(n).mp3",
                            publishedAt: Date(timeIntervalSince1970: 1_000), duration: 3_600)
            e.podcast = show
            c.insert(e)
            guard n == searched else { continue }
            e.lastProcessedAt = Date(timeIntervalSince1970: 5_000); e.detectorVersion = AdDetector.version; e.audioFileLength = 3_612
            for start in [100.0, 1_800.0] { let cut = AdSegment(start: start, end: start + 60); cut.episode = e; c.insert(cut) }
            e.adSegments[0].userVerdict = .confirmed; e.adSegments[0].isLocked = true
            e.correctionLogData = Data("[]".utf8)
            c.insert(Bookmark(timestamp: 300, note: "here", episode: e))
        }
        show.playbackSpeedOverride = searched == 0 ? 1.4 : nil
        c.insert(SmartFilter(name: "Station \(searched)"))
        try c.save()
        let suite = "Pass93Sync." + UUID().uuidString
        suites.append(suite)
        return (container, try XCTUnwrap(UserDefaults(suiteName: suite)))
    }

    func testDevicesWithNothingNewSendAndApplyNothing() async throws {
        let store = CountingStore(), devices = [try device(0), try device(1)]
        var clock = 2_000_000_000.0
        func round() async -> [CloudRecords.Outcome] {
            var out: [CloudRecords.Outcome] = []
            for d in devices {
                clock += 60
                out.append(await CloudRecords.sync(context: d.0.mainContext, store: store, defaults: d.1, now: Date(timeIntervalSince1970: clock)))
            }
            return out
        }
        let first = await round()
        XCTAssertGreaterThan(first[0].sent.values.reduce(0, +), 0)
        for _ in 0..<3 { _ = await round() }
        store.writes = 0
        for n in 0..<10 {
            for outcome in await round() {
                XCTAssertEqual(outcome.applied.values.reduce(0, +), 0, "round \(n) applied \(outcome.applied)")
                XCTAssertEqual(outcome.sent.values.reduce(0, +), 0, "round \(n) sent \(outcome.sent)")
            }
        }
        XCTAssertEqual(store.writes, 0, "nothing new, yet the store was written")
        XCTAssertFalse(devices.contains { $0.0.mainContext.hasChanges })
    }

    func testAnUnchangedFileIsNotDownloadedAgain() async throws {
        let bucket = Bucket(), key = SyncRelaySetup.new(credentials: nil).sealKey
        let phone = RelayStore(transport: bucket, key: key, deviceID: "phone", file: nil)
        let pad = RelayStore(transport: bucket, key: key, deviceID: "pad", file: nil)
        phone.set("one", forKey: "k")
        try await phone.send(kind: "iPhone")
        for n in 0..<60 {
            let changed = try await pad.receive()
            XCTAssertEqual(changed, n == 0 ? ["k"] : [])
        }
        var downloads = await bucket.downloads
        XCTAssertEqual(downloads, 1, "an hour of checks")
        XCTAssertEqual(pad.devices["phone"]?.kind, "iPhone", "still listed as heard from")
        try await Task.sleep(for: .milliseconds(5))
        phone.set("two", forKey: "k")
        try await phone.send(kind: "iPhone")
        let changed = try await pad.receive()
        XCTAssertEqual(changed, ["k"])
        XCTAssertEqual(pad.object(forKey: "k") as? String, "two")
        downloads = await bucket.downloads
        XCTAssertEqual(downloads, 2)
    }

    func testVersionsAreReadFromTheListing() {
        let xml = "<R><Contents><Key>f/a.sealed</Key><ETag>&quot;1&quot;</ETag></Contents><Contents><Key>f/b.sealed</Key><ETag>&quot;2&quot;</ETag></Contents></R>"
        let listed = R2Uploader.listed(Data(xml.utf8))
        XCTAssertEqual(listed.map(\.key), ["f/a.sealed", "f/b.sealed"])
        XCTAssertNotEqual(listed[0].version, listed[1].version)
        XCTAssertNil(R2Uploader.listed(Data("<R><Key>a</Key><Key>b</Key><ETag>1</ETag></R>".utf8))[0].version, "a tag that can't be paired isn't trusted")
    }
}

/// Pass 93, C1: the grey of a state's label is the usual one, and brighter with Increase Contrast.
@MainActor
final class Pass93QuietColourTests: XCTestCase {
    func testOnlyIncreaseContrastChangesIt() {
        func alpha(_ colour: UIColor, _ contrast: UIAccessibilityContrast) -> CGFloat {
            let traits = UITraitCollection { $0.userInterfaceStyle = .dark; $0.accessibilityContrast = contrast }
            var white: CGFloat = 0, alpha: CGFloat = 0
            XCTAssertTrue(colour.resolvedColor(with: traits).getWhite(&white, alpha: &alpha))
            return white * alpha
        }
        let quiet = UIColor(Color.quietLabel), usual = UIColor(Color.secondary)
        XCTAssertEqual(alpha(quiet, .normal), alpha(usual, .normal), accuracy: 0.01)
        XCTAssertEqual(alpha(quiet, .high), 0.78, accuracy: 0.01)
    }
}
