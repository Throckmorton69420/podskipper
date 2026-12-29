import Foundation
import os

/// What was read from a page, and what wasn't (Pass 96).
struct StoreReading: Codable, Hashable, Sendable {
    var items = 0
    /// Items Apple sent that couldn't be read at all.
    var dropped = 0
    /// Section and item types this version has no rule for. They are drawn in the nearest familiar style.
    var unknown: [String] = []
    /// Sections left out on purpose (`StoreRules.omit`) or without a readable item.
    var emptyShelves: [String] = []
}

/// Whether a page just read may replace the one kept.
enum StoreJudge {
    enum Verdict: Equatable { case good, suspicious(String) }

    /// A page that lost most of its sections may be a fault or Apple's own change; after this long it is taken as Apple's.
    static let patience: TimeInterval = 48 * 3600

    static func judge(_ page: StorePage, last: StorePage?, now: Date = .now) -> Verdict {
        guard !page.shelves.isEmpty else { return .suspicious("it had no sections that could be read") }
        let reading = page.reading ?? StoreReading()
        if reading.dropped > reading.items { return .suspicious("\(reading.dropped) of its \(reading.dropped + reading.items) items couldn’t be read") }
        if let last, last.shelves.count >= 4, page.shelves.count * 2 < last.shelves.count, now.timeIntervalSince(last.fetchedAt) < patience {
            return .suspicious("it had \(page.shelves.count) sections, down from \(last.shelves.count)")
        }
        return .good
    }
}

/// Notices when Apple's pages change shape, so the match with Apple Podcasts can't fade unseen (Pass 96). Each page's
/// last result is kept for the Diagnostics export, and a line goes to the background log when something changes.
enum StoreWatch {
    struct Entry: Codable, Equatable, Sendable {
        var checkedAt: Date
        var goodAt: Date?
        var source: StorePage.Source?
        var sections = 0
        var items = 0
        var dropped = 0
        var unknown: [String] = []
        /// Why Apple's web page wasn't used, last time.
        var problem: String?
    }

    enum Outcome { case read(StorePage), second(StorePage, problem: String), kept(problem: String) }

    static let limit = 60
    private static let held = OSAllocatedUnfairLock<[String: Entry]?>(initialState: nil)
    private static var file: URL { StoreClient.keptDirectory.appendingPathComponent("watch.json") }

    static var entries: [String: Entry] {
        if let known = held.withLock({ $0 }) { return known }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let saved = (try? Data(contentsOf: file)).flatMap { try? decoder.decode([String: Entry].self, from: $0) } ?? [:]
        held.withLock { $0 = saved }
        return saved
    }

    /// For tests.
    static func clear() { held.withLock { $0 = [:] }; try? FileManager.default.removeItem(at: file) }

    static func record(_ url: URL, _ outcome: Outcome, now: Date = .now) async {
        let name = String(url.path.dropFirst())
        let (entry, lines) = next(entries[name], name: name, outcome, now: now)
        var all = entries
        all[name] = entry
        while all.count > limit, let oldest = all.min(by: { $0.value.checkedAt < $1.value.checkedAt })?.key { all[oldest] = nil }
        let kept = all
        held.withLock { $0 = kept }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try? encoder.encode(kept).write(to: file, options: .atomic)
        for line in lines { await note(line) }
    }

    /// The page's new entry, and what is worth a line in the log: only changes.
    static func next(_ old: Entry?, name: String, _ outcome: Outcome, now: Date) -> (Entry, [String]) {
        var entry = old ?? Entry(checkedAt: now)
        entry.checkedAt = now
        var lines: [String] = []
        func take(_ page: StorePage) {
            entry.goodAt = now
            entry.source = page.source
            entry.sections = page.shelves.count
            entry.items = page.reading?.items ?? 0
            entry.dropped = page.reading?.dropped ?? 0
        }
        switch outcome {
        case .read(let page):
            take(page)
            if old?.problem != nil { lines.append("Apple’s page \(name) can be read again") }
            entry.problem = nil
            let unknown = page.reading?.unknown ?? []
            let new = unknown.filter { !(old?.unknown ?? []).contains($0) }
            if !new.isEmpty { lines.append("Apple’s page \(name) has something new: \(new.joined(separator: ", ")). It is shown in the nearest familiar style") }
            entry.unknown = unknown
        case .second(let page, let problem):
            take(page)
            if old?.problem != problem { lines.append("Apple’s page \(name) couldn’t be used (\(problem)). The same sections came from Apple’s catalogue") }
            entry.problem = problem
        case .kept(let problem):
            if old?.problem != problem { lines.append("Apple’s page \(name) couldn’t be used (\(problem)). The last good copy stays") }
            entry.problem = problem
        }
        return (entry, lines)
    }

    @MainActor static func note(_ text: String) { BackgroundLog.shared.note(text) }
}
