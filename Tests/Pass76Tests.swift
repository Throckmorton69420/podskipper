import XCTest
import AVFoundation
import SwiftData
@testable import PodSkipper

/// Pass 76 (his 30 Nov diagnostics, build 73ccace): the position going back
/// to where playback last started after iOS stopped the engine (1,381 s →
/// 3.1 s; 3,827 s → 1,872 s). Runs the real `AudioEngine` in the simulator.
@MainActor
final class Pass76AudioTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func tone(seconds: Double) throws -> AVAudioFile {
        let url = folder.appendingPathComponent("tone.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let frames = AVAudioFrameCount(seconds * 48_000)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let channels = try XCTUnwrap(buffer.floatChannelData)
        for i in 0..<Int(frames) {
            let v = Float(0.05 * sin(2 * Double.pi * 440 * Double(i) / 48_000))
            channels[0][i] = v; channels[1][i] = v
        }
        do {
            let out = try AVAudioFile(forWriting: url, settings: format.settings)
            try out.write(from: buffer)
        }
        return try AVAudioFile(forReading: url)
    }

    /// His 30 Nov sequence: "play from 3 s", 23 minutes of listening (the
    /// player's tick reading the position), then a call stops the engine —
    /// iOS's doing, with no `pause` first — and the player pauses it, and
    /// the format-change restart plays from the position. It was 3.1 s.
    func testIOSStoppingTheEngineKeepsTheHeardPosition() async throws {
        let engine = AudioEngine()
        defer { engine.stop() }
        engine.adopt(try tone(seconds: 60))
        try engine.play(from: 3)
        try await Task.sleep(for: .milliseconds(1_600))
        let heard = engine.currentTime          // what the tick last read
        XCTAssertGreaterThan(heard, 4.0)

        engine.stopEngineLikeTheSystemForTesting()
        XCTAssertFalse(engine.isRendering)
        XCTAssertEqual(engine.currentTime, heard, accuracy: 0.05,
                       "With the engine stopped the position must be the last one heard, not the schedule's start (3 s)")

        engine.pause()                          // interruptionBegan, after rendering already stopped
        XCTAssertEqual(engine.currentTime, heard, accuracy: 0.05)

        try engine.play(from: engine.currentTime)   // the restart after the format change
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertGreaterThan(engine.currentTime, heard + 0.2, "it carries on from there")
    }

    /// The second shape in his trace: a resume (no reschedule, so nothing
    /// re-measured the start) and then iOS stopping the engine.
    func testResumeThenSystemStopKeepsTheHeardPosition() async throws {
        let engine = AudioEngine()
        defer { engine.stop() }
        engine.adopt(try tone(seconds: 60))
        try engine.play(from: 3)
        try await Task.sleep(for: .milliseconds(500))
        engine.pause()
        try engine.resume()
        try await Task.sleep(for: .milliseconds(1_200))
        let heard = engine.currentTime
        XCTAssertGreaterThan(heard, 4.2)
        engine.stopEngineLikeTheSystemForTesting()
        XCTAssertEqual(engine.currentTime, heard, accuracy: 0.05)
    }
}

/// Pass 76: Exclude from Automatic Ad-Skipping — one switch per show that
/// stops every kind of automatic cut and the background ad-finding, keeps
/// Find Ads by hand, reads an older build's "Ads: Off" as excluded, and
/// syncs both ways with older builds.
@MainActor
final class Pass76ExclusionTests: XCTestCase {
    private var container: ModelContainer!
    private var suite: String!
    private var folder: URL!

    override func setUpWithError() throws {
        container = try ModelContainer(for: LibraryStore.schema,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        suite = "Pass76Tests." + UUID().uuidString
        folder = URL.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
        container = nil
        super.tearDown()
    }

    /// A show set to skip every kind, with one cut of each kind.
    private func showWithEveryKind() -> (Podcast, Episode) {
        let context = container.mainContext
        let show = Podcast(feedURL: "https://example.invalid/feed.xml", title: "Show")
        show.autoSkipEnabled = true
        show.skipSelfPromoOverride = true
        show.skipCrossPromoOverride = true
        show.skipIntroOverride = true
        show.skipOutroOverride = true
        let episode = Episode(guid: "ep", title: "Episode", episodeDescription: "",
                              audioURL: "https://example.invalid/1.mp3", publishedAt: .now, duration: 3_600)
        episode.podcast = show
        context.insert(show)
        context.insert(episode)
        for (index, kind) in [SegmentKind.ad, .selfPromo, .crossPromo, .intro, .outro].enumerated() {
            let cut = AdSegment(start: Double(index) * 600 + 10, end: Double(index) * 600 + 70, kind: kind)
            cut.episode = episode
            context.insert(cut)
        }
        try? context.save()
        return (show, episode)
    }

    func testExcludedShowSkipsNothingOfAnyKind() {
        let settings = AppSettings()
        let (show, episode) = showWithEveryKind()
        XCTAssertEqual(episode.skipRanges(settings: settings).count, 5)

        show.isExcludedFromAdSkipping = true
        for kind in [SegmentKind.ad, .selfPromo, .crossPromo, .intro, .outro] {
            XCTAssertFalse(episode.skips(kind, settings: settings), "\(kind) still skipped")
        }
        XCTAssertTrue(episode.skipRanges(settings: settings).isEmpty)
        XCTAssertFalse(PlaybackRequest.needsAsking(episode, settings: settings),
                       "no find-ads-first question for a show that skips nothing")
        XCTAssertFalse(show.effectiveAutoFindAds(settings), "no automatic ad-finding after a download")
        XCTAssertEqual(show.autoSkipEnabled, false, "an older build on another device stops skipping its ads too")

        show.isExcludedFromAdSkipping = false
        XCTAssertNil(show.autoSkipEnabled, "the Off it wrote goes back to Default")
        XCTAssertTrue(episode.skips(.selfPromo, settings: settings))
        XCTAssertEqual(episode.skipRanges(settings: settings).count, settings.autoSkipEnabled ? 5 : 4)
    }

    /// An older build's "Ads: Off" was the only way to leave a show's ads
    /// in; on upgrade that show is excluded, until the switch says otherwise.
    func testAnOlderBuildsAdsOffReadsAsExcluded() {
        let (show, episode) = showWithEveryKind()
        show.autoSkipEnabled = false
        XCTAssertNil(show.excludedFromAdSkipping)
        XCTAssertTrue(show.isExcludedFromAdSkipping)
        XCTAssertFalse(episode.skips(.selfPromo, settings: AppSettings()))

        show.excludedFromAdSkipping = false          // an Ads choice made on this build
        show.autoSkipEnabled = false
        XCTAssertFalse(show.isExcludedFromAdSkipping)
        XCTAssertFalse(episode.skips(.ad, settings: AppSettings()))
        XCTAssertTrue(episode.skips(.selfPromo, settings: AppSettings()), "Ads Off on its own is just Ads Off")
    }

    /// Automatic paths don't run for an excluded show; Find Ads by hand does.
    func testBackgroundAdFindingSkipsAnExcludedShowButFindAdsStillWorks() async throws {
        let (show, episode) = showWithEveryKind()
        show.isExcludedFromAdSkipping = true
        var ran: [String] = []
        let store = ProcessingJobStore(file: folder.appending(path: "jobs.json"),
                                       defaults: UserDefaults(suiteName: suite)!)
        let pipeline = ProcessingPipeline(jobs: store, resources: HeavyWorkCoordinator()) { episode, _ in
            ran.append(episode.guid)
        }
        pipeline.configure(context: container.mainContext, settings: AppSettings())

        await pipeline.process(episode)                       // automatic (prepare ahead, auto-download)
        XCTAssertEqual(ran, [], "an excluded show isn't searched on its own")
        episode.isInQueue = true
        await pipeline.processPending(limit: 5)               // the overnight window
        XCTAssertEqual(ran, [])
        pipeline.enqueueBackground([episode])
        XCTAssertFalse(pipeline.isRunning)

        await pipeline.process(episode, origin: .user)        // Find Ads
        XCTAssertEqual(ran, ["ep"], "Find Ads by hand still works")
    }

    // MARK: Sync with older and newer builds

    func testShowRecordsCarryTheSwitchAndOlderRecordsNeverClearIt() throws {
        let (show, _) = showWithEveryKind()
        show.isExcludedFromAdSkipping = true
        let value = CloudRecords.ShowValue(show)
        XCTAssertEqual(value.excludedFromAdSkipping, true)

        // A record an older build wrote has no such key.
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        XCTAssertEqual(object["excludedFromAdSkipping"] as? Bool, true)
        object.removeValue(forKey: "excludedFromAdSkipping")
        object["autoSkipEnabled"] = false
        let old = try JSONDecoder().decode(CloudRecords.ShowValue.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.excludedFromAdSkipping, "a missing key decodes as nil")
        old.apply(to: show)
        XCTAssertEqual(show.excludedFromAdSkipping, true, "an older device's record can't clear the switch")
        XCTAssertTrue(show.isExcludedFromAdSkipping)

        // A newer record read by a build that doesn't know the key: an
        // unknown key is ignored, the rest decodes.
        var newer = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        newer["someSwitchFromLater"] = true
        XCTAssertNoThrow(try JSONDecoder().decode(CloudRecords.ShowValue.self,
                                                  from: JSONSerialization.data(withJSONObject: newer)))

        // And the switch turned off on another device comes through.
        let other = Podcast(feedURL: "https://example.invalid/feed.xml", title: "Show")
        other.isExcludedFromAdSkipping = false
        CloudRecords.ShowValue(other).apply(to: show)
        XCTAssertFalse(show.isExcludedFromAdSkipping)
    }

    // MARK: The store, upgraded

    /// A copy of a library written before Pass 76 (the simulator's own,
    /// copied to build/p76/migration on 30 Nov) opens with the new field
    /// empty, and keeps a value once set. Skipped where the copy isn't there.
    func testALibraryFromBeforeOpensAndKeepsTheSwitch() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/p76/migration/pre76.store")
        guard FileManager.default.fileExists(atPath: fixture.path) else {
            throw XCTSkip("no pre-Pass-76 library copy at \(fixture.path)")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appendingPathComponent("library.store")
        for suffix in ["", "-wal", "-shm"] {
            let source = URL(fileURLWithPath: fixture.path + suffix)
            if FileManager.default.fileExists(atPath: source.path) {
                try FileManager.default.copyItem(at: source, to: URL(fileURLWithPath: copy.path + suffix))
            }
        }
        var feed = ""
        do {
            let opened = try LibraryStore.openContainer(at: copy).get()
            let shows = try opened.mainContext.fetch(FetchDescriptor<Podcast>())
            XCTAssertGreaterThan(shows.count, 0)
            XCTAssertTrue(shows.allSatisfy { $0.excludedFromAdSkipping == nil })
            XCTAssertEqual(try opened.mainContext.fetchCount(FetchDescriptor<Episode>()) > 0, true)
            let first = try XCTUnwrap(shows.first)
            feed = first.feedURL
            first.isExcludedFromAdSkipping = true
            try opened.mainContext.save()
        }
        let reopened = try LibraryStore.openContainer(at: copy).get()
        let show = try XCTUnwrap(try reopened.mainContext.fetch(
            FetchDescriptor<Podcast>(predicate: #Predicate { $0.feedURL == feed })).first)
        XCTAssertEqual(show.excludedFromAdSkipping, true)
    }
}

/// Pass 76: the hero card's play button picks the trailer for "Trailer".
final class Pass76HeroTests: XCTestCase {
    func testTrailerButtonPlaysTheTrailerAndOthersTheNewest() {
        var trailer = ParsedItem(); trailer.guid = "t"; trailer.episodeType = "trailer"
        trailer.publishedAt = Date(timeIntervalSince1970: 100)
        var newest = ParsedItem(); newest.guid = "n"; newest.publishedAt = Date(timeIntervalSince1970: 300)
        var older = ParsedItem(); older.guid = "o"; older.publishedAt = Date(timeIntervalSince1970: 200)
        let items = [older, trailer, newest]
        XCTAssertEqual(HeroCardActions.choose(for: "Trailer", in: items)?.guid, "t")
        XCTAssertEqual(HeroCardActions.choose(for: "Latest Episode", in: items)?.guid, "n")
        XCTAssertEqual(HeroCardActions.choose(for: "Trailer", in: [older, newest])?.guid, "n", "no trailer: the newest")
        XCTAssertNil(HeroCardActions.choose(for: nil, in: []))
    }
}
