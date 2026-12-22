import Foundation

/// Pass 93, D2: what sync did each day, by kind, for Diagnostics. `again` counts records applied a second time with nothing
/// changed in them: his 13 Dec export held the same found ads applied 420 times in eight days, and only a script over eight days
/// of log lines showed it.
final class SyncTally: @unchecked Sendable {
    static let shared = SyncTally()
    static let days = 120, remembered = 3_000

    struct Count: Codable, Equatable, Sendable { var applied = 0, sent = 0, again = 0 }
    private struct File: Codable {
        /// "2026-12-21" → kind → counts.
        var days: [String: [String: Count]] = [:]
        /// The last version applied of each record, oldest first.
        var last: [String: String] = [:]
        var order: [String] = []
    }

    private let url: URL
    private let lock = NSLock()
    private var file: File

    init(url: URL = Diagnostics.folder.appending(path: "sync-days.json")) {
        self.url = url
        file = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(File.self, from: $0) } ?? File()
    }

    /// Nothing is written for a sync that found nothing to do.
    func note(_ outcome: CloudRecords.Outcome, at now: Date = .now) {
        guard !outcome.applied.isEmpty || !outcome.sent.isEmpty else { return }
        lock.withLock {
            let day = Self.day(now)
            var counts = file.days[day] ?? [:]
            for (kind, n) in outcome.applied { counts[kind.rawValue, default: Count()].applied += n }
            for (kind, n) in outcome.sent { counts[kind.rawValue, default: Count()].sent += n }
            for record in outcome.records {
                let key = record.kind.rawValue + "|" + record.id
                if file.last[key] == record.digest { counts[record.kind.rawValue, default: Count()].again += 1 }
                if file.last.updateValue(record.digest, forKey: key) == nil { file.order.append(key) }
            }
            while file.order.count > Self.remembered { file.last[file.order.removeFirst()] = nil }
            file.days[day] = counts
            for old in file.days.keys.sorted().dropLast(Self.days) { file.days[old] = nil }
            try? JSONEncoder().encode(file).write(to: url, options: .atomic)
        }
    }

    var kept: [String: [String: Count]] { lock.withLock { file.days } }

    private static func day(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
