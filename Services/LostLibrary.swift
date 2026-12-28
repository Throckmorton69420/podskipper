import Foundation
import SwiftData

/// Pass 96: a library that was replaced or emptied isn't one its owner cleared.
///
/// What sync last agreed on is kept in the app's settings, not in the library. When another app replaced his library
/// (`LibraryHome`), every show came back from the synced list with nothing played, and the notes said the opposite: so
/// each played episode was sent as "taken back just now", and bookmarks and stations as deleted. Sync overwrote the one
/// copy that could have put them back.
enum LostLibrary {
    // MARK: When the library opens

    /// Notes what the library holds. When it is empty although this device has synced one, sync starts as on a new
    /// device: what is stored is the history, and nothing missing here counts as removed. True when that happened.
    @MainActor @discardableResult
    static func check(_ context: ModelContext, defaults: UserDefaults = .standard) -> Bool {
        guard !DemoData.isEnabled,
              let shows = try? context.fetchCount(FetchDescriptor<Podcast>()),
              let episodes = try? context.fetchCount(FetchDescriptor<Episode>()),
              let played = try? context.fetchCount(FetchDescriptor<Episode>(predicate: #Predicate { $0.isPlayed })),
              let bookmarks = try? context.fetchCount(FetchDescriptor<Bookmark>()),
              let stations = try? context.fetchCount(FetchDescriptor<SmartFilter>()) else { return false }
        BackgroundLog.shared.note("Library: \(shows) shows, \(episodes) episodes, \(played) played, \(bookmarks) bookmarks, \(stations) stations")
        guard shows + episodes + bookmarks + stations == 0, hasSynced(defaults) else { return false }
        forget(defaults)
        BackgroundLog.shared.note("The library is empty but this device has synced one: everything is brought back from the synced copy")
        return true
    }

    static func hasSynced(_ defaults: UserDefaults) -> Bool {
        !((defaults.dictionary(forKey: CloudSync.flagsLedgerKey) ?? [:]).isEmpty)
            || !CloudRecords.Ledger(defaults: defaults).ids(.shows).isEmpty
    }

    static func forget(_ defaults: UserDefaults) {
        defaults.removeObject(forKey: CloudSync.flagsLedgerKey)
        defaults.removeObject(forKey: QueueSync.stateKey)
        CloudRecords.Ledger.forget(defaults)
    }

    // MARK: Putting back what was overwritten

    static let repairedKey = "cloud.repairedLostLibrary.v1"
    /// 28 Dec 2026, 00:00 UTC: the day it happened. Nothing changed before is touched.
    static let since: Double = 1_798_416_000
    /// Marks cleared by hand carry their own times; a sync clearing them gives one time to all.
    static let batch = 5

    struct Repaired: Equatable {
        var played = 0, saved = 0, records = 0
        var damaged = false
        var any: Bool { played + saved + records > 0 }
    }

    /// Mends the synced copy and, when it was damaged, forgets this device's notes about it, so the next merge applies it.
    static func repair(_ store: any SyncStore, others: [RelayStore.Document], defaults: UserDefaults, now: Date = .now) -> Repaired {
        func values(_ key: String) -> [Data] {
            others.compactMap { $0.entries[key]?.value }
                .compactMap { try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil) as? Data }
        }
        var done = Repaired()
        let decoder = JSONDecoder()
        if let data = store.data(forKey: CloudSync.Key.listening),
           var mine = try? decoder.decode([String: CloudSync.Listening].self, from: data) {
            let theirs = values(CloudSync.Key.listening).compactMap { try? decoder.decode([String: CloudSync.Listening].self, from: $0) }
            done = listening(&mine, others: theirs, now: now)
            if done.damaged { store.setData(CloudSync.encodeWithinBudget(mine), forKey: CloudSync.Key.listening) }
        }
        guard done.damaged else { return done }
        let blank = CloudRecords.ShowValue(Podcast(feedURL: "", title: ""))
        done.records += records(.shows, store, values(CloudRecords.Kind.shows.key), now: now) { (record: CloudRecords.Stamped<CloudRecords.ShowValue>) in
            guard var value = record.value else { return true }
            value.knownSponsors = []
            return value == blank
        }
        done.records += records(.bookmarks, store, values(CloudRecords.Kind.bookmarks.key), now: now) { (record: CloudRecords.Stamped<CloudRecords.BookmarkValue>) in record.deleted }
        done.records += records(.stations, store, values(CloudRecords.Kind.stations.key), now: now) { (record: CloudRecords.Stamped<CloudRecords.StationValue>) in record.deleted }
        forget(defaults)
        return done
    }

    /// Played and saved marks cleared together since that day. Finishing an episode puts it back to its start and keeps
    /// when it was played, so one cleared in such a batch, at its start and with a time, had been played to the end. The
    /// other devices' files say so for the rest.
    static func listening(_ mine: inout [String: CloudSync.Listening], others: [[String: CloudSync.Listening]], now: Date) -> Repaired {
        var done = Repaired()
        var together: [Double: Int] = [:]
        for record in mine.values where !record.pl && record.fa >= since { together[record.fa, default: 0] += 1 }
        for (guid, record) in mine where !record.pl && record.fa >= since && together[record.fa, default: 0] >= batch {
            done.damaged = true
            let earlier = others.compactMap { $0[guid] }.filter { $0.fa < record.fa }.max { $0.fa < $1.fa }
            let played = record.p < 1 && (record.lp != nil || earlier?.pl == true)
            let saved = !record.st && earlier?.st == true
            guard played || saved else { continue }
            var back = record
            if played { back.pl = true; done.played += 1 }
            if saved { back.st = true; done.saved += 1 }
            back.lp = [record.lp, earlier?.lp].compactMap { $0 }.max()
            back.fa = now.timeIntervalSince1970
            mine[guid] = back
        }
        guard done.damaged else { return done }
        for other in others { for (guid, record) in other where mine[guid] == nil { mine[guid] = record } }
        return done
    }

    private static func records<Value: Codable & Equatable>(
        _ kind: CloudRecords.Kind, _ store: any SyncStore, _ others: [Data], now: Date,
        cleared: (CloudRecords.Stamped<Value>) -> Bool
    ) -> Int {
        typealias Records = [String: CloudRecords.Stamped<Value>]
        let decoder = JSONDecoder(), encoder = JSONEncoder()
        decoder.dateDecodingStrategy = .iso8601
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = store.data(forKey: kind.key), var mine = try? decoder.decode(Records.self, from: data) else { return 0 }
        var count = 0
        for theirs in others.compactMap({ try? decoder.decode(Records.self, from: $0) }) {
            for (id, record) in theirs {
                guard !record.deleted, let value = record.value, let here = mine[id], here.at.timeIntervalSince1970 >= since,
                      record.at < here.at, cleared(here), here.value != value else { continue }
                mine[id] = .init(at: now, value: value)
                count += 1
            }
        }
        guard count > 0, let data = try? encoder.encode(mine) else { return 0 }
        store.setData(data, forKey: kind.key)
        return count
    }
}
