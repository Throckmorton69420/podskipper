import Foundation
import Observation
import SwiftData

/// All heavy library work, off the main thread, in its own database context.
///
/// Reported after the build that started storing whole catalogues: the app
/// froze, scrolling stuttered, the phone got hot, the battery drained, and it
/// crashed a couple of times. The cause was this work running on the main
/// thread — the thread that draws the screen:
///
/// - Filling in every show's back catalogue inserted tens of thousands of
///   episodes through the main context in one go, then saved them all at once.
///   A crash part-way (memory) meant the "done" flag was never written, so it
///   started over on every launch.
/// - Library totals and each show's counts walked every episode in the store,
///   on the main thread, every time anything changed — and the show counts
///   expired every 0.75 s, so any screen showing them redid it constantly.
///
/// Now both happen here: an actor with its own context, saving in small
/// batches, one show at a time, resuming where it left off (each show records
/// `catalogueIndexedAt` when done). The main context picks up saved changes
/// automatically; screens read the published results from
/// `LibraryIndexStatus`, never compute them.
///
/// Pass 41: a plain actor, not `@ModelActor`. Instruments (simulator, iOS
/// 27) showed every `@ModelActor` call here running on the main thread —
/// each counts pass ~450 ms, a launch feed refresh's merges ~1.9 s, most of
/// a pass, with his found-ads episodes as downloads — and creating it off
/// the main thread didn't change that. A plain actor runs on the shared
/// background pool; its context is used only from inside it.
actor LibraryIndex {
    nonisolated let modelContainer: ModelContainer
    let modelContext: ModelContext
    /// Rows `dropTextKeptInFiles` passed over since the app opened: their transcript's file can't be read.
    private var textWithoutFile = 0

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        self.modelContext = context
    }

    struct Counts: Sendable, Equatable {
        var unplayed = 0
        var ready = 0
        var published = 0
        var total = 0
        var newest: Date?
        var newSinceSeen = 0
        /// Apple-style New episodes (see `NewEpisodeRules`).
        var new = 0
        var latestListenedPublishedAt: Date?
        var newSinceLatestListened = 0
        /// Seconds actually listened to across the show, for recommendations.
        var listened: Double = 0
    }

    struct Totals: Sendable, Equatable {
        var downloaded = 0
        var starred = 0
        var unplayed = 0
        var ready = 0
        var adsRemoved = 0
        var secondsSaved: Double = 0
        /// Episodes in ad-free feeds, and how many shows have one.
        var published = 0
        var feeds = 0
        /// Timestamps saved with Bookmark (Library → Bookmarks).
        var bookmarks = 0
    }

    struct Progress: Sendable {
        var showsDone: Int
        var showsTotal: Int
        var current: String
        var episodesAdded: Int
    }

    struct MergeResult: Sendable {
        var added = 0
        var freshIDs: [PersistentIdentifier] = []
        /// Pass 58 (L21): why a save failed, in the store's words. Nil when
        /// every save went in. After a failure the unsaved part is rolled
        /// back — `added` and `freshIDs` cover only episodes really stored,
        /// and a show is not marked complete — so the next pass retries it.
        var saveError: String?
    }

    /// Pass 58 (L21): a failed save no longer passes as done. The context's
    /// unsaved changes are thrown away (they would otherwise ride along with
    /// some later, unrelated save, marker included), and the result says
    /// what was stored and why the rest wasn't.
    private func saveFailed(_ error: Error, _ result: inout MergeResult, stored: [Episode], cutoff: Date?) {
        modelContext.rollback()
        result.added = stored.count
        result.saveError = error.localizedDescription
        if let cutoff {
            result.freshIDs = stored.filter { $0.publishedAt > cutoff }.map(\.persistentModelID)
        }
    }

    /// Whether an episode with this guid is already stored anywhere. A failed
    /// count counts as "yes": inserting a guid that belongs to another show
    /// would move that episode (`Episode.guid` is unique).
    private func guidTaken(_ guid: String) -> Bool {
        var probe = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
        probe.fetchLimit = 1
        return ((try? modelContext.fetchCount(probe)) ?? 1) > 0
    }

    // MARK: Catalogue

    /// Merge one parsed feed into a show. Batched saves keep memory flat.
    func merge(_ feed: ParsedFeed, into podcastID: PersistentIdentifier, markComplete: Bool) -> MergeResult {
        guard let podcast = modelContext.model(for: podcastID) as? Podcast else { return MergeResult() }
        var result = MergeResult()
        let cutoff = podcast.lastRefreshed

        // Only this show's guids, and a store-wide check per candidate —
        // `Episode.guid` is unique across the store, so a guid that belongs to
        // another show must not be inserted here (it would move that episode).
        let existing = Set(podcast.episodes.map(\.guid))
        if !feed.people.isEmpty { podcast.people = feed.people.joined(separator: "|") }
        // Video versions and named people can be added to a feed after an
        // episode was first stored; bring those across on every merge.
        // The same for the explicit rating and the bonus / trailer type,
        // which episodes stored before these were read do not have.
        let extras = Dictionary(feed.items.filter {
                                    $0.videoURL != nil || !$0.people.isEmpty
                                    || $0.explicit == true || !$0.episodeType.isEmpty
                                }
                                .map { ($0.guid, $0) }, uniquingKeysWith: { a, _ in a })
        if !extras.isEmpty {
            for episode in podcast.episodes {
                guard let item = extras[episode.guid] else { continue }
                if episode.videoURL != item.videoURL { episode.videoURL = item.videoURL }
                let joined = item.people.joined(separator: "|")
                if episode.people != joined { episode.people = joined }
                let explicit = item.explicit ?? false
                if episode.isExplicit != explicit { episode.isExplicit = explicit }
                if episode.episodeType != item.episodeType { episode.episodeType = item.episodeType }
            }
        }
        var pending = 0
        var inserted: [Episode] = []
        var stored: [Episode] = []
        // First merge of a show = the moment it was followed: only its newest episode is New.
        let firstMerge = cutoff == nil
        let latestAtFollow = feed.items.map(\.publishedAt).max()
        for item in feed.items where !item.guid.isEmpty && !existing.contains(item.guid) {
            if guidTaken(item.guid) { continue }

            let episode = Episode(item: item)
            episode.podcast = podcast
            episode.isNew = NewEpisodeRules.startsNew(
                publishedAt: episode.publishedAt, followedAt: podcast.dateAdded,
                isLatestAtFollow: firstMerge && latestAtFollow != nil && episode.publishedAt == latestAtFollow,
                showArchived: podcast.isArchived)
            modelContext.insert(episode)
            inserted.append(episode)
            result.added += 1
            pending += 1
            if pending >= 50 {
                do { try modelContext.save() } catch {
                    saveFailed(error, &result, stored: stored, cutoff: cutoff)
                    return result
                }
                stored += inserted
                inserted.removeAll()
                pending = 0
            }
        }
        podcast.lastRefreshed = .now
        if markComplete { podcast.catalogueIndexedAt = .now }
        do { try modelContext.save() } catch {
            saveFailed(error, &result, stored: stored, cutoff: cutoff)
            return result
        }
        stored += inserted
        // The identifiers only after the save. Read before it, an episode
        // inserted since the last batch save still had its temporary
        // identifier, which names nothing once saved; the main context's
        // `model(for:)` then handed back an empty shell and reading it
        // crashed the app (his crash log, 23–28 Sep: every one was here,
        // right after a new episode came out).
        if let cutoff {
            for episode in stored where episode.publishedAt > cutoff {
                result.freshIDs.append(episode.persistentModelID)
            }
        }
        return result
    }

    /// Bring Apple's catalog into a show (see `AppleCatalog`): the host's
    /// video stream and the clean length for episodes already here, and every
    /// episode the feed no longer lists, back as far as Apple goes.
    func mergeCatalog(_ items: [AppleCatalog.Item], into podcastID: PersistentIdentifier) -> MergeResult {
        guard let podcast = modelContext.model(for: podcastID) as? Podcast, !items.isEmpty else { return MergeResult() }
        var result = MergeResult()
        var byGuid: [String: Episode] = [:]
        var byTitle: [String: Episode] = [:]
        // Pass 58 (L21): a title stands in for a guid only when it names one
        // episode on each side. Reruns, "Best of" and bonus episodes repeat
        // titles; matching those wrote one episode's length and video onto
        // another, or skipped adding a real older one.
        var showTitles: [String: Int] = [:]
        for episode in podcast.episodes { showTitles[AppleCatalog.plain(episode.title), default: 0] += 1 }
        var appleTitles: [String: Int] = [:]
        for item in items { appleTitles[AppleCatalog.plain(item.title), default: 0] += 1 }
        for episode in podcast.episodes {
            byGuid[episode.guid] = episode
            let title = AppleCatalog.plain(episode.title)
            if showTitles[title] == 1, appleTitles[title] == 1 { byTitle[title] = episode }
        }
        var pending = 0
        var inserted: [Episode] = []
        var stored: [Episode] = []
        for item in items {
            if let episode = byGuid[item.guid] ?? byTitle[AppleCatalog.plain(item.title)] {
                if item.duration > 0, episode.cleanDuration != item.duration { episode.cleanDuration = item.duration }
                if episode.videoURL == nil, let stream = item.videoStream, episode.publicVideoURL != stream {
                    episode.publicVideoURL = stream
                    episode.videoSourceRaw = VideoSourceResolver.Source.publicHLS.rawValue
                    episode.videoResolvedAt = .now
                }
                continue
            }
            // Older than the feed: add it, unless the guid lives in another show.
            guard !item.guid.isEmpty, let audio = item.audioURL, !audio.isEmpty else { continue }
            let guid = item.guid
            if guidTaken(guid) { continue }
            var parsed = ParsedItem()
            parsed.guid = guid
            parsed.title = item.title
            parsed.description = item.summary
            parsed.audioURL = audio
            parsed.publishedAt = item.published ?? .distantPast
            parsed.duration = item.duration
            parsed.artworkURL = item.artworkURL
            parsed.episodeNumber = item.episodeNumber
            parsed.explicit = item.isExplicit
            parsed.episodeType = item.kind == "full" ? "" : item.kind
            let episode = Episode(item: parsed)
            episode.cleanDuration = item.duration
            episode.fromAppleCatalog = true
            if let stream = item.videoStream {
                episode.publicVideoURL = stream
                episode.videoSourceRaw = VideoSourceResolver.Source.publicHLS.rawValue
                episode.videoResolvedAt = .now
            }
            episode.podcast = podcast
            modelContext.insert(episode)
            byGuid[guid] = episode
            inserted.append(episode)
            result.added += 1
            pending += 1
            if pending >= 50 {  // short saves: the main thread waits on the store while one is written (the watchdog kill, pass 20)
                do { try modelContext.save() } catch {
                    saveFailed(error, &result, stored: stored, cutoff: nil)
                    return result
                }
                stored += inserted
                inserted.removeAll()
                pending = 0
            }
        }
        do { try modelContext.save() } catch {
            saveFailed(error, &result, stored: stored, cutoff: nil)
            return result
        }
        return result
    }

    /// Shows whose back catalogue has not been indexed yet.
    func unindexedShows() -> [(PersistentIdentifier, String, String)] {
        let all = (try? modelContext.fetch(FetchDescriptor<Podcast>())) ?? []
        return all.filter { $0.catalogueIndexedAt == nil && !$0.isArchived }
            .map { ($0.persistentModelID, $0.feedURL, $0.title) }
    }

    func allShows() -> [(PersistentIdentifier, String, String)] {
        let all = (try? modelContext.fetch(FetchDescriptor<Podcast>())) ?? []
        return all.filter { !$0.isArchived }.map { ($0.persistentModelID, $0.feedURL, $0.title) }
    }

    /// How many shows have their whole catalogue in, for the progress line.
    func indexedSummary() -> (indexed: Int, total: Int) {
        let all = (try? modelContext.fetch(FetchDescriptor<Podcast>())) ?? []
        let live = all.filter { !$0.isArchived }
        return (live.filter { $0.catalogueIndexedAt != nil }.count, live.count)
    }

    // MARK: Counts

    /// Every show's counts and the library totals, in one pass.
    ///
    /// A throwaway context, so the twelve thousand rows it touches are released
    /// when it returns instead of staying registered in the actor's context,
    /// and only the columns the counts need are read — not descriptions or
    /// transcripts.
    func computeCounts() -> (perShow: [String: Counts], totals: Totals) {
        let context = ModelContext(modelContainer)
        var descriptor = FetchDescriptor<Episode>()
        descriptor.propertiesToFetch = [\.isPlayed, \.isArchived, \.processingState, \.publishedURL,
                                        \.localFilename, \.isStarred, \.publishedAt, \.secondsListened,
                                        \.isNew, \.playbackPosition, \.lastPlayedAt]
        descriptor.relationshipKeyPathsForPrefetching = [\.podcast]
        let episodes = (try? context.fetch(descriptor)) ?? []
        var perShow: [String: Counts] = [:]
        var totals = Totals()
        let downloaded = FileIndex.snapshot()
        for episode in episodes {
            let key = episode.podcast?.feedURL ?? ""
            var counts = perShow[key] ?? Counts()
            counts.total += 1
            counts.listened += episode.secondsListened
            if counts.newest == nil || episode.publishedAt > counts.newest! { counts.newest = episode.publishedAt }
            if let seen = episode.podcast?.lastSeenAt, episode.publishedAt > seen { counts.newSinceSeen += 1 }
            if episode.lastPlayedAt != nil,
               counts.latestListenedPublishedAt == nil || episode.publishedAt > (counts.latestListenedPublishedAt ?? .distantPast) {
                counts.latestListenedPublishedAt = episode.publishedAt
            }
            if episode.showsAsNew { counts.new += 1 }
            if !episode.isPlayed && !episode.isArchived { counts.unplayed += 1; totals.unplayed += 1 }
            if episode.processingState == .ready {
                counts.ready += 1
                totals.ready += 1
            }
            if episode.publishedURL != nil { counts.published += 1; totals.published += 1 }
            if let name = episode.localFilename, downloaded.contains(name) { totals.downloaded += 1 }
            if episode.isStarred { totals.starred += 1 }
            perShow[key] = counts
        }
        for episode in episodes {
            let key = episode.podcast?.feedURL ?? ""
            guard var counts = perShow[key] else { continue }
            let cutoff = counts.latestListenedPublishedAt ?? episode.podcast?.dateAdded ?? .distantPast
            if episode.publishedAt > cutoff {
                counts.newSinceLatestListened += 1
                perShow[key] = counts
            }
        }
        totals.feeds = perShow.values.filter { $0.published > 0 }.count
        totals.bookmarks = (try? context.fetchCount(FetchDescriptor<Bookmark>())) ?? 0
        // Ads straight from their own table rather than through each episode.
        let segments = (try? context.fetch(FetchDescriptor<AdSegment>())) ?? []
        for segment in segments where segment.userVerdict != .notAnAd && segment.episode != nil {
            totals.adsRemoved += 1
            totals.secondsSaved += segment.duration
        }
        return (perShow, totals)
    }

    // MARK: Searching what was said

    struct TranscriptHit: Sendable, Identifiable {
        let id: PersistentIdentifier
        let title: String
        let show: String
        let artwork: String?
        let snippet: String
        let at: Double
    }

    /// Whether a stored transcript can hold `needle`, without decoding it: only a plain-letter needle and a file of plain
    /// letters are ruled out, since "cafe" also finds "café" and quotes are written differently in the file.
    static func mayContain(_ needle: String, _ data: Data) -> Bool {
        func lower(_ b: UInt8) -> UInt8 { b >= 65 && b <= 90 ? b + 32 : b }
        let wanted = needle.utf8.map(lower)
        guard let first = wanted.first, wanted.allSatisfy({ $0 >= 32 && $0 < 127 && $0 != 34 && $0 != 47 && $0 != 92 }) else { return true }
        return data.withUnsafeBytes { bytes in
            for i in 0..<bytes.count {
                let b = bytes[i]
                if b >= 128 || b == 92 { return true }   // a letter outside ASCII, or an escaped one
                guard lower(b) == first, i + wanted.count <= bytes.count else { continue }
                var n = 1
                while n < wanted.count, lower(bytes[i + n]) == wanted[n] { n += 1 }
                if n == wanted.count { return true }
            }
            return false
        }
    }

    /// Episodes whose transcript contains the words, with where they were
    /// said. Only processed episodes have transcripts; this reads them in a
    /// throwaway context so none of that text stays in memory afterwards.
    func searchTranscripts(_ term: String, limit: Int = 20) -> [TranscriptHit] {
        let needle = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.count >= 3 else { return [] }
        let context = ModelContext(modelContainer)
        var descriptor = FetchDescriptor<Episode>(
            predicate: #Predicate { $0.transcriptOnDisk || $0.transcriptData != nil },
            sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
        descriptor.relationshipKeyPathsForPrefetching = [\.podcast]
        let episodes = (try? context.fetch(descriptor)) ?? []
        var hits: [TranscriptHit] = []
        for episode in episodes {
            if Task.isCancelled { break }
            if let text = episode.transcriptText,
               text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) == nil { continue }
            guard let data = episode.transcriptBlob(), Self.mayContain(needle, data),
                  let lines = try? JSONDecoder().decode([TimedLine].self, from: data),
                  let index = lines.firstIndex(where: {
                      $0.text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                  }) else { continue }
            let around = lines[max(0, index - 1)...min(lines.count - 1, index + 1)]
                .map(\.text).joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            hits.append(TranscriptHit(id: episode.persistentModelID,
                                      title: episode.title,
                                      show: episode.podcast?.title ?? "",
                                      artwork: episode.artworkURL ?? episode.podcast?.artworkURL,
                                      snippet: around,
                                      at: lines[index].start))
            if hits.count >= limit { break }
        }
        return hits
    }

    /// Moves transcripts kept inside episodes' rows out to files, a few at
    /// a time (pass 20; see `Episode.transcriptData`). Returns how many moved.
    func moveTranscriptsToFiles(batch: Int = 6) -> Int {
        dropTextKeptInFiles(batch: batch * 4) + moveInlineTranscripts(batch: batch)
    }

    /// Pass 98: rows written before kept the words beside the file that holds them (`Episode.transcriptText`).
    private func dropTextKeptInFiles(batch: Int) -> Int {
        var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.transcriptOnDisk && $0.transcriptText != nil },
                                                  sortBy: [SortDescriptor(\.guid)])
        descriptor.fetchLimit = batch
        descriptor.fetchOffset = textWithoutFile
        guard let list = try? modelContext.fetch(descriptor), !list.isEmpty else { return 0 }
        for episode in list {
            // Without its file the text is all that is left of the transcript: it stays, and is passed over from now on.
            if (TranscriptStore.read(episode.guid)?.count ?? 0) > 2 { episode.transcriptText = nil } else { textWithoutFile += 1 }
        }
        do { try modelContext.save() } catch {
            modelContext.rollback()
            return 0
        }
        return list.count
    }

    private func moveInlineTranscripts(batch: Int) -> Int {
        var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.transcriptData != nil })
        descriptor.fetchLimit = batch
        guard let list = try? modelContext.fetch(descriptor), !list.isEmpty else { return 0 }
        for episode in list {
            guard let data = episode.transcriptData, TranscriptStore.write(data, guid: episode.guid) else { continue }
            episode.transcriptOnDisk = true
            episode.transcriptData = nil
            episode.transcriptText = nil
        }
        // Pass 58 (L21): on a failed save the rows keep their transcripts
        // (rolled back; the files written are only copies) and the caller's
        // loop stops — it used to fetch the same rows forever.
        do { try modelContext.save() } catch {
            modelContext.rollback()
            return 0
        }
        return list.count
    }

    // MARK: Apple Podcasts history

    /// Apply an Apple Podcasts history export, off the main thread.
    func applyHistory(_ file: HistoryImport.File, now: Date = .now) throws -> HistoryImport.Result {
        try file.validate()
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        var result = HistoryImport.Result()

        let podcasts = try context.fetch(FetchDescriptor<Podcast>())
        let followed = Set(podcasts.map { HistoryImport.normal($0.feedURL) }.filter { !$0.isEmpty })
        struct Key: Hashable {
            var feed: String
            var episode: String
        }
        struct RowKey: Hashable {
            var feeds: [String]
            var guid: String?
            var title: String?
        }

        // By show, then episode. The same guid appears in several shows — Cum
        // Town episodes are reposted in MYCTP and on The Adam Friedland Show —
        // so an Apple Podcasts episode only ever marks the PodSkipper episode
        // that belongs to the same feed.
        var descriptor = FetchDescriptor<Episode>()
        descriptor.relationshipKeyPathsForPrefetching = [\.podcast]
        let episodes = try context.fetch(descriptor)
        var byFeedGUID: [Key: [Episode]] = [:]
        var byFeedTitle: [Key: [Episode]] = [:]
        for episode in episodes {
            guard let feed = episode.podcast?.feedURL else { continue }
            let show = HistoryImport.normal(feed)
            guard !show.isEmpty else { continue }
            byFeedGUID[Key(feed: show, episode: episode.guid), default: []].append(episode)
            let title = HistoryImport.normalTitle(episode.title)
            if !title.isEmpty { byFeedTitle[Key(feed: show, episode: title), default: []].append(episode) }
        }

        // Resolve the whole archive before changing any episode. GUID matches
        // take priority across all aliases; title fallback is allowed only
        // when exactly one episode in the followed feed(s) has that title.
        var grouped: [Key: (episode: Episode, items: [HistoryImport.File.Item])] = [:]
        var unresolved = Set<RowKey>()
        for item in file.episodes {
            try Task.checkCancellation()
            let feeds = Array(Set([item.feedURL, item.originalFeedURL].compactMap { $0 }
                .map(HistoryImport.normal).filter { !$0.isEmpty })).sorted()
            let scope = feeds.filter { followed.contains($0) }
            let guid = item.guid.flatMap { $0.isEmpty ? nil : $0 }
            let title = item.title.map(HistoryImport.normalTitle).flatMap { $0.isEmpty ? nil : $0 }
            let rowKey = RowKey(feeds: feeds, guid: guid, title: title)
            guard !scope.isEmpty else {
                guard unresolved.insert(rowKey).inserted else { result.duplicateRows += 1; continue }
                result.otherShows += 1
                continue
            }
            var candidates: [PersistentIdentifier: Episode] = [:]
            if let guid {
                for feed in scope {
                    for episode in byFeedGUID[Key(feed: feed, episode: guid)] ?? [] {
                        candidates[episode.persistentModelID] = episode
                    }
                }
            }
            if candidates.isEmpty, let title {
                for feed in scope {
                    for episode in byFeedTitle[Key(feed: feed, episode: title)] ?? [] {
                        candidates[episode.persistentModelID] = episode
                    }
                }
            }
            guard candidates.count == 1, let episode = candidates.values.first else {
                guard unresolved.insert(rowKey).inserted else { result.duplicateRows += 1; continue }
                if candidates.count > 1 { result.ambiguous += 1 } else { result.notInFeed += 1 }
                continue
            }
            let key = Key(feed: HistoryImport.normal(episode.podcast!.feedURL), episode: episode.guid)
            if var group = grouped[key] {
                group.items.append(item)
                grouped[key] = group
                result.duplicateRows += 1
            } else {
                grouped[key] = (episode, [item])
            }
        }

        var changed = 0
        for key in grouped.keys.sorted(by: { $0.feed == $1.feed ? $0.episode < $1.episode : $0.feed < $1.feed }) {
            try Task.checkCancellation()
            guard let group = grouped[key] else { continue }
            let episode = group.episode
            let duration = episode.audioFileLength > 0 ? episode.audioFileLength : episode.duration
            let state = HistoryImport.state(group.items, version: file.version!, duration: duration, now: now)
            let previousLastPlayed = episode.lastPlayedAt
            if let last = state.lastPlayed, previousLastPlayed == nil || last > previousLastPlayed! {
                episode.lastPlayedAt = last
                episode.isNew = false
                result.dated += 1
                changed += 1
            }
            if let listened = group.items.compactMap(\.secondsListened).max(), listened.isFinite, listened > episode.secondsListened {
                episode.secondsListened = listened
                changed += 1
            }
            // Pass 97: being heard again here since: the place in it stays, and finishing it marks it.
            let heardAgain = file.madeBy != nil && episode.playbackPosition > 1 && !episode.isPlayed
                && previousLastPlayed.map { $0 > (state.lastPlayed ?? .distantPast) } ?? false
            if state.played, !heardAgain {
                if !episode.isPlayed {
                    episode.isPlayed = true
                    episode.isNew = false
                    episode.setPosition(0, at: state.lastPlayed ?? .now)
                    if file.madeBy == nil { episode.isInQueue = false }
                    result.markedPlayed += 1
                    changed += 1
                } else {
                    result.alreadyPlayed += 1
                }
            } else if !episode.isPlayed, let resume = state.resume {
                // An older/undated imported position cannot replace a newer
                // local listening choice. Explicit local played flags stay.
                let newer = previousLastPlayed == nil || (resume.date != nil && resume.date! >= previousLastPlayed!)
                if newer, abs(resume.position - episode.playbackPosition) > 1 {
                    episode.setPosition(resume.position, at: resume.date ?? .now)
                    episode.isNew = false
                    result.resumePoints += 1
                    changed += 1
                }
            }
            if state.saved, !episode.isStarred {
                episode.isStarred = true
                result.starred += 1
                changed += 1
            }
            if changed >= 500 {
                try context.save()
                changed = 0
            }
        }
        try addRecords(of: file, to: context, result: &result)
        try context.save()
        return result
    }

    /// Pass 97: the listening sessions, bookmarks and stations a copy of PodSkipper's own holds and the library doesn't.
    private func addRecords(of file: HistoryImport.File, to context: ModelContext, result: inout HistoryImport.Result) throws {
        if let sessions = file.sessions, !sessions.isEmpty {
            func id(_ at: Double, _ episode: String) -> String { "\(Int(at.rounded()))|\(episode)" }
            var have = Set(try context.fetch(FetchDescriptor<ListeningSession>()).map { id($0.startedAt.timeIntervalSince1970, $0.episodeTitle) })
            for s in sessions where s.startedAt.isFinite && s.startedAt > 0 && s.seconds.isFinite && have.insert(id(s.startedAt, s.episode)).inserted {
                context.insert(ListeningSession(startedAt: Date(timeIntervalSince1970: s.startedAt), seconds: s.seconds, adSecondsSkipped: s.ads,
                                                silenceSecondsSkipped: s.silence, showTitle: s.show, episodeTitle: s.episode))
                result.sessions += 1
            }
        }
        if let bookmarks = file.bookmarks, !bookmarks.isEmpty {
            var have = Set(try context.fetch(FetchDescriptor<Bookmark>()).map { CloudRecords.bookmarkID($0.episodeGUID, $0.timestamp) })
            for b in bookmarks where have.insert(CloudRecords.bookmarkID(b.guid, b.timestamp)).inserted {
                let made = Bookmark(timestamp: b.timestamp, note: b.note, guid: b.guid, episodeTitle: b.episodeTitle, showTitle: b.showTitle)
                made.createdAt = b.createdAt
                context.insert(made)
                result.bookmarks += 1
            }
        }
        if let stations = file.stations, !stations.isEmpty {
            var have = Set(try context.fetch(FetchDescriptor<SmartFilter>()).map(\.name))
            for s in stations where have.insert(s.name).inserted {
                let made = SmartFilter(name: s.name)
                s.apply(to: made)
                context.insert(made)
                result.stations += 1
            }
        }
    }
}

/// One show's counts, observed on its own.
@MainActor
@Observable
final class CountsBox {
    var value: LibraryIndex.Counts
    init(value: LibraryIndex.Counts) { self.value = value }
}

/// What the screens read: indexing progress and the counts, published on the
/// main thread. Nothing here computes anything.
@MainActor
@Observable
final class LibraryIndexStatus {
    static let shared = LibraryIndexStatus()

    private(set) var isIndexing = false
    private(set) var showsDone = 0
    private(set) var showsTotal = 0
    private(set) var currentShow = ""
    private(set) var episodesAdded = 0
    private(set) var failures: [String] = []
    /// Pass 58 (L21): the last save that failed, in words, until a later
    /// merge saves. Shown in the Library and Settings instead of "Every
    /// episode is in".
    private(set) var saveProblem: String?
    /// Why indexing stopped before the end, in words — no connection, Low
    /// Power Mode. Nil when it simply finished or has not started.
    private(set) var pausedReason: String?
    /// Across the whole library, including shows done on earlier launches.
    private(set) var indexedShows = 0
    private(set) var totalShows = 0

    @ObservationIgnored private(set) var counts: [String: LibraryIndex.Counts] = [:]
    private(set) var totals = LibraryIndex.Totals()

    @ObservationIgnored private var index: LibraryIndex?
    @ObservationIgnored private var countsTask: Task<Void, Never>?
    @ObservationIgnored private var indexTask: Task<Void, Never>?

    private init() {}

    func configure(container: ModelContainer) {
        guard index == nil else { return }
        index = LibraryIndex(modelContainer: container)
        refreshCounts(after: .seconds(1.5))
        Task { await refreshSummary() }
    }

    /// Every followed show has its whole catalogue in.
    var catalogueComplete: Bool { !isIndexing && totalShows > 0 && indexedShows >= totalShows }

    /// Counts for one show, or zeros until the first pass lands.
    ///
    /// Read through a box of its own, so a show's tile depends on that show's
    /// numbers only. Reading them out of the shared dictionary made every
    /// tile in the library depend on every show's counts, and one show
    /// changing redrew the whole grid — during indexing, every few seconds,
    /// sometimes mid-scroll.
    func counts(for feedURL: String) -> LibraryIndex.Counts { box(for: feedURL).value }

    @ObservationIgnored private var boxes: [String: CountsBox] = [:]

    private func box(for feedURL: String) -> CountsBox {
        if let box = boxes[feedURL] { return box }
        let box = CountsBox(value: counts[feedURL] ?? .init())
        boxes[feedURL] = box
        return box
    }

    func refreshSummary() async {
        guard let index else { return }
        let summary = await index.indexedSummary()
        if indexedShows != summary.indexed { indexedShows = summary.indexed }
        if totalShows != summary.total { totalShows = summary.total }
    }

    /// Recompute counts in the background, coalescing bursts of changes into
    /// one pass a moment later.
    func refreshCounts(after delay: Duration = .milliseconds(800)) {
        guard let index else { return }
        countsTask?.cancel()
        countsTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            let result = await index.computeCounts()
            guard !Task.isCancelled, let self else { return }
            if self.counts != result.perShow {
                self.counts = result.perShow
                for (key, box) in self.boxes {
                    let value = result.perShow[key] ?? .init()
                    if box.value != value { box.value = value }
                }
            }
            if self.totals != result.totals { self.totals = result.totals }
        }
    }

    /// Fill in back catalogues for shows that do not have them yet.
    ///
    /// One show at a time, at low priority, while the app is open. Safe to
    /// call on every launch and every return to the app: finished shows are
    /// skipped, so it picks up where it stopped. It pauses rather than
    /// pressing on in Low Power Mode or with no connection, since every show
    /// would only fail.
    func indexCatalogues(all: Bool = false) {
        guard let index, indexTask == nil else { return }
        // Demo runs have no feeds to fetch; just report where things stand.
        if DemoData.isEnabled {
            Task { await refreshSummary() }
            return
        }
        indexTask = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            defer { self.indexTask = nil }
            let shows = all ? await index.allShows() : await index.unindexedShows()
            await self.refreshSummary()
            guard !shows.isEmpty else { return }
            if ProcessInfo.processInfo.isLowPowerModeEnabled {
                self.pausedReason = "Paused in Low Power Mode"
                return
            }
            self.pausedReason = nil
            self.isIndexing = true
            self.showsTotal = shows.count
            self.showsDone = 0
            self.episodesAdded = 0
            self.failures = []
            var offlineStreak = 0
            for (id, feedURL, title) in shows {
                if Task.isCancelled { break }
                if ProcessInfo.processInfo.isLowPowerModeEnabled {
                    self.pausedReason = "Paused in Low Power Mode"
                    break
                }
                self.currentShow = title
                do {
                    let feed = try await FeedParser.fetch(feedURL)
                    let merged = await index.merge(feed, into: id, markComplete: true)
                    self.episodesAdded += merged.added
                    offlineStreak = 0
                    if let problem = merged.saveError {
                        self.noteSaveProblem(problem, show: title)
                        self.failures.append(title)
                    } else {
                        self.indexedShows += 1
                        self.saveProblem = nil
                    }
                } catch {
                    if NetworkStatus.shared.isOffline {
                        offlineStreak += 1
                        if offlineStreak >= 2 {
                            self.pausedReason = "Waiting for a connection"
                            break
                        }
                    }
                    self.failures.append(title)
                }
                self.showsDone += 1
                if self.showsDone % 3 == 0 { self.refreshCounts() }
            }
            self.isIndexing = false
            self.currentShow = ""
            self.refreshCounts(after: .zero)
            await self.refreshSummary()
            if self.pausedReason == "Waiting for a connection" {
                // Try again once the connection is back.
                Task { [weak self] in
                    await NetworkStatus.shared.waitUntilOnline()
                    self?.indexCatalogues()
                }
            }
        }
    }

    /// Wait for indexing to finish, starting it if some shows still need it.
    func waitForIndexing() async {
        indexCatalogues()
        await indexTask?.value
    }

    /// Merge a feed fetched elsewhere (a refresh or a new follow), off the
    /// main thread.
    func merge(_ feed: ParsedFeed, into podcastID: PersistentIdentifier) async -> LibraryIndex.MergeResult {
        guard let index else { return .init() }
        let result = await index.merge(feed, into: podcastID, markComplete: true)
        if let problem = result.saveError { noteSaveProblem(problem, show: feed.title) } else { saveProblem = nil }
        refreshCounts()
        return result
    }

    private func noteSaveProblem(_ problem: String, show: String) {
        saveProblem = problem
        BackgroundLog.shared.note("Episodes of \(show.isEmpty ? "a show" : show) couldn't be saved: \(problem). Tried again at the next refresh.")
    }

    /// Whether a show's Apple catalog is due its daily merge.
    static func isCatalogDue(feedURL: String) -> Bool {
        let last = UserDefaults.standard.double(forKey: "appleCatalogAt." + feedURL)
        return last <= 0 || Date.now.timeIntervalSince1970 - last >= 86_400
    }

    /// Apple's catalog for one show, merged off the main thread. Asked at
    /// most once a day per show unless `force` (pulling to refresh the show).
    @discardableResult
    func mergeAppleCatalog(into podcastID: PersistentIdentifier, title: String, feedURL: String,
                           force: Bool) async -> Int {
        guard let index else { return 0 }
        let key = "appleCatalogAt." + feedURL
        let last = UserDefaults.standard.double(forKey: key)
        if !force, last > 0, Date.now.timeIntervalSince1970 - last < 86_400 { return 0 }
        guard let showID = await EpisodeLink.appleShowID(title: title, feedURL: feedURL) else { return 0 }
        let items = await AppleCatalog.episodes(showID: showID)
        guard !items.isEmpty else { return 0 }
        let result = await index.mergeCatalog(items, into: podcastID)
        // Due again tomorrow only when it went in (Pass 58, L21).
        if let problem = result.saveError {
            noteSaveProblem(problem, show: title)
        } else {
            UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: key)
        }
        refreshCounts()
        return result.added
    }

    /// Every transcript still inside the database moved to its file, a few
    /// at a time with a pause between, off the main thread.
    func moveTranscriptsToFiles() async {
        guard let index else { return }
        while !Task.isCancelled, await index.moveTranscriptsToFiles() > 0 {
            try? await Task.sleep(for: .milliseconds(700))
        }
    }

    func searchTranscripts(_ term: String) async -> [LibraryIndex.TranscriptHit] {
        guard let index else { return [] }
        return await index.searchTranscripts(term)
    }

    func applyHistory(_ file: HistoryImport.File) async throws -> HistoryImport.Result {
        guard let index else { return .init() }
        let result = try await index.applyHistory(file)
        refreshCounts(after: .zero)
        return result
    }
}
