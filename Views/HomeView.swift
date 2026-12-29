import SwiftUI
import SwiftData

/// Pass 58 (Apple Podcasts 27.2–27.3 parity, his 5 Nov request): the Home
/// tab. Apple's Home has two sections in place of the old Up Next — New
/// Episodes ("the latest updates from your shows") and Continue Playing
/// ("pick up where you left off") — and 27.3 adds "Remove from Continue
/// Playing" and "Remove from New Episodes" to each item's menu. PodSkipper's
/// own queue (the episodes you chose with Play Next / Play Last, which are got
/// ready ahead of time) follows as Up Next, with the full page one tap away.
///
/// Each section reads only its own few episodes from the store (a predicate,
/// a fetch limit, the row's columns), and only while Home is the tab showing:
/// when it appears and after saves that touch episodes.
struct HomeView: View {
    private let active: Bool
    init(active: Bool = true) { self.active = active }

    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var shelves = HomeShelves.shared
    @State private var inProgress: [Episode] = []
    @State private var latest: [Episode] = []
    @State private var queue: [Episode] = []
    @State private var loaded = false
    @State private var reloadTask: Task<Void, Never>?
    /// Apple's own Home, after his (Pass 96): Popular Shows, Now with Video, New Shows, Essential Listens. What Apple picks
    /// from an account's listening isn't sent without signing in to Apple.
    @State private var applePage: StorePage?
    @State private var storeLink: StoreLink?
    private var appleAddress: URL? { StoreClient.url(forPath: "home") }

    private var continuePlaying: [Episode] {
        HomeShelves.continuePlaying(inProgress.filter(\.isLive), removals: shelves.removals)
    }

    private var newEpisodes: [Episode] {
        let playing = Set(continuePlaying.map(\.guid))
        return HomeShelves.newEpisodes(latest.filter { $0.isLive && !playing.contains($0.guid) },
                                       removals: shelves.removals)
    }

    var body: some View {
        let continuing = continuePlaying
        let fresh = newEpisodes
        // Pass 76: still queued, read live. The queue array is fetched again
        // 600 ms after a save, so a swiped-away row stayed in the list's
        // data while the swipe had already animated it out — the mismatch
        // behind his two crashes removing an episode (25 and 30 Nov).
        let queued = queue.filter { $0.isLive && $0.isInQueue }
        let notice = RefreshNotice.shared.shows
        return List {
            if notice {
                RefreshNoticeRow(notice: .shared)
                    .plainRow(top: 4, bottom: 12)
            }
            if !continuing.isEmpty {
                SectionHeader("Continue Playing", top: notice ? Metrics.sectionTop : Metrics.firstSectionTop)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(continuing) { episode in
                            ContinueCard(episode: episode) {
                                shelves.remove(episode, from: .continuePlaying)
                            }
                        }
                    }
                    .scrollTargetLayout()
                    // The same margin as the section titles (`plainRow`): wider
                    // on an iPad, so the first cover lines up under its title.
                    .padding(.horizontal, sizeClass == .regular ? Metrics.gutterWide : Metrics.gutter)
                }
                .scrollTargetBehavior(.viewAligned)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("home.continuePlaying")
            }

            if !fresh.isEmpty {
                ShelfHeader(title: "New Episodes", identifier: "home.newEpisodes.all", route: .newEpisodes,
                            top: notice || !continuing.isEmpty ? Metrics.sectionTop : Metrics.firstSectionTop)
                ForEach(fresh) { episode in
                    EpisodeListRow(episode: episode,
                                   removal: EpisodeRemoval(title: "Remove", systemImage: "minus.circle") {
                                       shelves.remove(episode, from: .newEpisodes)
                                   })
                        .environment(\.homeShelf, HomeShelfRemoval(title: "Remove from New Episodes") {
                            shelves.remove(episode, from: .newEpisodes)
                        })
                }
            }

            ShelfHeader(title: "Up Next", identifier: "home.upNext", route: .upNext,
                        top: notice || !continuing.isEmpty || !fresh.isEmpty ? Metrics.sectionTop : Metrics.firstSectionTop)
            if queued.isEmpty {
                Text("Episodes you add with Play Next or Play Last appear here.")
                    .font(.subheadline)
                    .foregroundStyle(.quiet)
                    .plainRow(top: 2, bottom: 8)
            } else {
                ForEach(queued.prefix(3)) { episode in
                    EpisodeListRow(episode: episode,
                                   removal: EpisodeRemoval(title: "Remove", systemImage: "minus.circle") {
                                       episode.removeFromUpNext(context: context)
                                   })
                }
            }

            if loaded && continuing.isEmpty && fresh.isEmpty && queued.isEmpty {
                ContentUnavailableView("Nothing New Yet",
                    systemImage: "house",
                    description: Text("New episodes from the shows you follow, and the ones you’ve started, will appear here."))
                    .messageRow(30)
            }
            if let applePage {
                StoreShelves(page: applePage) { storeLink = $0 }
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .measuresListWidth()
        .navigationDestination(item: $storeLink) { StoreDestination(link: $0) }
        .keepsCurrent(appleAddress?.absoluteString, page: $applePage)
        .task(id: active) {
            guard active, let url = appleAddress else { return }
            if applePage == nil { applePage = StoreClient.cached(url) }
            if let page = try? await StoreClient.load(url) { applePage = page }
        }
        // Pass 71: the shelf pages go on the tab's path as values, as the
        // Library's do (`LibraryRoute`). Pushed with
        // `NavigationLink(destination:)` they were outside the path, and their
        // rows' `NavigationLink(value: EpisodeRoute)` did nothing: an Up Next
        // row never opened its episode page.
        .navigationDestination(for: HomeRoute.self) { route in
            switch route {
            case .newEpisodes: EpisodeCollectionView(title: "New Episodes", kind: .latest)
            case .upNext: UpNextView(active: active)
            }
        }
        .navigationTitle("Home")
        .watchName("Home")
        .tabRootTitle()
        .amoledScreen()
        // Read when Home shows and again after any save that touched an
        // episode (debounced), from whichever context saved it — the pattern
        // the Library's collections use. Live queries missed episodes added
        // just after launch (the simulator's demo library, Pass 58).
        .task(id: active) {
            guard active else { return }
            RefreshNotice.shared.refresh()
            reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            RefreshNotice.shared.refresh()
        }
        .onReceive(StoreChanges.saves(in: context.container)) { change in
            guard active, change.unknown || !change.of(Episode.self, change.inserted.union(change.updated).union(change.deleted)).isEmpty
            else { return }
            reloadTask?.cancel()
            reloadTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                reload()
            }
        }
    }

    /// Pass 87: a save during playback (position, the pipeline, sync) used
    /// to hand every shelf a new array 600 ms later, even when the same
    /// episodes came back in the same order. The list then re-ran its
    /// diff under a row being swiped — the stranded artwork and clipped
    /// title he reported. A shelf is replaced only when what it holds
    /// changed; edits to the episodes themselves still show, because the
    /// rows observe the models directly.
    private func reload() {
        // A read that failed leaves the shelf as it was (Pass 93): it used to empty it.
        if let found = try? context.fetch(HomeShelves.inProgressDescriptor()) { ListIdentity.replace(&inProgress, with: found) }
        if let found = try? context.fetch(HomeShelves.latestDescriptor()) { ListIdentity.replace(&latest, with: found) }
        if let found = try? context.fetch(HomeShelves.queueDescriptor()) { ListIdentity.replace(&queue, with: found) }
        loaded = true
    }
}

/// A section title that opens its full page, as Apple's shelves do:
/// "New Episodes ›" — the whole title is the link, with no row chevron.
/// Home's full pages, pushed by value (see `navigationDestination` in `HomeView`).
enum HomeRoute: Hashable {
    case newEpisodes, upNext
}

private struct ShelfHeader: View {
    let title: String
    let identifier: String
    let route: HomeRoute
    var top: CGFloat = Metrics.sectionTop

    var body: some View {
        NavigationLink(value: route) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).font(.system(size: Metrics.titleSize, weight: .bold)).foregroundStyle(.primary)
                Image(systemName: "chevron.right")
                    .font(.system(size: Metrics.titleSize * 0.7, weight: .bold))
                    .foregroundStyle(.quiet)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(.isHeader)
        .plainRow(top: top, bottom: Metrics.sectionBottom)
    }
}

/// One episode you've started: cover, how far you are, what's left.
private struct ContinueCard: View {
    let episode: Episode
    let remove: () -> Void
    @Environment(AppSettings.self) private var settings
    @Environment(ProcessingPipeline.self) private var pipeline
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// Pass 89: bigger covers with an iPad's width, as Apple's shelves have.
    /// Pass 93: wider at the accessibility sizes, where two or three words filled the title.
    private var side: CGFloat { UIScale.pt((sizeClass == .regular ? 196 : 150) + (typeSize.isAccessibilitySize ? 90 : 0)) }
    @Environment(\.dynamicTypeSize) private var typeSize
    private var fraction: Double {
        let total = episode.playableLength
        return total > 0 ? min(1, max(0, episode.playbackPosition / total)) : 0
    }

    var body: some View {
        Button {
            Feel.selection.play()
            if PlayerEngine.shared.currentEpisode?.guid == episode.guid { PlayerEngine.shared.togglePlayPause() }
            else { PlayCoordinator.play(episode, settings: settings, pipeline: pipeline) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Artwork(url: episode.artworkURL ?? episode.podcast?.artworkURL, size: side)
                    .overlay(alignment: .bottom) {
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear)
                            .tint(.white)
                            .padding(.horizontal, 8)
                            .padding(.bottom, 8)
                    }
                    .padding(.bottom, 4)
                Text(episode.podcast?.title ?? "")
                    .font(.caption)
                    .foregroundStyle(.quiet)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                Text(episode.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2, reservesSpace: true)
                Text("\(formatMinutesLeft(episode.remainingSeconds)) left")
                    .font(.caption)
                    .foregroundStyle(.quiet)
            }
            .frame(width: side, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Pass 89 (his iPad, 14 Dec): long-pressing a card lifted the whole
        // shelf. The shelf is one row of Home's list, and a list lifts the
        // row a menu was opened in; with a preview of its own the menu shows
        // just this episode.
        .contextMenu {
            EpisodeMenuItems(episode: episode)
                .environment(\.homeShelf, HomeShelfRemoval(title: "Remove from Continue Playing", action: remove))
        } preview: {
            ContinueCardPreview(episode: episode, side: UIScale.pt(220))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(episode.title), \(episode.podcast?.title ?? ""), \(formatMinutesLeft(episode.remainingSeconds)) left")
        .accessibilityIdentifier("home.continue.card")
    }
}

/// What a Continue Playing card's menu shows above itself: the card, on
/// its own.
private struct ContinueCardPreview: View {
    let episode: Episode
    let side: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Artwork(url: episode.artworkURL ?? episode.podcast?.artworkURL, size: side)
            Text(episode.podcast?.title ?? "")
                .font(.caption)
                .foregroundStyle(.quiet)
                .lineLimit(1)
            Text(episode.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            Text("\(formatMinutesLeft(episode.remainingSeconds)) left")
                .font(.caption)
                .foregroundStyle(.quiet)
        }
        .frame(width: side, alignment: .leading)
        .padding(14)
        .background(Theme.surface)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.continue.preview")
    }
}

/// The Home section an episode's menu was opened from, and how to take it
/// off that section ("Remove from Continue Playing", "Remove from New
/// Episodes"). Read by `EpisodeMenuItems`.
struct HomeShelfRemoval {
    var title: String
    var action: () -> Void
}

extension EnvironmentValues {
    @Entry var homeShelf: HomeShelfRemoval? = nil
}

/// What Home shows, and what you took off it. Removals are kept on this
/// device (UserDefaults, by episode guid and when): an episode taken off
/// Continue Playing comes back once you play it again; one taken off New
/// Episodes stays off. Entries older than 120 days are forgotten.
@MainActor @Observable
final class HomeShelves {
    static let shared = HomeShelves()

    enum Shelf: String, CaseIterable, Sendable { case continuePlaying, newEpisodes }

    struct Removals: Equatable, Sendable {
        var byShelf: [Shelf: [String: Date]] = [:]

        func isRemoved(guid: String, lastPlayedAt: Date?, from shelf: Shelf) -> Bool {
            guard let at = byShelf[shelf]?[guid] else { return false }
            if shelf == .continuePlaying, let played = lastPlayedAt, played > at { return false }
            return true
        }
    }

    private(set) var removals = Removals()
    private let defaults: UserDefaults
    private static let key = "home.removed.v1"
    static let forgetAfter: TimeInterval = 120 * 24 * 3600

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.dictionary(forKey: Self.key) as? [String: [String: Double]] {
            let cutoff = Date().timeIntervalSince1970 - Self.forgetAfter
            for shelf in Shelf.allCases {
                let kept = (raw[shelf.rawValue] ?? [:]).filter { $0.value > cutoff }
                removals.byShelf[shelf] = kept.mapValues { Date(timeIntervalSince1970: $0) }
            }
        }
    }

    func remove(_ episode: Episode, from shelf: Shelf, at date: Date = Date()) {
        remove(guid: episode.guid, from: shelf, at: date)
        Haptics.success()
    }

    func remove(guid: String, from shelf: Shelf, at date: Date = Date()) {
        removals.byShelf[shelf, default: [:]][guid] = date
        let raw = Dictionary(uniqueKeysWithValues: Shelf.allCases.map { shelf in
            (shelf.rawValue, (removals.byShelf[shelf] ?? [:]).mapValues(\.timeIntervalSince1970))
        })
        defaults.set(raw, forKey: Self.key)
    }

    /// Started (past the first half-minute), not finished — marked played, or
    /// under a minute of listening left (`isEssentiallyFinished`) — newest
    /// listen first.
    nonisolated static func continuePlaying(_ episodes: [Episode], removals: Removals, limit: Int = 12) -> [Episode] {
        // Sorted first and filtered lazily, so the finished check (which can
        // read an episode's ads) runs only until the shelf is full.
        Array(episodes.sorted { listened($0) > listened($1) }.lazy.filter { episode in
            !episode.isPlayed && episode.playbackPosition >= 30
                && !removals.isRemoved(guid: episode.guid, lastPlayedAt: episode.lastPlayedAt, from: .continuePlaying)
                && !episode.isEssentiallyFinished
        }
        .prefix(limit))
    }

    /// When it was last listened to: here, or (a position synced from another
    /// device) when its position last changed.
    nonisolated static func listened(_ episode: Episode) -> Date {
        episode.lastPlayedAt ?? episode.playbackPositionChangedAt ?? episode.publishedAt
    }

    /// The newest unplayed, unstarted episodes of the shows you follow, two
    /// at most from any one show so one busy feed doesn't fill the section.
    nonisolated static func newEpisodes(_ episodes: [Episode], removals: Removals,
                                        limit: Int = 8, perShow: Int = 2) -> [Episode] {
        var counts: [String: Int] = [:]
        var out: [Episode] = []
        for episode in episodes.sorted(by: { $0.publishedAt > $1.publishedAt }) {
            guard !episode.isPlayed, !episode.isArchived, episode.playbackPosition < 30,
                  let show = episode.podcast, !show.isArchived,
                  !removals.isRemoved(guid: episode.guid, lastPlayedAt: episode.lastPlayedAt, from: .newEpisodes)
            else { continue }
            let key = show.feedURL
            guard counts[key, default: 0] < perShow else { continue }
            counts[key, default: 0] += 1
            out.append(episode)
            if out.count >= limit { break }
        }
        return out
    }

    nonisolated static func inProgressDescriptor() -> FetchDescriptor<Episode> {
        var descriptor = FetchDescriptor<Episode>(
            predicate: #Predicate { !$0.isPlayed && !$0.isArchived && $0.playbackPosition >= 30 },
            sortBy: [SortDescriptor(\.lastPlayedAt, order: .reverse)])
        descriptor.fetchLimit = 60
        descriptor.propertiesToFetch = EpisodeRowFetch.properties + [\.playbackPositionChangedAt]
        descriptor.relationshipKeyPathsForPrefetching = [\.podcast]
        return descriptor
    }

    nonisolated static func latestDescriptor() -> FetchDescriptor<Episode> {
        var descriptor = FetchDescriptor<Episode>(
            predicate: #Predicate { !$0.isArchived && !$0.isPlayed && $0.playbackPosition < 30 },
            sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
        descriptor.fetchLimit = 80
        descriptor.propertiesToFetch = EpisodeRowFetch.properties
        descriptor.relationshipKeyPathsForPrefetching = [\.podcast]
        return descriptor
    }

    nonisolated static func queueDescriptor() -> FetchDescriptor<Episode> {
        var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.isInQueue },
                                                  sortBy: [SortDescriptor(\.queueOrder)])
        descriptor.fetchLimit = 12
        descriptor.propertiesToFetch = EpisodeRowFetch.properties
        descriptor.relationshipKeyPathsForPrefetching = [\.podcast]
        return descriptor
    }
}

/// Pass 87: lists that re-read the store after a save replace their rows
/// only when the identities or their order changed. Handing `List` a fresh
/// array of the same episodes still re-ran its diff and re-laid out the
/// cells, and a cell mid-swipe came apart (artwork stranded in the middle,
/// title clipped off the left, ⋯ detached). The rows observe the models
/// themselves, so their contents stay current either way.
enum ListIdentity {
    @discardableResult
    static func replace<Model: PersistentModel>(_ rows: inout [Model], with fresh: [Model]) -> Bool {
        guard !same(rows, fresh) else { return false }
        rows = fresh
        return true
    }

    static func same<Model: PersistentModel>(_ a: [Model], _ b: [Model]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0.persistentModelID == $1.persistentModelID }
    }
}

/// Home's version: what is off, what it stops, and the way to turn it on.
struct RefreshNoticeRow: View {
    let notice: RefreshNotice

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Background App Refresh Is Off")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { withAnimation(.snappy) { notice.dismiss() } } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.quiet)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, -12)
                .padding(.trailing, -12)
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("home.refreshNotice.dismiss")
            }
            Text("PodSkipper can’t check for new episodes or find ads until you open it.")
                .font(.subheadline)
                .foregroundStyle(.quiet)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Settings") { RefreshNotice.openSettings() }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
                .frame(minHeight: 32)
                .accessibilityIdentifier("home.refreshNotice.settings")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: Metrics.panelCorner, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.refreshNotice")
    }
}
