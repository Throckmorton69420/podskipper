import Foundation
import Observation
import SwiftData

/// Pass 58 (L21, and the standing rule that save failures are never
/// swallowed): the 92 places that saved with `try?` now save through
/// `saveOrReport()`. Behaviour is otherwise unchanged — a failed save on the
/// main context keeps its changes in memory and SwiftData tries again with
/// its next save — but the failure is no longer silent: it is written to the
/// background log (in every Diagnostics export) with where it happened and
/// the store's own words, and the Library shows a plain line while it lasts.
extension ModelContext {
    @discardableResult
    func saveOrReport(_ fileID: StaticString = #fileID, _ line: UInt = #line) -> Bool {
        do {
            guard Thread.isMainThread, hasChanges else { try save(); return true }
            // Pass 98 (his 24–28 Dec export: nine freezes of up to 2.7 s in saves, with nothing to say what was saved).
            let waiting = SlowSave.Waiting(self), started = ProcessInfo.processInfo.systemUptime
            try save()
            let seconds = ProcessInfo.processInfo.systemUptime - started
            if seconds >= SlowSave.worthALine { SlowSave.note(seconds, waiting, at: "\(fileID):\(line)") }
            return true
        } catch {
            let place = "\(fileID):\(line)"
            let words = error.localizedDescription
            Task { @MainActor in StoreSaveProblems.shared.record(words, at: place) }
            return false
        }
    }
}

/// A save on the main thread that took long enough to feel: one line in the background log with what it held.
enum SlowSave {
    static let worthALine = 0.25

    struct Waiting: Equatable {
        var new = 0, changed = 0, deleted = 0
        /// The kinds of record, most first.
        var kinds: [String: Int] = [:]

        init(new: Int = 0, changed: Int = 0, deleted: Int = 0, kinds: [String: Int] = [:]) {
            (self.new, self.changed, self.deleted, self.kinds) = (new, changed, deleted, kinds)
        }

        init(_ context: ModelContext) {
            let lists = [context.insertedModelsArray, context.changedModelsArray, context.deletedModelsArray]
            (new, changed, deleted) = (lists[0].count, lists[1].count, lists[2].count)
            for model in lists.joined() { kinds[String(describing: type(of: model)), default: 0] += 1 }
        }
    }

    static func line(_ seconds: Double, _ waiting: Waiting, at place: String) -> String {
        let kinds = waiting.kinds.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(4).map { "\($0.key) \($0.value)" }
        return "Saving took \(seconds.formatted(.number.precision(.fractionLength(1)))) s on the main thread (\(place)): "
            + "\(waiting.new) new, \(waiting.changed) changed, \(waiting.deleted) deleted"
            + (kinds.isEmpty ? "" : " · " + kinds.joined(separator: ", "))
    }

    static func note(_ seconds: Double, _ waiting: Waiting, at place: String) {
        let text = line(seconds, waiting, at: place)
        Task { @MainActor in BackgroundLog.shared.note(text) }
    }
}

@MainActor
@Observable
final class StoreSaveProblems {
    static let shared = StoreSaveProblems()

    /// Failed saves since launch.
    private(set) var count = 0
    private(set) var lastAt: Date?

    /// One log line per place per ten minutes: a full disk fails every save,
    /// and the log keeps 1,500 lines.
    @ObservationIgnored private var lastLogged: [String: Date] = [:]
    @ObservationIgnored var now: () -> Date = { .now }

    /// Shown in the Library while a failure is recent.
    var isRecent: Bool { lastAt.map { now().timeIntervalSince($0) < 600 } ?? false }

    func record(_ words: String, at place: String) {
        count += 1
        lastAt = now()
        if let last = lastLogged[place], now().timeIntervalSince(last) < 600 { return }
        lastLogged[place] = now()
        BackgroundLog.shared.note("A change couldn't be saved (\(place)): \(words)")
    }
}
