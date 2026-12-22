import Foundation
import SwiftData

/// One show's episodes for its page (Pass 93). `podcast.episodes` hands back empty shells, each filled by a read of its own
/// the first time it is touched: a page of 1,400 held the main thread for over a second. One query fills them all.
enum ShowEpisodes {
    /// Every episode, in the order the show is kept, unsaved changes included.
    @MainActor static func all(of podcast: Podcast, in context: ModelContext) -> [Episode] {
        let show = podcast.persistentModelID
        let order = SortDescriptor(\Episode.publishedAt, order: podcast.newestFirst ? .reverse : .forward)
        var wanted = FetchDescriptor<Episode>(predicate: #Predicate { $0.podcast?.persistentModelID == show }, sortBy: [order])
        wanted.propertiesToFetch = EpisodeRowFetch.properties
        return (try? context.fetch(wanted)) ?? podcast.sortedEpisodes
    }

    /// Whether any is on this device. Only those that name a file are read.
    @MainActor static func haveDownloads(_ podcast: Podcast, in context: ModelContext) -> Bool {
        let show = podcast.persistentModelID
        var wanted = FetchDescriptor<Episode>(predicate: #Predicate {
            $0.podcast?.persistentModelID == show && ($0.localFilename != nil || $0.extractedAudioFilename != nil)
        })
        wanted.propertiesToFetch = [\.localFilename, \.extractedAudioFilename]
        return ((try? context.fetch(wanted)) ?? []).contains(where: \.isDownloaded)
    }

    struct Summary: Sendable, Equatable {
        /// The seasons the show numbers its episodes in, if any.
        var seasons: [Int] = []
        /// Each "name|role…" entry of the episodes' people, once, newest episode first.
        var people: [String] = []
    }

    /// What the page says about all of them, read off the main thread.
    nonisolated static func summary(of show: PersistentIdentifier, in container: ModelContainer) async -> Summary {
        await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var wanted = FetchDescriptor<Episode>(predicate: #Predicate { $0.podcast?.persistentModelID == show },
                                                  sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
            wanted.propertiesToFetch = [\.seasonNumber, \.people]
            var seasons = Set<Int>(), seen = Set<String>(), found = Summary()
            for episode in (try? context.fetch(wanted)) ?? [] {
                if episode.seasonNumber > 0 { seasons.insert(episode.seasonNumber) }
                for entry in episode.people.split(separator: "|").map(String.init) where seen.insert(entry).inserted { found.people.append(entry) }
            }
            found.seasons = seasons.sorted()
            return found
        }.value
    }
}
