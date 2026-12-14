import SwiftData
import XCTest
@testable import PodSkipper

/// Pass 51: ads one device found reach the other before it looks itself —
/// only into an episode it hasn't searched or corrected, only from the same
/// finder, and only for a copy of the same length.
@MainActor
final class Pass51FoundCutsSyncTests: XCTestCase {
    final class FakeStore: CloudRecords.Store {
        var values: [String: Data] = [:]
        func data(forKey key: String) -> Data? { values[key] }
        func setData(_ data: Data?, forKey key: String) { values[key] = data }
    }

    private let store = FakeStore()
    private var suites: [String] = []

    override func tearDown() {
        for suite in suites { UserDefaults().removePersistentDomain(forName: suite) }
        super.tearDown()
    }

    private func device(processed: Bool) throws -> (ModelContainer, UserDefaults) {
        let container = try ModelContainer(for: Podcast.self, Episode.self, AdSegment.self, Chapter.self, Bookmark.self,
                                           SmartFilter.self, ListeningSession.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let show = Podcast(feedURL: "https://example.invalid/feed.xml", title: "Show")
        let episode = Episode(guid: "ep-1", title: "Episode", episodeDescription: "", audioURL: "https://example.invalid/1.mp3",
                              publishedAt: Date(timeIntervalSince1970: 1_000), duration: 3_600)
        episode.podcast = show
        container.mainContext.insert(show)
        container.mainContext.insert(episode)
        if processed {
            episode.lastProcessedAt = Date(timeIntervalSince1970: 5_000)
            episode.detectorVersion = AdDetector.version
            episode.audioFileLength = 3_612
            for (start, end) in [(100.0, 160.0), (1_800.0, 1_890.0)] {
                let cut = AdSegment(start: start, end: end)
                cut.episode = episode
                container.mainContext.insert(cut)
            }
        }
        try container.mainContext.save()
        let suite = "Pass51Tests." + UUID().uuidString
        suites.append(suite)
        return (container, UserDefaults(suiteName: suite)!)
    }

    private func episode(_ c: ModelContainer) -> Episode { try! c.mainContext.fetch(FetchDescriptor<Episode>()).first! }

    @discardableResult
    private func sync(_ d: (ModelContainer, UserDefaults), at seconds: TimeInterval) async -> CloudRecords.Outcome {
        await CloudRecords.sync(context: d.0.mainContext, store: store, defaults: d.1,
                          now: Date(timeIntervalSince1970: 2_000_000_000 + seconds))
    }

    func testFoundAdsReachAnEpisodeNotSearchedHere() async throws {
        let phone = try device(processed: true), pad = try device(processed: false)
        let outcome1 = await sync(phone, at: 0)
        XCTAssertEqual(outcome1.sent[.found], 1)
        let received = await sync(pad, at: 1)
        XCTAssertEqual(received.applied[.found], 1)
        let cuts = episode(pad.0).adSegments.sorted { $0.start < $1.start }
        XCTAssertEqual(cuts.map(\.start), [100, 1_800])
        XCTAssertTrue(cuts.allSatisfy { $0.origin == CloudRecords.syncedOrigin && $0.canApplyAutomatically })
        XCTAssertEqual(episode(pad.0).audioFileLength, 3_612, "the stream is checked against their copy")
        // Synced cuts aren't sent back as this device's own finds.
        let outcome2 = await sync(pad, at: 2)
        XCTAssertNil(outcome2.sent[.found])
    }

    /// Pass 87 (his 5–13 Dec export: the same 56 and 23 found ads "received"
    /// 420 times): found ads are applied once; later syncs neither apply them
    /// again nor replace the cuts, and send nothing back.
    func testFoundAdsApplyOnceNotEverySync() async throws {
        let phone = try device(processed: true), pad = try device(processed: false)
        await sync(phone, at: 0)
        let first = await sync(pad, at: 1)
        XCTAssertEqual(first.applied[.found], 1)
        let ids = Set(episode(pad.0).adSegments.map(\.persistentModelID))
        for second in 2...5 {
            let later = await sync(pad, at: TimeInterval(second))
            XCTAssertNil(later.applied[.found], "sync \(second) applied the same found ads again")
            XCTAssertNil(later.sent[.found])
        }
        XCTAssertEqual(Set(episode(pad.0).adSegments.map(\.persistentModelID)), ids, "cuts were deleted and re-inserted")
        // The phone, syncing again, sees nothing new either.
        let back = await sync(phone, at: 6)
        XCTAssertNil(back.applied[.found])
    }

    func testNotIntoAnEpisodeSearchedHereOrADifferentCopy() async throws {
        let phone = try device(processed: true)
        await sync(phone, at: 0)
        let value = CloudRecords.FoundValue(length: 3_612, version: AdDetector.version,
                                            cuts: [.init(s: 1, e: 2, k: "ad")])
        // The containers are kept: an episode outlives its store only as a crash.
        let searchedDevice = try device(processed: true), otherDevice = try device(processed: false)
        let searched = episode(searchedDevice.0)
        XCTAssertFalse(CloudRecords.takesFound(value, into: searched))
        let other = episode(otherDevice.0)
        other.audioFileLength = 3_700   // its own copy, stitched differently
        XCTAssertFalse(CloudRecords.takesFound(value, into: other))
        other.audioFileLength = 3_611
        XCTAssertTrue(CloudRecords.takesFound(value, into: other))
        var older = value; older.version -= 1
        XCTAssertFalse(CloudRecords.takesFound(older, into: other))
    }

    func testCorrectedCutsAreLeftToTheCorrectionsSync() async throws {
        let phone = try device(processed: true)
        let ep = episode(phone.0)
        ep.adSegments[0].userVerdict = .confirmed
        ep.correctionLogData = Data("[]".utf8)
        try phone.0.mainContext.save()
        let sent = await sync(phone, at: 0)
        XCTAssertNil(sent.sent[.found])
        XCTAssertEqual(sent.sent[.cuts], 1)
    }
}

/// Pass 51: the Bonsai 2 loader's reading of a pack. MLX itself can't start
/// in the simulator's test host (its GPU library path is null there), so the
/// load and a generation are checked in the Mac lab (`mlx-lab … hello`, and the
/// 25-episode dev set) instead.
final class Pass51PrismBonsai2Tests: XCTestCase {
    private func config(layout: String = "grouped", block: Int = 512) -> Data {
        var modules: [[String: Any]] = [["path": "model.embed_tokens", "block": block, "embedding": true, "dtype": "float16"]]
        for layer in 0..<4 {
            modules.append(["path": "model.layers.\(layer).mlp.gate_proj", "block": block, "embedding": false, "dtype": "float16"])
        }
        let text: [String: Any] = [
            "model_type": "qwen3_5_text", "hidden_size": 512, "num_hidden_layers": 4, "intermediate_size": 1024,
            "num_attention_heads": 4, "num_key_value_heads": 2, "head_dim": 128, "vocab_size": 1024,
        ]
        let root: [String: Any] = [
            "model_type": "prism_hadamard_qwen35", "base_model_type": "qwen3_5", "tie_word_embeddings": true,
            "gdn_activation_layout": layout, "text_config": text, "modules": modules,
        ]
        return try! JSONSerialization.data(withJSONObject: root)
    }

    func testThePackIsRead() throws {
        let (_, records) = try PrismBonsai2.read(configuration: config())
        XCTAssertEqual(records.count, 5)
        XCTAssertEqual(records.filter(\.embedding).map(\.path), ["model.embed_tokens"])
    }

    func testOtherLayoutsAndBlocksAreRefused() {
        XCTAssertThrowsError(try PrismBonsai2.read(configuration: config(layout: "tiled")))
        XCTAssertThrowsError(try PrismBonsai2.read(configuration: config(block: 100)))
    }

    /// The published 4B pack's own configuration, when the lab copy is here.
    func testThePublishedPackIsRead() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "build/p51/bonsai2/config.json")
        guard let data = try? Data(contentsOf: url) else { throw XCTSkip("no lab copy of the pack") }
        let (_, records) = try PrismBonsai2.read(configuration: data)
        XCTAssertEqual(records.count, 201)
    }
}
