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
        // Pass 97: also when only most of it is gone, and whether or not this device syncs.
        let lost = defaults == .standard && HistoryCare.shared.check(context)
        guard shows + episodes + bookmarks + stations == 0, hasSynced(defaults) else {
            if lost { forget(defaults) }
            return lost
        }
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

    /// v2 (Pass 97): v1 brought back 1,034 marks on 29 Dec, only those with a last-played time or in the iPad's file.
    static let repairedKey = "cloud.repairedLostLibrary.v2"
    /// 28 Dec 2026, 00:00 UTC: the day it happened. Nothing changed before is touched.
    static let since: Double = 1_798_416_000
    /// Marks cleared by hand carry their own times; a sync clearing them gives one time to all.
    static let batch = 5

    struct Repaired: Equatable {
        var played = 0, saved = 0, records = 0
        var damaged = false
        var any: Bool { played + saved + records > 0 }
    }

    /// iCloud's store as this device last wrote it, in the shape of another device's file. Read only.
    static func leftInICloud(_ store: any SyncStore) -> RelayStore.Document {
        var entries: [String: RelayStore.Entry] = [:]
        for key in [CloudSync.Key.listening, CloudRecords.Kind.shows.key, CloudRecords.Kind.bookmarks.key, CloudRecords.Kind.stations.key] {
            guard let data = store.data(forKey: key),
                  let value = try? PropertyListSerialization.data(fromPropertyList: data, format: .binary, options: 0) else { continue }
            entries[key] = .init(value: value, at: 0, by: "icloud")
        }
        return .init(device: "icloud", kind: "iCloud", sent: 0, entries: entries)
    }

    /// Mends the synced copy and, when it was damaged, forgets this device's notes about it, so the next merge applies it.
    static func repair(_ store: any SyncStore, others: [RelayStore.Document], defaults: UserDefaults, until: Date = .distantFuture,
                       now: Date = .now) -> Repaired {
        func values(_ key: String) -> [Data] {
            others.compactMap { $0.entries[key]?.value }
                .compactMap { try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil) as? Data }
        }
        var done = Repaired()
        let decoder = JSONDecoder()
        if let data = store.data(forKey: CloudSync.Key.listening),
           var mine = try? decoder.decode([String: CloudSync.Listening].self, from: data) {
            let theirs = values(CloudSync.Key.listening).compactMap { try? decoder.decode([String: CloudSync.Listening].self, from: $0) }
            done = listening(&mine, others: theirs, until: until, now: now)
            if done.damaged { store.setData(CloudSync.encodeWithinBudget(mine, budget: CloudSync.budget(for: store)), forKey: CloudSync.Key.listening) }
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

    /// Played and saved marks cleared together since that day, up to when the library got a folder of its own. A record is
    /// only stamped as cleared when it had been played or saved, so one in such a batch at its start had been played,
    /// unless another device's file says it was only saved. One part-way through needs the other device to say so.
    static func listening(_ mine: inout [String: CloudSync.Listening], others: [[String: CloudSync.Listening]],
                          until: Date = .distantFuture, now: Date) -> Repaired {
        let end = until.timeIntervalSince1970
        var done = Repaired()
        var together: [Double: Int] = [:]
        for record in mine.values where !record.pl && record.fa >= since && record.fa < end { together[record.fa, default: 0] += 1 }
        for (guid, record) in mine where !record.pl && record.fa >= since && record.fa < end && together[record.fa, default: 0] >= batch {
            done.damaged = true
            let earlier = others.compactMap { $0[guid] }.filter { $0.fa < record.fa }.max { $0.fa < $1.fa }
            let onlySaved = earlier.map { $0.st && !$0.pl } ?? false
            let played = earlier?.pl == true || (record.p < 1 && !onlySaved)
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
