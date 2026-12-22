import Foundation
import SwiftData

/// Pass 93, D1: Up Next on each device. One record holds the whole list in order; what each device added and removed since the last
/// sync is put onto the other's list, so two changed lists come together and neither is lost.
///
/// Episodes of a show this device doesn't have yet stay in the shared list and join its Up Next once the feed brings them.
/// Only an episode that is still here and out of Up Next counts as removed: a library being rebuilt or restored never empties
/// the other device's.
enum QueueSync {
    /// A longer list than this isn't shared (iCloud's key-value store holds 1 MB in all).
    static let limit = 1_000

    struct Value: Codable, Equatable { var guids: [String] }

    /// The list as last agreed, and which of it this device showed then, in order.
    struct State: Codable, Equatable {
        var base: [String] = []
        var shown: [String] = []
        var at: Date = .distantPast
    }

    struct Decision: Equatable {
        /// The shared list after this sync.
        var list: [String]
        var send: Bool
    }

    /// Pure: `here` is this device's Up Next in order, `theirs` another device's newer list (nil: nothing newer), and `exists`
    /// whether an episode is in this library.
    static func decide(_ state: State, here: [String], theirs: [String]?, exists: (String) -> Bool) -> Decision {
        let shown = Set(state.shown), now = Set(here), base = Set(state.base)
        let removed = shown.filter { !now.contains($0) && exists($0) }
        let added = here.filter { !base.contains($0) }
        guard let theirs else {
            guard here != state.shown else { return Decision(list: state.base, send: false) }
            // This device's order, with what isn't in this library kept near where it was.
            var list = here
            for (index, guid) in state.base.enumerated() where !now.contains(guid) && !removed.contains(guid) {
                let before = state.base[..<index].last { list.contains($0) }
                list.insert(guid, at: before.flatMap { list.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
            }
            return Decision(list: list, send: list != state.base)
        }
        var list = theirs.filter { !removed.contains($0) }
        let have = Set(list)
        // Added here with Play Next: still ahead of what was already waiting. The rest go last.
        let firstKept = here.firstIndex { base.contains($0) } ?? (state.base.isEmpty ? 0 : here.count)
        let ahead = added.filter { !have.contains($0) && (here.firstIndex(of: $0) ?? 0) < firstKept }
        let after = added.filter { !have.contains($0) && !ahead.contains($0) }
        list = ahead + list + after
        return Decision(list: list, send: list != theirs)
    }

    /// Reads, decides, applies here and writes the shared record. Main context: the list is his to edit while it runs.
    @MainActor
    static func sync(_ context: ModelContext, store: CloudRecords.Store, defaults: UserDefaults, now: Date,
                     outcome: inout CloudRecords.Outcome) {
        let kind = CloudRecords.Kind.upNext
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601; decoder.dateDecodingStrategy = .iso8601
        var state = defaults.data(forKey: stateKey).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
        var remote: CloudRecords.Stamped<Value>?
        if let data = store.data(forKey: kind.key), !data.isEmpty {
            guard let read = try? decoder.decode(CloudRecords.Stamped<Value>.self, from: data) else { outcome.unreadKinds.append(kind); return }
            remote = read
        }
        // A list that can't be read is neither sent nor changed.
        guard let queued = try? context.fetch(FetchDescriptor<Episode>(predicate: #Predicate { $0.isInQueue }, sortBy: [SortDescriptor(\.queueOrder)]))
        else { return }
        let here = unique(queued.map(\.guid))
        // Times are kept to the second in the record.
        let theirs = remote.flatMap { $0.at.timeIntervalSince(state.at) > 0.5 ? $0.value.map { unique($0.guids) } : nil }
        let known = Array(Set(state.base).union(theirs ?? []).union(state.shown))
        if theirs == nil, here == state.shown, state.base.count == state.shown.count { return }
        guard let found = try? context.fetch(FetchDescriptor<Episode>(predicate: #Predicate { known.contains($0.guid) })) else { return }
        // Two shows can use the same identifier (a feed followed twice): the one already in Up Next stands for it.
        let episodes = Dictionary((queued + found).map { ($0.guid, $0) }, uniquingKeysWith: { a, _ in a })
        var decision = decide(state, here: here, theirs: theirs) { episodes[$0] != nil }
        // Entries of shows followed nowhere any more go first.
        if decision.list.count > limit { decision = Decision(list: decision.list.filter { episodes[$0] != nil }, send: true) }
        guard decision.list.count <= limit else { outcome.skippedForSize += 1; return }

        let show = decision.list.filter { episodes[$0] != nil }
        if show != here {
            for (order, guid) in show.enumerated() {
                guard let episode = episodes[guid] else { continue }
                if !episode.isInQueue { episode.isInQueue = true }
                if episode.queueOrder != order { episode.queueOrder = order }
            }
            let keep = Set(show)
            for episode in queued where !keep.contains(episode.guid) { episode.isInQueue = false }
            // Not saved: nothing is agreed yet, and the next sync does it again.
            guard context.saveOrReport() else { return }
            outcome.applied[kind, default: 0] += 1
            outcome.records.append(.init(kind: kind, id: "queue", digest: CloudRecords.Ledger.digest(decision.list)))
        }
        state.base = decision.list; state.shown = show
        if let remote, theirs != nil { state.at = remote.at }
        // Always later than what it answers, also when this device's clock is behind the other's.
        let sentAt = max(now, max(state.at, remote?.at ?? .distantPast).addingTimeInterval(1))
        if decision.send, let data = try? encoder.encode(CloudRecords.Stamped(at: sentAt, value: Value(guids: decision.list))) {
            store.setData(data, forKey: kind.key)
            state.at = sentAt
            outcome.sent[kind, default: 0] += 1
        }
        defaults.set(try? JSONEncoder().encode(state), forKey: stateKey)
    }

    static let stateKey = "cloudRecords.upNext.v1"

    private static func unique(_ guids: [String]) -> [String] {
        var seen = Set<String>()
        return guids.filter { seen.insert($0).inserted }
    }
}
