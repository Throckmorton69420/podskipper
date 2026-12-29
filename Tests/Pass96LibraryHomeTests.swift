import XCTest
import SwiftData
@testable import PodSkipper

/// The other app that opened his library on 28 Dec 2026, in one table: any model that isn't PodSkipper's does the same.
@Model final class Pass96OtherAppItem {
    var name: String
    init(name: String) { self.name = name }
}

/// Pass 96: his played marks were lost when another app signed with the same certificate opened the library file both
/// apps shared. Everything here works on throwaway files and settings.
@MainActor
final class Pass96LibraryHomeTests: XCTestCase {
    private var folder: URL!
    private var places: LibraryHome.Places!
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "pass96-\(UUID().uuidString)", directoryHint: .isDirectory)
        for name in ["own", "shared"] {
            try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
        }
        places = .init(own: folder.appending(path: "own/default.store"), shared: folder.appending(path: "shared/default.store"),
                       marker: folder.appending(path: "home.json"), setAside: folder.appending(path: "older"))
        suite = "pass96-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Helpers

    private func open(_ url: URL) throws -> ModelContext {
        let context = ModelContext(try LibraryStore.openContainer(at: url).get())
        // Its timer would fire after the test has deleted the file.
        context.autosaveEnabled = false
        return context
    }

    /// 12 played to the end, one part-way (and saved), one not touched.
    @discardableResult
    private func fill(_ context: ModelContext, listened: Bool) throws -> [Episode] {
        let show = Podcast(feedURL: "https://example.com/feed", title: "Show")
        context.insert(show)
        let episodes = (0..<14).map { n in
            Episode(guid: "e\(n)", title: "Episode \(n)", episodeDescription: "", audioURL: "https://example.com/\(n).mp3",
                    publishedAt: Date(timeIntervalSince1970: 1_790_000_000 + Double(n)), duration: 3_600)
        }
        for (n, episode) in episodes.enumerated() {
            context.insert(episode)
            episode.podcast = show
            guard listened, n < 13 else { continue }
            let day = Date(timeIntervalSince1970: 1_797_000_000 + Double(n) * 1_000)
            episode.lastPlayedAt = day
            if n < 12 { episode.isPlayed = true; episode.setPosition(0, at: day) }
            else { episode.setPosition(900, at: day); episode.isStarred = true }
        }
        try context.save()
        return episodes
    }

    private func openAsTheOtherApp(_ url: URL) throws {
        let schema = Schema([Pass96OtherAppItem.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        let context = ModelContext(container)
        context.insert(Pass96OtherAppItem(name: "theirs"))
        try context.save()
    }

    private func played(_ context: ModelContext) throws -> Int {
        try context.fetchCount(FetchDescriptor<Episode>(predicate: #Predicate { $0.isPlayed }))
    }

    // MARK: The cause

    func testAnotherAppsOpenEmptiesASharedLibrary() throws {
        try fill(open(places.shared), listened: true)
        try openAsTheOtherApp(places.shared)
        let context = try open(places.shared)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Episode>()), 0, "this is what happened on his phone")
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Podcast>()), 0)
    }

    // MARK: Its own folder

    func testTheLibraryMovesOnceAndIsThenOutOfReach() throws {
        try fill(open(places.shared), listened: true)
        let done = try LibraryHome.settle(places)
        XCTAssertEqual(done?.result, .moved)
        XCTAssertEqual(done?.shows, 1)
        XCTAssertEqual(done?.episodes, 14)
        try openAsTheOtherApp(places.shared)
        XCTAssertNil(try LibraryHome.settle(places), "done once")
        let context = try open(places.own)
        XCTAssertEqual(try played(context), 12)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Podcast>()), 1)
    }

    /// Copied while a connection still has it open, with changes not yet written into the file itself.
    func testWhatIsStillInTheWriteAheadLogComesToo() throws {
        let live = try open(places.shared)
        try fill(live, listened: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: places.shared.path + "-wal"))
        XCTAssertEqual(try LibraryHome.settle(places)?.result, .moved)
        XCTAssertEqual(try played(open(places.own)), 12)
        XCTAssertEqual(try played(live), 12, "the shared file is left as it was")
    }

    func testAnotherAppsFileIsNotTaken() throws {
        try openAsTheOtherApp(places.shared)
        XCTAssertEqual(try LibraryHome.settle(places)?.result, .notOurs)
        XCTAssertFalse(FileManager.default.fileExists(atPath: places.own.path))
        XCTAssertEqual(try open(places.own).fetchCount(FetchDescriptor<Podcast>()), 0)
        let schema = Schema([Pass96OtherAppItem.self])
        let theirs = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: places.shared)]))
        XCTAssertEqual(try theirs.fetchCount(FetchDescriptor<Pass96OtherAppItem>()), 1, "and it keeps what it had")
    }

    func testAnOlderLibraryInTheWayIsKept() throws {
        try fill(open(places.own), listened: false)
        try fill(open(places.shared), listened: true)
        XCTAssertEqual(try LibraryHome.settle(places)?.result, .moved)
        XCTAssertEqual(try played(open(places.own)), 12)
        let kept = try FileManager.default.contentsOfDirectory(at: places.setAside, includingPropertiesForKeys: nil)
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(try open(try XCTUnwrap(kept.first).appending(path: "default.store")).fetchCount(FetchDescriptor<Episode>()), 14)
    }

    /// A file that can't be read is an error, never an empty library; and it isn't marked as done.
    func testAnUnreadableFileIsAnErrorAndTriedAgain() throws {
        try Data(repeating: 7, count: 8_192).write(to: places.shared)
        XCTAssertThrowsError(try LibraryHome.settle(places))
        XCTAssertFalse(FileManager.default.fileExists(atPath: places.marker.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: places.own.path))
        XCTAssertTrue(LibraryStore.isPassing(LibraryHome.Failure(code: 5, doing: "x").description))
        try FileManager.default.removeItem(at: places.shared)
        try fill(open(places.shared), listened: true)
        XCTAssertEqual(try LibraryHome.settle(places)?.result, .moved)
    }

    func testWithNoGroupNothingMoves() throws {
        places.shared = places.own
        try fill(open(places.own), listened: true)
        XCTAssertNil(try LibraryHome.settle(places))
        XCTAssertFalse(FileManager.default.fileExists(atPath: places.marker.path))
        XCTAssertEqual(LibraryStore.defaultStoreURL.deletingLastPathComponent().standardizedFileURL.path,
                       URL.applicationSupportDirectory.standardizedFileURL.path)
    }

    // MARK: Sync

    private actor Bucket: RelayTransport {
        var files: [String: Data] = [:]
        func put(_ data: Data, name: String) async throws { files[name] = data }
        func get(name: String) async throws -> Data? { files[name] }
        func names() async throws -> [String] { Array(files.keys) }
    }

    private func listening(_ store: any SyncStore) throws -> [String: CloudSync.Listening] {
        try JSONDecoder().decode([String: CloudSync.Listening].self, from: try XCTUnwrap(store.data(forKey: CloudSync.Key.listening)))
    }

    /// 28 December, start to finish: synced, replaced, filled again from the feeds, overwritten in the cloud, put back.
    func testHisPlayedMarksComeBack() async throws {
        let bucket = Bucket(), setup = SyncRelaySetup.new(credentials: nil)
        let phone = RelayStore(transport: bucket, key: setup.sealKey, deviceID: "phone", file: nil)
        let pad = RelayStore(transport: bucket, key: setup.sealKey, deviceID: "pad", file: nil)
        let before = Date(timeIntervalSince1970: 1_797_278_040), lost = Date(timeIntervalSince1970: 1_798_451_497)

        // Both devices agreed on 14 December; a station went with it.
        XCTAssertTrue(CloudSync.writeListening(try fill(open(places.shared), listened: true), store: phone, defaults: defaults, now: before))
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let station = CloudRecords.StationValue(SmartFilter(name: "Commute"))
        phone.setData(try encoder.encode(["Commute": CloudRecords.Stamped(at: before, value: station)]), forKey: CloudRecords.Kind.stations.key)
        try await phone.send(kind: "iPhone")
        _ = try await pad.receive()
        try await pad.send(kind: "iPad")

        // The other app opens the file; the shows come back from their feeds, with only what a pull still gave them then.
        try openAsTheOtherApp(places.shared)
        let context = try open(places.shared)
        let refilled = try fill(context, listened: false)
        for (n, episode) in refilled.enumerated() where n < 13 {
            episode.lastPlayedAt = Date(timeIntervalSince1970: 1_797_000_000 + Double(n) * 1_000)
        }
        refilled[12].setPosition(900, at: Date(timeIntervalSince1970: 1_797_012_000))
        _ = CloudSync.writeListening(refilled, store: phone, defaults: defaults, now: lost)
        phone.setData(try encoder.encode(["Commute": CloudRecords.Stamped<CloudRecords.StationValue>(at: lost, deleted: true, value: nil)]),
                      forKey: CloudRecords.Kind.stations.key)
        XCTAssertEqual(try listening(phone).values.filter(\.pl).count, 0, "the loss reached the synced copy")

        let done = LostLibrary.repair(phone, others: try await phone.otherDevices(), defaults: defaults)
        XCTAssertEqual(done.played, 12)
        XCTAssertEqual(done.saved, 1)
        XCTAssertEqual(done.records, 1)
        let sync = CloudSync(store: phone)
        sync.pullListening(context: context, defaults: defaults)
        XCTAssertEqual(try played(context), 12)
        XCTAssertFalse(refilled[12].isPlayed, "part-way stays part-way")
        XCTAssertEqual(refilled[12].playbackPosition, 900)
        XCTAssertTrue(refilled[12].isStarred)
        XCTAssertFalse(refilled[13].isPlayed)
        XCTAssertEqual(refilled[3].lastPlayedAt, Date(timeIntervalSince1970: 1_797_003_000))
        // And it holds: the next push and pull change nothing.
        _ = CloudSync.writeListening(refilled, store: phone, defaults: defaults)
        sync.pullListening(context: context, defaults: defaults)
        XCTAssertEqual(try played(context), 12)
        XCTAssertEqual(try listening(phone).values.filter(\.pl).count, 12)
        XCTAssertFalse(LostLibrary.repair(phone, others: [], defaults: defaults).damaged, "once")
    }

    /// With no other device: what a finished episode leaves behind is enough.
    func testPlayedMarksComeBackWithoutAnotherDevice() {
        let at = LostLibrary.since + 40_000
        var mine: [String: CloudSync.Listening] = [:]
        for n in 0..<8 { mine["e\(n)"] = .init(p: 0, pa: 5, pl: false, st: false, fa: at, lp: 100) }
        mine["partway"] = .init(p: 300, pa: 5, pl: false, st: false, fa: at, lp: 100)
        mine["byHand"] = .init(p: 0, pa: 5, pl: false, st: false, fa: at + 60, lp: 100)
        mine["earlier"] = .init(p: 0, pa: 5, pl: false, st: false, fa: LostLibrary.since - 60, lp: 100)
        let done = LostLibrary.listening(&mine, others: [], now: Date(timeIntervalSince1970: at + 500))
        XCTAssertEqual(done.played, 8)
        XCTAssertEqual(Set(mine.filter { $0.value.pl }.keys), Set((0..<8).map { "e\($0)" }))
    }

    /// Marks he cleared himself, one at a time or before that day, are his.
    func testAnUndamagedCopyIsLeftAlone() {
        var mine: [String: CloudSync.Listening] = [:]
        for n in 0..<20 { mine["e\(n)"] = .init(p: 0, pa: 5, pl: false, st: false, fa: LostLibrary.since + Double(n), lp: 100) }
        let same = mine
        XCTAssertFalse(LostLibrary.listening(&mine, others: [["e1": .init(p: 0, pa: 1, pl: true, st: true, fa: 1, lp: 100)]], now: .now).damaged)
        XCTAssertEqual(mine, same)
    }

    /// From now on: an emptied library is filled from the synced copy, and clears nothing in it.
    func testAnEmptiedLibraryTakesTheSyncedCopyInsteadOfClearingIt() throws {
        let store = RelayStore(transport: Bucket(), key: SyncRelaySetup.new(credentials: nil).sealKey, deviceID: "phone", file: nil)
        _ = CloudSync.writeListening(try fill(open(places.shared), listened: true), store: store, defaults: defaults,
                                     now: Date(timeIntervalSince1970: 1_797_278_040))
        XCTAssertFalse(LostLibrary.check(try open(places.shared), defaults: defaults), "a library with shows in it isn't empty")
        try openAsTheOtherApp(places.shared)
        let context = try open(places.shared)
        XCTAssertTrue(LostLibrary.check(context, defaults: defaults))
        XCTAssertFalse(LostLibrary.check(context, defaults: defaults), "once: nothing is left to forget")
        let episodes = try fill(context, listened: false)
        // Sent before the synced copy was taken in: nothing is cleared, and it still arrives.
        _ = CloudSync.writeListening(episodes, store: store, defaults: defaults)
        CloudSync(store: store).pullListening(context: context, defaults: defaults)
        XCTAssertEqual(try played(context), 12)
        XCTAssertTrue(episodes[12].isStarred)
    }

    /// A mark with no time counts; one taken back at a known time stays taken back.
    func testMarksOlderThanSyncCount() {
        let old = CloudSync.Listening(p: 0, pa: 0, pl: true, st: true, fa: 0, lp: nil)
        let blank = CloudSync.Listening(p: 0, pa: 0, pl: false, st: false, fa: 0, lp: nil)
        XCTAssertTrue(CloudSync.merged(local: blank, remote: old).pl)
        XCTAssertTrue(CloudSync.merged(local: old, remote: blank).st)
        var takenBack = blank; takenBack.fa = 50
        XCTAssertFalse(CloudSync.merged(local: takenBack, remote: old).pl)
        XCTAssertFalse(CloudSync.merged(local: old, remote: takenBack).pl)
    }

    func testAShowMissingHereStaysOnTheList() {
        let a = ["feed": "a", "title": "A"], b = ["feed": "b", "title": "B"]
        XCTAssertEqual(CloudSync.followed([a], listed: [b, a]), [a, b])
        XCTAssertEqual(CloudSync.followed([], listed: [a, b]), [a, b])
        XCTAssertEqual(CloudSync.followed([a, b], listed: []), [a, b])
    }
}
