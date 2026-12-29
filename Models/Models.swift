import Foundation
import SwiftData
import Observation

// MARK: - Podcast

@Model
final class Podcast {
    @Attribute(.unique) var feedURL: String
    var title: String
    var author: String
    var summary: String
    var artworkURL: String?
    var category: String = ""
    /// Hosts named in the feed, "role:Name" joined with "|".
    var people: String = ""
    var dateAdded: Date
    var lastRefreshed: Date?
    /// When the whole feed was last merged in by `LibraryIndex`. Nil means the
    /// back catalogue has not been indexed yet.
    var catalogueIndexedAt: Date?
    var publishedFeedURL: String?
    var lastPublished: Date?

    /// The last time this show's episode list was on screen.
    ///
    /// This is what makes "new" mean something. The library used to label every
    /// show with its unplayed count, so following a show with a back catalogue
    /// said "100 new" — technically true and completely useless, since none of
    /// it was new, it was just old and unheard. Counting against the last time
    /// you looked gives the number back its meaning: three episodes have
    /// arrived since you were last here.
    var lastSeenAt: Date?

    /// Which episode filter this show is showing.
    ///
    /// Stored here rather than in the view, because SwiftUI discards a view's
    /// `@State` when it leaves the navigation stack — which is exactly why
    /// choosing "Unplayed" and coming back a minute later silently put you on
    /// "All Episodes" again. It is the show's setting, so it lives on the show.
    var episodeFilter: String = "All Episodes"
    /// Apple's "Hide Played Episodes", per show.
    var hidePlayed: Bool = false
    /// The show's official YouTube channel ID (UC…), for "Watch on YouTube".
    var youtubeChannel: String = ""

    // MARK: - Freshness

    /// What the library row says under the title. Both halves come from the
    /// background count (see `LibraryIndex`) — worked out here, each tile
    /// walked its show's every episode three times per redraw.
    ///
    /// Apple leads with the date and treats the count as a suffix, which is the
    /// right way round: the date is always meaningful, the count often is not.
    /// The separator is the one Apple uses in this exact position — a middle
    /// dot with three-per-em spaces around it, not a plain space, which reads
    /// noticeably tighter at small sizes.
    @MainActor
    var freshnessLine: String {
        guard let updated = lastUpdatedAt else { return "No episodes yet" }
        let when = RelativeDate.short(updated)
        let count = newCount
        guard count > 0 else { return when }
        return "\(when)\u{2004}·\u{2004}\(count) new"
    }

    /// Record that the list has been seen. Called when a show page appears.
    func markSeen() { lastSeenAt = .now }

    // Per-show settings, all optional overrides of the global default
    var autoSkipEnabled: Bool?
    /// Pass 76 (his request): leave this show alone — nothing found in it is
    /// skipped automatically, of any kind, and its episodes aren't searched
    /// for ads in the background (Find Ads by hand still works). Optional so
    /// the store migrates by itself and older records read as nil; read it
    /// through `isExcludedFromAdSkipping`, which turns nil into what an
    /// older build's "Ads: Off" meant.
    var excludedFromAdSkipping: Bool?
    var playbackSpeedOverride: Double?
    var skipIntroSeconds: Double = 0
    var skipOutroSeconds: Double = 0
    var autoDownloadNew: Bool = false
    /// Automatic download rule for this show. nil follows the app default.
    /// Stored as raw strings so adding a choice later is not a migration.
    var autoDownloadModeRaw: String?
    var autoDownloadLimitRaw: String?
    /// Find ads in what was downloaded, straight away. nil follows the default.
    var autoDownloadFindAds: Bool?
    /// Skip anything shorter than this many minutes — trailers, bonus clips.
    var autoDownloadMinMinutes: Int = 0
    /// Skip titles containing any of these, comma-separated.
    var autoDownloadExcludeWords: String = ""
    /// When "Only New" was switched on, so it means new from then.
    var autoDownloadSince: Date?
    var autoQueueNew: Bool = true
    var notifyOnNewEpisodes: Bool = false
    /// 0 normal, 1 high, -1 low. Drives ordering in the library and the queue.
    var priority: Int = 0
    var isArchived: Bool = false
    var newestFirst: Bool = true
    /// nil means "use the global default". Apple Podcasts calls this
    /// "Remove Played Downloads" and keeps it per show.
    var removePlayedDownloads: Bool?
    /// Publish each episode to this show's ad-free feed as soon as its ads
    /// have been found.
    var autoPublish: Bool = false

    // Per-show audio. Every one of these is optional: nil means "use whatever
    // the app default is", which is the Default / Custom split Apple Podcasts
    // uses for its own per-show playback settings.
    /// Superseded by `customSoundData`: the only per-show sound control there
    /// used to be. Still honoured for a show without its own sound, and
    /// cleared when the show is given one (see `Podcast.customSound`).
    var voiceBoostOverride: Bool?
    /// This show's own preset and repairs, a JSON `SoundState`. nil uses the
    /// app default. Data rather than a struct so the shape can grow without
    /// a store migration.
    var customSoundData: Data?
    /// Pass 58 (his request): when this show's own sound plays — nil or
    /// "on" always, "off" never (kept, the default plays), "outputs" only on
    /// the speakers and headphones in `ownSoundOutputsRaw`. Raw strings, so a
    /// new choice is not a store migration. See `Podcast.ownSoundUse`.
    var ownSoundUseRaw: String?
    /// JSON `[SoundOutput]`: where this show's own sound plays when
    /// `ownSoundUseRaw` is "outputs".
    var ownSoundOutputsRaw: String?
    /// Carry on to the next episode when one of this show's ends. nil follows
    /// the app's "Play next automatically".
    var continuousPlaybackOverride: Bool?
    /// Open this show's episodes in video when they have it. nil follows
    /// the app's "Always Start in Video".
    var startInVideoOverride: Bool?
    var smartSpeedOverride: Bool?
    var volumeNormalizationOverride: Bool?
    /// Trim silences more or less aggressively for this show than the default.
    var smartSpeedAmountOverride: Double?
    /// Detect and skip the recurring intro and outro using the transcript,
    /// rather than the fixed second counts above. nil follows the default.
    ///
    /// Superseded by the two separate switches below, and kept because it is
    /// what existing shows have stored. It is still consulted, after them.
    var skipIntroOutroOverride: Bool?
    /// The cold open alone. nil follows the combined switch, then the default.
    var skipIntroOverride: Bool?
    /// The closing alone.
    var skipOutroOverride: Bool?
    /// The show selling its own Patreon, merch or tour. Some people want
    /// their favourite show's tour dates and want the mattress ad gone, so
    /// this is a separate switch from `autoSkipEnabled`.
    var skipSelfPromoOverride: Bool?
    /// Plugs for other podcasts.
    var skipCrossPromoOverride: Bool?

    /// Brands this show has read ads for before.
    ///
    /// A show reads the same handful of sponsors for months. Recognising one
    /// is far more reliable than working it out from the words again every
    /// week, so each episode's findings are folded back in here and handed to
    /// the detector next time.
    var knownSponsors: [String] = []

    /// What the listener has told us we got wrong — or right — on this show.
    ///
    /// The thumbs on the "what was skipped" page used to be close to
    /// decoration: a thumbs-down set `userVerdict` on one segment, which
    /// stopped that one segment being skipped in that one episode, and nothing
    /// carried into next week. This is where a correction is kept so it can be
    /// handed to the detector the next time this show is processed, exactly the
    /// way `knownSponsors` already is — and that mechanism demonstrably works,
    /// which is the argument for reusing it rather than inventing something.
    ///
    /// Optional `Data` rather than an array of a model type, so an older store
    /// opens without a migration.
    var correctionData: Data?

    @Relationship(deleteRule: .cascade, inverse: \Episode.podcast)
    var episodes: [Episode] = []

    init(feedURL: String, title: String, author: String = "", summary: String = "",
         artworkURL: String? = nil, category: String = "") {
        self.feedURL = feedURL
        self.title = title
        self.author = author
        self.summary = summary
        self.artworkURL = artworkURL
        self.category = category
        self.dateAdded = .now
    }

    var sortedEpisodes: [Episode] {
        newestFirst
            ? episodes.sorted { $0.publishedAt > $1.publishedAt }
            : episodes.sorted { $0.publishedAt < $1.publishedAt }
    }


    var priorityLabel: String {
        switch priority {
        case 1:  return "High"
        case -1: return "Low"
        default: return "Normal"
        }
    }

    /// What the listener has corrected on this show, newest last.
    var corrections: [DetectionCorrection] {
        guard let correctionData,
              let decoded = try? JSONDecoder().decode([DetectionCorrection].self,
                                                      from: correctionData)
        else { return [] }
        return decoded
    }

    /// Records one correction, replacing any earlier one about the same words.
    ///
    /// Capped at twenty-four. These are going into a prompt, and a prompt that
    /// grows without limit eventually crowds out the passage being judged —
    /// which would make the feedback actively harmful rather than merely
    /// useless. The newest survive.
    func recordCorrection(_ correction: DetectionCorrection) {
        guard !correction.excerpt.isEmpty else { return }
        var all = corrections.filter { $0.excerpt != correction.excerpt }
        all.append(correction)
        // Passages and edge lessons are capped separately, so a run of
        // handle drags can't push out the show's worked examples.
        let passages = all.filter { $0.boundary == nil }.suffix(24)
        let edges = all.filter { $0.boundary != nil }.suffix(16)
        all = (Array(passages) + Array(edges)).sorted { $0.addedAt < $1.addedAt }
        correctionData = KeptData.encode(all, else: correctionData, what: "A show's corrections")
    }

    func forgetCorrection(excerpt: String) {
        let key = DetectionCorrection.normalise(excerpt)
        let all = corrections.filter { $0.excerpt != key }
        correctionData = all.isEmpty ? nil : KeptData.encode(all, else: correctionData, what: "A show's corrections")
    }
}

// Kept out of the `@Model` body deliberately: the macro rewrites everything it
// finds in the class itself, and these carry attributes it has no reason to
// see. An extension is invisible to it.
extension Podcast {

    /// Pass 76: Exclude from Automatic Ad-Skipping, as the show's switch
    /// reads it. Until the switch has been set, a show an older build had at
    /// "Ads: Off" counts as excluded — that was the only way to say "leave
    /// this show's ads in", and it left self-promotion, cross-promotion,
    /// intros and outros still being cut.
    ///
    /// Setting it also writes the old field, so a device still on an older
    /// build at least stops skipping this show's ads: on, `autoSkipEnabled`
    /// becomes Off; off, an Off left over from before goes back to Default.
    var isExcludedFromAdSkipping: Bool {
        get { excludedFromAdSkipping ?? (autoSkipEnabled == false) }
        set {
            excludedFromAdSkipping = newValue
            if newValue { autoSkipEnabled = false } else if autoSkipEnabled == false { autoSkipEnabled = nil }
        }
    }

    /// These three walk the whole episode relationship, and they are read from
    /// inside list rows that SwiftUI re-evaluates constantly. `CountsCache`
    /// memoises them for a fraction of a second and is invalidated by every
    /// mutation site, so the badges stay correct without the repeated walk.
    @MainActor
    var unplayedCount: Int { CountsCache.counts(for: self).unplayed }

    @MainActor
    var readyCount: Int { CountsCache.counts(for: self).ready }

    @MainActor
    var publishedCount: Int { CountsCache.counts(for: self).published }

    /// Episodes published since the last time this show was opened.
    @MainActor
    var newSinceLastSeen: Int { CountsCache.counts(for: self).newSinceSeen }

    /// Apple-style New episodes: arrived after following, not heard yet.
    @MainActor
    var newCount: Int { CountsCache.counts(for: self).newSinceLatestListened }

    /// When the feed last had something new in it.
    @MainActor
    var lastUpdatedAt: Date? { CountsCache.counts(for: self).newest }

    /// Episode order, named the way Apple Podcasts names it rather than as a
    /// bare "Newest First" switch.
    var episodeOrder: EpisodeOrder {
        get { newestFirst ? .newestToOldest : .oldestToNewest }
        set { newestFirst = (newValue == .newestToOldest) }
    }

    /// Resolve a per-show override against the app default.
    func resolved(_ override: Bool?, default fallback: Bool) -> Bool {
        override ?? fallback
    }

    /// The show description with its HTML removed.
    ///
    /// Feeds put markup in `<description>`, so the show page was rendering a
    /// literal `<p>` in front of every summary. Episodes already had this via
    /// `plainDescription`; shows never did.
    var plainSummary: String {
        if let cached = DerivedCache.summaries[feedURL] { return cached }
        let result = HTMLText.strip(summary)
        DerivedCache.summaries[feedURL] = result
        return result
    }
}

// MARK: - Episode

@Model
final class Episode {
    @Attribute(.unique) var guid: String
    var title: String
    var episodeDescription: String
    var audioURL: String
    var publishedAt: Date
    var duration: Double
    var artworkURL: String?
    var seasonNumber: Int = 0
    var episodeNumber: Int = 0
    /// The enclosure's MIME type. Empty for everything that existed before
    /// video was supported, which is correct: they are all audio.
    var mediaType: String = ""
    /// A separate video version of this episode, when the feed offers one
    /// (`podcast:alternateEnclosure`). Nil for most feeds: the video Apple
    /// Podcasts shows for big shows is delivered to Apple privately and is
    /// not in the public feed any app can read.
    var videoURL: String?
    /// A picture found somewhere other than the feed (see
    /// `VideoSourceResolver`): today, a host's own open HLS stream that
    /// Apple's public episode page links to. Used only when the feed has none.
    var publicVideoURL: String?
    /// Which source the picture comes from: "rssHLS", "rssFile", "publicHLS",
    /// "youtube", or empty when nothing has been looked for.
    var videoSourceRaw: String = ""
    /// The matching upload on the show's YouTube channel, when one was found.
    var youtubeVideoID: String?
    /// When the resolver last looked, so it doesn't ask again every play.
    var videoResolvedAt: Date?
    /// The episode's length without ads stitched in at download time, from
    /// Apple's catalog (`AppleCatalog`). Zero when unknown.
    var cleanDuration: Double = 0
    /// Added from Apple's catalog because the feed no longer lists it.
    var fromAppleCatalog: Bool = false
    /// People named on the episode, "role:Name" joined with "|".
    var people: String = ""
    /// The feed's `itunes:explicit`, for the episode or, failing that, the show.
    var isExplicit: Bool = false
    /// `itunes:episodeType`: "full" (or empty), "bonus" or "trailer".
    var episodeType: String = ""

    // Local state
    var localFilename: String?
    /// Set when a video episode's audio has been pulled out into its own
    /// file, because transcription and the silence pass read audio only.
    var extractedAudioFilename: String?
    /// The length of the audio file on the phone, as the player last opened
    /// it. Hosts that stitch ads in per download can send a copy of another
    /// length later; a stream is checked against this before the saved cuts
    /// are used on it (task 07). Zero when never measured.
    var audioFileLength: Double = 0
    var playbackPosition: Double = 0
    /// Pass 47: when `playbackPosition` was last set on purpose — by the
    /// player (pause, seek, each minute of play), by marking played, or by
    /// another device whose change was newer. nil for positions saved before
    /// Pass 47. The freshest of this, the player's crash-safe snapshot
    /// (`PlaybackState`) and iCloud's copy wins (`setPosition`).
    var playbackPositionChangedAt: Date?
    var isPlayed: Bool = false
    /// Arrived in a followed show after it was followed, and not heard yet.
    /// Cleared by playing or marking played and never set again (see
    /// `NewEpisodeRules`). Existing episodes default to false, so nothing in
    /// the current library turns New.
    var isNew: Bool = false
    var isArchived: Bool = false
    var isInQueue: Bool = false
    var queueOrder: Int = 0
    var lastPlayedAt: Date?
    var isStarred: Bool = false
    /// Downloaded by a rule rather than by hand, so the rule may also remove it.
    var wasAutoDownloaded: Bool = false
    /// Seconds of the episode actually listened to, for stats.
    var secondsListened: Double = 0
    /// Quick per-episode override for intro and outro skipping, set from the
    /// player. nil falls through to the show, then to the app default.
    var skipIntroOutroOverride: Bool?
    /// Per-episode override for the cold open alone.
    var skipIntroOverride: Bool?
    /// Per-episode override for the closing alone.
    var skipOutroOverride: Bool?

    // Processing
    var processingState: ProcessingState = ProcessingState.notStarted
    /// The words alone, only while the transcript isn't in a file (Pass 98): SQLite writes a whole row again for any change
    /// to it, and with some 80 KB of text in the row each saved position wrote 123 KB, and 4 KB without it.
    var transcriptText: String?
    /// Timed transcript, JSON-encoded. Before pass 20 it lived here, in the
    /// episode's own row — several megabytes with word times — so every list
    /// that showed a processed episode loaded all of it, on the main thread,
    /// just to draw a time left. Now it lives in a file (`TranscriptStore`)
    /// and this is nil once moved.
    var transcriptData: Data?
    /// The transcript is in `TranscriptStore`'s file for this episode.
    var transcriptOnDisk: Bool = false

    /// Whether there is a transcript, without loading it.
    var hasTranscript: Bool { transcriptOnDisk || transcriptData != nil }

    /// The encoded transcript, wherever it is kept.
    func transcriptBlob() -> Data? {
        transcriptOnDisk ? TranscriptStore.read(guid) : transcriptData
    }
    var lastProcessedAt: Date?
    var processingError: String?
    /// Which version of the ad finder made this episode's cuts
    /// (`AdDetector.version`). 0 = before pass 17. When the finder improves,
    /// episodes made by an older one are re-labelled from their stored
    /// transcript in the background — never re-transcribed, and cuts the
    /// listener touched are left alone (D22).
    var detectorVersion: Int = 0
    /// Where the downloaded file has audio the host's ad-free copy doesn't:
    /// ads stitched in at download time, to the frame. JSON of
    /// [InsertedSpan]; nil when never compared.
    var insertedSpansData: Data?
    /// Legacy comparison data remains stored, but is not trusted as exact
    /// alignment until checked by the current comparison policy.
    var insertedSpansPolicyVersion: Int?
    /// Every stretch the ad-free comparison found missing from the clean copy,
    /// pre- and post-rolls included. Used only to keep a host's clean video in
    /// step with the download, never to cut audio: `VideoSync` takes it only
    /// when its total accounts for the difference in length. JSON of
    /// [InsertedSpan]; nil when never compared.
    var videoAlignmentData: Data?
    /// Audio in this episode that also plays in the show's other episodes
    /// or twice in this one (`AdPrints`), kept so a re-label can use it.
    /// JSON of [AdPrints.Produced]; nil when never looked for.
    var producedSpansData: Data?
    /// The reader's own cuts, saved on every job even when the on-device
    /// model's replaced them, so both answers can be compared (task 05).
    /// JSON of [ModelFinder.StoredCut]; nil before task 05.
    var readerSegmentsData: Data?
    /// Pass 31: what he changed and how right the detector was about it
    /// (`[CorrectionDelta]` JSON, newest last; see `CorrectionLedger`).
    var correctionLogData: Data?
    /// Its cuts came from the model's fast read (phone locked, suspicious
    /// stretches only); read in full the next time the app is open.
    var needsFullModelRead: Bool = false
    /// The model couldn't run for this episode, so the reader's cuts stand
    /// for now; re-checked when the app is open unless he keeps them.
    var modelPending: Bool = false
    /// Which version of the model finder made the cuts (`ModelFinder.version`);
    /// 0 = the reader. Separate from `detectorVersion`.
    var modelVersion: Int = 0
    /// Who found this episode's ads, in plain words, for Activity: "Found by
    /// the reader for now: the on-device model isn't downloaded yet".
    var finderNote: String = ""

    /// Silence stretches found during analysis, stored as flattened
    /// [start, end, start, end…]. Smart Speed shortens these at playback.
    var silenceData: Data?
    /// Gain multiplier that brings this episode to a common loudness.
    var normalizationGain: Double = 1.0

    // Publishing
    var publishedURL: String?
    var publishedByteCount: Int = 0
    var publishedDuration: Double = 0
    var publishedAdVersion: String?

    var podcast: Podcast?

    @Relationship(deleteRule: .cascade, inverse: \AdSegment.episode)
    var adSegments: [AdSegment] = []

    @Relationship(deleteRule: .cascade, inverse: \Chapter.episode)
    var chapters: [Chapter] = []

    init(guid: String, title: String, episodeDescription: String, audioURL: String,
         publishedAt: Date, duration: Double, artworkURL: String? = nil) {
        self.guid = guid
        self.title = title
        self.episodeDescription = episodeDescription
        self.audioURL = audioURL
        self.publishedAt = publishedAt
        self.duration = duration
        self.artworkURL = artworkURL
    }

    // MARK: Derived

    /// Every detected segment the user hasn't rejected, regardless of kind.
    ///
    /// Used where the question is "what did we find" — the timeline, the
    /// published feed, the counts. What actually gets jumped during playback
    /// is `skipRanges(settings:)`, which consults the per-kind switches.
    var skipRanges: [ClosedRange<Double>] {
        SkipJoin.joined(adSegments
            .filter { $0.userVerdict != .notAnAd && $0.canApplyAutomatically }
            .map { $0.start...$0.end })
    }

    /// The ranges to jump for this listener, right now.
    ///
    /// Each kind resolves episode → show → app default independently, so
    /// someone can keep their favourite show's tour dates and still lose the
    /// mattress ad in the same episode.
    func skipRanges(settings: AppSettings) -> [ClosedRange<Double>] {
        SkipJoin.joined(adSegments
            .filter { $0.userVerdict != .notAnAd && $0.canApplyAutomatically && skips($0.kind, settings: settings)
                      && !$0.keptByDelivery(settings) }
            .map { $0.start...$0.end })
    }

    /// Decoded once and kept. This used to run a JSON decode on every single
    /// render — including every tick of the playhead — which is most of why
    /// scrolling and playback stuttered.
    var silenceRanges: [ClosedRange<Double>] {
        if let cached = DerivedCache.silence[guid] { return cached }
        guard let silenceData,
              let flat = try? JSONDecoder().decode([Double].self, from: silenceData)
        else {
            DerivedCache.silence[guid] = []
            return []
        }
        let ranges = stride(from: 0, to: flat.count - 1, by: 2)
            .compactMap { flat[$0] < flat[$0 + 1] ? flat[$0]...flat[$0 + 1] : nil }
        DerivedCache.silence[guid] = ranges
        return ranges
    }

    func storeSilence(_ ranges: [ClosedRange<Double>]) {
        let flat = ranges.flatMap { [$0.lowerBound, $0.upperBound] }
        silenceData = try? JSONEncoder().encode(flat)
        DerivedCache.silence[guid] = ranges
    }

    var timedTranscript: [TimedLine] {
        if let cached = DerivedCache.transcript[guid] { return cached }
        guard let blob = transcriptBlob(),
              let lines = try? JSONDecoder().decode([TimedLine].self, from: blob)
        else {
            DerivedCache.rememberTranscript([], for: guid)
            return []
        }
        DerivedCache.rememberTranscript(lines, for: guid)
        return lines
    }

    /// Decodes the transcript off the main thread and caches it, so the first
    /// view to show it doesn't. With word times a two-hour transcript is
    /// several megabytes of JSON, and decoding it where it was first read —
    /// in a view's body — held the screen while it did.
    /// The transcript, decoded off the main thread and cached — for the
    /// ad finder and the re-labelling, which used to decode it on the main
    /// thread as each episode started: a visible hitch per episode, several
    /// in a row after an update (pass 19).
    @MainActor
    func loadTranscript() async -> [TimedLine] {
        if let cached = DerivedCache.transcript[guid] { return cached }
        guard hasTranscript else { return [] }
        let onDisk = transcriptOnDisk, guid = self.guid
        let inline = onDisk ? nil : transcriptData
        let lines = await Task.detached(priority: .utility) {
            guard let data = onDisk ? TranscriptStore.read(guid) : inline else { return [TimedLine]() }
            return (try? JSONDecoder().decode([TimedLine].self, from: data)) ?? []
        }.value
        DerivedCache.rememberTranscript(lines, for: guid)
        return lines
    }

    @MainActor
    func prewarmTranscript() {
        guard DerivedCache.transcript[guid] == nil, hasTranscript else { return }
        let guid = self.guid, onDisk = transcriptOnDisk
        let inline = onDisk ? nil : transcriptData
        Task.detached(priority: .utility) {
            guard let data = onDisk ? TranscriptStore.read(guid) : inline else { return }
            let lines = (try? JSONDecoder().decode([TimedLine].self, from: data)) ?? []
            await MainActor.run {
                if DerivedCache.transcript[guid] == nil { DerivedCache.rememberTranscript(lines, for: guid) }
            }
        }
    }

    /// Ads that were stitched into the audio rather than read by the host —
    /// the ones a video version of the same episode usually doesn't have.
    ///
    /// The exact spans from the ad-free comparison when there are any (they
    /// are known to the frame); otherwise the breaks the detector judged
    /// produced rather than host-read.
    var insertedAdRanges: [(start: Double, end: Double)] {
        let exact = insertedSpans.map { (start: $0.start, end: $0.end) }
        return exact.isEmpty ? videoGapCandidates.first ?? [] : exact
    }

    /// Ways the audio might differ from an ad-free video of the same episode,
    /// best first. `VideoSync` takes the first whose total accounts for the
    /// difference in length. Host reads are included in the last one because
    /// some hosts (Stavvy's World) insert their own reads at download time.
    var videoGapCandidates: [[(start: Double, end: Double)]] {
        let live = adSegments.filter { $0.kind == .ad && $0.userVerdict != .notAnAd && $0.canApplyAutomatically }
        let produced = live.filter { $0.deliveryRaw != "host" }.map { (start: $0.start, end: $0.end) }
        let every = live.map { (start: $0.start, end: $0.end) }
        let exact = insertedSpans.map { (start: $0.start, end: $0.end) }
        let aligned = videoAlignmentSpans.map { (start: $0.start, end: $0.end) }
        let union = Self.merged(exact + produced)
        return [aligned, exact, produced.sorted { $0.start < $1.start }, union, Self.merged(every)].filter { !$0.isEmpty }
    }

    /// `videoAlignmentData`, ordered and checked: inside the file, not
    /// overlapping. Anything malformed gives nothing rather than a guess.
    var videoAlignmentSpans: [InsertedSpan] {
        guard let videoAlignmentData,
              let stored = try? JSONDecoder().decode([InsertedSpan].self, from: videoAlignmentData) else { return [] }
        return Self.validAlignment(stored, duration: audioFileLength > 0 ? audioFileLength : duration)
    }

    static func validAlignment(_ spans: [InsertedSpan], duration: Double) -> [InsertedSpan] {
        let ordered = spans.sorted { $0.start < $1.start }
        var end = 0.0
        for span in ordered {
            guard span.start.isFinite, span.end.isFinite, span.start >= end, span.end > span.start,
                  duration <= 0 || span.end <= duration + 1 else { return [] }
            end = span.end
        }
        return ordered
    }

    private static func merged(_ ranges: [(start: Double, end: Double)]) -> [(start: Double, end: Double)] {
        var out: [(start: Double, end: Double)] = []
        for r in ranges.sorted(by: { $0.start < $1.start }) {
            if let last = out.last, r.start <= last.end + 0.5 {
                out[out.count - 1].end = max(last.end, r.end)
            } else {
                out.append(r)
            }
        }
        return out
    }

    func storeTranscript(_ lines: [TimedLine], encoded: Data? = nil) {
        if let data = encoded ?? (try? JSONEncoder().encode(lines)), TranscriptStore.write(data, guid: guid) {
            transcriptOnDisk = true
            transcriptData = nil
            transcriptText = nil
        } else {
            transcriptData = encoded ?? KeptData.encode(lines, else: transcriptData, what: "A transcript")
        }
        DerivedCache.rememberTranscript(lines, for: guid)
    }

    /// Pass 35 (his 11 Oct "What was skipped" screenshots): how long the
    /// episode really is, for editing. The feed's `duration` can be shorter
    /// than the audio (ads inserted at download make the file longer), and
    /// the editor capped everything at it: a cut past it got a one-second
    /// window, both handles pinned to the right edge and no transcript.
    var editableLength: Double {
        var length = max(duration, audioFileLength)
        if let last = timedTranscript.last { length = max(length, last.end) }
        if let last = adSegments.map(\.end).max() { length = max(length, last) }
        return length
    }

    /// The transcript lines that overlap a stretch of the episode. Lines are
    /// in time order, so this halves to the first candidate rather than
    /// filtering thousands of lines for a stretch of a few seconds.
    func lines(in range: ClosedRange<Double>) -> [TimedLine] {
        let all = timedTranscript
        guard !all.isEmpty else { return [] }
        // First line starting within a minute before the stretch: a line is
        // never longer than that, so nothing overlapping starts earlier.
        let from = range.lowerBound - 60
        var low = 0, high = all.count
        while low < high {
            let mid = (low + high) / 2
            if all[mid].start < from { low = mid + 1 } else { high = mid }
        }
        var out: [TimedLine] = []
        var i = low
        while i < all.count, all[i].start < range.upperBound {
            if all[i].end > range.lowerBound { out.append(all[i]) }
            i += 1
        }
        return out
    }

    /// What was said inside a stretch, as one string. Empty for music or
    /// silence, which is a useful thing to be able to tell.
    /// The picture to play: the feed's own, else one the resolver found.
    var pictureURL: String? { videoURL ?? publicVideoURL }

    /// Whether any video of this episode is known — its own file, a picture
    /// PodSkipper plays, or its upload on the show's YouTube channel. What
    /// the lists' "Video" label goes by.
    var hasKnownVideo: Bool { isVideo || pictureURL != nil || youtubeVideoID != nil }

    /// The words spoken in a stretch, cut at word times when the transcript
    /// has them (pass 13 onward) and at line edges when it doesn't.
    func exactWords(in range: ClosedRange<Double>) -> [String] {
        var out: [String] = []
        for line in lines(in: range) {
            if let words = line.words, !words.isEmpty {
                out += words.filter { $0.end > range.lowerBound && $0.start < range.upperBound }.map(\.text)
            } else {
                out += line.text.split(separator: " ").map(String.init)
            }
        }
        return out
    }

    /// Nearest word edge to `time` within `reach` seconds: a start for a cut's
    /// start, an end for its end. Falls back to line edges.
    func snapToWord(_ time: Double, start: Bool, reach: Double = 0.4) -> Double {
        let lines = lines(in: (time - 3)...(time + 3))
        var edges: [Double] = []
        for line in lines {
            if let words = line.words, !words.isEmpty {
                edges += words.map { start ? $0.start : $0.end }
            } else {
                edges.append(start ? line.start : line.end)
            }
        }
        guard let best = edges.min(by: { abs($0 - time) < abs($1 - time) }), abs(best - time) <= reach else { return time }
        return best
    }

    /// An edge moved by hand, as something the detector learns from.
    ///
    /// The words the listener cut away from an edge were lead-in or lead-out;
    /// the words they pulled in were part of it. Both are filed against the
    /// show as boundary lessons, which the edge questions read next time
    /// (see `SegmentDetector.lessons`). The corrected passage itself is filed
    /// as a confirmed example of its kind, as a thumbs-up would be: fixing a
    /// cut's edges says the cut was real.
    func recordEdit(_ segment: AdSegment, from old: ClosedRange<Double>) {
        guard let show = podcast else { return }
        func file(_ words: [String], _ boundary: String, keepLast: Bool) {
            let picked = keepLast ? Array(words.suffix(12)) : Array(words.prefix(12))
            guard picked.count >= 2 else { return }
            let correction = DetectionCorrection(excerpt: picked.joined(separator: " "), kind: segment.kind,
                                                 boundary: boundary)
            show.recordCorrection(correction)
        }
        // A cut the listener added started somewhere arbitrary; only its
        // finished passage says anything.
        if segment.isAdded {
        } else if segment.start > old.lowerBound + 0.3 {
            file(exactWords(in: old.lowerBound...segment.start), "outsideStart", keepLast: true)
        } else if segment.start < old.lowerBound - 0.3 {
            file(exactWords(in: segment.start...old.lowerBound), "insideStart", keepLast: false)
        }
        if segment.isAdded {
        } else if segment.end < old.upperBound - 0.3 {
            file(exactWords(in: segment.end...old.upperBound), "outsideEnd", keepLast: false)
        } else if segment.end > old.upperBound + 0.3 {
            file(exactWords(in: old.upperBound...segment.end), "insideEnd", keepLast: true)
        }
        let passage = words(in: segment.start...segment.end)
        if passage.count >= 12 {
            let correction = DetectionCorrection(excerpt: passage, kind: segment.kind)
            show.recordCorrection(correction)
            GlobalCorrections.record(correction)
        }
    }

    func words(in range: ClosedRange<Double>) -> String {
        lines(in: range).map(\.text).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The single place a thumbs-up or thumbs-down is applied.
    ///
    /// It does two things, and the second is the one that was missing: it sets
    /// the verdict on this segment — which is what stops it being skipped in
    /// *this* episode — and it files the passage against the *show*, which is
    /// what makes the next episode of the same show come out differently.
    /// Every caller goes through here so the two cannot drift apart.
    func apply(_ verdict: UserVerdict, to segment: AdSegment, reason: NotAdReason? = nil) {
        segment.userVerdict = verdict
        // Pass 79: a reason belongs to a "Not an ad" only.
        segment.notAdReason = verdict == .notAnAd ? reason : nil
        // Pass 31: graded, with what the detector first said kept beside it.
        CorrectionLedger.verdict(verdict, on: segment, in: self)
        // Its sound too, not only its words (pass 19): see `AdPrints.Library`.
        // Pass 79: not when part of it was an ad — its sound would then never
        // be cut by fingerprint again.
        if !(verdict == .notAnAd && reason == .mostlyShow) {
            ProcessingPipeline.learnVerdict(verdict, on: segment, in: self)
        }
        fileVerdict(verdict, on: segment, reason: reason)
    }

    /// Files a verdict's passage against the show and every show.
    private func fileVerdict(_ verdict: UserVerdict, on segment: AdSegment, reason: NotAdReason?) {
        guard let show = podcast else { return }
        let excerpt = words(in: segment.start...segment.end)
        // Nothing was said, so there is nothing to teach anyone with. The
        // verdict still applies to this episode.
        guard excerpt.count >= 12 else { return }
        switch verdict {
        case .notAnAd:
            let correction = DetectionCorrection(excerpt: excerpt, kind: nil, reason: reason)
            show.recordCorrection(correction)
            GlobalCorrections.record(correction)
        case .confirmed:
            let correction = DetectionCorrection(excerpt: excerpt, kind: segment.kind)
            show.recordCorrection(correction)
            GlobalCorrections.record(correction)
        case .unreviewed:
            show.forgetCorrection(excerpt: excerpt)
            GlobalCorrections.forget(excerpt: excerpt)
        }
    }

    /// Pass 79: what a cut he marked "Not an ad" was instead — or nil to
    /// take the reason back. Re-files the rejection with it, so every
    /// detector (and the Reader's learning on this iPhone) reads the reason
    /// from the next episode on. Nothing happens to a cut that isn't
    /// marked "Not an ad".
    func setNotAdReason(_ reason: NotAdReason?, on segment: AdSegment) {
        guard segment.userVerdict == .notAnAd, segment.notAdReason != reason else { return }
        segment.notAdReason = reason
        CorrectionLedger.verdict(.notAnAd, on: segment, in: self)
        fileVerdict(.notAnAd, on: segment, reason: reason)
    }

    var localFileURL: URL? {
        guard let localFilename else { return nil }
        return FileStore.episodesDirectory.appendingPathComponent(localFilename)
    }

    /// Whether the audio is on disk.
    ///
    /// This used to stat the filesystem on every read, and it is read from
    /// inside scrolling rows, filters and counts — hundreds of synchronous
    /// stats per frame. `FileIndex` answers the same question from a set that
    /// is built once and kept in step by whoever writes or deletes a file.
    var isDownloaded: Bool {
        if let extractedAudioFilename, FileIndex.contains(extractedAudioFilename) { return true }
        return localFilename.map(FileIndex.contains) ?? false
    }

    var adSecondsRemoved: Double {
        adSegments.filter { $0.userVerdict != .notAnAd && $0.canApplyAutomatically }.reduce(0) { $0 + $1.duration }
    }

    /// Pass 89: the length the playhead moves through — the audio file's own,
    /// once the player has opened it, else the feed's figure. Feeds state the
    /// show's length, but hosts stitch ads in per download, so the file can
    /// run minutes shorter or longer; measured from the feed, an episode
    /// stopped at the file's end still had "1h 20m left" on Continue Playing.
    var playableLength: Double {
        if audioFileLength > 0 { return audioFileLength }
        return duration > 0 ? duration : publishedDuration
    }

    /// How much of the episode is left, ads already discounted.
    ///
    /// Pass 89: only the ads still AHEAD of the playhead are discounted. It
    /// used to take off every ad in the episode, including the ones already
    /// played past, so an hour-long show with eight minutes of ads read
    /// "0m left" at 52 minutes (his iPad's Continue Playing, 14 Dec).
    var remainingSeconds: Double {
        let total = playableLength
        let at = playbackPosition
        let adsAhead = adSegments.reduce(0.0) { sum, ad in
            guard ad.userVerdict != .notAnAd, ad.canApplyAutomatically else { return sum }
            return sum + max(0, min(ad.end, total) - max(ad.start, at))
        }
        return max(0, total - at - adsAhead)
    }

    /// Pass 89: nothing worth coming back for is left — less than a minute
    /// (a tenth of a short episode) once the ads ahead and the show's trimmed
    /// outro are taken off. Apple keeps finished episodes off Continue
    /// Playing; this is the same for an episode that stopped in its closing
    /// ads or credits (the app closed, another episode started) without the
    /// end ever being reached.
    static func finishedWithin(total: Double) -> Double { min(60, max(10, total * 0.1)) }

    var isEssentiallyFinished: Bool {
        let total = playableLength
        guard !isPlayed, total > 0, playbackPosition > 0 else { return false }
        let outro = max(0, podcast?.skipOutroSeconds ?? 0)
        let limit = Self.finishedWithin(total: total)
        if total - playbackPosition - outro < limit { return true }
        // Only an episode whose ads were found has any to take off; reading
        // `adSegments` of the others would load them for nothing.
        guard processingState == .ready else { return false }
        return remainingSeconds - outro < limit
    }

    /// `remainingSeconds` for a list row.
    ///
    /// The real one reads `adSegments`, a relationship, which makes SwiftData
    /// load every segment of every row that scrolls on screen — on the main
    /// thread — and re-renders the rows whenever segments are written while
    /// ads are being found. Until ads are found there is nothing to subtract,
    /// so the row skips that read.
    var rowRemainingSeconds: Double {
        guard processingState == .ready else {
            let total = playableLength
            return max(0, total - playbackPosition)
        }
        return remainingSeconds
    }

    var progressFraction: Double {
        let total = playableLength
        guard total > 0 else { return 0 }
        return min(1, playbackPosition / total)
    }

    /// Stripping HTML with four regex passes, on every render of every row in
    /// a scrolling list, is exactly as slow as it sounds. Done once now.
    var plainDescription: String {
        if let cached = DerivedCache.notes[guid] { return cached }
        let result = HTMLText.strip(episodeDescription)
        DerivedCache.notes[guid] = result
        return result
    }

    /// True when this episode is a video.
    ///
    /// The feed's declared type decides it, falling back to the file
    /// extension — plenty of feeds omit the type, and a few get it wrong.
    var isVideo: Bool {
        if mediaType.hasPrefix("video") { return true }
        if mediaType.hasPrefix("audio") { return false }
        // The feed's address, not the saved file: a video's saved file is
        // its audio only (video is streamed, never kept).
        let name = audioURL.lowercased()
        // Extension only after stripping any query string, or a URL ending
        // "?format=mp3&x=y.mp4" would read as video.
        let path = name.components(separatedBy: "?").first ?? name
        return ["mp4", "m4v", "mov", "webm"].contains { path.hasSuffix(".\($0)") }
    }

    /// The file the transcriber and the silence pass should read.
    ///
    /// For video that is the extracted audio track, because `AVAudioFile`
    /// cannot open an mp4 at all. For audio it is just the episode.
    var analysableFileURL: URL? {
        if let extractedAudioFilename, FileIndex.contains(extractedAudioFilename) {
            return FileStore.episodesDirectory.appendingPathComponent(extractedAudioFilename)
        }
        guard let localFilename, FileIndex.contains(localFilename) else { return nil }
        return localFileURL
    }

    /// Episode beats show beats app default.
    ///
    /// Three scopes, resolved in one place so the player, the show sheet and
    /// Settings can never disagree about what is actually in effect.
    func skipsIntroOutro(default fallback: Bool) -> Bool {
        if let mine = skipIntroOutroOverride { return mine }
        if let show = podcast, let theirs = show.skipIntroOutroOverride { return theirs }
        return fallback
    }

    /// The cold open, resolved episode → show → app default.
    ///
    /// Split from the outro because they are separate decisions. Plenty of
    /// people want to lose a ninety-second theme and keep the credits, or the
    /// other way round; one switch for both made that impossible. The combined
    /// override still wins where someone set it, so nobody's existing choice
    /// silently changes meaning.
    func skipsIntro(default fallback: Bool) -> Bool {
        if isExcludedFromAdSkipping { return false }
        if let mine = skipIntroOverride { return mine }
        if let show = podcast, let theirs = show.skipIntroOverride { return theirs }
        if let mine = skipIntroOutroOverride { return mine }
        if let show = podcast, let theirs = show.skipIntroOutroOverride { return theirs }
        return fallback
    }

    /// The closing — credits, sign-off, next-week tease.
    func skipsOutro(default fallback: Bool) -> Bool {
        if isExcludedFromAdSkipping { return false }
        if let mine = skipOutroOverride { return mine }
        if let show = podcast, let theirs = show.skipOutroOverride { return theirs }
        if let mine = skipIntroOutroOverride { return mine }
        if let show = podcast, let theirs = show.skipIntroOutroOverride { return theirs }
        return fallback
    }

    /// Pass 76: the show is excluded from automatic ad skipping. Nothing in
    /// it is cut, whatever each kind's own setting says.
    var isExcludedFromAdSkipping: Bool { podcast?.isExcludedFromAdSkipping ?? false }

    func skipsAds(default fallback: Bool) -> Bool {
        if isExcludedFromAdSkipping { return false }
        // Flattened by hand. The show's value is itself optional, so a single
        // ?? against a Bool would infer Bool? and not match the return type.
        let showPreference: Bool? = podcast.flatMap { $0.autoSkipEnabled }
        return showPreference ?? fallback
    }

    func skipsSelfPromotion(default fallback: Bool) -> Bool {
        if isExcludedFromAdSkipping { return false }
        let showPreference: Bool? = podcast.flatMap { $0.skipSelfPromoOverride }
        return showPreference ?? fallback
    }

    func skipsCrossPromotion(default fallback: Bool) -> Bool {
        if isExcludedFromAdSkipping { return false }
        let showPreference: Bool? = podcast.flatMap { $0.skipCrossPromoOverride }
        return showPreference ?? fallback
    }

    /// The single place that decides whether a detected segment gets cut.
    ///
    /// Every kind resolves episode → show → app default through its own
    /// three-scope accessor, so the player, the episode menu, the show sheet
    /// and Settings cannot disagree about what is in effect.
    func skips(_ kind: SegmentKind, settings: AppSettings) -> Bool {
        switch kind {
        case .ad:
            return skipsAds(default: settings.autoSkipEnabled)
        case .selfPromo:
            return skipsSelfPromotion(default: settings.skipSelfPromo)
        case .crossPromo:
            return skipsCrossPromotion(default: settings.skipCrossPromo)
        case .intro:
            return skipsIntro(default: settings.skipIntro)
        case .outro:
            return skipsOutro(default: settings.skipOutro)
        }
    }
}

// MARK: - HTML

/// Turns the markup podcast feeds put in their descriptions into plain text.
///
/// Shared by episodes and shows. Feeds are inconsistent about this: some send
/// clean text, some send a full HTML document, and plenty send a single
/// `<p>…</p>` that used to be printed verbatim.
enum HTMLText {

    static func strip(_ html: String) -> String {
        guard !html.isEmpty else { return "" }
        var text = html

        // Block-level tags become line breaks before everything else is
        // dropped, otherwise paragraphs run together into one wall of text.
        for pattern in ["<br\\s*/?>", "</p\\s*>", "</div\\s*>", "</li\\s*>"] {
            text = text.replacingOccurrences(of: pattern, with: "\n",
                                             options: [.regularExpression, .caseInsensitive])
        }
        text = text.replacingOccurrences(of: "<li\\s*[^>]*>", with: "• ",
                                         options: [.regularExpression, .caseInsensitive])
        // Anything inside a script or style block is not readable content.
        text = text.replacingOccurrences(of: "<(script|style)[^>]*>[\\s\\S]*?</\\1>", with: "",
                                         options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)

        text = decodeEntities(text)

        // Collapse the runs of blank lines the tag removal leaves behind.
        text = text.replacingOccurrences(of: "[ \\t]+\\n", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Pass 37: the notes with their links kept, without WebKit. His 14 Oct
    /// phone was closed by iOS (scene-update watchdog, 30 s) inside
    /// `NSAttributedString`'s HTML import, run on the main thread while the
    /// app was in the background — that import drives a hidden web view and
    /// waits for it. This reads the same markup the way `strip` does, but
    /// keeps each `<a href>` as a link, and can run on any thread.
    static func linked(_ html: String) -> AttributedString {
        guard !html.isEmpty else { return AttributedString() }
        var source = html
        source = source.replacingOccurrences(of: "<(script|style)[^>]*>[\\s\\S]*?</\\1>", with: "",
                                             options: [.regularExpression, .caseInsensitive])
        var pieces: [(text: String, link: URL?)] = []
        var link: URL?
        var index = source.startIndex
        while index < source.endIndex {
            guard let open = source[index...].firstIndex(of: "<") else {
                pieces.append((String(source[index...]), link)); break
            }
            if open > index { pieces.append((String(source[index..<open]), link)) }
            guard let close = source[open...].firstIndex(of: ">") else {
                pieces.append((String(source[open...]), link)); break
            }
            let tag = source[source.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
            let lower = tag.lowercased()
            let closing = lower.hasPrefix("/")
            let name = (closing ? "/" : "") + lower.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }
            switch name {
            case "a":
                link = href(in: String(tag))
            case "/a":
                link = nil
            case "br", "/p", "/div", "/li", "/h1", "/h2", "/h3", "/h4", "/ul", "/ol":
                pieces.append(("\n", nil))
            case "li":
                pieces.append(("• ", nil))
            default:
                break
            }
            index = source.index(after: close)
        }
        var result = AttributedString()
        for piece in pieces {
            var text = decodeEntities(piece.text)
            if piece.text != "\n" {
                // Markup line breaks aren't text line breaks.
                text = text.replacingOccurrences(of: "[ \\t\\r\\n]+", with: " ", options: .regularExpression)
            }
            var part = AttributedString(text)
            if let url = piece.link { part.link = url }
            result += part
        }
        // Tidy the spacing the tags leave, as `strip` does.
        return tidy(result)
    }

    private static func href(in tag: String) -> URL? {
        guard let range = tag.range(of: #"href\s*=\s*("([^"]*)"|'([^']*)'|([^\s>]+))"#,
                                    options: [.regularExpression, .caseInsensitive]) else { return nil }
        var value = String(tag[range])
        value = value.replacingOccurrences(of: #"^href\s*=\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        value = decodeEntities(value).trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto", "tel"].contains(scheme) else { return nil }
        return url
    }

    /// Spacing tidy that keeps link runs: works on characters, never
    /// rebuilds the attributes.
    private static func tidy(_ input: AttributedString) -> AttributedString {
        var text = input
        func remove(where shouldRemove: (AttributedString, AttributedString.Index) -> Bool) {
            var index = text.startIndex
            while index < text.endIndex {
                if shouldRemove(text, index) {
                    text.removeSubrange(index..<text.index(afterCharacter: index))
                } else {
                    index = text.index(afterCharacter: index)
                }
            }
        }
        // A space next to a line break.
        remove { t, i in
            guard t.characters[i] == " " else { return false }
            let next = t.index(afterCharacter: i)
            if next < t.endIndex, t.characters[next] == "\n" { return true }
            if i > t.startIndex, t.characters[t.index(beforeCharacter: i)] == "\n" { return true }
            return false
        }
        // A third line break in a row.
        remove { t, i in
            guard t.characters[i] == "\n", i > t.startIndex else { return false }
            let one = t.index(beforeCharacter: i)
            guard one > t.startIndex, t.characters[one] == "\n" else { return false }
            return t.characters[t.index(beforeCharacter: one)] == "\n"
        }
        while let first = text.characters.first, first.isWhitespace || first.isNewline {
            text.removeSubrange(text.startIndex..<text.index(afterCharacter: text.startIndex))
        }
        while let last = text.characters.last, last.isWhitespace || last.isNewline {
            text.removeSubrange(text.index(beforeCharacter: text.endIndex)..<text.endIndex)
        }
        return text
    }

    private static let namedEntities: [String: String] = [
        "&nbsp;": " ", "&amp;": "&", "&quot;": "\"", "&apos;": "'",
        "&lt;": "<", "&gt;": ">", "&hellip;": "…", "&mdash;": "—",
        "&ndash;": "–", "&rsquo;": "\u{2019}", "&lsquo;": "\u{2018}",
        "&ldquo;": "\u{201C}", "&rdquo;": "\u{201D}", "&bull;": "•",
        "&trade;": "™", "&copy;": "©", "&reg;": "®", "&deg;": "°"
    ]

    static func decodeEntities(_ input: String) -> String {
        var text = input
        for (entity, replacement) in namedEntities {
            text = text.replacingOccurrences(of: entity, with: replacement,
                                             options: .caseInsensitive)
        }
        guard text.contains("&#") else { return text }

        // Numeric entities, decimal and hex: &#8217; and &#x2019;
        var output = ""
        output.reserveCapacity(text.count)
        var remainder = Substring(text)
        while let start = remainder.range(of: "&#") {
            output += remainder[remainder.startIndex..<start.lowerBound]
            let afterMarker = remainder[start.upperBound...]
            guard let semicolon = afterMarker.firstIndex(of: ";") else {
                output += remainder[start.lowerBound...]
                return output
            }
            let digits = afterMarker[afterMarker.startIndex..<semicolon]
            let isHex = digits.first == "x" || digits.first == "X"
            let number = isHex ? digits.dropFirst() : digits
            if let value = UInt32(number, radix: isHex ? 16 : 10),
               let scalar = Unicode.Scalar(value) {
                output.append(Character(scalar))
            } else {
                output += remainder[start.lowerBound...semicolon]
            }
            remainder = afterMarker[afterMarker.index(after: semicolon)...]
        }
        output += remainder
        return output
    }
}

struct TimedLine: Codable, Hashable, Identifiable {
    var text: String
    var start: Double
    var end: Double
    /// Each word's own time, kept so that detecting again on a stored
    /// transcript can still cut mid-line. Nil for transcripts made before
    /// pass 13.
    var words: [TranscriptWord]? = nil
    var id: Double { start }
}

/// Small in-memory caches for values that are expensive to derive and never
/// change unless the episode is re-processed.
///
/// Pass 93: each behind a lock. An `Episode` reads and fills them from whichever thread its context belongs to, and two
/// threads changing one dictionary at once end the app.
enum DerivedCache {
    final class Box<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: Value] = [:]
        /// Newest last, when only so many are kept.
        private var order: [String] = []
        private let limit: Int?
        init(limit: Int? = nil) { self.limit = limit }

        subscript(key: String) -> Value? {
            get { lock.withLock { values[key] } }
            set {
                lock.withLock {
                    values[key] = newValue
                    guard let limit else { return }
                    order.removeAll { $0 == key }
                    if newValue != nil { order.append(key) }
                    while order.count > limit { values[order.removeFirst()] = nil }
                }
            }
        }
    }

    static let silence = Box<[ClosedRange<Double>]>()
    /// Transcripts are kept for the few most recently used episodes, not for
    /// every episode opened in the session: with word times each can be
    /// megabytes.
    static let transcript = Box<[TimedLine]>(limit: 4)
    static let notes = Box<String>()
    static let summaries = Box<String>()

    static func clear(_ guid: String) {
        silence[guid] = nil
        transcript[guid] = nil
        notes[guid] = nil
    }

    static func rememberTranscript(_ lines: [TimedLine], for guid: String) { transcript[guid] = lines }
}

enum ProcessingState: String, Codable {
    case notStarted, downloading, transcribing, detecting, analyzing, ready, failed
}

enum EpisodeOrder: String, CaseIterable, Identifiable {
    case newestToOldest = "Newest to Oldest"
    case oldestToNewest = "Oldest to Newest"
    var id: String { rawValue }
}

// MARK: - Ad segment

@Model
final class AdSegment {
    var start: Double
    var end: Double
    var sponsor: String
    var confidence: Int
    var userVerdict: UserVerdict = UserVerdict.unreviewed
    /// Stored as a string so an unrecognised value from a future version
    /// reads back as an ad rather than failing to load the store at all.
    var kindRaw: String = SegmentKind.ad.rawValue
    var episode: Episode?
    /// "host" or "produced"; empty when unknown. See `AdDetector.classifyStyle`.
    var deliveryRaw: String = ""
    /// The host doing a bit with the ad rather than simply reading it.
    var isComedyBit: Bool = false
    /// Stitched into this download by the ad server, found by comparing
    /// with the host's ad-free copy. Edges exact to the frame.
    var insertedAtDownload: Bool = false
    /// The finer class within the kind (D17): "credits", "trailer",
    /// "patreon", "merch", "tour", "bonus", "network", "otherShow";
    /// empty when nothing finer applies. See `CutDetail`.
    var detailRaw: String = ""

    // What the detector said, kept apart from what the listener made of it.
    // -1 / empty on segments made before pass 13, which read as "unchanged".
    var detectedStart: Double = -1
    var detectedEnd: Double = -1
    var detectedKindRaw: String = ""
    /// "detected", or "added" for a cut the listener made themselves.
    var origin: String = "detected"
    /// Locked: finding ads again never changes or removes it, and its edges
    /// can't be dragged by accident.
    var isLocked: Bool = false
    /// How sure the detector was about each edge, 0–100.
    var startConfidence: Int = 0
    var endConfidence: Int = 0
    /// Why it thinks this, in plain English, joined with " · ".
    var evidenceText: String = ""
    /// Pass 31: the detector's own cuts this one took in when he locked it
    /// over them (`CorrectionLedger`), as `[CutGrade.Piece]` JSON. They no
    /// longer show in What Was Skipped; what they said is kept for learning.
    var mergedFromData: Data?
    /// Pass 31: every kind the stretch holds, comma-separated, when it
    /// holds more than its own (a merged break of ads and plugs).
    var containsRaw: String = ""
    /// Pass 79: for a cut marked "Not an ad", what it was instead
    /// (`NotAdReason` raw value); empty when not said, or not rejected.
    var notAdReasonRaw: String = ""

    /// Not sure enough to be left alone: the listener is asked to look.
    var needsReview: Bool {
        guard !isReviewed else { return false }
        if confidence > 0, confidence < 70 { return true }
        let edges = [startConfidence, endConfidence].filter { $0 > 0 }
        return !edges.isEmpty && edges.min()! < 50
    }

    /// Pass 79: why it is not an ad, when he said.
    var notAdReason: NotAdReason? {
        get { NotAdReason(rawValue: notAdReasonRaw) }
        set { notAdReasonRaw = newValue?.rawValue ?? "" }
    }

    var originalStart: Double { detectedStart >= 0 ? detectedStart : start }
    var originalEnd: Double { detectedEnd >= 0 ? detectedEnd : end }
    var originalKind: SegmentKind { SegmentKind(rawValue: detectedKindRaw) ?? kind }
    var isAdded: Bool { origin == "added" }
    var isEdited: Bool {
        !isAdded && (abs(originalStart - start) > 0.05 || abs(originalEnd - end) > 0.05 || originalKind != kind)
    }
    /// Anything the listener has had a say in. Finding ads again keeps these.
    var isReviewed: Bool { isLocked || isAdded || isEdited || userVerdict != .unreviewed }

    /// Old byte comparisons could mistake shortened program endings for ads.
    /// Preserve those detections and explicit corrections in history, but
    /// require matching current evidence before an unreviewed cut is used.
    var hasUsableTiming: Bool {
        guard start.isFinite, end.isFinite, start >= 0, end > start else { return false }
        if let episode {
            let length = episode.audioFileLength > 0 ? episode.audioFileLength : episode.duration
            guard length.isFinite, length > 0, end <= length + 0.1 else { return false }
        }
        return end < Double(Int.max) / 2
    }

    var canApplyAutomatically: Bool {
        guard hasUsableTiming else { return false }
        guard insertedAtDownload, !isReviewed else { return true }
        guard let episode else { return false }
        return episode.insertedSpans.contains {
            abs($0.start - start) <= 0.1 && abs($0.end - end) <= 0.1
        }
    }

    /// One word for where this cut stands.
    var status: String {
        if !hasUsableTiming { return "Timing needs review" }
        if !canApplyAutomatically { return "Comparison needs review" }
        if isLocked { return "Locked" }
        if needsReview { return "Worth a look" }
        if userVerdict == .notAnAd { return "Rejected" }
        if isAdded { return "Added by you" }
        if isEdited { return "Edited" }
        if userVerdict == .confirmed { return "Confirmed" }
        return "Unreviewed"
    }

    /// Back to what the detector found.
    func revertToDetected() {
        start = originalStart
        end = originalEnd
        kind = originalKind
    }

    /// Pass 56: whether this cut is a host's comedy bit — the class "Keep
    /// Funny Ads" keeps — as far as the saved flag can be trusted. He says so
    /// in the editor (`CutDetail.comedy`): it is. Otherwise a model's flag
    /// holds only on a host-read ad that stands alone: never on a produced
    /// spot (Pass 55's rule, which saved cuts from before it didn't get),
    /// and never on a block that took in other cuts (his 31 Oct #954: a
    /// locked 410 s block of three sponsors and a Patreon plug kept the
    /// first spot's funny flag, so with Keep Funny Ads on all of it played).
    var isFunnyHostRead: Bool {
        if detailRaw == CutDetail.comedy.rawValue { return kind == .ad }
        guard isComedyBit, kind == .ad, deliveryRaw != "produced" else { return false }
        return !absorbedOtherCuts
    }

    /// Took in other cuts when he locked it or dragged an edge over them.
    var absorbedOtherCuts: Bool {
        guard let data = mergedFromData,
              let pieces = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return false }
        return !pieces.isEmpty
    }

    /// Kept by the listener's delivery settings, whatever its kind's switch.
    func keptByDelivery(_ settings: AppSettings) -> Bool {
        guard kind == .ad, userVerdict != .confirmed else { return false }
        if settings.keepComedyBitAds && isFunnyHostRead { return true }
        if settings.keepHostReadAds && deliveryRaw == "host" { return true }
        return false
    }

    init(start: Double, end: Double, sponsor: String = "",
         confidence: Int = 0, kind: SegmentKind = .ad) {
        self.start = start
        self.end = end
        self.sponsor = sponsor
        self.confidence = confidence
        self.kindRaw = kind.rawValue
        self.detectedStart = start
        self.detectedEnd = end
        self.detectedKindRaw = kind.rawValue
    }

    var kind: SegmentKind {
        get { SegmentKind(rawValue: kindRaw) ?? .ad }
        set { kindRaw = newValue.rawValue }
    }

    var duration: Double { max(0, end - start) }
}

enum UserVerdict: String, Codable {
    case unreviewed, confirmed, notAnAd
}

// MARK: - File storage

enum FileStore {
    /// Resolved once. The old version called `createDirectory` on every access,
    /// and `localFileURL` reads this — so every episode row was issuing a
    /// filesystem call just to build a path.
    nonisolated(unsafe) private static var cachedDirectory: URL?
    private static let directoryLock = NSLock()

    static var episodesDirectory: URL {
        directoryLock.lock()
        defer { directoryLock.unlock() }
        if let cachedDirectory { return cachedDirectory }
        let base = URL.applicationSupportDirectory
            .appendingPathComponent("Episodes", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        cachedDirectory = base
        return base
    }

    struct DeletionResult: Sendable {
        var removed = Set<String>()
        var absent = Set<String>()
        var failed = Set<String>()
        var bytes: Int64 = 0
        var retired: Set<String> { removed.union(absent) }
        var succeeded: Bool { failed.isEmpty }
        func canRetireAudioReference(_ filename: String) -> Bool {
            retired.contains(filename) && !failed.contains(MediaExtractor.audioFilename(for: filename))
        }
    }

    /// Stored filenames are basenames, never paths. A damaged database must
    /// not turn “delete a download” into deleting another category of data.
    static func directChild(named filename: String, in directory: URL) -> URL? {
        guard !filename.isEmpty, filename != ".", filename != "..",
              !filename.contains("/"), !filename.contains("\\"), !filename.contains("\0") else { return nil }
        let base = directory.standardizedFileURL
        let file = base.appendingPathComponent(filename).standardizedFileURL
        guard file.deletingLastPathComponent().path == base.path else { return nil }
        return file
    }

    /// Outcomes are per file: an absent file can retire its stale reference,
    /// while a failed deletion keeps both the reference and the file index.
    static func deleteNamedFiles(_ filenames: Set<String>, in directory: URL = episodesDirectory,
                                 removeItem: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) },
                                 retire: (String) -> Void = { FileIndex.remove($0) }) -> DeletionResult {
        var result = DeletionResult()
        if let attributes = try? FileManager.default.attributesOfItem(atPath: directory.path),
           attributes[.type] as? FileAttributeType != .typeDirectory {
            result.failed = filenames
            return result
        }
        for name in filenames.sorted() {
            guard let file = directChild(named: name, in: directory) else {
                result.failed.insert(name); continue
            }
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
                // Refuse folders and links, including links to another data
                // category. Downloads are regular files in this one folder.
                guard attributes[.type] as? FileAttributeType == .typeRegular else {
                    result.failed.insert(name); continue
                }
                let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
                try removeItem(file)
                result.removed.insert(name)
                result.bytes += max(0, size)
                retire(name)
            } catch {
                let error = error as NSError
                if error.domain == NSCocoaErrorDomain,
                   error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError {
                    result.absent.insert(name)
                    retire(name)
                } else { result.failed.insert(name) }
            }
        }
        return result
    }

    static func deleteAudioFiles(named filenames: Set<String>, in directory: URL = episodesDirectory,
                                 removeItem: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) },
                                 retire: (String) -> Void = { FileIndex.remove($0) }) -> DeletionResult {
        var names = filenames
        for name in filenames where directChild(named: name, in: directory) != nil {
            names.insert(MediaExtractor.audioFilename(for: name))
        }
        return deleteNamedFiles(names, in: directory, removeItem: removeItem, retire: retire)
    }

    /// Delete audio and its extracted companion, reporting partial failure.
    @discardableResult
    static func deleteAudio(named filename: String) -> Bool {
        deleteAudioFiles(named: [filename]).succeeded
    }
}

// MARK: - Settings

@Observable
final class AppSettings {

    // Ad skipping
    var autoSkipEnabled: Bool { didSet { save(autoSkipEnabled, "autoSkip") } }
    /// Carry on playing after a phone call, Siri or another app's sound
    /// (pass 20; his report: after a call the episode stayed paused).
    var resumeAfterInterruption: Bool { didSet { save(resumeAfterInterruption, "resumeAfterInterruption") } }

    /// How eager detection is, in words rather than a number.
    ///
    /// "Minimum confidence: 60" told a listener nothing — it asked them to have
    /// an opinion about a machine-learning score. The three named settings mean
    /// exactly the same thing underneath, and the number is still there on the
    /// advanced screen for anyone who wants it.
    var detectionSensitivity: String { didSet { save(detectionSensitivity, "sensitivity") } }

    var minimumConfidence: Int { didSet { save(minimumConfidence, "minConfidence") } }
    var boundaryPadding: Double { didSet { save(boundaryPadding, "padding") } }

    /// The show's recurring opening, found from the transcript rather than
    /// trimmed as a fixed number of seconds.
    var skipIntro: Bool { didSet { save(skipIntro, "skipIntro") } }
    /// The closing. Separate from the intro because they are separate
    /// decisions: plenty of people want to lose the cold open and keep the
    /// credits, or the other way round.
    var skipOutro: Bool { didSet { save(skipOutro, "skipOutro") } }

    /// Both, for callers that do not care which. Setting it sets both.
    var skipIntroOutro: Bool {
        get { skipIntro || skipOutro }
        set { skipIntro = newValue; skipOutro = newValue }
    }
    /// The show's own Patreon, merch, tour dates and bonus feed. On by
    /// default: to a listener this is an ad, and it is the one the old
    /// single-bucket detector waved straight through.
    var skipSelfPromo: Bool { didSet { save(skipSelfPromo, "skipSelfPromo") } }
    /// Plugs for other people's podcasts.
    var skipCrossPromo: Bool { didSet { save(skipCrossPromo, "skipCrossPromo") } }
    /// Keep ads the host reads themselves; skip only produced spots.
    var keepHostReadAds: Bool { didSet { save(keepHostReadAds, "keepHostRead") } }
    /// Keep ad reads the host turns into a comedy bit.
    var keepComedyBitAds: Bool { didSet { save(keepComedyBitAds, "keepComedyBits") } }
    /// Compare each download with the host's ad-free copy, when it has one
    /// (pass 17). See `AdFreeCopy`.
    var useAdFreeCopy: Bool { didSet { save(useAdFreeCopy, "adFreeCopy") } }

    // Processing
    /// Who finds the ads: "model" (the downloaded on-device model, when it
    /// is ready) or "reader" (PodSkipper's own reader). See `AdFinderChoice`.
    var adFinder: String { didSet { save(adFinder, "adFinder") } }
    var processOnlyWhileCharging: Bool { didSet { save(processOnlyWhileCharging, "chargingOnly") } }
    var autoQueueNewEpisodes: Bool { didSet { save(autoQueueNewEpisodes, "autoQueue") } }
    var analyzeSilence: Bool { didSet { save(analyzeSilence, "analyzeSilence") } }

    // Playback
    var defaultPlaybackSpeed: Double { didSet { save(defaultPlaybackSpeed, "speed") } }
    var seekForwardSeconds: Double { didSet { save(seekForwardSeconds, "seekFwd") } }
    var seekBackwardSeconds: Double { didSet { save(seekBackwardSeconds, "seekBack") } }
    var continuousPlayback: Bool { didSet { save(continuousPlayback, "continuous") } }
    var markPlayedAtEnd: Bool { didSet { save(markPlayedAtEnd, "markPlayed") } }
    /// Open an episode in video whenever it has one, even after Audio was
    /// chosen for the last one. Off: the last choice carries over, as in
    /// Apple Podcasts. Shows can override it.
    var alwaysStartInVideo: Bool { didSet { save(alwaysStartInVideo, "startInVideo") } }

    /// How many episodes ahead to download and find ads in while the current
    /// one plays, so autoplay does not stop to think. Zero switches it off.
    var preprocessAhead: Int { didSet { save(preprocessAhead, "preprocessAhead") } }

    /// The app-wide text and icon size, a `UIScale` step id. 0 is Default.
    var interfaceSize: Int { didSet { save(interfaceSize, UIScale.key) } }
    /// Pass 58 (accessibility audit): follow the iPhone's text size, one
    /// step smaller (so the iPhone's standard size is PodSkipper's Default,
    /// as before). Off: `interfaceSize` alone, as before.
    var interfaceSizeFollowsSystem: Bool { didSet { save(interfaceSizeFollowsSystem, UIScale.followsSystemKey) } }

    /// App-wide automatic download rule; shows can override it.
    var autoDownloadMode: String { didSet { save(autoDownloadMode, "autoDownloadMode") } }
    var autoDownloadLimit: String { didSet { save(autoDownloadLimit, "autoDownloadLimit") } }
    var autoDownloadFindAds: Bool { didSet { save(autoDownloadFindAds, "autoDownloadFindAds") } }
    /// Only over Wi-Fi.
    var autoDownloadWiFiOnly: Bool { didSet { save(autoDownloadWiFiOnly, "autoDownloadWiFi") } }
    /// Pass 66: Apple Podcasts 27.3's Video Streaming Options › Use Cellular Data.
    /// Off: video pictures stream only on Wi‑Fi (the sound always plays).
    var videoStreamingOverCellular: Bool { didSet { save(videoStreamingOverCellular, "videoStreamingCellular") } }

    /// What pressing play on an unprocessed episode does when nobody answers
    /// the prompt. Playing is the safe default: waiting for a transcription is
    /// never what someone who just pressed play wanted.
    var playUnprocessedByDefault: Bool { didSet { save(playUnprocessedByDefault, "playUnprocessed") } }

    /// Seconds the prompt waits before taking the default.
    var playPromptCountdown: Double { didSet { save(playPromptCountdown, "playPromptCountdown") } }

    /// What swiping the prompt away means. On: nothing plays — the swipe is
    /// how you say "not now". Off: a swipe plays it, as the countdown would.
    var promptSwipeCancels: Bool { didSet { save(promptSwipeCancels, "promptSwipeCancels") } }

    // Audio effects
    var smartSpeedEnabled: Bool { didSet { save(smartSpeedEnabled, "smartSpeed") } }
    /// Fraction of each silence that gets removed. 1.0 strips it entirely.
    var smartSpeedAggressiveness: Double { didSet { save(smartSpeedAggressiveness, "smartSpeedAmount") } }
    /// Enhance Dialogue. Stored under Voice Boost's key: the two were one
    /// control once they did the same job (see `SoundSettingsMigration`).
    var voiceBoostEnabled: Bool { didSet { save(voiceBoostEnabled, "voiceBoost") } }
    var voiceBoostStrength: Double { didSet { save(voiceBoostStrength, "voiceBoostAmount") } }
    var volumeNormalizationEnabled: Bool { didSet { save(volumeNormalizationEnabled, "normalize") } }
    var rumbleFilterEnabled: Bool { didSet { save(rumbleFilterEnabled, "rumble") } }

    // Speech repairs. Each is switched and set independently, and each is
    // named for the problem it fixes rather than the filter it uses — a
    // listener knows a voice sounds harsh, not that they want 6 dB off a bell
    // at 7 kHz. What each does to the sound is in `Repair` (SoundModel.swift).

    /// Harsh S, SH and T sounds.
    var deEsserEnabled: Bool { didSet { save(deEsserEnabled, "deEsser") } }
    var deEsserStrength: Double { didSet { save(deEsserStrength, "deEsserAmount") } }

    /// Muddy, boxy, congested midrange.
    var mudReductionEnabled: Bool { didSet { save(mudReductionEnabled, "mudCut") } }
    var mudReductionStrength: Double { didSet { save(mudReductionStrength, "mudCutAmount") } }

    /// Boomy, chesty, bass-heavy voices.
    var bassReductionEnabled: Bool { didSet { save(bassReductionEnabled, "bassCut") } }
    var bassReductionStrength: Double { didSet { save(bassReductionStrength, "bassCutAmount") } }

    /// Upper-mid glare that gets tiring over a long session.
    var harshnessReductionEnabled: Bool { didSet { save(harshnessReductionEnabled, "harshCut") } }
    var harshnessReductionStrength: Double { didSet { save(harshnessReductionStrength, "harshCutAmount") } }

    /// Honky, nasal voices (pass 29).
    var nasalReductionEnabled: Bool { didSet { save(nasalReductionEnabled, "nasalCut") } }
    var nasalReductionStrength: Double { didSet { save(nasalReductionStrength, "nasalCutAmount") } }

    /// Dull, muffled voices (pass 29).
    var brightenEnabled: Bool { didSet { save(brightenEnabled, "brighten") } }
    var brightenStrength: Double { didSet { save(brightenStrength, "brightenAmount") } }

    /// Even Out Volume (pass 29): a gentle compressor that brings loud and
    /// quiet voices in the same episode closer together. Not an equalizer
    /// setting, so it is not drawn on the sound chart. 0…1.
    var evenOutVolumeEnabled: Bool { didSet { save(evenOutVolumeEnabled, "evenOut") } }
    var evenOutVolumeStrength: Double { didSet { save(evenOutVolumeStrength, "evenOutAmount") } }
    var monoDownmix: Bool { didSet { save(monoDownmix, "mono") } }
    var equalizerEnabled: Bool { didSet { save(equalizerEnabled, "eqOn") } }
    var equalizerPreset: String { didSet { save(equalizerPreset, "eqPreset") } }
    /// Ten band gains in dB, low to high.
    var equalizerGains: [Double] {
        didSet { UserDefaults.standard.set(equalizerGains, forKey: "eqGains") }
    }

    // Downloads
    /// Gigabytes of episode audio to keep before the oldest played ones are
    /// deleted. 0 means never clean up.
    var storageLimitGB: Double { didSet { save(storageLimitGB, "storageLimit") } }
    var deletePlayedAfterDays: Int { didSet { save(deletePlayedAfterDays, "deletePlayed") } }
    /// Delete the audio as soon as an episode is marked played. Default for
    /// shows that haven't set their own preference.
    var removePlayedDownloads: Bool { didSet { save(removePlayedDownloads, "removePlayed") } }

    // Notifications
    var notificationsEnabled: Bool { didSet { save(notificationsEnabled, "notify") } }

    /// How many of its own backup files the app keeps after making a new
    /// one. 0 keeps them all.
    var backupsToKeep: Int { didSet { save(backupsToKeep, "keepBackups") } }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "autoSkip": true, "resumeAfterInterruption": true, "minConfidence": 60, "padding": 0.4,
            "sensitivity": DetectionSensitivity.balanced.rawValue,
            "skipIntro": true, "skipOutro": true,
            "preprocessAhead": 2,
            "autoDownloadMode": "off", "autoDownloadLimit": "recent3",
            "autoDownloadFindAds": true, "autoDownloadWiFi": true, "videoStreamingCellular": true,
            "playUnprocessed": true, "playPromptCountdown": 5.0, "promptSwipeCancels": true,
            "deEsserAmount": 6.0, "mudCut": false, "mudCutAmount": 5.0,
            "bassCut": false, "bassCutAmount": 6.0,
            "voiceBoostAmount": Repair.dialogue.defaultStrength,
            "harshCut": false, "harshCutAmount": 4.0,
            "nasalCut": false, "nasalCutAmount": Repair.nasal.defaultStrength,
            "brighten": false, "brightenAmount": Repair.muffled.defaultStrength,
            "evenOut": false, "evenOutAmount": 0.5,
            // On by default. Off by default would mean the thing the user
            // actually complained about — four minutes of tour dates — still
            // plays until they go looking for a switch.
            "skipSelfPromo": true,
            "skipCrossPromo": true,
            // Funny reads of real ads are kept (decided 23 Sep). A default,
            // so it only applies to anyone who never touched the switch.
            "keepComedyBits": true,
            "adFreeCopy": true,
            // The model once it's downloaded; until then the reader is used.
            "adFinder": AdFinderChoice.apple.rawValue,
            "chargingOnly": true, "autoQueue": true, "analyzeSilence": true,
            "speed": 1.0, "seekFwd": 30.0, "seekBack": 15.0,
            "continuous": true, "markPlayed": true, "startInVideo": false,
            UIScale.followsSystemKey: true,
            "smartSpeed": false, "smartSpeedAmount": 0.7,
            // Neutral (his 9 Oct decision): 1×, every effect off, EQ flat.
            // Installs from before that keep what they heard: see
            // `SoundSettingsMigration.keepPreviousDefaults`.
            "voiceBoost": false, "normalize": false, "deEsser": false,
            "rumble": false, "mono": false, "eqOn": false, "eqPreset": "Flat",
            "notify": false, "storageLimit": 8.0, "deletePlayed": 7,
            "removePlayed": false,
            "keepBackups": 3
        ])
        SoundSettingsMigration.keepPreviousDefaults(d)
        SoundSettingsMigration.run(d)
        autoSkipEnabled = d.bool(forKey: "autoSkip")
        resumeAfterInterruption = d.bool(forKey: "resumeAfterInterruption")
        detectionSensitivity = d.string(forKey: "sensitivity") ?? DetectionSensitivity.balanced.rawValue
        minimumConfidence = d.integer(forKey: "minConfidence")
        boundaryPadding = d.double(forKey: "padding")
        // Migrate the single combined switch. Someone who had it on keeps both.
        let legacyIntroOutro = d.object(forKey: "skipIntroOutro") as? Bool
        skipIntro = legacyIntroOutro ?? d.bool(forKey: "skipIntro")
        skipOutro = legacyIntroOutro ?? d.bool(forKey: "skipOutro")
        skipSelfPromo = d.bool(forKey: "skipSelfPromo")
        skipCrossPromo = d.bool(forKey: "skipCrossPromo")
        keepHostReadAds = d.bool(forKey: "keepHostRead")
        keepComedyBitAds = d.bool(forKey: "keepComedyBits")
        useAdFreeCopy = d.bool(forKey: "adFreeCopy")
        FinderRouting.migratePrimarySwitch(defaults: d)
        adFinder = d.string(forKey: "adFinder") ?? AdFinderChoice.apple.rawValue
        processOnlyWhileCharging = d.bool(forKey: "chargingOnly")
        autoQueueNewEpisodes = d.bool(forKey: "autoQueue")
        analyzeSilence = d.bool(forKey: "analyzeSilence")
        defaultPlaybackSpeed = d.double(forKey: "speed")
        seekForwardSeconds = d.double(forKey: "seekFwd")
        seekBackwardSeconds = d.double(forKey: "seekBack")
        continuousPlayback = d.bool(forKey: "continuous")
        markPlayedAtEnd = d.bool(forKey: "markPlayed")
        alwaysStartInVideo = d.bool(forKey: "startInVideo")
        preprocessAhead = d.integer(forKey: "preprocessAhead")
        interfaceSize = d.integer(forKey: UIScale.key)
        interfaceSizeFollowsSystem = d.bool(forKey: UIScale.followsSystemKey)
        autoDownloadMode = d.string(forKey: "autoDownloadMode") ?? "off"
        autoDownloadLimit = d.string(forKey: "autoDownloadLimit") ?? "recent3"
        autoDownloadFindAds = d.bool(forKey: "autoDownloadFindAds")
        autoDownloadWiFiOnly = d.bool(forKey: "autoDownloadWiFi")
        videoStreamingOverCellular = d.bool(forKey: "videoStreamingCellular")
        playUnprocessedByDefault = d.bool(forKey: "playUnprocessed")
        playPromptCountdown = d.double(forKey: "playPromptCountdown")
        promptSwipeCancels = d.bool(forKey: "promptSwipeCancels")
        smartSpeedEnabled = d.bool(forKey: "smartSpeed")
        smartSpeedAggressiveness = d.double(forKey: "smartSpeedAmount")
        voiceBoostEnabled = d.bool(forKey: "voiceBoost")
        voiceBoostStrength = d.double(forKey: "voiceBoostAmount")
        volumeNormalizationEnabled = d.bool(forKey: "normalize")
        rumbleFilterEnabled = d.bool(forKey: "rumble")
        deEsserEnabled = d.bool(forKey: "deEsser")
        deEsserStrength = d.double(forKey: "deEsserAmount")
        mudReductionEnabled = d.bool(forKey: "mudCut")
        mudReductionStrength = d.double(forKey: "mudCutAmount")
        bassReductionEnabled = d.bool(forKey: "bassCut")
        bassReductionStrength = d.double(forKey: "bassCutAmount")
        harshnessReductionEnabled = d.bool(forKey: "harshCut")
        harshnessReductionStrength = d.double(forKey: "harshCutAmount")
        nasalReductionEnabled = d.bool(forKey: "nasalCut")
        nasalReductionStrength = d.double(forKey: "nasalCutAmount")
        brightenEnabled = d.bool(forKey: "brighten")
        brightenStrength = d.double(forKey: "brightenAmount")
        evenOutVolumeEnabled = d.bool(forKey: "evenOut")
        evenOutVolumeStrength = d.double(forKey: "evenOutAmount")
        monoDownmix = d.bool(forKey: "mono")
        equalizerEnabled = d.bool(forKey: "eqOn")
        equalizerPreset = d.string(forKey: "eqPreset") ?? "Flat"
        equalizerGains = (d.array(forKey: "eqGains") as? [Double]) ?? EQPreset.flat.gains
        storageLimitGB = d.double(forKey: "storageLimit")
        deletePlayedAfterDays = d.integer(forKey: "deletePlayed")
        removePlayedDownloads = d.bool(forKey: "removePlayed")
        notificationsEnabled = d.bool(forKey: "notify")
        backupsToKeep = d.integer(forKey: "keepBackups")
    }

    /// Pass 35: re-reads every setting, after iCloud brought in another
    /// device's (CloudRecords). Each assignment saves the same value back.
    func reload() {
        let d = UserDefaults.standard
        autoSkipEnabled = d.bool(forKey: "autoSkip")
        resumeAfterInterruption = d.bool(forKey: "resumeAfterInterruption")
        detectionSensitivity = d.string(forKey: "sensitivity") ?? DetectionSensitivity.balanced.rawValue
        minimumConfidence = d.integer(forKey: "minConfidence")
        boundaryPadding = d.double(forKey: "padding")
        // Migrate the single combined switch. Someone who had it on keeps both.
        skipIntro = d.bool(forKey: "skipIntro")
        skipOutro = d.bool(forKey: "skipOutro")
        skipSelfPromo = d.bool(forKey: "skipSelfPromo")
        skipCrossPromo = d.bool(forKey: "skipCrossPromo")
        keepHostReadAds = d.bool(forKey: "keepHostRead")
        keepComedyBitAds = d.bool(forKey: "keepComedyBits")
        useAdFreeCopy = d.bool(forKey: "adFreeCopy")
        FinderRouting.migratePrimarySwitch(defaults: d)
        adFinder = d.string(forKey: "adFinder") ?? AdFinderChoice.apple.rawValue
        processOnlyWhileCharging = d.bool(forKey: "chargingOnly")
        autoQueueNewEpisodes = d.bool(forKey: "autoQueue")
        analyzeSilence = d.bool(forKey: "analyzeSilence")
        defaultPlaybackSpeed = d.double(forKey: "speed")
        seekForwardSeconds = d.double(forKey: "seekFwd")
        seekBackwardSeconds = d.double(forKey: "seekBack")
        continuousPlayback = d.bool(forKey: "continuous")
        markPlayedAtEnd = d.bool(forKey: "markPlayed")
        alwaysStartInVideo = d.bool(forKey: "startInVideo")
        preprocessAhead = d.integer(forKey: "preprocessAhead")
        interfaceSize = d.integer(forKey: UIScale.key)
        interfaceSizeFollowsSystem = d.bool(forKey: UIScale.followsSystemKey)
        autoDownloadMode = d.string(forKey: "autoDownloadMode") ?? "off"
        autoDownloadLimit = d.string(forKey: "autoDownloadLimit") ?? "recent3"
        autoDownloadFindAds = d.bool(forKey: "autoDownloadFindAds")
        autoDownloadWiFiOnly = d.bool(forKey: "autoDownloadWiFi")
        videoStreamingOverCellular = d.bool(forKey: "videoStreamingCellular")
        playUnprocessedByDefault = d.bool(forKey: "playUnprocessed")
        playPromptCountdown = d.double(forKey: "playPromptCountdown")
        promptSwipeCancels = d.bool(forKey: "promptSwipeCancels")
        smartSpeedEnabled = d.bool(forKey: "smartSpeed")
        smartSpeedAggressiveness = d.double(forKey: "smartSpeedAmount")
        voiceBoostEnabled = d.bool(forKey: "voiceBoost")
        voiceBoostStrength = d.double(forKey: "voiceBoostAmount")
        volumeNormalizationEnabled = d.bool(forKey: "normalize")
        rumbleFilterEnabled = d.bool(forKey: "rumble")
        deEsserEnabled = d.bool(forKey: "deEsser")
        deEsserStrength = d.double(forKey: "deEsserAmount")
        mudReductionEnabled = d.bool(forKey: "mudCut")
        mudReductionStrength = d.double(forKey: "mudCutAmount")
        bassReductionEnabled = d.bool(forKey: "bassCut")
        bassReductionStrength = d.double(forKey: "bassCutAmount")
        harshnessReductionEnabled = d.bool(forKey: "harshCut")
        harshnessReductionStrength = d.double(forKey: "harshCutAmount")
        nasalReductionEnabled = d.bool(forKey: "nasalCut")
        nasalReductionStrength = d.double(forKey: "nasalCutAmount")
        brightenEnabled = d.bool(forKey: "brighten")
        brightenStrength = d.double(forKey: "brightenAmount")
        evenOutVolumeEnabled = d.bool(forKey: "evenOut")
        evenOutVolumeStrength = d.double(forKey: "evenOutAmount")
        monoDownmix = d.bool(forKey: "mono")
        equalizerEnabled = d.bool(forKey: "eqOn")
        equalizerPreset = d.string(forKey: "eqPreset") ?? "Flat"
        equalizerGains = (d.array(forKey: "eqGains") as? [Double]) ?? EQPreset.flat.gains
        storageLimitGB = d.double(forKey: "storageLimit")
        deletePlayedAfterDays = d.integer(forKey: "deletePlayed")
        removePlayedDownloads = d.bool(forKey: "removePlayed")
        notificationsEnabled = d.bool(forKey: "notify")
        backupsToKeep = d.integer(forKey: "keepBackups")
    }
}

// MARK: - Who finds the ads

/// "Find ads with" (task 05).
enum AdFinderChoice: String, CaseIterable, Identifiable {
    case model
    case coreAI
    case apple
    case reader
    /// Pass 63: a CPU model as the finder, on screen and off (it was the
    /// hidden "Use It on Screen Too" switch).
    case cpu

    var id: String { rawValue }

    /// The order they are offered in.
    static let ordered: [AdFinderChoice] = [.reader, .apple, .model, .coreAI, .cpu]

    var title: String {
        switch self {
        case .model: return "Open-source models (MLX, graphics chip)"
        case .coreAI: return "Core AI models"
        case .apple: return "Apple Intelligence"
        case .reader: return "PodSkipper Reader"
        case .cpu: return "CPU models (processor)"
        }
    }
    var explanation: String {
        switch self {
        case .apple: return "Apple’s built-in language model judges context. Requires Apple Intelligence on this device."
        case .reader: return "PodSkipper’s bundled ad classifier finds likely ads quickly, without a separate model download. It also runs first when a language model is selected."
        case .coreAI: return "Open models packaged for Apple’s Core AI runtime. Download and enable a compatible iOS model to judge context on this device."
        case .model: return "Open models run with MLX, Apple’s machine-learning framework. Download and enable a model to judge context on this device."
        case .cpu: return "Open models run on the processor instead of the graphics chip, so they can read with the \(Diagnostics.deviceName) locked or another app open. Slower on screen than MLX or Core AI; the same model everywhere."
        }
    }
}

// MARK: - Detection sensitivity

/// How eager ad detection is, expressed as a choice rather than a score.
///
/// Each case is a confidence threshold with a sentence attached. The threshold
/// is still adjustable by hand on the advanced screen — choosing a case just
/// sets it, and moving the number by hand puts the choice into `custom`.
enum DetectionSensitivity: String, CaseIterable, Identifiable {
    case conservative = "Conservative"
    case balanced = "Balanced"
    case aggressive = "Aggressive"
    case custom = "Custom"

    var id: String { rawValue }

    /// The confidence floor a passage has to clear to be cut.
    var threshold: Int {
        switch self {
        case .conservative: return 80
        case .balanced:     return 60
        case .aggressive:   return 42
        case .custom:       return 60
        }
    }

    var summary: String {
        switch self {
        case .conservative:
            return "Only cuts what it is sure about. Some ads will get through."
        case .balanced:
            return "Recommended. Catches most ads and rarely cuts anything else."
        case .aggressive:
            return "Catches more, and will occasionally cut a few seconds of the show."
        case .custom:
            return "Using your own confidence threshold."
        }
    }

    /// The named setting a given threshold corresponds to, or custom.
    static func matching(_ threshold: Int) -> DetectionSensitivity {
        allCases.first { $0 != .custom && $0.threshold == threshold } ?? .custom
    }
}

// MARK: - Equalizer presets

/// Ten ISO bands: 32, 64, 125, 250, 500, 1k, 2k, 4k, 8k, 16k Hz.
///
/// The curves are built from what each band actually does to a voice rather
/// than from a label: 32 and 64 are rumble and room, 125–250 is chest and
/// boxiness, 500–1k is body, 2–4k is articulation and also where harshness
/// lives, 8k is sibilance and air, 16k is mostly hiss on spoken-word material.
///
/// Two kinds. A tone preset is a base curve; the repairs layer on top of it.
/// A "fix one problem" preset is the matching repair at a set strength on a
/// flat base — the same thing the repair's own switch does, so there is only
/// one way to get each fix (see `AppSettings.choosePreset`).
struct EQPreset: Identifiable, Hashable {
    let name: String
    /// One line saying what it is for, because "Warm Speech" is not
    /// self-explanatory to someone who just wants the podcast to sound better.
    let summary: String
    let gains: [Double]
    /// The repair this preset switches on, for a "fix one problem" preset.
    var repair: Repair? = nil
    var repairStrength: Double = 0
    var id: String { name }

    static let flat = EQPreset(
        name: "Flat", summary: "No change.",
        gains: Array(repeating: 0, count: 10))

    /// Bands dragged by hand. Never in the list; the picker shows it only
    /// while it is the current state.
    static let custom = EQPreset(
        name: "Custom", summary: "Your own curve.",
        gains: Array(repeating: 0, count: 10))

    static let speech = EQPreset(
        name: "Speech", summary: "An everyday lift for talk. A good starting point.",
        gains: [-6, -5, -2,  0,  1,  2,  3,  2,  0, -2])

    static let warmSpeech = EQPreset(
        name: "Warm Speech", summary: "Softer and rounder. Easier on thin recordings.",
        gains: [-2, -1,  1,  2,  2,  1,  0, -1, -2, -3])

    static let balanced = EQPreset(
        name: "Balanced", summary: "Mild shaping that suits almost anything.",
        gains: [-3, -2,  0,  0,  1,  1,  2,  1,  1,  0])

    static let music = EQPreset(
        name: "Music", summary: "For music-heavy shows and live sets.",
        gains: [ 4,  3,  1,  0, -1,  0,  1,  2,  3,  3])

    static let trebleReduction = EQPreset(
        name: "Treble Reduction", summary: "Less hiss and top end.",
        gains: [ 0,  0,  0,  0,  0,  0, -1, -3, -6, -8])

    static let lateNight = EQPreset(
        name: "Late Night", summary: "Softer lows and highs for quiet listening. Pair it with Even Out Volume so nothing startles you.",
        gains: [-6, -5, -2,  1,  3,  3,  2,  0, -2, -4])

    // "Fix one problem" presets. Strengths match the depth the old curves had
    // at their centre band.

    static let voiceClarity = EQPreset(
        name: "Voice Clarity", summary: "Turns on Enhance Dialogue.",
        gains: Array(repeating: 0, count: 10), repair: .dialogue, repairStrength: 5)

    static let reduceHarshness = EQPreset(
        name: "Reduce Harshness", summary: "Turns on Reduce Harshness.",
        gains: Array(repeating: 0, count: 10), repair: .harshness, repairStrength: 5)

    static let reduceBoom = EQPreset(
        name: "Reduce Boom", summary: "Turns on Reduce Boom.",
        gains: Array(repeating: 0, count: 10), repair: .boom, repairStrength: 8)

    static let reduceMud = EQPreset(
        name: "Reduce Mud", summary: "Turns on Reduce Muddiness.",
        gains: Array(repeating: 0, count: 10), repair: .mud, repairStrength: 5)

    static let tone: [EQPreset] = [flat, speech, warmSpeech, balanced, trebleReduction, lateNight, music]
    static let fixes: [EQPreset] = [voiceClarity, reduceBoom, reduceMud, reduceHarshness]
    static let all: [EQPreset] = tone + fixes

    static let frequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    static func named(_ name: String) -> EQPreset { all.first { $0.name == name } ?? flat }

    /// Kept so old stored preset names still resolve to something sensible
    /// rather than silently snapping back to flat.
    static func resolving(_ stored: String) -> EQPreset {
        if let exact = all.first(where: { $0.name == stored }) { return exact }
        switch stored {
        case "Custom":         return custom
        case "Voice":          return voiceClarity
        case "Podcast":        return speech
        case "Bass Reduce",
             "Bass Reduction": return reduceBoom
        case "Treble Boost":   return voiceClarity
        case "Night":          return lateNight
        default:               return flat
        }
    }
}


/// Transcripts as files, one per episode, in Application Support (pass 20).
/// Kept out of the episode's database row: SwiftData loads a whole row to
/// read any one field, and a transcript with word times is megabytes.
enum TranscriptStore {
    static let folder: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Transcripts", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func url(_ guid: String) -> URL {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in guid.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return folder.appendingPathComponent(String(hash, radix: 16) + ".json")
    }

    static func read(_ guid: String) -> Data? { try? Data(contentsOf: url(guid)) }

    @discardableResult
    static func write(_ data: Data, guid: String) -> Bool {
        (try? data.write(to: url(guid), options: .atomic)) != nil
    }
}
