import Foundation
import Observation
import SwiftData

/// Turns processed episodes into a private RSS feed hosted on R2, so
/// Apple Podcasts (and CarPlay, Watch, HomePod, iPad) can subscribe to
/// ad-free versions of your shows.
///
/// The split that makes this work: your phone is the *worker*, R2 is the
/// *server*. Apple Podcasts refreshes feeds on its own schedule, often while
/// your phone is asleep — so the feed can't live on the phone. It has to live
/// somewhere always-on, and R2 costs nothing.
@MainActor
@Observable
final class FeedPublisher {

    static let shared = FeedPublisher()

    // MARK: - Progress

    var isPublishing = false
    var currentEpisodeTitle: String?
    private(set) var currentEpisodeGUID: String?
    var stage: Stage = .idle
    var stageFraction: Double = 0
    var itemsRemaining = 0
    private var startedAt: Date?

    /// The steps this episode actually goes through, in order.
    ///
    /// Reported as "starts at step 2 of 4" twice. The four steps included
    /// fetching the original audio, which an episode already on the phone
    /// skips — so the count was honest about the process and wrong about the
    /// episode. The plan is worked out per episode now.
    private(set) var plan: [Stage] = Stage.ordered
    var stepNumber: Int { (plan.firstIndex(of: stage) ?? 0) + 1 }
    var stepCount: Int { plan.count }

    /// What is happening, as sentences, newest last. The detail sheet shows all
    /// of it; the banner shows the last line as it changes.
    private(set) var log: [LogLine] = []

    struct LogLine: Identifiable, Equatable {
        let id = UUID()
        let at: Date
        let text: String
    }

    func note(_ text: String) {
        log.append(LogLine(at: .now, text: text))
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }

    enum Stage: Equatable {
        case idle, downloading, cutting, uploading, writingFeed

        static let ordered: [Stage] = [.downloading, .cutting, .uploading, .writingFeed]

        var label: String {
            switch self {
            case .idle:        return ""
            // Its own step, named for what it is. Fetching the original audio
            // used to happen silently under "Removing ads from audio", which on
            // a slow connection sat there for a minute and read as the app
            // running ad detection again on an episode that was already done.
            case .downloading: return "Fetching the original audio"
            // Reported from the phone as "publish is finding the ads again,
            // starting at step 2 of 4". It is not — nothing in publishing
            // runs detection — but "Removing ads from audio" reads exactly
            // like it. This is the step that writes a new audio file with the
            // already-found ads taken out, which Apple Podcasts needs because
            // it cannot skip anything itself.
            case .cutting:     return "Writing the ad-free audio file"
            case .uploading:   return "Uploading to Cloudflare"
            case .writingFeed: return "Updating your feed"
            }
        }
        var weight: Double {
            switch self {
            case .idle:        return 0
            case .downloading: return 0.15
            case .cutting:     return 0.40
            case .uploading:   return 0.38
            case .writingFeed: return 0.07
            }
        }
        var number: Int { (Stage.ordered.firstIndex(of: self) ?? 0) + 1 }
        static var count: Int { ordered.count }
    }

    var overallFraction: Double {
        guard stage != .idle else { return 0 }
        let total = plan.reduce(0) { $0 + $1.weight }
        let done = plan.prefix(while: { $0 != stage }).reduce(0) { $0 + $1.weight }
        return min(1, (done + stage.weight * stageFraction) / max(0.001, total))
    }

    var etaSeconds: Double? {
        guard let startedAt, isPublishing else { return nil }
        let fraction = overallFraction
        guard fraction > 0.05 else { return nil }
        let elapsed = Date().timeIntervalSince(startedAt)
        return elapsed / fraction * (1 - fraction)
    }


    struct PublishResult {
        let feedURL: URL
        /// Newly cut and uploaded by this run.
        let episodesPublished: Int
        /// Already up and unchanged, so left alone.
        let episodesAlreadyUp: Int
        /// Everything the feed now lists, including earlier runs.
        let episodesInFeed: Int
        let bytesUploaded: Int
    }

    struct PublishAllSummary: Sendable {
        var requested = 0
        var completed = 0
        var failed = 0
        var cancelled = 0
        var pending = 0
        var error: String?

        var dialogue: String {
            if let error { return "Publishing needs attention. " + error }
            guard requested > 0 else { return "No processed episodes were available to publish." }
            var parts: [String] = []
            if completed > 0 { parts.append("\(completed) episode\(completed == 1 ? " is" : "s are") ready in your feeds.") }
            if failed > 0 { parts.append("\(failed) couldn't publish. Open Activity to see why and retry.") }
            if cancelled > 0 { parts.append("\(cancelled) \(cancelled == 1 ? "was" : "were") cancelled.") }
            if pending > 0 { parts.append("\(pending) \(pending == 1 ? "is" : "are") saved to continue when you open PodSkipper.") }
            return parts.joined(separator: " ")
        }
    }

    enum PublishError: LocalizedError {
        case noCredentials
        case nothingToPublish
        case alreadyPublishing
        case downloadFailed
        case cutsChanged

        var errorDescription: String? {
            switch self {
            case .noCredentials:     return "Add your R2 credentials in Settings first."
            case .nothingToPublish:  return "No processed episodes are ready to publish."
            case .alreadyPublishing: return "Another feed update is in progress. Try again when it finishes."
            case .downloadFailed: return "The original audio could not be downloaded. Publishing is saved for retry."
            case .cutsChanged: return "The episode's corrections changed during publishing. Publish it again to use the latest cuts."
            }
        }
    }

    private var context: ModelContext?
    private var pipeline: ProcessingPipeline = .shared
    @ObservationIgnored private let operations: Operations?
    @ObservationIgnored private var runID: UUID?

    /// Test seam for disposable data. Production continues using the current
    /// Keychain credentials, audio cutter and public R2 upload policy.
    struct Operations {
        var workingDirectory: URL
        var credentials: @MainActor () -> R2Uploader.Credentials
        var download: @MainActor (Episode) async throws -> URL
        var cut: @MainActor (URL, [ClosedRange<Double>], URL) async throws -> AudioCutter.Result
        var uploadFile: @MainActor (URL, String) async throws -> URL
        var uploadFeed: @MainActor (Data, String) async throws -> URL
    }

    init(operations: Operations? = nil) { self.operations = operations }

    /// `pipeline` defaults to nil rather than `.shared`. A default argument is
    /// evaluated in a nonisolated context, so referencing a main-actor static
    /// there is a warning today and an error under Swift 6.
    func configure(context: ModelContext, pipeline: ProcessingPipeline? = nil) {
        self.context = context
        self.pipeline = pipeline ?? .shared
    }

    // MARK: - Publish one show

    /// Cut, upload and re-publish episodes of a show.
    /// - Parameter only: when supplied, publish just these episodes. Otherwise
    ///   every processed episode of the show, newest first.
    @discardableResult
    func publish(_ podcast: Podcast,
                 only selection: [Episode]? = nil,
                 episodeLimit: Int = 20) async throws -> PublishResult {
        try Task.checkCancellation()
        guard !isPublishing else { throw PublishError.alreadyPublishing }
        guard let context else { throw PublishError.noCredentials }
        guard let creds = operations?.credentials() ?? R2Credentials.load() else { throw PublishError.noCredentials }
        let uploader = R2Uploader(credentials: creds)
        let slug = podcast.slug

        let pool = selection ?? Self.readyEpisodes(of: podcast, in: context, limit: episodeLimit * 2)
        var seen = Set<String>()
        let candidates = Array(pool.filter { $0.processingState == .ready && seen.insert($0.guid).inserted }.prefix(episodeLimit))

        guard !candidates.isEmpty else { throw PublishError.nothingToPublish }

        isPublishing = true
        let token = UUID(); runID = token
        startedAt = Date()
        if operations == nil { BackgroundWork.shared.workStarted() }
        defer {
            if runID == token { runID = nil }
            isPublishing = false
            stage = .idle
            stageFraction = 0
            currentEpisodeTitle = nil
            currentEpisodeGUID = nil
            itemsRemaining = 0
            startedAt = nil
        }

        var bytes = 0
        var published: [PublishedEpisode] = []
        var alreadyUp = 0
        var uploaded = 0

        for (index, episode) in candidates.enumerated() {
            try Task.checkCancellation()
            let audioVersion = episode.adSegmentsFingerprint
            currentEpisodeTitle = episode.title
            currentEpisodeGUID = episode.guid
            itemsRemaining = candidates.count - index - 1

            plan = episode.isDownloaded ? [.cutting, .uploading, .writingFeed] : Stage.ordered

            // Already uploaded and unchanged? Reuse it.
            if let existing = episode.publishedURL,
               let existingURL = URL(string: existing),
               episode.publishedAdVersion == audioVersion {
                published.append(PublishedEpisode(episode: episode,
                                                  url: existingURL,
                                                  byteCount: episode.publishedByteCount,
                                                  duration: episode.publishedDuration))
                alreadyUp += 1
                note("“\(episode.title)” is already up and unchanged — left alone.")
                continue
            }

            // Fetched if it is not here, rather than skipped.
            //
            // This was a bare `continue`, so publishing an episode whose audio
            // had been deleted to save space reported "Published 1 episode" and
            // published nothing. Detection is not re-run: the episode stays
            // `.ready` and its transcript and segments are untouched.
            if !episode.isDownloaded {
                stage = .downloading
                stageFraction = 0
                note("Fetching the original audio for “\(episode.title)”.")
            }
            let localURL: URL
            if let operations { localURL = try await operations.download(episode) }
            else {
                if episode.analysableFileURL == nil {
                    if episode.isVideo { _ = await DownloadManager.fetchAudio(for: episode) }
                    else { await pipeline.ensureDownloaded(episode) }
                }
                try Task.checkCancellation()
                guard let url = episode.analysableFileURL, FileManager.default.fileExists(atPath: url.path) else {
                    throw PublishError.downloadFailed
                }
                localURL = url
            }
            try Task.checkCancellation()

            // 1. Cut the ads out for real.
            stage = .cutting
            stageFraction = 0
            let ranges = episode.skipRanges
            let removing = ranges.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
            note("Writing “\(episode.title)” without its \(ranges.count) cut\(ranges.count == 1 ? "" : "s") (\(formatMinutes(removing))). No ad search — using the ones already found.")
            let cutURL = (operations?.workingDirectory ?? FileStore.episodesDirectory)
                .appendingPathComponent("cut-\(episode.guid.stableHash)-\(audioVersion).m4a")
            defer { try? FileManager.default.removeItem(at: cutURL) }
            // Throttled, as processing is: these callbacks fire per chunk,
            // many times a second, and each one woke the main thread.
            let cutThrottle = ProgressThrottle { [weak self] p in
                guard let self, self.runID == token, self.stage == .cutting else { return }
                self.stageFraction = p
            }
            let cut: AudioCutter.Result
            if let operations { cut = try await operations.cut(localURL, ranges, cutURL) }
            else {
                let lease = try await HeavyWorkCoordinator.shared.acquire(owner: "publish:\(episode.guid)", priority: .user)
                defer { HeavyWorkCoordinator.shared.release(lease) }
                cut = try await AudioCutter.cut(source: localURL, removing: ranges,
                                               to: cutURL) { cutThrottle.report($0) }
            }
            try Task.checkCancellation()
            guard episode.adSegmentsFingerprint == audioVersion else { throw PublishError.cutsChanged }

            // 2. Upload.
            stage = .cutting
            stageFraction = 1
            stage = .uploading
            stageFraction = 0
            note("Uploading \(ByteCountFormatter.string(fromByteCount: Int64(cut.byteCount), countStyle: .file)) to Cloudflare.")
            // New corrections cannot replace audio an existing feed still
            // references. A retry uses the same content identity and key.
            let key = "audio/\(slug)/\(episode.guid.stableHash)-\(audioVersion).m4a"
            let uploadThrottle = ProgressThrottle { [weak self] p in
                guard let self, self.runID == token, self.stage == .uploading else { return }
                self.stageFraction = p
            }
            let remoteURL: URL
            if let operations { remoteURL = try await operations.uploadFile(cutURL, key) }
            else {
                remoteURL = try await uploader.upload(fileURL: cutURL, key: key,
                                                      contentType: "audio/mp4") { uploadThrottle.report($0) }
            }
            try Task.checkCancellation()
            guard episode.adSegmentsFingerprint == audioVersion else { throw PublishError.cutsChanged }

            // 3. Record it, and delete the local cut copy — R2 has it now.
            episode.publishedURL = remoteURL.absoluteString
            episode.publishedByteCount = cut.byteCount
            episode.publishedDuration = cut.duration
            episode.publishedAdVersion = audioVersion
            stage = .uploading
            stageFraction = 1
            try context.save()
            try? FileManager.default.removeItem(at: cutURL)

            bytes += cut.byteCount
            uploaded += 1
            published.append(PublishedEpisode(episode: episode,
                                              url: remoteURL,
                                              byteCount: cut.byteCount,
                                              duration: cut.duration))
        }

        // 4. Rewrite and upload the feed.
        if !plan.contains(.writingFeed) { plan.append(.writingFeed) }
        stage = .writingFeed
        stageFraction = 0
        try Task.checkCancellation()
        // Every episode that is up, not only this run's.
        //
        // The feed was written from `published` alone — the episodes this run
        // happened to handle. So publishing one newly processed episode from a
        // selection replaced the whole feed with a feed of one, and every
        // episode published before it disappeared from Apple Podcasts on its
        // next refresh while its audio sat on R2 with nothing pointing at it.
        let handled = Set(published.map { $0.episode.guid })
        let earlier = try Self.inFeed(podcast, in: context).compactMap { episode -> PublishedEpisode? in
            guard !handled.contains(episode.guid),
                  let string = episode.publishedURL,
                  let url = URL(string: string) else { return nil }
            return PublishedEpisode(episode: episode, url: url,
                                    byteCount: episode.publishedByteCount,
                                    duration: episode.publishedDuration)
        }
        var feedGUIDs = Set<String>()
        let everything = (published + earlier).filter { feedGUIDs.insert($0.episode.guid).inserted }
            .sorted { $0.episode.publishedAt > $1.episode.publishedAt }
        let xml = Self.buildRSS(podcast: podcast, episodes: everything, baseURL: creds.publicBaseURL)
        let feedKey = "feeds/\(slug).xml"
        let feedURL: URL
        if let operations { feedURL = try await operations.uploadFeed(Data(xml.utf8), feedKey) }
        else {
            feedURL = try await uploader.upload(data: Data(xml.utf8), key: feedKey,
                                                contentType: "application/rss+xml; charset=utf-8")
        }
        try Task.checkCancellation()

        podcast.publishedFeedURL = feedURL.absoluteString
        podcast.lastPublished = .now
        try context.save()
        note("Feed for \(podcast.title) updated — it lists \(everything.count) episode\(everything.count == 1 ? "" : "s").")

        return PublishResult(feedURL: feedURL,
                             episodesPublished: uploaded,
                             episodesAlreadyUp: alreadyUp,
                             episodesInFeed: everything.count,
                             bytesUploaded: bytes)
    }

    /// The newest processed episodes of a show, asked of the store rather
    /// than by loading and sorting its whole catalogue.
    static func readyEpisodes(of podcast: Podcast, in context: ModelContext, limit: Int) -> [Episode] {
        let feedURL = podcast.feedURL
        var descriptor = FetchDescriptor<Episode>(
            predicate: #Predicate { $0.podcast?.feedURL == feedURL },
            sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
        descriptor.fetchLimit = 400
        return Array(((try? context.fetch(descriptor)) ?? [])
            .filter { $0.processingState == .ready }.prefix(limit))
    }

    /// A show's episodes that are in its ad-free feed. Throws when the library can't be read (Pass 93): the feed is written
    /// whole from this list, so "none" would take every episode out of Apple Podcasts.
    static func inFeed(_ podcast: Podcast, in context: ModelContext) throws -> [Episode] {
        let feedURL = podcast.feedURL
        let descriptor = FetchDescriptor<Episode>(
            predicate: #Predicate { $0.podcast?.feedURL == feedURL && $0.publishedURL != nil })
        return try context.fetch(descriptor)
    }

    /// Take episodes out of a show's ad-free feed and rewrite the feed.
    ///
    /// The cut audio stays in storage — deleting it is not needed for the
    /// episode to disappear from Apple Podcasts, and it means putting one back
    /// is instant.
    func removeFromFeed(_ episodes: [Episode], of podcast: Podcast) async throws {
        try Task.checkCancellation()
        guard !isPublishing else { throw PublishError.alreadyPublishing }
        guard let context else { throw PublishError.noCredentials }
        guard let creds = operations?.credentials() ?? R2Credentials.load() else { throw PublishError.noCredentials }
        isPublishing = true
        defer { isPublishing = false; stage = .idle; stageFraction = 0 }
        let removed = Set(episodes.map(\.guid))
        let remaining = try Self.inFeed(podcast, in: context).compactMap { episode -> PublishedEpisode? in
            guard !removed.contains(episode.guid), let string = episode.publishedURL,
                  let url = URL(string: string) else { return nil }
            return PublishedEpisode(episode: episode, url: url,
                                    byteCount: episode.publishedByteCount,
                                    duration: episode.publishedDuration)
        }.sorted { $0.episode.publishedAt > $1.episode.publishedAt }
        let xml = Self.buildRSS(podcast: podcast, episodes: remaining, baseURL: creds.publicBaseURL)
        let uploader = R2Uploader(credentials: creds)
        stage = .writingFeed; stageFraction = 0
        if let operations {
            _ = try await operations.uploadFeed(Data(xml.utf8), "feeds/\(podcast.slug).xml")
        } else {
            _ = try await uploader.upload(data: Data(xml.utf8), key: "feeds/\(podcast.slug).xml",
                                          contentType: "application/rss+xml; charset=utf-8")
        }
        try Task.checkCancellation()
        // A failed upload leaves the local subscription exactly as it was.
        for episode in episodes { episode.publishedURL = nil }
        podcast.lastPublished = .now
        try context.save()
        note("Took \(episodes.count) episode\(episodes.count == 1 ? "" : "s") out of the \(podcast.title) feed — it now lists \(remaining.count).")
        if operations == nil { LibraryIndexStatus.shared.refreshCounts() }
    }

    /// Process anything outstanding, then publish every show that has a feed.
    func processAndPublishAll() async -> PublishAllSummary {
        await pipeline.processPending(limit: 10, origin: .user)
        guard !Task.isCancelled else {
            return .init(error: "Processing was interrupted. Open Activity to check or resume the remaining work.")
        }
        guard let context else { return .init(error: "The library could not be opened.") }
        let descriptor = FetchDescriptor<Podcast>()
        guard let podcasts = try? context.fetch(descriptor) else { return .init(error: "The shows could not be read from the library.") }
        let queue = PublishQueue.shared
        queue.configure(context: context)
        var requested = Set<String>()
        for podcast in podcasts {
            let episodes = Self.readyEpisodes(of: podcast, in: context, limit: 20)
            requested.formUnion(episodes.map(\.guid))
            queue.enqueue(episodes)
        }
        await queue.waitForCompletion(of: requested)
        return queue.completionSummary(for: requested)
    }

    // MARK: - RSS

    struct PublishedEpisode {
        let episode: Episode
        let url: URL
        let byteCount: Int
        let duration: Double
    }

    static func buildRSS(podcast: Podcast,
                         episodes: [PublishedEpisode],
                         baseURL: String) -> String {
        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0"
             xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"
             xmlns:content="http://purl.org/rss/1.0/modules/content/">
        <channel>
          <title>\(podcast.title.xmlEscaped) (ad-free)</title>
          <link>\(baseURL.xmlEscaped)</link>
          <description>\(podcast.summary.xmlEscaped)</description>
          <language>en-us</language>
          <itunes:author>\(podcast.author.xmlEscaped)</itunes:author>
          <itunes:explicit>false</itunes:explicit>
          <itunes:block>Yes</itunes:block>

        """
        // itunes:block keeps this private feed out of Apple's directory if it
        // ever gets crawled. It's your copy, not a republication.

        if let art = podcast.artworkURL {
            xml += "  <itunes:image href=\"\(art.xmlEscaped)\"/>\n"
        }

        for item in episodes {
            let e = item.episode
            let removed = e.adSegments.reduce(0) { $0 + $1.duration }
            xml += """
              <item>
                <title>\(e.title.xmlEscaped)</title>
                <guid isPermaLink="false">podskipper-\(e.guid.stableHash)</guid>
                <pubDate>\(Self.rfc822.string(from: e.publishedAt))</pubDate>
                <description>\(e.episodeDescription.xmlEscaped)</description>
                <itunes:duration>\(item.duration.wholeSeconds)</itunes:duration>
                <itunes:summary>\(e.episodeDescription.xmlEscaped)</itunes:summary>
                <enclosure url="\(item.url.absoluteString.xmlEscaped)" length="\(item.byteCount)" type="audio/mp4"/>
                <itunes:subtitle>\(Int(removed / 60)) min of ads removed</itunes:subtitle>
              </item>

            """
        }

        xml += "</channel>\n</rss>\n"
        return xml
    }

    private static let rfc822: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f
    }()
}

// MARK: - Supporting bits

extension Podcast {
    /// Stable, URL-safe identifier used for R2 keys and the feed filename.
    var slug: String {
        // Existing subscriptions keep their exact object key after a show is
        // renamed or its upstream RSS URL redirects. New shows use a title-
        // independent key. Do not turn a title edit into a second private feed.
        if let publishedFeedURL, let url = URL(string: publishedFeedURL),
           url.pathComponents.count >= 3,
           url.deletingLastPathComponent().lastPathComponent == "feeds",
           url.pathExtension == "xml" {
            return url.deletingPathExtension().lastPathComponent
        }
        return "show-" + feedURL.stableHash
    }
}

extension Episode {
    /// Changes whenever the detected ads change, so republishing only happens
    /// when the audio would actually be different.
    var adSegmentsFingerprint: String {
        // Publishing cuts these exact accepted ranges. Rejected corrections
        // and a changed original must invalidate reuse too. Versioning safely
        // leaves old uploaded audio available while a new version is prepared.
        ("cuts-v2|" + audioURL + "|" + skipRanges.map {
            "\($0.lowerBound)-\($0.upperBound)"
        }.joined(separator: ",")).stableHash
    }
}

extension String {
    /// Deterministic across launches, unlike hashValue.
    var stableHash: String {
        var hash: UInt64 = 5381
        for byte in self.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        return String(hash, radix: 36)
    }

    var xmlEscaped: String {
        replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
