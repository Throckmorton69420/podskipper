import CryptoKit
import Foundation
import SwiftData
import UIKit

/// Pass 97: copies of what the user has listened to, kept outside the library.
///
/// On 28 Dec 2026 another app emptied the library. Sync brought back the shows and the newest played marks, but it had
/// only ever carried about 1,500 episodes, and nothing at all held the listening sessions, so History stayed empty. What
/// can't be fetched again now has copies the library's own faults can't reach:
/// - on this device, one a day, in Library/PodSkipperHistory (outside Application Support, which a restore replaces);
/// - in the user's own Cloudflare storage when sync uses it, sealed as sync is, which outlives the app itself.
///
/// A copy is a history file (`HistoryImport.File`) with the sessions, bookmarks and stations in it too, so putting one
/// back is an import: it adds what is missing and takes nothing away. A library that opens with most of its history gone
/// is filled from the newest full copy without being asked (`check`).
enum HistoryKeeper {
    struct Counts: Codable, Equatable, Sendable {
        var shows = 0, played = 0, sessions = 0

        /// More than a tenth of it gone (Pass 100; it was more than half). Listening only ever adds, and every way to take
        /// history away says so as it does (`HistoryCare.changedByHand`), so a fall nobody noted is a loss.
        func lost(to now: Counts) -> Bool {
            func gone(_ before: Int, _ after: Int) -> Bool { before - after >= 20 && after * 10 < before * 9 }
            let emptied = now == Counts() && played + sessions > 0
            return emptied || gone(played, now.played) || gone(sessions, now.sessions)
        }

        /// "1,450 → 1,037 played, 27 → 0 sessions"; nil when nothing went down.
        func fall(to now: Counts) -> String? {
            let parts = [(played, now.played, "played"), (sessions, now.sessions, "sessions")]
                .filter { $0.0 > $0.1 }.map { "\($0.0.formatted()) → \($0.1.formatted()) \($0.2)" }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }
    }

    /// Pass 98: how far back the history goes, so nobody has to remember what should be there.
    struct Reach: Equatable, Sendable {
        var played = 0, dated = 0, sessions = 0
        var first: Date?, last: Date?

        /// "3,546 episodes played, June 2017 to December 2026"
        var sentence: String {
            let count = "\(played.formatted()) episode\(played == 1 ? "" : "s") played"
            guard let first, let last else { return count }
            func month(_ d: Date) -> String { d.formatted(.dateTime.month(.wide).year()) }
            return month(first) == month(last) ? "\(count), \(month(first))" : "\(count), \(month(first)) to \(month(last))"
        }

        /// The same for the log and Diagnostics, to the day.
        var detail: String {
            func day(_ d: Date?) -> String { d?.formatted(date: .abbreviated, time: .omitted) ?? "—" }
            return "\(played) played (\(dated) with a date), \(sessions) sessions, \(day(first)) to \(day(last))"
        }
    }

    static func reach(_ context: ModelContext) throws -> Reach {
        let dated = #Predicate<Episode> { $0.isPlayed && $0.lastPlayedAt != nil }
        func edge(_ order: SortOrder) throws -> Date? {
            var d = FetchDescriptor<Episode>(predicate: dated, sortBy: [SortDescriptor(\.lastPlayedAt, order: order)])
            d.fetchLimit = 1
            return try context.fetch(d).first?.lastPlayedAt
        }
        return Reach(played: try context.fetchCount(FetchDescriptor<Episode>(predicate: #Predicate { $0.isPlayed })),
                     dated: try context.fetchCount(FetchDescriptor<Episode>(predicate: dated)),
                     sessions: try context.fetchCount(FetchDescriptor<ListeningSession>()),
                     first: try edge(.forward), last: try edge(.reverse))
    }

    struct Copy: Identifiable, Sendable, Equatable {
        var url: URL
        var at: Date
        var counts: Counts
        var id: URL { url }
    }

    static var folder: URL {
        // A demo's copies are its own, and go when iOS likes.
        (DemoData.isEnabled ? FileManager.default.temporaryDirectory : URL.libraryDirectory)
            .appending(path: "PodSkipperHistory", directoryHint: .isDirectory)
    }
    private static let latestName = "latest.json"
    private static let suffix = ".podhistory"

    // MARK: Making one

    static func counts(_ context: ModelContext) -> Counts? {
        guard let shows = try? context.fetchCount(FetchDescriptor<Podcast>()),
              let played = try? context.fetchCount(FetchDescriptor<Episode>(predicate: #Predicate { $0.isPlayed })),
              let sessions = try? context.fetchCount(FetchDescriptor<ListeningSession>()) else { return nil }
        return Counts(shows: shows, played: played, sessions: sessions)
    }

    static func counts(_ file: HistoryImport.File) -> Counts {
        Counts(shows: file.shows.count, played: file.episodes.count { $0.played == 1 }, sessions: file.sessions?.count ?? 0)
    }

    static func make(_ context: ModelContext, device: String, now: Date = .now) throws -> HistoryImport.File {
        let shows = try context.fetch(FetchDescriptor<Podcast>()).map {
            HistoryImport.File.Show(feedURL: $0.feedURL, title: $0.title, subscribed: 1)
        }
        var descriptor = FetchDescriptor<Episode>(predicate: #Predicate {
            $0.isPlayed || $0.isStarred || $0.lastPlayedAt != nil || $0.playbackPosition > 1
        })
        descriptor.relationshipKeyPathsForPrefetching = [\.podcast]
        let episodes = try context.fetch(descriptor).map { e in
            HistoryImport.File.Item(
                feedURL: e.podcast?.feedURL, originalFeedURL: nil, guid: e.guid, title: e.title, played: e.isPlayed ? 1 : 0,
                playhead: e.isPlayed ? 0 : e.playbackPosition, lastPlayed: e.lastPlayedAt?.timeIntervalSince1970,
                saved: e.isStarred ? 1 : 0, playStateSource: nil,
                // Evidence, in the terms the import asks for: it was played, or marked by hand.
                playCount: e.isPlayed || e.lastPlayedAt != nil ? 1 : 0, lastUserMarkedPlayed: nil,
                secondsListened: e.secondsListened > 0 ? e.secondsListened.rounded() : nil)
        }
        let sessions = try context.fetch(FetchDescriptor<ListeningSession>()).map {
            HistoryImport.File.Session(startedAt: $0.startedAt.timeIntervalSince1970, seconds: $0.seconds, ads: $0.adSecondsSkipped,
                                       silence: $0.silenceSecondsSkipped, show: $0.showTitle, episode: $0.episodeTitle)
        }
        return HistoryImport.File(
            format: HistoryImport.format, version: 3, shows: shows, episodes: episodes, madeBy: "PodSkipper",
            madeAt: now.timeIntervalSince1970, device: device, sessions: sessions,
            bookmarks: try context.fetch(FetchDescriptor<Bookmark>()).map(CloudRecords.BookmarkValue.init),
            stations: try context.fetch(FetchDescriptor<SmartFilter>()).map(CloudRecords.StationValue.init))
    }

    static func pack(_ file: HistoryImport.File) throws -> Data {
        try (JSONEncoder().encode(file) as NSData).compressed(using: .lzfse) as Data
    }

    static func unpack(_ data: Data) throws -> HistoryImport.File {
        try HistoryImport.decode((try? (data as NSData).decompressed(using: .lzfse) as Data) ?? data)
    }

    // MARK: Keeping them

    /// What the library held when last looked at, to compare with at the next launch.
    static func latest(in folder: URL = folder) -> Counts? {
        (try? Data(contentsOf: folder.appending(path: latestName))).flatMap { try? JSONDecoder().decode(Counts.self, from: $0) }
    }

    static func noteLatest(_ counts: Counts, in folder: URL = folder) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(counts) else { return }
        try? data.write(to: folder.appending(path: latestName), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// A backup being restored brings its own history: nothing to compare it with.
    static func forgetLatest(in folder: URL = folder) {
        try? FileManager.default.removeItem(at: folder.appending(path: latestName))
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Writes today's copy. One a day is kept; a second that day replaces it, unless it holds much less: then both stay.
    /// Returns the packed copy; nil when there is nothing to keep.
    @discardableResult
    static func keep(_ context: ModelContext, device: String, in folder: URL = folder, now: Date = .now) throws -> Data? {
        let file = try make(context, device: device, now: now)
        let counts = counts(file)
        guard counts.played + counts.sessions > 0 else { return nil }
        let data = try pack(file)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = day.string(from: now)
        var url = folder.appending(path: name + suffix)
        if let today = read(url), today.counts.lost(to: counts) {
            url = folder.appending(path: "\(name) \(Int(now.timeIntervalSince1970))\(suffix)")
        }
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        prune(folder, now: now)
        return data
    }

    private static func read(_ url: URL) -> Copy? {
        guard let data = try? Data(contentsOf: url), let file = try? unpack(data) else { return nil }
        return Copy(url: url, at: Date(timeIntervalSince1970: file.madeAt ?? 0), counts: counts(file))
    }

    /// Newest first. Reads each file: not on the main thread.
    static func copies(in folder: URL = folder) -> [Copy] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasSuffix(suffix) }.compactMap(read).sorted { $0.at > $1.at }
    }

    /// Two weeks of days, a year of months, and always the fullest one.
    private static func prune(_ folder: URL, now: Date) {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(suffix) }
        guard names.count > 14 else { return }
        let all = copies(in: folder)
        var keep = Set(all.prefix(14).map(\.url))
        var months = Set<String>()
        for copy in all where months.count < 12 {
            if months.insert(String(day.string(from: copy.at).prefix(7))).inserted { keep.insert(copy.url) }
        }
        if let fullest = all.max(by: { ($0.counts.played + $0.counts.sessions) < ($1.counts.played + $1.counts.sessions) }) { keep.insert(fullest.url) }
        for copy in all where !keep.contains(copy.url) { try? FileManager.default.removeItem(at: copy.url) }
    }

    // MARK: Putting one back

    /// The copy to fill a library from that held `before`: the newest that holds nearly as much, else the fullest.
    static func best(for before: Counts, in folder: URL = folder) -> Copy? {
        let all = copies(in: folder)
        return all.first { $0.counts.played * 10 >= before.played * 9 && $0.counts.sessions * 10 >= before.sessions * 9 }
            ?? all.max { ($0.counts.played + $0.counts.sessions) < ($1.counts.played + $1.counts.sessions) }
    }
}

// MARK: - In the app

/// When copies are made, sent and put back.
@MainActor
final class HistoryCare {
    static let shared = HistoryCare()

    private var working: Task<Void, Never>?
    /// What the library held before it was lost, found at launch; its history is put back once sync has had its turn.
    private(set) var missing: HistoryKeeper.Counts?
    private var puttingBack = false
    private static let keptKey = "history.keptAt", sentKey = "history.sentAt", monthKey = "history.sentMonth"
    static let clearedKey = "history.clearedAt"
    static let restoredKey = "history.lastRestored", reachKey = "history.reach"

    /// Pass 98: in Diagnostics: what the history holds, and the last time some was put back.
    static var facts: [(title: String, value: String)] {
        let d = UserDefaults.standard
        return [("Listening history", d.string(forKey: reachKey) ?? "Not counted yet"),
                ("Listening history last restored", d.string(forKey: restoredKey) ?? "Never")]
    }

    /// Whether listening from before 28 Dec 2026 is gone and nothing has been put back: the history pages then say so and
    /// offer the file (Pass 100; it was three taps away in a menu, and was never found).
    static func offersRestore(_ context: ModelContext, defaults: UserDefaults = .standard) -> Bool {
        if DemoData.isEnabled { return defaults.bool(forKey: "history.showMissing") }   // for its picture
        return defaults.string(forKey: restoredKey) == nil && HistoryRescue.isNeeded(context)
    }

    /// Counts it off the main thread, for `facts`.
    func noteReach(_ context: ModelContext) async {
        guard !DemoData.isEnabled else { return }
        let container = context.container
        guard let reach = await Task.detached(priority: .utility, operation: { try? HistoryKeeper.reach(ModelContext(container)) }).value else { return }
        UserDefaults.standard.set(reach.detail, forKey: Self.reachKey)
    }

    /// Every way history comes back says so in the log: diagnostics of 29 Dec could not tell whether a file had been restored.
    func noteRestored(_ result: HistoryImport.Result, from source: String, rows: Int, _ context: ModelContext) async {
        guard !DemoData.isEnabled else { return }
        await noteReach(context)
        let text = "from \(source) (\(rows) episodes): \(result.summary)"
        UserDefaults.standard.set("\(Date.now.formatted(date: .abbreviated, time: .shortened)), \(text)", forKey: Self.restoredKey)
        BackgroundLog.shared.note("History: \(text) Now \(UserDefaults.standard.string(forKey: Self.reachKey) ?? "not counted")")
    }

    /// At launch, before anything else touches the library. True when most of the history is gone.
    /// Pass 100: also as the app leaves and comes back, and it says so when only a little has gone.
    @discardableResult
    func check(_ context: ModelContext, when: String = "since PodSkipper last ran", folder: URL = HistoryKeeper.folder) -> Bool {
        guard missing == nil, let before = HistoryKeeper.latest(in: folder), let now = HistoryKeeper.counts(context) else { return missing != nil }
        guard before.lost(to: now) else {
            if let fall = before.fall(to: now) {
                BackgroundLog.shared.note("History: \(fall) \(when), and nothing noted why")
                HistoryKeeper.noteLatest(now, in: folder)
            }
            return false
        }
        missing = before
        BackgroundLog.shared.note("History: some of it went missing \(when) (\(before.fall(to: now) ?? "everything")), and nothing noted why; "
            + "it will be put back from PodSkipper's own copy, and nothing missing is sent as cleared")
        return true
    }

    /// After sync's first pass, so shows are not followed twice.
    func putBackIfMissing(_ context: ModelContext) async {
        guard let before = missing, !puttingBack else { return }
        puttingBack = true
        defer { puttingBack = false }
        let best = await Task.detached { HistoryKeeper.best(for: before) }.value
        guard let best else {
            BackgroundLog.shared.note("History: there is no copy to put back")
            missing = nil
            return
        }
        do {
            let result = try await restore(best.url, into: context)
            missing = nil
            BackgroundLog.shared.note("History: put back from the copy of \(best.at.formatted(date: .abbreviated, time: .shortened)): \(result.summary)")
        } catch {
            BackgroundLog.shared.note("History: couldn't be put back, tried again at the next launch: \(error.localizedDescription)")
        }
    }

    @discardableResult
    func restore(_ url: URL, into context: ModelContext, progress: ((String) -> Void)? = nil) async throws -> HistoryImport.Result {
        try await restore(try await Task.detached { try HistoryKeeper.unpack(try Data(contentsOf: url)) }.value,
                          from: "PodSkipper's own copy", into: context, progress: progress)
    }

    func restore(_ file: HistoryImport.File, from source: String, into context: ModelContext, progress: ((String) -> Void)? = nil) async throws -> HistoryImport.Result {
        // Shows are followed again only when all of them are gone: one missing on its own was unfollowed.
        var file = file
        if (try context.fetchCount(FetchDescriptor<Podcast>())) > 0 { file = file.followingNothing }
        let result = try await HistoryImport.importFile(file, into: context, progress: progress)
        UserDefaults.standard.removeObject(forKey: Self.clearedKey)
        await keepNow(context)
        await noteRestored(result, from: source, rows: file.episodes.count, context)
        return result
    }

    /// As the app leaves the screen: what it holds is noted every time, a full copy is made at most hourly.
    func leaving(_ context: ModelContext) {
        guard !DemoData.isEnabled else { return }
        let known = missing != nil
        guard !check(context, when: "while PodSkipper was open") else {
            // Before sync sends anything as the app leaves: what is missing isn't "taken back".
            if !known { LostLibrary.forget(.standard) }
            return
        }
        guard let now = HistoryKeeper.counts(context) else { return }
        HistoryKeeper.noteLatest(now)
        let last = UserDefaults.standard.double(forKey: Self.keptKey)
        guard now.played + now.sessions > 0, Date.now.timeIntervalSince1970 - last >= 3_600, working == nil else { return }
        let hold = UIApplication.shared.beginBackgroundTask(withName: "PodSkipper history copy") {}
        working = Task {
            await keepNow(context)
            working = nil
            UIApplication.shared.endBackgroundTask(hold)
        }
    }

    /// After history is taken away on purpose, with what did it: not a loss, but never silent (Pass 100).
    func changedByHand(_ context: ModelContext, _ what: String, folder: URL = HistoryKeeper.folder) {
        guard missing == nil, let now = HistoryKeeper.counts(context) else { return }
        // What was noted last can be older than what was played since; the reason is said either way.
        let fall = HistoryKeeper.latest(in: folder).flatMap { $0.fall(to: now) }
        BackgroundLog.shared.note("History: \(what)" + (fall.map { " (\($0))" } ?? ""))
        HistoryKeeper.noteLatest(now, in: folder)
    }

    /// Follows no longer wanted: what goes with the show is said, and other devices are told.
    func unfollow(_ show: Podcast, in context: ModelContext) {
        let title = show.title, played = show.episodes.count(where: \.isPlayed)
        CloudSync.shared.noteUnfollowed(feed: show.feedURL)
        context.delete(show)
        context.saveOrReport()
        changedByHand(context, "\(title) unfollowed here, with \(played) played episode\(played == 1 ? "" : "s")")
    }

    func keepNow(_ context: ModelContext) async {
        context.saveOrReport()
        let container = context.container, device = UIDevice.current.model
        let made = await Task.detached(priority: .utility) { () -> Result<Data?, Error> in
            Result { try HistoryKeeper.keep(ModelContext(container), device: device) }
        }.value
        switch made {
        case .success(let data):
            if let now = HistoryKeeper.counts(context) { HistoryKeeper.noteLatest(now) }
            UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Self.keptKey)
            await noteReach(context)
            if let data { await send(data) }
        case .failure(let error):
            BackgroundLog.shared.note("History: the copy couldn't be saved: \(error.localizedDescription)")
        }
    }

    // MARK: In the user's Cloudflare storage

    private func away() -> (transport: R2RelayTransport, key: SymmetricKey)? {
        guard !DemoData.isEnabled, CloudSync.shared.usesRelay, let setup = SyncRelaySetup.load(), let credentials = setup.credentials ?? R2Credentials.load() else { return nil }
        return (R2RelayTransport(uploader: R2Uploader(credentials: credentials), folder: setup.historyFolder), setup.sealKey)
    }

    /// Once a day, one file for each day of the week; and the first of each month, which nothing overwrites for a year.
    private func send(_ data: Data) async {
        let defaults = UserDefaults.standard, now = Date.now
        guard let away = away(), now.timeIntervalSince1970 - defaults.double(forKey: Self.sentKey) >= 72_000,
              let sealed = try? AES.GCM.seal(data, using: away.key).combined else { return }
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .weekday], from: now)
        let month = "\(parts.year ?? 0)-\(parts.month ?? 0)"
        do {
            try await away.transport.put(sealed, name: "\(CloudSync.deviceID)-day\(parts.weekday ?? 0).sealed")
            if defaults.string(forKey: Self.monthKey) != month {
                try await away.transport.put(sealed, name: "\(CloudSync.deviceID)-month\(parts.month ?? 0).sealed")
                defaults.set(month, forKey: Self.monthKey)
            }
            defaults.set(now.timeIntervalSince1970, forKey: Self.sentKey)
        } catch {
            BackgroundLog.shared.note("History: the copy couldn't be sent to your Cloudflare storage: \(error.localizedDescription)")
        }
    }

    struct AwayCopy: Identifiable, Sendable {
        var id: String
        var file: HistoryImport.File
        var at: Date { Date(timeIntervalSince1970: file.madeAt ?? 0) }
    }

    var hasAway: Bool { away() != nil }

    func awayCopies() async throws -> [AwayCopy] {
        guard let away = away() else { return [] }
        var found: [AwayCopy] = []
        for name in try await away.transport.names() where name.hasSuffix(".sealed") {
            guard let sealed = try await away.transport.get(name: name), let box = try? AES.GCM.SealedBox(combined: sealed),
                  let plain = try? AES.GCM.open(box, using: away.key), let file = try? HistoryKeeper.unpack(plain) else { continue }
            found.append(AwayCopy(id: name, file: file))
        }
        return found.sorted { $0.at > $1.at }
    }
}

extension HistoryImport.File {
    var followingNothing: Self {
        var copy = Self(format: format, version: version, shows: shows.map { .init(feedURL: $0.feedURL, title: $0.title, subscribed: 0) }, episodes: episodes)
        copy.madeBy = madeBy; copy.madeAt = madeAt; copy.device = device
        copy.sessions = sessions; copy.bookmarks = bookmarks; copy.stations = stations
        return copy
    }
}
