import Foundation
import SwiftData

/// Pass 35 (his request: pick up on the iPad where the iPhone left off):
/// more of what can't be rebuilt from the feeds, synced through iCloud's
/// key-value store alongside `CloudSync`'s shows and positions.
///
/// What syncs here: listening and sound settings (not device ones — model
/// choice, downloads, storage limits, notifications, text size), each show's
/// own settings and what it has learned from him, bookmarks, stations, and
/// the cuts of every episode he has reviewed (confirmed, rejected, moved,
/// added, locked). Media, transcripts and models never sync.
///
/// Why the key-value store and not CloudKit: it needs only the entitlement
/// his install may already have, and these records are small. Its limits are
/// 1 MB and 1,024 keys in all, so each kind is one key holding a JSON map,
/// the cuts are capped to the most recent 200 reviewed episodes, and the
/// size is checked before writing. A whole-library sync (CloudKit) would
/// need an iCloud container in his signing and isn't attempted.
///
/// Rules, per record (a show's settings, a bookmark, a station, one
/// episode's cuts): each carries the time it last changed and, when
/// removed, a tombstone. A device applies another's record only when it is
/// newer than what it last synced; a record changed on this device since
/// then is not overwritten — for cuts that means his corrections here always
/// stay, and the conflict is counted. No migration: "changed here" is found
/// by comparing each record with a digest of what was last synced.
enum CloudRecords {
    protocol Store: AnyObject {
        func data(forKey key: String) -> Data?
        func setData(_ data: Data?, forKey key: String)
    }

    struct Stamped<Value: Codable & Equatable>: Codable, Equatable {
        var at: Date
        var deleted = false
        var value: Value?
    }

    enum Kind: String, CaseIterable, Sendable {
        case settings, shows, bookmarks, stations, cuts, found, upNext
        var key: String { "sync.\(rawValue).v1" }
        var title: String {
            switch self {
            case .settings: "Listening and sound settings"
            case .shows: "Each show's settings and what it learned"
            case .bookmarks: "Bookmarks"
            case .stations: "Stations"
            case .cuts: "Your ad corrections"
            case .found: "Ads found on another device"
            case .upNext: "Up Next"
            }
        }
    }

    struct Outcome: Equatable {
        var applied: [Kind: Int] = [:]
        var sent: [Kind: Int] = [:]
        var conflictsKeptHere = 0
        var waiting = 0          // for a show or episode not on this device yet
        var skippedForSize = 0
        var settingsChanged = false
        /// Pass 60: the library was read off the main thread, and how many
        /// batches of other devices' records were applied on it.
        var builtOffMain = false
        var batches = 0
        /// Pass 93: nothing was sent or applied, because this couldn't be read.
        var unread: String?
        /// Kinds left alone because what other devices sent couldn't be read.
        var unreadKinds: [Kind] = []
        /// What was applied, version by version, so applying the same thing twice can be counted (`SyncTally`).
        var records: [Applied] = []
        struct Applied: Equatable { var kind: Kind; var id: String; var digest: String }
    }

    /// Keys that describe how he listens, not this device.
    static let settingKeys: [String] = [
        "autoSkip", "resumeAfterInterruption", "sensitivity", "minConfidence", "padding",
        "skipIntro", "skipOutro", "skipSelfPromo", "skipCrossPromo", "keepHostRead", "keepComedyBits",
        "adFreeCopy", "autoQueue", "speed", "seekFwd", "seekBack", "continuous", "markPlayed",
        "startInVideo", "playUnprocessed", "playPromptCountdown", "promptSwipeCancels",
        "smartSpeed", "smartSpeedAmount", "voiceBoost", "voiceBoostAmount", "normalize", "rumble",
        "deEsser", "deEsserAmount", "mudCut", "mudCutAmount", "bassCut", "bassCutAmount",
        "harshCut", "harshCutAmount", "nasalCut", "nasalCutAmount", "brighten", "brightenAmount",
        "evenOut", "evenOutAmount", "mono", "eqOn", "eqPreset", "eqGains",
    ]

    static let cutsLimit = 200
    /// Pass 51: episodes whose found ads (not reviewed) are shared, newest
    /// processed first. About 60 bytes a cut, so this stays near 100 KB.
    static let foundLimit = 150
    static let byteBudget = 800_000

    // MARK: Values

    struct ShowValue: Codable, Equatable, Sendable {
        var autoSkipEnabled: Bool?, playbackSpeedOverride: Double?, skipIntroSeconds: Double, skipOutroSeconds: Double
        var voiceBoostOverride: Bool?, customSoundData: Data?, continuousPlaybackOverride: Bool?, startInVideoOverride: Bool?
        var smartSpeedOverride: Bool?, volumeNormalizationOverride: Bool?, smartSpeedAmountOverride: Double?
        var skipIntroOutroOverride: Bool?, skipIntroOverride: Bool?, skipOutroOverride: Bool?
        var skipSelfPromoOverride: Bool?, skipCrossPromoOverride: Bool?, removePlayedDownloads: Bool?
        var newestFirst: Bool, hidePlayed: Bool, episodeFilter: String, priority: Int, knownSponsors: [String]
        var correctionData: Data?
        /// Pass 58. Optional, so records and backups made before read as nil (always on).
        var ownSoundUseRaw: String?, ownSoundOutputsRaw: String?
        /// Pass 76: Exclude from Automatic Ad-Skipping. Optional, so a record
        /// from an older build (no key) decodes as nil, and an older build
        /// reading this one ignores the key it doesn't know.
        var excludedFromAdSkipping: Bool?

        init(_ p: Podcast) {
            autoSkipEnabled = p.autoSkipEnabled; playbackSpeedOverride = p.playbackSpeedOverride
            skipIntroSeconds = p.skipIntroSeconds; skipOutroSeconds = p.skipOutroSeconds
            voiceBoostOverride = p.voiceBoostOverride; customSoundData = p.customSoundData
            continuousPlaybackOverride = p.continuousPlaybackOverride; startInVideoOverride = p.startInVideoOverride
            smartSpeedOverride = p.smartSpeedOverride; volumeNormalizationOverride = p.volumeNormalizationOverride
            smartSpeedAmountOverride = p.smartSpeedAmountOverride; skipIntroOutroOverride = p.skipIntroOutroOverride
            skipIntroOverride = p.skipIntroOverride; skipOutroOverride = p.skipOutroOverride
            skipSelfPromoOverride = p.skipSelfPromoOverride; skipCrossPromoOverride = p.skipCrossPromoOverride
            removePlayedDownloads = p.removePlayedDownloads; newestFirst = p.newestFirst; hidePlayed = p.hidePlayed
            episodeFilter = p.episodeFilter; priority = p.priority; knownSponsors = p.knownSponsors
            correctionData = p.correctionData
            ownSoundUseRaw = p.ownSoundUseRaw; ownSoundOutputsRaw = p.ownSoundOutputsRaw
            excludedFromAdSkipping = p.excludedFromAdSkipping
        }

        func apply(to p: Podcast) {
            p.autoSkipEnabled = autoSkipEnabled; p.playbackSpeedOverride = playbackSpeedOverride
            p.skipIntroSeconds = skipIntroSeconds; p.skipOutroSeconds = skipOutroSeconds
            p.voiceBoostOverride = voiceBoostOverride; p.customSoundData = customSoundData
            p.continuousPlaybackOverride = continuousPlaybackOverride; p.startInVideoOverride = startInVideoOverride
            p.smartSpeedOverride = smartSpeedOverride; p.volumeNormalizationOverride = volumeNormalizationOverride
            p.smartSpeedAmountOverride = smartSpeedAmountOverride; p.skipIntroOutroOverride = skipIntroOutroOverride
            p.skipIntroOverride = skipIntroOverride; p.skipOutroOverride = skipOutroOverride
            p.skipSelfPromoOverride = skipSelfPromoOverride; p.skipCrossPromoOverride = skipCrossPromoOverride
            p.removePlayedDownloads = removePlayedDownloads; p.newestFirst = newestFirst; p.hidePlayed = hidePlayed
            p.episodeFilter = episodeFilter; p.priority = priority; p.knownSponsors = knownSponsors
            p.correctionData = correctionData
            p.ownSoundUseRaw = ownSoundUseRaw; p.ownSoundOutputsRaw = ownSoundOutputsRaw
            // Pass 76: only a value that was sent. An older build's record
            // has none, and must not clear a choice made on a newer one; its
            // `autoSkipEnabled` above still says what it knew.
            if let excludedFromAdSkipping { p.excludedFromAdSkipping = excludedFromAdSkipping }
        }
    }

    struct BookmarkValue: Codable, Equatable, Sendable {
        var guid: String, timestamp: Double, note: String, createdAt: Date, episodeTitle: String, showTitle: String

        init(guid: String, timestamp: Double, note: String, createdAt: Date, episodeTitle: String, showTitle: String) {
            self.guid = guid; self.timestamp = timestamp; self.note = note; self.createdAt = createdAt
            self.episodeTitle = episodeTitle; self.showTitle = showTitle
        }

        init(_ b: Bookmark) {
            self.init(guid: b.episodeGUID, timestamp: b.timestamp, note: b.note, createdAt: b.createdAt,
                      episodeTitle: b.episodeTitle, showTitle: b.showTitle)
        }
    }

    struct StationValue: Codable, Equatable, Sendable {
        var name, iconName, colorHex: String
        var order: Int
        var onlyUnplayed, onlyDownloaded, onlyAdFree, onlyStarred: Bool
        var withinDays, maxMinutes, minMinutes: Int
        var showFeedURLs: [String]
        var sortRaw: String
        var perShow: Int
        var groupByShow: Bool
        var manualEpisodeGUIDs: [String]

        init(_ f: SmartFilter) {
            name = f.name; iconName = f.iconName; colorHex = f.colorHex; order = f.order
            onlyUnplayed = f.onlyUnplayed; onlyDownloaded = f.onlyDownloaded; onlyAdFree = f.onlyAdFree; onlyStarred = f.onlyStarred
            withinDays = f.withinDays; maxMinutes = f.maxMinutes; minMinutes = f.minMinutes
            showFeedURLs = f.showFeedURLs; sortRaw = f.sortRaw; perShow = f.perShow; groupByShow = f.groupByShow
            manualEpisodeGUIDs = f.manualEpisodeGUIDs
        }

        func apply(to f: SmartFilter) {
            f.iconName = iconName; f.colorHex = colorHex; f.order = order
            f.onlyUnplayed = onlyUnplayed; f.onlyDownloaded = onlyDownloaded; f.onlyAdFree = onlyAdFree; f.onlyStarred = onlyStarred
            f.withinDays = withinDays; f.maxMinutes = maxMinutes; f.minMinutes = minMinutes
            f.showFeedURLs = showFeedURLs; f.sortRaw = sortRaw; f.perShow = perShow; f.groupByShow = groupByShow
            f.manualEpisodeGUIDs = manualEpisodeGUIDs
        }
    }

    struct CutValue: Codable, Equatable, Sendable {
        var start, end: Double
        var kindRaw, sponsor, origin, deliveryRaw, detailRaw, detectedKindRaw, containsRaw: String
        var verdict: String
        var locked: Bool
        var detectedStart, detectedEnd: Double
        var confidence: Int
        /// Pass 79: why a rejected cut was not an ad (`AdSegment.notAdReasonRaw`).
        /// Absent in records from earlier builds, which ignore it in newer ones.
        var notAdReason: String?

        init(_ s: AdSegment) {
            start = s.start; end = s.end; kindRaw = s.kindRaw; sponsor = s.sponsor; origin = s.origin
            deliveryRaw = s.deliveryRaw; detailRaw = s.detailRaw; detectedKindRaw = s.detectedKindRaw
            containsRaw = s.containsRaw; verdict = s.userVerdict.rawValue; locked = s.isLocked
            detectedStart = s.detectedStart; detectedEnd = s.detectedEnd; confidence = s.confidence
            notAdReason = s.notAdReasonRaw.isEmpty ? nil : s.notAdReasonRaw
        }

        private enum CodingKeys: String, CodingKey {
            case start, end, kindRaw, sponsor, origin, deliveryRaw, detailRaw, detectedKindRaw, containsRaw
            case verdict, locked, detectedStart, detectedEnd, confidence, notAdReason
        }

        /// Pass 79: decoded field by field so a record written before Pass 79
        /// (no `notAdReason`) reads back unchanged.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            start = try c.decode(Double.self, forKey: .start); end = try c.decode(Double.self, forKey: .end)
            kindRaw = try c.decode(String.self, forKey: .kindRaw); sponsor = try c.decode(String.self, forKey: .sponsor)
            origin = try c.decode(String.self, forKey: .origin)
            deliveryRaw = try c.decode(String.self, forKey: .deliveryRaw)
            detailRaw = try c.decode(String.self, forKey: .detailRaw)
            detectedKindRaw = try c.decode(String.self, forKey: .detectedKindRaw)
            containsRaw = try c.decode(String.self, forKey: .containsRaw)
            verdict = try c.decode(String.self, forKey: .verdict); locked = try c.decode(Bool.self, forKey: .locked)
            detectedStart = try c.decode(Double.self, forKey: .detectedStart)
            detectedEnd = try c.decode(Double.self, forKey: .detectedEnd)
            confidence = try c.decode(Int.self, forKey: .confidence)
            notAdReason = try c.decodeIfPresent(String.self, forKey: .notAdReason)
        }

        func make() -> AdSegment {
            let s = AdSegment(start: start, end: end, sponsor: sponsor, confidence: confidence)
            s.kindRaw = kindRaw; s.origin = origin; s.deliveryRaw = deliveryRaw; s.detailRaw = detailRaw
            s.detectedKindRaw = detectedKindRaw; s.containsRaw = containsRaw
            s.userVerdict = UserVerdict(rawValue: verdict) ?? .unreviewed
            s.isLocked = locked; s.detectedStart = detectedStart; s.detectedEnd = detectedEnd
            if s.userVerdict == .notAnAd { s.notAdReasonRaw = notAdReason ?? "" }
            return s
        }
    }

    /// Pass 51: ads one device found and nobody reviewed — so the other
    /// device can skip them before it finds its own. Only the times and kind,
    /// with the length of the copy they were found in and the finder's version.
    struct FoundValue: Codable, Equatable, Sendable {
        struct Cut: Codable, Equatable, Sendable { var s, e: Double; var k: String }
        var length: Double
        var version: Int
        var cuts: [Cut]

        init(length: Double, version: Int, cuts: [Cut]) {
            self.length = length; self.version = version; self.cuts = cuts
        }

        init(_ episode: Episode) {
            self.init(length: episode.audioFileLength, version: episode.detectorVersion,
                      cuts: episode.adSegments.sorted { $0.start < $1.start }.map { Cut(s: $0.start, e: $0.end, k: $0.kindRaw) })
        }
    }

    struct CutsValue: Codable, Equatable, Sendable {
        var cuts: [CutValue]
        var correctionLog: Data?

        init(cuts: [CutValue], correctionLog: Data?) {
            self.cuts = cuts; self.correctionLog = correctionLog
        }

        init(_ episode: Episode) {
            self.init(cuts: episode.adSegments.sorted { $0.start < $1.start }.map(CutValue.init),
                      correctionLog: episode.correctionLogData)
        }
    }

    // MARK: Sync

    /// Pass 60 (his 7 Nov export: three 4-s stalls as PodSkipper went to the
    /// background, right after "Cloudflare sync: sent 39"): what this device
    /// holds, as plain values, read off the main thread from the saved
    /// library (`CloudRecordsBuilder`) — every show, bookmark and station,
    /// the cuts of up to 200 reviewed episodes and the found ads of up to 150
    /// — where it used to be read on the main thread.
    struct Snapshot: Sendable {
        var settings: [String: [String: SettingValue]] = [:]
        var shows: [String: ShowValue] = [:]
        var bookmarks: [String: BookmarkValue] = [:]
        var stations: [String: StationValue] = [:]
        var cuts: [String: CutsValue] = [:]
        var found: [String: FoundValue] = [:]
    }

    /// Another device's record, to apply here.
    enum Change: Sendable {
        case settings([String: SettingValue]?)
        case show(ShowValue?)
        case bookmark(BookmarkValue?)
        case station(StationValue?)
        case cuts(CutsValue?)
        case found(FoundValue?)
    }

    struct Pending: Sendable {
        var kind: Kind
        var id: String
        var change: Change
        /// Their record's time and digest, for the ledger once applied.
        var at: Date
        var digest: String?
        /// This device's record when the snapshot was read: if it changed
        /// since (he edited it while the sync ran), it isn't overwritten.
        var localDigest: String?
    }

    /// The decisions, made off the main thread: what to apply here; what
    /// to send has been written to the store already.
    struct Prepared: @unchecked Sendable {
        var pending: [Pending]
        var outcome: Outcome
        var ledger: Ledger
        /// Reviewed episodes whose cuts this device sent or holds.
        var localCuts: Set<String>
        var builtOffMain: Bool
    }

    static func bookmarkID(_ guid: String, _ t: Double) -> String { guid + "@" + String(format: "%.1f", t) }

    /// This device's records, from `context` (the builder's own). Pass 93: throws when the library can't be read. "None" would
    /// say every bookmark and station was deleted here, and the other device would delete its own.
    static func snapshot(_ context: ModelContext, defaults: UserDefaults) throws -> Snapshot {
        var s = Snapshot()
        s.settings = settingsSnapshot(defaults).map { ["app": $0] } ?? [:]
        let podcasts = try context.fetch(FetchDescriptor<Podcast>())
        s.shows = Dictionary(podcasts.map { ($0.feedURL, ShowValue($0)) }, uniquingKeysWith: { a, _ in a })
        let bookmarks = try context.fetch(FetchDescriptor<Bookmark>())
        s.bookmarks = Dictionary(bookmarks.map { (bookmarkID($0.episodeGUID, $0.timestamp), BookmarkValue($0)) },
                                 uniquingKeysWith: { a, _ in a })
        let stations = try context.fetch(FetchDescriptor<SmartFilter>())
        s.stations = Dictionary(stations.map { ($0.name, StationValue($0)) }, uniquingKeysWith: { a, _ in a })
        // Cuts of reviewed episodes, most recent first, capped.
        var reviewed = FetchDescriptor<Episode>(predicate: #Predicate { $0.correctionLogData != nil },
                                                sortBy: [SortDescriptor(\.lastProcessedAt, order: .reverse)])
        reviewed.fetchLimit = cutsLimit
        let reviewedEpisodes = try context.fetch(reviewed).filter { $0.adSegments.contains(where: \.isReviewed) }
        s.cuts = Dictionary(reviewedEpisodes.map { ($0.guid, CutsValue($0)) }, uniquingKeysWith: { a, _ in a })
        // Pass 51: found ads of episodes nobody has reviewed.
        var processed = FetchDescriptor<Episode>(predicate: #Predicate { $0.lastProcessedAt != nil && $0.audioFileLength > 0 },
                                                 sortBy: [SortDescriptor(\.lastProcessedAt, order: .reverse)])
        processed.fetchLimit = foundLimit * 2
        let foundLocal = try context.fetch(processed)
            .filter { $0.detectorVersion == AdDetector.version && !$0.adSegments.isEmpty
                      && !$0.adSegments.contains(where: \.isReviewed) }
            .prefix(foundLimit)
        s.found = Dictionary(foundLocal.map { ($0.guid, FoundValue($0)) }, uniquingKeysWith: { a, _ in a })
        return s
    }

    /// Every kind: which of the other devices' records to apply here, and
    /// this device's changes written to the store.
    static func decide(_ s: Snapshot, store: Store, ledger: Ledger, now: Date, outcome: inout Outcome) -> [Pending] {
        var pending: [Pending] = []
        pending += merge(.settings, local: s.settings, store: store, ledger: ledger, now: now, outcome: &outcome,
                         conflictKeepsLocal: false, wrap: Change.settings)
        pending += merge(.shows, local: s.shows, store: store, ledger: ledger, now: now, outcome: &outcome,
                         conflictKeepsLocal: false, tombstones: false, wrap: Change.show)
        pending += merge(.bookmarks, local: s.bookmarks, store: store, ledger: ledger, now: now, outcome: &outcome,
                         conflictKeepsLocal: false, wrap: Change.bookmark)
        pending += merge(.stations, local: s.stations, store: store, ledger: ledger, now: now, outcome: &outcome,
                         conflictKeepsLocal: false, wrap: Change.station)
        pending += merge(.cuts, local: s.cuts, store: store, ledger: ledger, now: now, outcome: &outcome,
                         conflictKeepsLocal: true, tombstones: false, wrap: Change.cuts)
        // Applied only to an episode this device hasn't looked for ads in,
        // whose copy (when it has measured one) is the same length, and only
        // from the same finder; this device's own search replaces them.
        pending += merge(.found, local: s.found, store: store, ledger: ledger, now: now, outcome: &outcome,
                         conflictKeepsLocal: false, tombstones: false, wrap: Change.found)
        return pending
    }

    /// Brings in what other devices changed, then sends what changed here.
    ///
    /// Pass 60: the library is read and the decisions made in
    /// `CloudRecordsBuilder` (a plain actor with its own context — off the
    /// main thread); only applying another device's records happens here,
    /// `batch` at a time, letting the main thread draw between batches.
    @MainActor
    static func sync(context: ModelContext, store: Store, defaults: UserDefaults = .standard,
                     now: Date = .now, batch: Int = 25,
                     read: @escaping @Sendable (ModelContext, UserDefaults) throws -> Snapshot = { try CloudRecords.snapshot($0, defaults: $1) }) async -> Outcome {
        // The builder reads what is saved: his edits pending here first.
        context.saveOrReport()
        let prepared = await CloudRecordsBuilder(container: context.container)
            .prepare(store: store, defaults: defaults, now: now, read: read)
        if prepared.outcome.unread != nil { return prepared.outcome }
        var outcome = prepared.outcome
        var applier = Applier(context: context, defaults: defaults, localCuts: prepared.localCuts)
        for (index, item) in prepared.pending.enumerated() {
            // A real turn of the main run loop between batches (a yield can
            // resume before the screen gets one).
            if index > 0, index.isMultiple(of: max(1, batch)) { try? await Task.sleep(for: .milliseconds(1)) }
            switch applier.apply(item) {
            case .applied:
                outcome.records.append(.init(kind: item.kind, id: item.id, digest: item.digest ?? "deleted"))
                prepared.ledger.set(item.kind, item.id, digest: item.digest, at: item.at)
                outcome.applied[item.kind, default: 0] += 1
            case .keptHere:
                prepared.ledger.set(item.kind, item.id, digest: item.digest, at: item.at)
                outcome.applied[item.kind, default: 0] += 1
                outcome.conflictsKeptHere += 1
            case .waiting:
                outcome.waiting += 1
            case .changedHereSince:
                // Sent with the next sync, as a change made here.
                if item.kind == .cuts { outcome.conflictsKeptHere += 1 }
            }
        }
        if applier.touched { context.saveOrReport() }
        QueueSync.sync(context, store: store, defaults: defaults, now: now, outcome: &outcome)
        prepared.ledger.save()
        if applier.touched { LibraryTotals.shared.invalidate() }
        outcome.settingsChanged = applier.settingsChanged
        outcome.builtOffMain = prepared.builtOffMain
        outcome.batches = prepared.pending.isEmpty ? 0 : (prepared.pending.count + max(1, batch) - 1) / max(1, batch)
        return outcome
    }

    /// Applies another device's records to the main context, one at a
    /// time (shows, bookmarks and stations looked up once per sync).
    @MainActor
    struct Applier {
        enum Result { case applied, keptHere, waiting, changedHereSince }
        let context: ModelContext
        let defaults: UserDefaults
        let localCuts: Set<String>
        private(set) var settingsChanged = false
        private(set) var touched = false
        private var shows: [String: Podcast]?
        private var bookmarks: [String: Bookmark]?
        private var stations: [String: SmartFilter]?

        init(context: ModelContext, defaults: UserDefaults, localCuts: Set<String>) {
            self.context = context
            self.defaults = defaults
            self.localCuts = localCuts
        }

        private mutating func show(_ feed: String) throws -> Podcast? {
            if shows == nil {
                shows = Dictionary(try context.fetch(FetchDescriptor<Podcast>()).map { ($0.feedURL, $0) },
                                   uniquingKeysWith: { a, _ in a })
            }
            return shows?[feed]
        }

        private mutating func bookmark(_ id: String) throws -> Bookmark? {
            if bookmarks == nil {
                bookmarks = Dictionary(try context.fetch(FetchDescriptor<Bookmark>())
                    .map { (CloudRecords.bookmarkID($0.episodeGUID, $0.timestamp), $0) }, uniquingKeysWith: { a, _ in a })
            }
            return bookmarks?[id]
        }

        private mutating func station(_ name: String) throws -> SmartFilter? {
            if stations == nil {
                stations = Dictionary(try context.fetch(FetchDescriptor<SmartFilter>()).map { ($0.name, $0) },
                                      uniquingKeysWith: { a, _ in a })
            }
            return stations?[name]
        }

        /// Whether this device's record changed after the snapshot was read.
        private mutating func changedSince(_ item: Pending) throws -> Bool {
            guard let before = item.localDigest else { return false }
            let now: String?
            switch item.change {
            case .settings: now = CloudRecords.settingsSnapshot(defaults).map { Ledger.digest($0) }
            case .show: now = try show(item.id).map { Ledger.digest(ShowValue($0)) }
            case .bookmark: now = try bookmark(item.id).map { Ledger.digest(BookmarkValue($0)) }
            case .station: now = try station(item.id).map { Ledger.digest(StationValue($0)) }
            case .cuts: now = CloudRecords.episode(item.id, context).map { Ledger.digest(CutsValue($0)) }
            case .found: return false   // `takesFound` guards anything found or corrected here
            }
            return now != before
        }

        mutating func apply(_ item: Pending) -> Result {
            // The library couldn't be read just now: the next sync applies it.
            do { return try applied(item) } catch { return .waiting }
        }

        private mutating func applied(_ item: Pending) throws -> Result {
            if try changedSince(item) { return .changedHereSince }
            switch item.change {
            case .settings(let value):
                guard let value else { return .applied }
                CloudRecords.applySettings(value, defaults)
                settingsChanged = true
                return .applied
            case .show(let value):
                guard let value else { return .applied }
                guard let target = try show(item.id) else { return .waiting }
                value.apply(to: target)
                touched = true
                return .applied
            case .bookmark(let value):
                if let value {
                    if let existing = try bookmark(item.id) {
                        existing.note = value.note
                    } else {
                        guard let episode = CloudRecords.episode(value.guid, context) else { return .waiting }
                        let made = Bookmark(timestamp: value.timestamp, note: value.note, episode: episode)
                        made.createdAt = value.createdAt
                        context.insert(made)
                        bookmarks?[item.id] = made
                    }
                } else if let existing = try bookmark(item.id) {
                    context.delete(existing)
                    bookmarks?[item.id] = nil
                }
                touched = true
                return .applied
            case .station(let value):
                if let value {
                    if let existing = try station(item.id) {
                        value.apply(to: existing)
                    } else {
                        let made = SmartFilter(name: value.name)
                        value.apply(to: made)
                        context.insert(made)
                        stations?[item.id] = made
                    }
                } else if let existing = try station(item.id) {
                    context.delete(existing)
                    stations?[item.id] = nil
                }
                touched = true
                return .applied
            case .cuts(let value):
                guard let value else { return .applied }
                guard let target = CloudRecords.episode(item.id, context) else { return .waiting }
                // Never over his corrections made here (merge() checks they
                // haven't changed since the last sync; this guards the first one).
                if target.adSegments.contains(where: \.isReviewed), !localCuts.contains(item.id) { return .keptHere }
                for segment in target.adSegments { context.delete(segment) }
                for cut in value.cuts {
                    let segment = cut.make()
                    segment.episode = target
                    context.insert(segment)
                }
                target.correctionLogData = value.correctionLog
                touched = true
                return .applied
            case .found(let value):
                guard let value else { return .applied }
                guard let target = CloudRecords.episode(item.id, context) else { return .waiting }
                guard CloudRecords.takesFound(value, into: target) else { return .applied }
                // Pass 87: the same cuts already here are left alone (no
                // delete, insert, save or redraw for nothing).
                let have = target.adSegments.map { [$0.start, $0.end] }.sorted { $0[0] < $1[0] }
                let want = value.cuts.map { [$0.s, $0.e] }.sorted { $0[0] < $1[0] }
                if have == want, target.audioFileLength == value.length,
                   Set(target.adSegments.map(\.kindRaw)) == Set(value.cuts.map(\.k)) { return .applied }
                for old in target.adSegments { context.delete(old) }   // only earlier synced ones
                for cut in value.cuts {
                    let segment = AdSegment(start: cut.s, end: cut.e)
                    segment.kindRaw = cut.k
                    segment.origin = CloudRecords.syncedOrigin
                    segment.episode = target
                    context.insert(segment)
                }
                // The stream and the file are checked against this length.
                target.audioFileLength = value.length
                touched = true
                return .applied
            }
        }
    }

    /// Marks cuts that came from another device's search.
    static let syncedOrigin = "synced"

    /// Whether another device's found ads may go into this episode: nothing
    /// has been found or corrected here (earlier synced ones are replaced),
    /// the finder is the same, and any copy this device has measured is the
    /// same length — a host that stitches ads in per download sends copies
    /// of different lengths.
    static func takesFound(_ value: FoundValue, into episode: Episode) -> Bool {
        guard episode.lastProcessedAt == nil, value.version == AdDetector.version, value.length > 0 else { return false }
        if episode.adSegments.contains(where: { $0.isReviewed || $0.origin != syncedOrigin }) { return false }
        if episode.audioFileLength > 0, abs(episode.audioFileLength - value.length) > 2 { return false }
        return true
    }

    /// One kind: newer remote records not changed here are returned to be
    /// applied; records changed here are sent. Pass 60: runs off the main
    /// thread; the applying (and its ledger entries) happens on it after.
    private static func merge<Value: Codable & Equatable>(
        _ kind: Kind, local: [String: Value], store: Store, ledger: Ledger, now: Date, outcome: inout Outcome,
        conflictKeepsLocal: Bool, tombstones: Bool = true, wrap: (Value?) -> Change
    ) -> [Pending] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var remote: [String: Stamped<Value>] = [:]
        if let data = store.data(forKey: kind.key), !data.isEmpty {
            // There but unreadable (damaged, or a newer version's): left as it is, not replaced by this device's records alone.
            guard let read = try? decoder.decode([String: Stamped<Value>].self, from: data) else {
                outcome.unreadKinds.append(kind)
                return []
            }
            remote = read
        }
        var remoteChanged = false
        var pending: [Pending] = []
        for id in Set(remote.keys).union(local.keys).union(ledger.ids(kind)).sorted() {
            let current = local[id]
            let known = ledger.entry(kind, id)
            let digest = current.map(Ledger.digest)
            let changedHere = known == nil ? current != nil : known?.digest != digest
            if let theirs = remote[id], theirs.at > (known?.at ?? .distantPast) {
                // First sync on this device: the cloud's record is the
                // history, except corrections made here, which stay.
                let editedHere = known == nil ? (current != nil && conflictKeepsLocal) : changedHere
                if editedHere, current != nil {
                    // Both changed since the last sync: this device's stays.
                    if conflictKeepsLocal { outcome.conflictsKeptHere += 1 }
                } else {
                    pending.append(Pending(kind: kind, id: id, change: wrap(theirs.deleted ? nil : theirs.value),
                                           at: theirs.at, digest: theirs.value.map(Ledger.digest), localDigest: digest))
                    continue
                }
            }
            guard changedHere else { continue }
            // Pass 87 (his 5–13 Dec export: "received 56 … received 23", the
            // same found ads, 420 times in eight days): a kind without
            // tombstones has nothing to send for a record missing here — and
            // a record applied from another device is often missing from
            // this device's own snapshot (found ads go only into episodes not
            // searched here, which the snapshot leaves out). Dropping its
            // ledger entry made the next sync apply it again, deleting and
            // re-inserting every cut, saving and redrawing the library each
            // time. The entry stays; only a real change here is sent.
            if current == nil && !tombstones { continue }
            remote[id] = Stamped(at: now, deleted: current == nil, value: current)
            ledger.set(kind, id, digest: digest, at: now)
            remoteChanged = true
            outcome.sent[kind, default: 0] += 1
        }
        // Tombstones older than a month have reached every device that syncs.
        let monthAgo = now.addingTimeInterval(-30 * 86_400)
        let before = remote.count
        remote = remote.filter { !$0.value.deleted || $0.value.at > monthAgo }
        if remote.count != before { remoteChanged = true }
        guard remoteChanged else { return pending }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard var data = try? encoder.encode(remote) else { return pending }
        // Within iCloud's limits: the oldest records go first if too big.
        if data.count > byteBudget / (kind == .cuts ? 1 : 4) {
            let sorted = remote.sorted { $0.value.at > $1.value.at }
            var kept = sorted
            while let encoded = try? encoder.encode(Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })),
                  encoded.count > byteBudget / (kind == .cuts ? 1 : 4), kept.count > 1 {
                kept.removeLast(max(1, kept.count / 10))
                data = encoded
            }
            outcome.skippedForSize += sorted.count - kept.count
            data = (try? encoder.encode(Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) }))) ?? data
        }
        store.setData(data, forKey: kind.key)
        return pending
    }

    static func episode(_ guid: String, _ context: ModelContext) -> Episode? {
        var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// A setting's value, typed so the same settings always encode the same.
    enum SettingValue: Codable, Equatable, Sendable {
        case bool(Bool), number(Double), text(String), numbers([Double])

        init?(_ any: Any) {
            switch any {
            case let v as Bool where CFGetTypeID(v as CFTypeRef) == CFBooleanGetTypeID(): self = .bool(v)
            case let v as NSNumber: self = .number(v.doubleValue)
            case let v as String: self = .text(v)
            case let v as [Double]: self = .numbers(v)
            case let v as [NSNumber]: self = .numbers(v.map(\.doubleValue))
            default: return nil
            }
        }

        var object: Any {
            switch self {
            case .bool(let v): v
            case .number(let v): v
            case .text(let v): v
            case .numbers(let v): v
            }
        }
    }

    static func settingsSnapshot(_ defaults: UserDefaults) -> [String: SettingValue]? {
        var values: [String: SettingValue] = [:]
        for key in settingKeys { if let raw = defaults.object(forKey: key), let value = SettingValue(raw) { values[key] = value } }
        return values.isEmpty ? nil : values
    }

    static func applySettings(_ values: [String: SettingValue], _ defaults: UserDefaults) {
        for key in settingKeys { if let value = values[key] { defaults.set(value.object, forKey: key) } }
    }

    /// What this device last synced, per record: a digest and the time.
    /// Pass 60: filled off the main thread, then handed to it (one sync at a
    /// time, never both at once).
    final class Ledger: @unchecked Sendable {
        struct Entry: Codable { var digest: String?; var at: Date }
        private let defaults: UserDefaults
        private var all: [String: [String: Entry]]
        private static let key = "cloudRecords.ledger.v1"

        /// Pass 37: the ledger as last saved, so a save still queued for
        /// the settings store (`PreferenceWriter`) is what the next sync reads.
        /// Only for the app's own settings store; others (tests) are written
        /// and read directly.
        /// Read by the builder off the main thread, written on it.
        nonisolated(unsafe) private static var saved: [String: [String: Entry]]?
        private static let savedLock = NSLock()

        init(defaults: UserDefaults) {
            self.defaults = defaults
            if defaults === UserDefaults.standard, let saved = Self.savedLock.withLock({ Self.saved }) {
                all = saved
            } else {
                let decoder = JSONDecoder()
                all = defaults.data(forKey: Self.key).flatMap { try? decoder.decode([String: [String: Entry]].self, from: $0) } ?? [:]
            }
        }
        func ids(_ kind: Kind) -> Set<String> { Set(all[kind.rawValue]?.keys.map { $0 } ?? []) }
        func entry(_ kind: Kind, _ id: String) -> Entry? { all[kind.rawValue]?[id] }
        func set(_ kind: Kind, _ id: String, digest: String?, at: Date) { all[kind.rawValue, default: [:]][id] = Entry(digest: digest, at: at) }
        func remove(_ kind: Kind, _ id: String) { all[kind.rawValue]?[id] = nil }
        /// Pass 96: nothing synced yet, as on a new device (`LostLibrary`).
        static func forget(_ defaults: UserDefaults) {
            if defaults === UserDefaults.standard {
                savedLock.withLock { saved = nil }
                PreferenceWriter.flush()
            }
            defaults.removeObject(forKey: key)
        }
        func save() {
            let data = try? JSONEncoder().encode(all)
            if defaults === UserDefaults.standard {
                Self.savedLock.withLock { Self.saved = all }
                PreferenceWriter.set(data, forKey: Self.key)
            } else {
                defaults.set(data, forKey: Self.key)
            }
        }

        static func digest<Value: Encodable>(_ value: Value) -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(value) else { return "" }
            // FNV-1a, 64 bits: a change detector, not security.
            var hash: UInt64 = 0xcbf29ce484222325
            for byte in data { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
            return String(hash, radix: 16) + ":" + String(data.count)
        }
    }
}

/// Pass 60: reads the library and decides what to send and apply, off the
/// main thread. A plain actor with its own context (an `@ModelActor`'s work
/// ran on the main thread here: see `LibraryIndex`); the context is made and
/// used only inside `prepare`.
actor CloudRecordsBuilder {
    private let container: ModelContainer

    init(container: ModelContainer) { self.container = container }

    func prepare(store: CloudRecords.Store, defaults: UserDefaults, now: Date,
                 read: @Sendable (ModelContext, UserDefaults) throws -> CloudRecords.Snapshot) -> CloudRecords.Prepared {
        let offMain = pthread_main_np() == 0
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let ledger = CloudRecords.Ledger(defaults: defaults)
        var outcome = CloudRecords.Outcome()
        let snapshot: CloudRecords.Snapshot
        do { snapshot = try read(context, defaults) } catch {
            outcome.unread = "the library (" + error.localizedDescription + ")"
            return CloudRecords.Prepared(pending: [], outcome: outcome, ledger: ledger, localCuts: [], builtOffMain: offMain)
        }
        let pending = CloudRecords.decide(snapshot, store: store, ledger: ledger, now: now, outcome: &outcome)
        return CloudRecords.Prepared(pending: pending, outcome: outcome, ledger: ledger,
                                     localCuts: Set(snapshot.cuts.keys), builtOffMain: offMain)
    }
}

extension NSUbiquitousKeyValueStore: CloudRecords.Store {
    func setData(_ data: Data?, forKey key: String) { set(data, forKey: key) }
}
