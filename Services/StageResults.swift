import Foundation

/// Pass 93: what a job had worked out besides its transcript and answers when it was stopped, so the next window
/// doesn't work it out again.
///
/// His iPad, 8–14 Dec: iOS gave PodSkipper about five minutes at a time, and one episode took up to nine of them.
/// The transcript and the model's answers were kept between windows; the comparison with the ad-free copy (up to two
/// minutes of waiting) and the audio fingerprints were made again in every one.
///
/// Kept beside the other caches, only for the very file it was made from, and removed when the job is done or its
/// audio is replaced.
struct StageResults: Codable, Sendable {
    var file: String
    var size: Int64
    var savedAt: Date
    var adFree: AdFreeCopy.Outcome?
    var produced: [AdPrints.Produced]?

    /// Older than this it is made again: the host may have changed what it serves.
    static let maxAge: TimeInterval = 3 * 24 * 3600

    static var folder: URL { URL.cachesDirectory.appending(path: "StageResults", directoryHint: .isDirectory) }

    static func url(_ guid: String, in folder: URL = folder) -> URL {
        folder.appending(path: TranscriptCheckpointStore.url(guid).lastPathComponent)
    }

    static func load(_ guid: String, audio: URL, in folder: URL = folder, now: Date = .now) -> StageResults? {
        guard let data = try? Data(contentsOf: url(guid, in: folder)),
              let saved = try? JSONDecoder().decode(StageResults.self, from: data),
              saved.file == audio.lastPathComponent, saved.size == size(of: audio), saved.size > 0,
              now.timeIntervalSince(saved.savedAt) < maxAge else { return nil }
        return saved
    }

    private static let lock = NSLock()

    /// Adds one stage's result to what is kept for this file. Two stages can finish at once, on different threads.
    static func keep(_ guid: String, audio: URL, in folder: URL = folder, now: Date = .now,
                     _ change: (inout StageResults) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var results = load(guid, audio: audio, in: folder, now: now)
            ?? StageResults(file: audio.lastPathComponent, size: size(of: audio), savedAt: now)
        change(&results)
        guard results.size > 0, let data = try? JSONEncoder().encode(results) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: url(guid, in: folder), options: .atomic)
    }

    static func remove(_ guid: String, in folder: URL = folder) {
        try? FileManager.default.removeItem(at: url(guid, in: folder))
    }

    private static func size(of file: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }
}
