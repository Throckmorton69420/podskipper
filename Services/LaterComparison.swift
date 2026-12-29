import Foundation
import SwiftData

/// Pass 98: downloads processed before added ads could be found exactly (`AdSlots`) are compared once more, so the
/// episodes already waiting to be heard get exact breaks too. Unplayed ones only, newest first, on a connection that
/// isn't cellular or in Low Data Mode; an episode is re-labelled only when that finds breaks it didn't have.
@MainActor
struct LaterComparison {
    var context: ModelContext
    var defaults: UserDefaults = .standard
    var compare: (Episode, URL) async -> AdFreeCopy.Outcome
    /// Finds the episode's ads again with these breaks known. Throws when it couldn't now; the ordinary upkeep then does it.
    var relabel: (Episode, [InsertedSpan]) async throws -> Void
    var mayGoOn: () -> Bool
    /// The download, if it is still here.
    var file: (Episode) -> URL? = { $0.analysableFileURL }

    private static let sinceKey = "laterComparison.since", doneKey = "laterComparison.done"

    /// When this version first ran: whatever was processed later was compared by its own job.
    static func since(_ defaults: UserDefaults = .standard) -> Date {
        if let kept = defaults.object(forKey: sinceKey) as? Date { return kept }
        let now = Date.now
        defaults.set(now, forKey: sinceKey)
        return now
    }

    private var done: [String] { defaults.stringArray(forKey: Self.doneKey) ?? [] }
    private func finish(_ episode: Episode) { defaults.set(Array((done + [episode.guid]).suffix(1_000)), forKey: Self.doneKey) }

    func waiting() -> [Episode] {
        let since = Self.since(defaults), done = Set(done)
        var descriptor = FetchDescriptor<Episode>(
            predicate: #Predicate { $0.lastProcessedAt != nil && !$0.isPlayed && $0.localFilename != nil },
            sortBy: [SortDescriptor(\.lastProcessedAt, order: .reverse)])
        descriptor.fetchLimit = 500
        return ((try? context.fetch(descriptor)) ?? []).filter {
            ($0.lastProcessedAt ?? .distantFuture) < since && !done.contains($0.guid) && !$0.isVideo && file($0) != nil
        }
    }

    /// Returns how many were compared and how many got breaks they didn't have.
    @discardableResult
    func run(limit: Int) async -> (compared: Int, changed: Int) {
        var compared = 0, changed = 0, silent = 0
        for episode in waiting().prefix(limit) {
            guard !Task.isCancelled, mayGoOn() else { break }
            guard !episode.wasRemoved, let url = file(episode) else { continue }
            let outcome = await compare(episode, url)
            guard !Task.isCancelled, !episode.wasRemoved else { break }
            // Asked and not one byte came back: the connection or the host. Another time; after three in a row, all of them.
            if outcome.requests > 0, outcome.bytes == 0 {
                silent += 1
                if silent == 3 { break }
                continue
            }
            silent = 0
            compared += 1
            let length = episode.audioFileLength > 0 ? episode.audioFileLength : episode.duration
            let found = AdFreeCopy.trustedInserted(outcome.inserted, policyVersion: outcome.policyVersion, duration: length)
            guard Self.adds(found, to: episode.insertedSpans) else { finish(episode); continue }
            let breaks = episode.keepBreaks(outcome.inserted, policyVersion: outcome.policyVersion, file: url)
            finish(episode)
            do {
                try await relabel(episode, breaks)
                guard !episode.wasRemoved else { continue }
                changed += 1
                BackgroundLog.shared.note("Compared an older download again: \(breaks.count) ad break\(breaks.count == 1 ? "" : "s") the host added, now exact: \(episode.title)")
            } catch {
                // Stopped or not possible now. The breaks are kept, and an older label version has the ordinary upkeep
                // find its ads again, without asking the host a second time.
                if !episode.wasRemoved { episode.detectorVersion = min(episode.detectorVersion, AdDetector.version - 1) }
                break
            }
        }
        return (compared, changed)
    }

    /// Whether `found` holds more than five seconds that `known` doesn't.
    static func adds(_ found: [InsertedSpan], to known: [InsertedSpan]) -> Bool {
        found.reduce(0) { sum, span in
            sum + (span.end - span.start) - known.reduce(0) { $0 + max(0, min(span.end, $1.end) - max(span.start, $1.start)) }
        } > 5
    }
}

extension Episode {
    /// Stores the exact ad breaks of `file` after a comparison: what it found, with the ones already known. No single
    /// comparison shows them all (a host can fill a break with the same ad again), and one without a connection shows
    /// none. Known breaks hold only for the file they were found in, so a newer download starts afresh.
    @discardableResult
    func keepBreaks(_ inserted: [InsertedSpan], policyVersion: Int?, file: URL) -> [InsertedSpan] {
        let length = audioFileLength > 0 ? audioFileLength : duration
        var breaks = AdFreeCopy.trustedInserted(inserted, policyVersion: policyVersion, duration: length), version = policyVersion
        let known = wasProcessed(from: file) ? insertedSpans : []
        if !known.isEmpty {
            let original = AdFreeCopy.originalPolicyVersion
            let both = insertedSpansPolicyVersion == original || (!breaks.isEmpty && policyVersion == original)
                ? original : AdFreeCopy.comparisonPolicyVersion
            let all = AdFreeCopy.joined(breaks + known), kept = AdFreeCopy.trustedInserted(all, policyVersion: both, duration: length)
            if kept.count == all.count { (breaks, version) = (kept, both) }
            else if breaks.isEmpty { (breaks, version) = (known, insertedSpansPolicyVersion) }
        }
        insertedSpansData = try? JSONEncoder().encode(breaks)
        insertedSpansPolicyVersion = version
        return breaks
    }

    /// Whether `file` was already here when this episode's ads were last found.
    private func wasProcessed(from file: URL) -> Bool {
        // Not `resourceValues`: a URL keeps the dates it read before.
        guard let lastProcessedAt, let values = try? FileManager.default.attributesOfItem(atPath: file.path),
              let newest = [values[.creationDate], values[.modificationDate]].compactMap({ $0 as? Date }).max() else { return false }
        return newest <= lastProcessedAt
    }
}
