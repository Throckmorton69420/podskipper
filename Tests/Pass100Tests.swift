import SwiftData
import XCTest
@testable import PodSkipper

/// Pass 100 (his phone on 29 Dec 2026: hot, twice, with nothing in the log to say why, and history that kept coming back
/// incomplete). Automatic work stops when the device gets hot, readings say what it was doing, and history can't go quietly.
@MainActor
final class Pass100Tests: XCTestCase {
    private var folder: URL!
    private var defaults: UserDefaults!
    private var suite = ""
    private var kept: URL { folder.appending(path: "kept", directoryHint: .isDirectory) }
    private let start = Date(timeIntervalSince1970: 1_797_000_000)

    override func setUpWithError() throws {
        suite = "pass100-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        folder = URL.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    private func open(_ name: String) throws -> ModelContext {
        let context = ModelContext(try LibraryStore.openContainer(at: folder.appending(path: name)).get())
        context.autosaveEnabled = false
        return context
    }

    /// `shows` shows of `each` played episodes.
    @discardableResult
    private func fill(_ context: ModelContext, shows: Int, each: Int) throws -> [Episode] {
        var all: [Episode] = []
        for s in 0..<shows {
            let show = Podcast(feedURL: "https://example.com/feed\(s)", title: "Show \(s)")
            context.insert(show)
            for n in 0..<each {
                let e = Episode(guid: "s\(s)e\(n)", title: "Episode \(s).\(n)", episodeDescription: "", audioURL: "https://example.com/\(s)/\(n).mp3",
                                publishedAt: start.addingTimeInterval(Double(n)), duration: 3_600)
                context.insert(e)
                e.podcast = show
                e.isPlayed = true
                e.lastPlayedAt = start.addingTimeInterval(Double(n) * 3_600)
                all.append(e)
            }
        }
        try context.save()
        return all
    }

    private func noted(_ text: String) -> Bool { BackgroundLog.shared.events.prefix(40).contains { $0.text.contains(text) } }

    // MARK: Heat

    func testAHotOrWarmDeviceHoldsWorkNobodyAskedFor() {
        let now = Date.now
        func hold(_ state: ProcessInfo.ThermalState, warm: TimeInterval? = nil, worked: TimeInterval? = nil) -> Bool {
            ProcessingPipeline.heatHold(state, warmSince: warm.map { now.addingTimeInterval(-$0) },
                                        lastWork: worked.map { now.addingTimeInterval(-$0) }, now: now)
        }
        XCTAssertTrue(hold(.serious))
        XCTAssertTrue(hold(.critical, warm: 7_200, worked: 7_200))
        XCTAssertTrue(hold(.fair, warm: 60), "just turned warm, or only just stopped being hot")
        XCTAssertTrue(hold(.fair, warm: 1_199))
        XCTAssertFalse(hold(.fair, warm: 1_201), "warm and staying there")
        XCTAssertTrue(hold(.fair, warm: 7_200, worked: 60), "one episode, then a wait")
        XCTAssertFalse(hold(.fair, warm: 7_200, worked: 1_201))
        XCTAssertFalse(hold(.nominal, worked: 1), "a cool one never waits")
    }

    func testWarmSinceIsTheStartOfTheWarmSpell() {
        HeatLog.reset()
        defer { HeatLog.reset() }
        XCTAssertNil(HeatLog.warmSince())
        HeatLog.record(.fair, at: start)
        HeatLog.record(.fair, at: start.addingTimeInterval(5))
        XCTAssertEqual(HeatLog.warmSince(), start)
        HeatLog.record(.serious, at: start.addingTimeInterval(10))
        XCTAssertNil(HeatLog.warmSince(), "hot")
        HeatLog.record(.fair, at: start.addingTimeInterval(30))
        XCTAssertEqual(HeatLog.warmSince(), start.addingTimeInterval(30), "from hot back to warm")
        HeatLog.record(.nominal, at: start.addingTimeInterval(40))
        XCTAssertNil(HeatLog.warmSince(), "cool")
    }

    /// 29 Dec, 16:12: an automatic job went on for three minutes on a phone it had made hot.
    func testHeatStopsAnAutomaticJobAndNotOneAskedFor() async throws {
        for origin in [ProcessingPipeline.Origin.automatic, .user] {
            let context = try open("\(origin.rawValue).store")
            let episode = try fill(context, shows: 1, each: 1)[0]
            var began = false, cancelled = false
            let jobs = ProcessingJobStore(file: folder.appending(path: "\(origin.rawValue).json"), defaults: defaults)
            let pipeline = ProcessingPipeline(jobs: jobs, resources: HeavyWorkCoordinator(), worker: { _, _ in
                began = true
                do { try await Task.sleep(for: .seconds(1.5)) } catch { cancelled = true; throw error }
            })
            pipeline.configure(context: context, settings: AppSettings())
            let job = Task { await pipeline.process(episode, origin: origin) }
            for _ in 0..<200 where !began { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(began)
            pipeline.heatChanged(.fair)
            XCTAssertTrue(pipeline.isRunning, "warm is not hot")
            pipeline.heatChanged(.serious)
            await job.value
            XCTAssertEqual(cancelled, origin == .automatic, origin.rawValue)
        }
        XCTAssertTrue(noted("Automatic job stopped for the heat"))
    }

    // MARK: Readings

    func testUseBetweenTwoReadings() {
        let a = LoadLog.Totals(at: start, appSeconds: 100, busyTicks: 1_000, allTicks: 10_000, received: ["en0": 4_294_000_000, "pdp_ip0": 5], sent: ["en0": 0])
        let b = LoadLog.Totals(at: start.addingTimeInterval(300), appSeconds: 250, busyTicks: 4_000, allTicks: 20_000,
                               received: ["en0": 5_032_704, "pdp_ip0": 5, "pdp_ip1": 2_000_000], sent: ["en0": 1_500_000])
        let use = LoadLog.use(from: a, to: b)
        XCTAssertEqual(use.seconds, 300)
        XCTAssertEqual(use.app, 50)
        XCTAssertEqual(use.device, 30)
        XCTAssertEqual(use.received, 8, accuracy: 0.11, "a counter that went past 4 GB, and an interface that appeared")
        XCTAssertEqual(use.sent, 1.5)
    }

    func testAReadingSeesThisProcessWork() async throws {
        let log = LoadLog(url: folder.appending(path: "load.json"))
        await log.take("launch")
        let until = Date.now.addingTimeInterval(1)
        var x = 0.0
        while Date.now < until { x += sin(x + 1) }
        let entry = await log.take("heat", doing: "a test")
        XCTAssertGreaterThan(entry.appPercent ?? 0, 40, "a second flat out (\(x))")
        XCTAssertGreaterThan(entry.devicePercent ?? 0, 0)
        XCTAssertLessThanOrEqual(entry.devicePercent ?? 101, 100)
        XCTAssertGreaterThan(entry.memoryMB, 0)
        XCTAssertTrue(entry.words.contains("a test; PodSkipper used"), entry.words)
        print("pass100 reading:", entry.words)
        await log.flush()
        let again = LoadLog(url: folder.appending(path: "load.json"))
        XCTAssertEqual(again.entries.map(\.why), ["heat", "launch"])
        XCTAssertEqual(again.entries.first?.appPercent, entry.appPercent)
    }

    func testTheExportCarriesTheReadings() async throws {
        await LoadLog.shared.take("heat", doing: "pass100")
        let url = try await Diagnostics.exportFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let load = try XCTUnwrap(json["load"] as? [[String: Any]])
        XCTAssertTrue(load.contains { $0["doing"] as? String == "pass100" })
    }

    // MARK: History

    func testASmallFallIsSaidAndATenthIsPutBack() throws {
        let library = try open("a.store"); let all = try fill(library, shows: 2, each: 100)
        HistoryKeeper.noteLatest(try XCTUnwrap(HistoryKeeper.counts(library)), in: kept)
        let care = HistoryCare()
        for e in all.prefix(5) { e.isPlayed = false }
        XCTAssertFalse(care.check(library, when: "in the test", folder: kept))
        XCTAssertTrue(noted("200 → 195 played in the test, and nothing noted why"))
        XCTAssertEqual(HistoryKeeper.latest(in: kept)?.played, 195, "said once")
        for e in all.prefix(30) { e.isPlayed = false }
        XCTAssertTrue(care.check(library, when: "in the test", folder: kept), "195 → 170 went unnoticed before: less than half")
        XCTAssertEqual(care.missing?.played, 195)
    }

    func testWhatIsTakenAwayOnPurposeIsNotALoss() throws {
        let library = try open("a.store"); try fill(library, shows: 3, each: 50)
        HistoryKeeper.noteLatest(try XCTUnwrap(HistoryKeeper.counts(library)), in: kept)
        let care = HistoryCare()
        let show = try XCTUnwrap(library.fetch(FetchDescriptor<Podcast>()).first)
        library.delete(show)
        try library.save()
        care.changedByHand(library, "Show unfollowed here", folder: kept)
        XCTAssertTrue(noted("Show unfollowed here (150 → 100 played)"))
        XCTAssertFalse(care.check(library, folder: kept))
        XCTAssertNil(care.missing)
    }

    func testWhatLooksLikeAnEmptiedDevice() {
        XCTAssertTrue(CloudSync.isMassClearing(1_400, shows: 19, of: 1_450))
        XCTAssertTrue(CloudSync.isMassClearing(200, shows: 3, of: 1_450))
        XCTAssertFalse(CloudSync.isMassClearing(300, shows: 1, of: 1_450), "one show marked not played")
        XCTAssertFalse(CloudSync.isMassClearing(60, shows: 5, of: 1_450), "chosen by hand")
        XCTAssertFalse(CloudSync.isMassClearing(12, shows: 4, of: 14))
    }

    /// An iPad whose library was emptied says "not played" about everything, newer than the phone's own marks.
    func testAnEmptiedDeviceCannotClearThisOne() throws {
        let store = RelayStore(transport: NoTransport(), key: SyncRelaySetup.new(credentials: nil).sealKey, deviceID: "phone", file: nil)
        let context = try open("a.store"); let all = try fill(context, shows: 4, each: 30)
        XCTAssertTrue(CloudSync.writeListening(CloudSync.listened(context), store: store, defaults: defaults))
        let later = Date.now.timeIntervalSince1970 - 60
        func say(_ episodes: [Episode]) {
            var records = (try? JSONDecoder().decode([String: CloudSync.Listening].self, from: store.data(forKey: CloudSync.Key.listening) ?? Data())) ?? [:]
            for e in episodes { records[e.guid] = CloudSync.Listening(p: 0, pa: 0, pl: false, st: false, fa: later, lp: nil) }
            store.setData(CloudSync.encodeWithinBudget(records), forKey: CloudSync.Key.listening)
        }
        say(all)
        CloudSync(store: store).pullListening(context: context, defaults: defaults)
        XCTAssertEqual(all.count(where: \.isPlayed), 120, "all stay")
        XCTAssertTrue(noted("another device says 120 played episodes of 4 shows are not played"))
        let sent = try JSONDecoder().decode([String: CloudSync.Listening].self, from: XCTUnwrap(store.data(forKey: CloudSync.Key.listening)))
        XCTAssertTrue(sent.values.allSatisfy { $0.pl && $0.fa > later }, "and the other device gets them back")
        // A few are his doing.
        for e in all.prefix(4) {
            let one = CloudSync.Listening(p: 0, pa: 0, pl: false, st: false, fa: Date.now.timeIntervalSince1970 + 5, lp: nil)
            store.setData(try JSONEncoder().encode(sent.merging([e.guid: one]) { $1 }), forKey: CloudSync.Key.listening)
            CloudSync(store: store).pullListening(context: context, defaults: defaults)
        }
        XCTAssertEqual(all.count(where: \.isPlayed), 116)
    }

    private struct NoTransport: RelayTransport {
        func names() async throws -> [String] { [] }
        func get(name: String) async throws -> Data? { nil }
        func put(_ data: Data, name: String) async throws {}
    }
}
