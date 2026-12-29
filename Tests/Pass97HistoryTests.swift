import XCTest
import SwiftData
@testable import PodSkipper

/// Pass 97: the history that sync could not bring back on 29 Dec 2026, and copies of it no other app can reach. Throwaway
/// files and settings only.
@MainActor
final class Pass97HistoryTests: XCTestCase {
    private var folder: URL!
    private var kept: URL { folder.appending(path: "kept", directoryHint: .isDirectory) }
    private let start = Date(timeIntervalSince1970: 1_797_000_000)

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "pass97-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func open(_ name: String) throws -> ModelContext {
        let context = ModelContext(try LibraryStore.openContainer(at: folder.appending(path: name)).get())
        // Its timer would fire after the test has deleted the file.
        context.autosaveEnabled = false
        return context
    }

    /// `count` episodes; with `listened`, all but the last two are played (every third with no date), the last but one is
    /// part-way, and each dated one has a session.
    @discardableResult
    private func fill(_ context: ModelContext, count: Int = 40, listened: Bool) throws -> [Episode] {
        let show = Podcast(feedURL: "https://example.com/feed", title: "Show")
        context.insert(show)
        let episodes = (0..<count).map { n in
            Episode(guid: "e\(n)", title: "Episode \(n)", episodeDescription: "", audioURL: "https://example.com/\(n).mp3",
                    publishedAt: start.addingTimeInterval(Double(n)), duration: 3_600)
        }
        for (n, e) in episodes.enumerated() {
            context.insert(e)
            e.podcast = show
            guard listened, n < count - 1 else { continue }
            let at = start.addingTimeInterval(Double(n) * 86_400)
            if n == count - 2 { e.lastPlayedAt = at; e.setPosition(700, at: at); e.isStarred = true; continue }
            e.isPlayed = true
            guard n % 3 != 0 else { continue }
            e.lastPlayedAt = at
            e.secondsListened = 3_000
            context.insert(ListeningSession(startedAt: at, seconds: 3_000, adSecondsSkipped: 120, showTitle: "Show", episodeTitle: e.title))
        }
        if listened {
            context.insert(Bookmark(timestamp: 12, note: "here", episode: episodes[1]))
            context.insert(SmartFilter(name: "Commute"))
        }
        try context.save()
        return episodes
    }

    private func counts(_ c: ModelContext) throws -> HistoryKeeper.Counts { try XCTUnwrap(HistoryKeeper.counts(c)) }

    // MARK: Copies

    func testACopyPutsEverythingBackAndOnlyOnce() async throws {
        let before = try open("a.store")
        try fill(before, listened: true)
        let data = try XCTUnwrap(try HistoryKeeper.keep(before, device: "iPhone", in: kept))
        XCTAssertEqual(try counts(before), .init(shows: 1, played: 38, sessions: 25))

        let after = try open("b.store")
        try fill(after, listened: false)
        let index = LibraryIndex(modelContainer: after.container)
        let done = try await index.applyHistory(HistoryKeeper.unpack(data))
        XCTAssertEqual(done.markedPlayed, 38)
        XCTAssertEqual(done.sessions, 25)
        XCTAssertEqual(done.bookmarks, 1)
        XCTAssertEqual(done.stations, 1)
        let look = try open("b.store")
        XCTAssertEqual(try counts(look), try counts(before))
        let all = Dictionary(uniqueKeysWithValues: try look.fetch(FetchDescriptor<Episode>()).map { ($0.guid, $0) })
        XCTAssertNil(all["e0"]?.lastPlayedAt, "played, but nothing says when")
        XCTAssertEqual(all["e1"]?.lastPlayedAt, start.addingTimeInterval(86_400))
        XCTAssertEqual(all["e1"]?.secondsListened, 3_000)
        XCTAssertEqual(all["e38"]?.playbackPosition, 700)
        XCTAssertEqual(all["e38"]?.isStarred, true)
        XCTAssertEqual(all["e39"]?.isPlayed, false)
        let again = try await index.applyHistory(HistoryKeeper.unpack(data))
        XCTAssertEqual([again.markedPlayed, again.sessions, again.bookmarks, again.stations, again.dated], [0, 0, 0, 0, 0])
    }

    func testAMuchSmallerCopyNeverReplacesAFullOne() throws {
        let full = try open("a.store"); try fill(full, listened: true)
        try HistoryKeeper.keep(full, device: "iPhone", in: kept, now: start)
        let small = try open("b.store"); try fill(small, listened: false)[0].isPlayed = true
        try small.save()
        try HistoryKeeper.keep(small, device: "iPhone", in: kept, now: start.addingTimeInterval(60))
        XCTAssertEqual(HistoryKeeper.copies(in: kept).map(\.counts.played), [1, 38], "both stay")
        // Two months of days with little in them: the full one is still there, and it is the one chosen.
        for day in 1...60 { try HistoryKeeper.keep(small, device: "iPhone", in: kept, now: start.addingTimeInterval(Double(day) * 86_400)) }
        let copies = HistoryKeeper.copies(in: kept)
        XCTAssertLessThanOrEqual(copies.count, 18)
        XCTAssertEqual(HistoryKeeper.best(for: .init(shows: 1, played: 38, sessions: 25), in: kept)?.counts.played, 38)
    }

    func testWhatCountsAsALoss() {
        let before = HistoryKeeper.Counts(shows: 19, played: 3_400, sessions: 900)
        XCTAssertTrue(before.lost(to: .init(shows: 19, played: 3, sessions: 0)), "28 December")
        XCTAssertTrue(before.lost(to: .init(shows: 19, played: 3_400, sessions: 0)), "the sessions alone")
        XCTAssertTrue(before.lost(to: .init()))
        XCTAssertTrue(HistoryKeeper.Counts(shows: 1, played: 3, sessions: 1).lost(to: .init()), "a small library emptied")
        XCTAssertFalse(before.lost(to: .init(shows: 18, played: 3_100, sessions: 900)), "a show unfollowed")
        XCTAssertFalse(before.lost(to: .init(shows: 19, played: 3_401, sessions: 901)))
        XCTAssertFalse(HistoryKeeper.Counts(shows: 2, played: 12, sessions: 4).lost(to: .init(shows: 2, played: 1, sessions: 4)), "a few marks taken back")
    }

    /// 28 December again, with this build: the library is emptied between two launches, and opens with its history.
    func testAnEmptiedLibraryIsNoticedAndFilled() async throws {
        let library = try open("shared.store"); try fill(library, listened: true)
        try HistoryKeeper.keep(library, device: "iPhone", in: kept)
        HistoryKeeper.noteLatest(try counts(library), in: kept)
        let care = HistoryCare()
        XCTAssertFalse(care.check(library, folder: kept))
        let schema = Schema([Pass96OtherAppItem.self])
        let other = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: folder.appending(path: "shared.store"))]))
        other.insert(Pass96OtherAppItem(name: "theirs")); try other.save()

        let opened = try open("shared.store")
        XCTAssertTrue(care.check(opened, folder: kept))
        try fill(opened, listened: false)
        let best = try XCTUnwrap(HistoryKeeper.best(for: try XCTUnwrap(care.missing), in: kept))
        _ = try await LibraryIndex(modelContainer: opened.container).applyHistory(HistoryKeeper.unpack(Data(contentsOf: best.url)))
        XCTAssertEqual(try counts(open("shared.store")), .init(shows: 1, played: 38, sessions: 25))
    }

    // MARK: Putting back leaves what was done since alone

    func testRestoringLeavesUpNextAndWhatIsBeingHeardAgain() async throws {
        let old = try open("a.store"); try fill(old, listened: true)
        let file = try HistoryKeeper.make(old, device: "iPhone")
        let now = try open("b.store"); let episodes = try fill(now, listened: false)
        episodes[4].isInQueue = true
        episodes[5].setPosition(300, at: .now); episodes[5].lastPlayedAt = .now
        try now.save()
        _ = try await LibraryIndex(modelContainer: now.container).applyHistory(file)
        let look = Dictionary(uniqueKeysWithValues: try open("b.store").fetch(FetchDescriptor<Episode>()).map { ($0.guid, $0) })
        XCTAssertEqual(look["e4"]?.isPlayed, true)
        XCTAssertEqual(look["e4"]?.isInQueue, true)
        XCTAssertEqual(look["e5"]?.playbackPosition, 300)
        XCTAssertEqual(look["e5"]?.isPlayed, false)
    }

    // MARK: The synced copy, second time

    /// What v1 left out on the phone: marks from the September import, which carry no last-played time.
    func testClearedMarksWithNoDateComeBack() {
        let at = LostLibrary.since + 35_000, until = Date(timeIntervalSince1970: at + 70_000)
        var mine: [String: CloudSync.Listening] = [:]
        for n in 0..<8 { mine["e\(n)"] = .init(p: 0, pa: 0, pl: false, st: false, fa: at, lp: nil) }
        mine["partway"] = .init(p: 300, pa: 5, pl: false, st: false, fa: at, lp: nil)
        mine["onlySaved"] = .init(p: 0, pa: 0, pl: false, st: false, fa: at, lp: nil)
        for n in 0..<8 { mine["since\(n)"] = .init(p: 0, pa: 0, pl: false, st: false, fa: until.timeIntervalSince1970 + 9, lp: 100) }
        let pad: [String: CloudSync.Listening] = ["onlySaved": .init(p: 0, pa: 0, pl: false, st: true, fa: 9, lp: nil),
                                                  "e0": .init(p: 0, pa: 0, pl: false, st: false, fa: 0, lp: nil)]
        let done = LostLibrary.listening(&mine, others: [pad], until: until, now: until)
        XCTAssertEqual(done.played, 8)
        XCTAssertEqual(done.saved, 1)
        XCTAssertEqual(Set(mine.filter { $0.value.pl }.keys), Set((0..<8).map { "e\($0)" }), "nothing cleared after the library moved is touched")
    }

    func testSyncCarriesAWholeHistoryThroughOwnStorage() throws {
        let store = RelayStore(transport: NoTransport(), key: SyncRelaySetup.new(credentials: nil).sealKey, deviceID: "phone", file: nil)
        let suite = "pass97-\(UUID().uuidString)"; let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let context = try open("a.store"); try fill(context, count: 4_000, listened: true)
        XCTAssertTrue(CloudSync.writeListening(CloudSync.listened(context), store: store, defaults: defaults))
        // Another device, or this one after its library was lost: no ledger.
        let theirs = suite + "-b"; let other = try XCTUnwrap(UserDefaults(suiteName: theirs))
        defer { other.removePersistentDomain(forName: theirs) }
        let fresh = try open("b.store"); try fill(fresh, count: 4_000, listened: false)
        let began = Date.now
        CloudSync(store: store).pullListening(context: fresh, defaults: other)
        print("pass97 pull of 4,000:", Date.now.timeIntervalSince(began))
        XCTAssertEqual(try counts(fresh).played, 3_998)
    }

    /// The phone on 29 Dec: the synced copy says "not played" for episodes the restore file marks played. The file wins, and
    /// goes on winning.
    func testARestoredHistoryIsNotTakenBackBySync() async throws {
        let store = RelayStore(transport: NoTransport(), key: SyncRelaySetup.new(credentials: nil).sealKey, deviceID: "phone", file: nil)
        let suite = "pass97-\(UUID().uuidString)"; let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = try open("a.store"); try fill(old, listened: true)
        let file = try HistoryKeeper.make(old, device: "iPhone")
        let now = try open("b.store"); let episodes = try fill(now, listened: false)
        let cleared = Dictionary(uniqueKeysWithValues: episodes.map {
            ($0.guid, CloudSync.Listening(p: 0, pa: 0, pl: false, st: false, fa: LostLibrary.since + 35_000, lp: nil)) })
        store.setData(CloudSync.encodeWithinBudget(cleared), forKey: CloudSync.Key.listening)
        CloudSync(store: store).pullListening(context: now, defaults: defaults)
        try now.save()
        XCTAssertEqual(try counts(now).played, 0)
        _ = try await LibraryIndex(modelContainer: now.container).applyHistory(file)
        let after = try open("b.store")
        // A pull first, as when the app comes to the front; then a push and a pull.
        CloudSync(store: store).pullListening(context: after, defaults: defaults)
        XCTAssertEqual(try counts(after).played, 38)
        _ = CloudSync.writeListening(CloudSync.listened(after), store: store, defaults: defaults)
        CloudSync(store: store).pullListening(context: after, defaults: defaults)
        XCTAssertEqual(try counts(after).played, 38)
    }

    private struct NoTransport: RelayTransport {
        func put(_ data: Data, name: String) async throws {}
        func get(name: String) async throws -> Data? { nil }
        func names() async throws -> [String] { [] }
    }

    // MARK: The page

    func testHistoryListsPlayedEpisodesThatHaveNoSession() throws {
        let context = try open("a.store"); try fill(context, listened: true)
        for s in try context.fetch(FetchDescriptor<ListeningSession>()) where s.episodeTitle != "Episode 1" { context.delete(s) }
        try context.save()
        let log = try HistoryLog.read(context)
        XCTAssertEqual(log.days.flatMap(\.rows).count, 26, "25 dated and the one part-way")
        XCTAssertEqual(log.days.last?.rows.first?.seconds, 3_000, "a session's own row, not twice")
        XCTAssertEqual(log.days.first?.rows.first?.finished, false)
        XCTAssertEqual(log.undated, 13)
        XCTAssertEqual(log.days.map(\.day), log.days.map(\.day).sorted(by: >))
        let cleared = try HistoryLog.read(context, clearedAt: start.addingTimeInterval(37.5 * 86_400))
        XCTAssertEqual(cleared.days.flatMap(\.rows).count, 2, "clearing hides what came before it, sessions aside")
    }

    // MARK: Older copies on the device

    func testOlderCopiesOnTheDeviceAreFound() async throws {
        let suite = "pass97-\(UUID().uuidString)"; let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let places = BackupService.Locations(
            appSupport: folder.appending(path: "AppSupport"), documents: folder.appending(path: "Documents"),
            restoreRoot: folder.appending(path: "Restore"), checkpoints: folder.appending(path: "Checkpoints"), defaults: defaults, domain: suite)
        for url in [places.appSupport.appending(path: "Transcripts"), places.documents, places.restoreRoot.appending(path: "previous/AppSupport"),
                    folder.appending(path: "older/x")] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        try Data(repeating: 7, count: 50_000).write(to: places.appSupport.appending(path: "Transcripts/t.json"))
        try fill(open("AppSupport/default.store"), listened: true)
        _ = try await BackupService.make(manifest: .init(createdAt: start, build: "x", bundleID: "x", shows: 1, episodes: 40, includesAudio: false),
                                         locations: places) { _, _ in }
        try fill(open("Restore/previous/AppSupport/default.store"), count: 10, listened: true)
        try fill(open("older/x/default.store"), count: 6, listened: true)
        let found = HistoryRescue.search(locations: places, setAside: folder.appending(path: "older"), temporary: folder.appending(path: "tmp"))
        XCTAssertEqual(found.files.map { HistoryKeeper.counts($0).played }.sorted(), [4, 8, 38], found.notes.joined(separator: "\n"))
        XCTAssertEqual(found.files.map { $0.sessions?.count ?? 0 }.max(), 25)
        XCTAssertTrue(found.files.allSatisfy { $0.shows.allSatisfy { $0.subscribed == 0 } }, "nothing is followed again")
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "tmp").path)) ?? [], [])
    }

    func testRescueOnlyWhereSessionsWereLost() throws {
        let whole = try open("a.store"); try fill(whole, listened: true)
        XCTAssertFalse(HistoryRescue.isNeeded(whole))
        for s in try whole.fetch(FetchDescriptor<ListeningSession>()) { whole.delete(s) }
        try whole.save()
        XCTAssertTrue(HistoryRescue.isNeeded(whole))
        XCTAssertFalse(HistoryRescue.isNeeded(try open("b.store")), "nothing was ever played")
    }

    // MARK: On request: the restore file against the live feeds (build/p97/real.txt names the file)

    func testTheRestoreFileAgainstTheLiveFeeds() async throws {
        let ask = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "build/p97/real.txt")
        guard let path = try? String(contentsOf: ask, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw XCTSkip("only on request")
        }
        let file = try HistoryKeeper.unpack(try Data(contentsOf: URL(filePath: path)))
        let context = try open("real.store")
        let index = LibraryIndex(modelContainer: context.container)
        let played = Set(file.episodes.filter { $0.played == 1 }.compactMap(\.feedURL))
        for show in file.shows where played.contains(show.feedURL) {
            guard let feed = try? await FeedParser.fetch(show.feedURL) else { print("pass97 real: no feed", show.title ?? ""); continue }
            let podcast = Podcast(feedURL: show.feedURL, title: feed.title, author: feed.author, summary: "", artworkURL: nil)
            context.insert(podcast); try context.save()
            _ = await index.merge(feed, into: podcast.persistentModelID, markComplete: true)
        }
        let result = try await index.applyHistory(file)
        let log = try HistoryLog.read(ModelContext(context.container))
        print("pass97 real:", result.summary, "dated", result.dated, "rows", log.days.flatMap(\.rows).count, "days", log.days.count, "undated", log.undated,
              "episodes", try context.fetchCount(FetchDescriptor<Episode>()), "from", log.days.last?.day ?? .now, "to", log.days.first?.day ?? .now)
        XCTAssertGreaterThan(result.markedPlayed, 3_000)
    }
}
