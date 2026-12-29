import Foundation
import SwiftData
import SwiftUI

// MARK: - Bookmarks

/// A moment you want to come back to. Overcast calls these clips; Apple
/// Podcasts has nothing like it. Cheap to store, and the thing people
/// actually miss when switching apps.
@Model
final class Bookmark {
    var timestamp: Double
    var note: String
    var createdAt: Date
    var episodeGUID: String
    var episodeTitle: String
    var showTitle: String

    init(timestamp: Double, note: String = "", episode: Episode) {
        self.timestamp = timestamp
        self.note = note
        self.createdAt = .now
        self.episodeGUID = episode.guid
        self.episodeTitle = episode.title
        self.showTitle = episode.podcast?.title ?? ""
    }

    /// Pass 97: from a copy of the history; its episode may not be in the library yet.
    init(timestamp: Double, note: String, guid: String, episodeTitle: String, showTitle: String) {
        self.timestamp = timestamp
        self.note = note
        self.createdAt = .now
        self.episodeGUID = guid
        self.episodeTitle = episodeTitle
        self.showTitle = showTitle
    }
}

// MARK: - Chapters

/// Chapters parsed from the feed or from the file's own metadata.
@Model
final class Chapter {
    var start: Double
    var title: String
    var imageURL: String?
    var linkURL: String?
    var episode: Episode?

    init(start: Double, title: String, imageURL: String? = nil, linkURL: String? = nil) {
        self.start = start
        self.title = title
        self.imageURL = imageURL
        self.linkURL = linkURL
    }
}

// MARK: - Listening history

/// One continuous stretch of listening. Rolled up into the stats screen and
/// the streak counter.
@Model
final class ListeningSession {
    var startedAt: Date
    var seconds: Double
    var adSecondsSkipped: Double
    var silenceSecondsSkipped: Double
    var showTitle: String
    var episodeTitle: String

    init(startedAt: Date = .now, seconds: Double = 0, adSecondsSkipped: Double = 0,
         silenceSecondsSkipped: Double = 0, showTitle: String = "", episodeTitle: String = "") {
        self.startedAt = startedAt
        self.seconds = seconds
        self.adSecondsSkipped = adSecondsSkipped
        self.silenceSecondsSkipped = silenceSecondsSkipped
        self.showTitle = showTitle
        self.episodeTitle = episodeTitle
    }

    var day: Date { Calendar.current.startOfDay(for: startedAt) }
}

// MARK: - Smart filters

/// A saved rule-based playlist, in the shape Pocket Casts made standard.
///
/// Rules are stored as plain flags rather than a general expression tree.
/// A tree would be more powerful and nobody would ever build one on a phone.
@Model
final class SmartFilter {
    var name: String
    var iconName: String
    var colorHex: String
    var order: Int

    // Rules. nil or false means "don't care".
    var onlyUnplayed: Bool = true
    var onlyDownloaded: Bool = false
    var onlyAdFree: Bool = false
    var onlyStarred: Bool = false
    /// 0 = any, otherwise only episodes newer than this many days.
    var withinDays: Int = 0
    /// 0 = any. Otherwise a ceiling in minutes.
    var maxMinutes: Int = 0
    var minMinutes: Int = 0
    /// Empty means every show. Otherwise feed URLs.
    var showFeedURLs: [String] = []
    var sortRaw: String = FilterSort.newest.rawValue
    /// Stations, Apple's way: 0 takes every match; otherwise only the newest
    /// this many from each show, so one prolific show can't fill it.
    var perShow: Int = 0
    /// Existing stations keep their current presentation until explicitly changed.
    var groupByShow: Bool = false
    /// Station-specific ranks. Hidden matches retain their rank when rules change.
    var manualEpisodeGUIDs: [String] = []

    init(name: String, iconName: String = "line.3.horizontal.decrease.circle",
         colorHex: String = "FF3080", order: Int = 0) {
        self.name = name
        self.iconName = iconName
        self.colorHex = colorHex
        self.order = order
    }

    var sort: FilterSort {
        get { FilterSort(rawValue: sortRaw) ?? .newest }
        set { sortRaw = newValue.rawValue }
    }

    var tint: Color { Color(hex: colorHex) }

    /// Human-readable summary for the row subtitle.
    var summary: String {
        var parts: [String] = []
        if onlyUnplayed { parts.append("unplayed") }
        if onlyDownloaded { parts.append("downloaded") }
        if onlyAdFree { parts.append("ad-free") }
        if onlyStarred { parts.append("starred") }
        if withinDays > 0 { parts.append("last \(withinDays)d") }
        if maxMinutes > 0 { parts.append("under \(maxMinutes)m") }
        if minMinutes > 0 { parts.append("over \(minMinutes)m") }
        if !showFeedURLs.isEmpty { parts.append("\(showFeedURLs.count) shows") }
        if perShow > 0 { parts.append("newest \(perShow) each") }
        return parts.isEmpty ? "Everything" : parts.joined(separator: " · ")
    }

    func matches(_ episode: Episode) -> Bool {
        if episode.isArchived { return false }
        if onlyUnplayed && episode.isPlayed { return false }
        if onlyDownloaded && !episode.isDownloaded { return false }
        if onlyAdFree && episode.processingState != .ready { return false }
        if onlyStarred && !episode.isStarred { return false }
        if withinDays > 0 {
            let cutoff = Date().addingTimeInterval(-Double(withinDays) * 86_400)
            if episode.publishedAt < cutoff { return false }
        }
        let minutes = episode.duration / 60
        if maxMinutes > 0 && minutes > Double(maxMinutes) { return false }
        if minMinutes > 0 && minutes < Double(minMinutes) { return false }
        if !showFeedURLs.isEmpty {
            guard let feed = episode.podcast?.feedURL, showFeedURLs.contains(feed) else { return false }
        }
        return true
    }

    /// The station's episodes, asked of the store with the cheap rules first
    /// rather than loading every episode in the library and testing each.
    @MainActor
    func episodes(in context: ModelContext) -> [Episode] {
        let unplayed = onlyUnplayed
        let starred = onlyStarred
        let cutoff = withinDays > 0 ? Date().addingTimeInterval(-Double(withinDays) * 86_400) : Date.distantPast
        // The chosen shows are checked afterwards by `matches`: a predicate
        // cannot follow the optional relationship to the show's address.
        let descriptor = FetchDescriptor<Episode>(predicate: #Predicate {
            !$0.isArchived && (!unplayed || !$0.isPlayed) && (!starred || $0.isStarred)
                && $0.publishedAt >= cutoff
        })
        return apply(to: (try? context.fetch(descriptor)) ?? [])
    }

    func apply(to episodes: [Episode]) -> [Episode] {
        var matched = episodes.filter { matches($0) }
        if perShow > 0 {
            var taken: [String: Int] = [:]
            matched = matched.sorted(by: StationEpisodeOrder.newestFirst).filter { episode in
                let key = episode.podcast?.feedURL ?? ""
                let count = taken[key, default: 0]
                guard count < perShow else { return false }
                taken[key] = count + 1
                return true
            }
        }
        let ordered: [Episode]
        switch sort {
        case .newest: ordered = matched.sorted(by: StationEpisodeOrder.newestFirst)
        case .oldest: ordered = matched.sorted {
            $0.publishedAt == $1.publishedAt ? $0.guid < $1.guid : $0.publishedAt < $1.publishedAt
        }
        case .shortest: ordered = matched.sorted {
            $0.remainingSeconds == $1.remainingSeconds ? $0.guid < $1.guid : $0.remainingSeconds < $1.remainingSeconds
        }
        case .longest: ordered = matched.sorted {
            $0.remainingSeconds == $1.remainingSeconds ? $0.guid < $1.guid : $0.remainingSeconds > $1.remainingSeconds
        }
        case .show: ordered = matched.sorted {
            let first = $0.podcast?.title ?? "", second = $1.podcast?.title ?? ""
            return first == second ? StationEpisodeOrder.newestFirst($0, $1) : first < second
        }
        case .manual:
            let ranks = Dictionary(uniqueKeysWithValues: StationEpisodeOrder.uniqueGUIDs(manualEpisodeGUIDs)
                .enumerated().map { ($0.element, $0.offset) })
            ordered = matched.sorted {
                let first = ranks[$0.guid], second = ranks[$1.guid]
                if let first, let second { return first < second }
                if first != nil { return true }
                if second != nil { return false }
                return StationEpisodeOrder.newestFirst($0, $1)
            }
        }
        return groupByShow ? StationEpisodeOrder.groups(in: ordered).flatMap(\.episodes) : ordered
    }

    /// The set every new install starts with, so the feature isn't an empty screen.
    static func defaults() -> [SmartFilter] {
        let commute = SmartFilter(name: "Commute", iconName: "car.fill", colorHex: "FF9A3D", order: 0)
        commute.onlyUnplayed = true
        commute.onlyDownloaded = true
        commute.maxMinutes = 45

        let fresh = SmartFilter(name: "New this week", iconName: "sparkles", colorHex: "FF3080", order: 1)
        fresh.onlyUnplayed = true
        fresh.withinDays = 7

        let clean = SmartFilter(name: "Ad-free ready", iconName: "wand.and.sparkles", colorHex: "3DD68C", order: 2)
        clean.onlyAdFree = true
        clean.onlyUnplayed = true

        let starred = SmartFilter(name: "Starred", iconName: "star.fill", colorHex: "FFD23D", order: 3)
        starred.onlyStarred = true
        starred.onlyUnplayed = false

        return [commute, fresh, clean, starred]
    }
}

enum FilterSort: String, CaseIterable, Identifiable {
    case newest = "Newest first"
    case oldest = "Oldest first"
    case shortest = "Shortest first"
    case longest = "Longest first"
    case show = "By show"
    case manual = "Manual"
    var id: String { rawValue }
}

/// Presentation and playback share this ordering. No global Up Next ranks are
/// changed until the user chooses Queue All or Play All.
enum StationEpisodeOrder {
    struct Group: Identifiable {
        let id: String
        let title: String
        var episodes: [Episode]
    }

    static func newestFirst(_ first: Episode, _ second: Episode) -> Bool {
        first.publishedAt == second.publishedAt ? first.guid < second.guid : first.publishedAt > second.publishedAt
    }

    static func uniqueGUIDs(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Replace only visible ranks. Played, undownloaded, or temporarily
    /// excluded episodes keep their slots and can return without losing order.
    static func replacingVisibleOrder(existing: [String], with visible: [String]) -> [String] {
        let requested = uniqueGUIDs(visible)
        let visibleIDs = Set(requested)
        var remaining = requested.makeIterator()
        var result = uniqueGUIDs(existing).map { id in
            visibleIDs.contains(id) ? (remaining.next() ?? id) : id
        }
        while let id = remaining.next() { result.append(id) }
        return result
    }

    /// Shows appear in order of their first episode; episodes retain their
    /// selected sort within each show. Feeds, rather than titles, identify shows.
    static func groups(in episodes: [Episode]) -> [Group] {
        var positions: [String: Int] = [:]
        var result: [Group] = []
        for episode in episodes {
            let id = episode.podcast.map { "feed:\($0.feedURL)" } ?? "unknown-show"
            if let position = positions[id] {
                result[position].episodes.append(episode)
            } else {
                positions[id] = result.count
                result.append(Group(id: id, title: episode.podcast?.title ?? "Unknown Show", episodes: [episode]))
            }
        }
        return result
    }
}

// MARK: - Colour helper

extension Color {
    init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&value)
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

// MARK: - Up Next

extension Episode {
    /// Pass 47: the position and when it was set, together (see
    /// `playbackPositionChangedAt`).
    func setPosition(_ seconds: Double, at when: Date = .now) {
        playbackPosition = seconds
        playbackPositionChangedAt = when
    }

    /// The one way into Up Next.
    ///
    /// Up Next shows played episodes too now, so queuing one to hear again
    /// leaves it marked played; it plays from the start. "Play Next" goes
    /// above everything; "Add to Up Next" goes to the end.
    @MainActor
    func addToUpNext(next: Bool, context: ModelContext) {
        let queued = (try? context.fetch(FetchDescriptor<Episode>(
            predicate: #Predicate { $0.isInQueue }))) ?? []
        let others = queued.filter { $0.guid != guid }
        if next {
            queueOrder = (others.map(\.queueOrder).min() ?? 1) - 1
        } else if !isInQueue {
            queueOrder = (others.map(\.queueOrder).max() ?? -1) + 1
        }
        if isPlayed { setPosition(0) }
        isInQueue = true
        context.saveOrReport()
        CountsCache.invalidate(podcast)
        LibraryTotals.shared.invalidate()
        PrepareAhead.shared.refresh()
    }

    @MainActor
    func removeFromUpNext(context: ModelContext) {
        isInQueue = false
        context.saveOrReport()
        PrepareAhead.shared.refresh()
    }
}
