import Foundation

/// Pass 93: what each stretch of background time iOS gave PodSkipper was used for, or why it wasn't.
///
/// The log said a window had opened and nothing about what came of it: of 70 on his iPhone that opened with the app
/// already running, 33 show no work at all and 18 re-labelled episodes without a word. Each window is one record,
/// written when it opens (so one iOS cut short by closing the app is still counted) and completed when it ends, with
/// one plain line in the background log.
struct BackgroundWindow: Codable, Identifiable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable { case processing, refresh }
    enum Ending: String, Codable, Sendable {
        /// The work ran out before the time did.
        case finished
        /// iOS asked for the time back.
        case expired
        /// The library couldn't be opened.
        case notReady
        /// Found at the next launch: the app was closed with the window still open.
        case closed
    }

    var id = UUID()
    var kind: Kind
    var opened: Date
    var ended: Date?
    var ending: Ending?
    /// iOS had to start the app for it.
    var startedApp: Bool
    var charging: Bool
    /// Seconds until the library was ready to work on.
    var setup: Double?
    var work = Work()
    /// Why nothing was done, when nothing was.
    var reason: String?
    var build: String?

    struct Work: Codable, Sendable, Equatable {
        /// Episodes whose ads were found, and ones carried further without finishing.
        var finished = 0
        var carriedOn = 0
        /// Older episodes re-labelled by the current Reader.
        var relabelled = 0
        var showsChecked = 0
        var newEpisodes = 0

        static func - (a: Work, b: Work) -> Work {
            Work(finished: a.finished - b.finished, carriedOn: a.carriedOn - b.carriedOn,
                 relabelled: a.relabelled - b.relabelled, showsChecked: a.showsChecked - b.showsChecked,
                 newEpisodes: a.newEpisodes - b.newEpisodes)
        }
        /// Anything beyond checking for new episodes.
        var didHeavyWork: Bool { finished + carriedOn + relabelled > 0 }
        var didAnything: Bool { didHeavyWork || showsChecked > 0 }
    }

    /// The line in the log.
    var line: String {
        func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
        var done: [String] = []
        if work.finished > 0 { done.append("found ads in " + count(work.finished, "episode", "episodes")) }
        if work.carriedOn > 0 { done.append("carried on with " + count(work.carriedOn, "episode", "episodes")) }
        if work.relabelled > 0 { done.append("re-labelled " + count(work.relabelled, "older episode", "older episodes")) }
        if work.showsChecked > 0 {
            done.append("checked " + count(work.showsChecked, "show", "shows")
                        + (work.newEpisodes > 0 ? " (\(work.newEpisodes) new)" : ""))
        }
        let length = ended.map { Duration.seconds($0.timeIntervalSince(opened)).formatted(.units(allowed: [.minutes, .seconds], width: .narrow)) }
        var text = kind == .processing ? "Processing window" : "Feed check"
        if let length { text += " (\(length))" }
        text += ": " + (done.isEmpty ? "nothing done" : done.joined(separator: ", "))
        if !work.didHeavyWork, let reason { text += " — " + reason }
        switch ending {
        case .expired: text += "; iOS ended it"
        case .closed: text += "; the app was closed during it"
        default: break
        }
        return text
    }
}

/// The last `limit` windows, kept across launches for Diagnostics.
@MainActor
final class BackgroundWindowLog {
    static let shared = BackgroundWindowLog()
    static let limit = 600

    private(set) var windows: [BackgroundWindow] = []
    private let url: URL
    private let note: @MainActor (String) -> Void

    init(url: URL = Diagnostics.folder.appending(path: "windows.json"),
         note: @escaping @MainActor (String) -> Void = { BackgroundLog.shared.note($0) }) {
        self.url = url
        self.note = note
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: url), let saved = try? decoder.decode([BackgroundWindow].self, from: data) {
            windows = saved
        }
        // Still open in the file: the app was closed during it, before this launch.
        for i in windows.indices where windows[i].ending == nil {
            windows[i].ending = .closed
            note(windows[i].line)
        }
    }

    func open(_ window: BackgroundWindow) {
        windows.insert(window, at: 0)
        if windows.count > Self.limit { windows.removeLast(windows.count - Self.limit) }
        save()
    }

    /// Completes a window. The first ending wins: an expired window's work still returns, a moment later.
    func close(_ id: UUID, ending: BackgroundWindow.Ending, work: BackgroundWindow.Work, setup: Double?, reason: String?,
               at now: Date = .now) {
        guard let i = windows.firstIndex(where: { $0.id == id }), windows[i].ending == nil else { return }
        windows[i].ended = now
        windows[i].ending = ending
        windows[i].work = work
        windows[i].setup = setup
        windows[i].reason = work.didHeavyWork ? nil : reason
        note(windows[i].line)
        save()
    }

    private func save() {
        let snapshot = windows, url = url
        // At most twice a window, and small: written at once, since iOS may suspend the app as soon as one ends.
        guard let data = try? JSONEncoder.iso.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// Counts for Diagnostics.
    var summary: [String: Int] {
        var out = ["opened": windows.count]
        for w in windows where w.kind == .processing {
            out["processing", default: 0] += 1
            if w.startedApp { out["processingStartedApp", default: 0] += 1 }
            if w.work.didHeavyWork { out["processingDidWork", default: 0] += 1 }
            if w.startedApp, w.work.didHeavyWork { out["processingStartedAppDidWork", default: 0] += 1 }
        }
        return out
    }
}
