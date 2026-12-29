import SwiftUI
import SwiftData
import Observation

/// Public catalog loading preserves a successful snapshot on network failure.
/// Cancelled or replaced requests cannot publish stale results into a view.
@MainActor
@Observable
final class CatalogLoader<Item: Sendable> {
    enum State: Equatable {
        case idle, loading, loaded, failed(String)
    }
    private(set) var items: [Item] = []
    private(set) var state: State = .idle
    @ObservationIgnored private var requestID = UUID()

    var failure: String? {
        if case .failed(let message) = state { return message }
        return nil
    }

    func reset() {
        requestID = UUID()
        items = []
        state = .idle
    }

    func load(using fetch: @Sendable () async throws -> [Item]) async {
        let request = UUID()
        requestID = request
        state = .loading
        do {
            let fresh = try await fetch()
            try Task.checkCancellation()
            guard requestID == request else { return }
            items = fresh
            state = .loaded
        } catch {
            guard requestID == request else { return }
            if Task.isCancelled || error is CancellationError {
                state = items.isEmpty ? .idle : .loaded
            } else if let searchError = error as? PodcastSearch.SearchError, case .noResults = searchError {
                items = []
                state = .loaded
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

// MARK: - New and Search tabs
//
// Two tabs, the way the Podcasts app splits them (checked against the iOS
// 27.2 beta 2 build: `TITLE_CATALOG` "New" and `TITLE_SEARCH` "Search").
//
// New is the shelves you take in at a glance — what you might like, favourite
// categories, "Because You Listen to", the top shows and top episodes.
//
// Search, before you type, is only the categories, as big colour tiles that
// each open their own page. Typing shows your own library first, then shows,
// then episodes. Nothing subscribes on a tap: a show opens a preview of itself
// with its episodes, and following it is a deliberate button on that page.
//
// This used to be one "Discover" tab doing both, with the categories at the
// bottom of the shelves.

struct DiscoverView: View {
    enum Mode { case new, search }
    var mode: Mode = .new

    @Environment(\.modelContext) private var context
    /// Pass 40: the shows followed, from `LiveQuery` while this tab shows
    /// (its `@Query` redrew this page on every library save — 178 times in
    /// 40 s of back-catalogue-style saves, tab hidden or not). Each show's
    /// own fields reach the page through observation.
    @State private var followed: [Podcast] = []
    private var podcasts: [Podcast] { followed.filter(\.isLive) }
    private let active: Bool

    init(mode: Mode = .new, active: Bool = true) {
        self.mode = mode
        self.active = active
    }

    @State private var search = ""
    /// Pass 89: Find (⌘F) puts the cursor in the search field.
    @FocusState private var searchFieldFocused: Bool
    /// Pass 45: Apple's two sources while searching (27.2 b2
    /// `SEARCH_SOURCE_STORE`, `SEARCH_SOURCE_LIBRARY`).
    @State private var searchScope: SearchScope = .store
    enum SearchScope: Hashable { case store, library }
    @State private var showSearch = CatalogLoader<PodcastSearchResult>()
    @State private var episodeSearch = CatalogLoader<DiscoverService.EpisodeResult>()
    @State private var hostSearch = CatalogLoader<PodcastSearchResult>()
    @State private var chart: [PodcastSearchResult] = []
    @State private var topEpisodes: [DiscoverService.ChartEpisode] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var searchErrorMessage: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var activeSearchTerm = ""
    @State private var recommendations: [TasteProfile.Suggestion] = []
    @State private var recommendationNote: String?
    @AppStorage("recentSearches") private var recentRaw = ""
    /// Categories pinned from a category tile, each shown as its own shelf.
    @AppStorage("favoriteCategories") private var favoriteRaw = ""
    @State private var favoriteShelves: [Int: [PodcastSearchResult]] = [:]
    /// "Because You Listen to …", one shelf for each of the shows you
    /// listen to most — the kind of hand-built row Apple's editors make,
    /// built here from what you actually play.
    @State private var becauseShelves: [(show: String, results: [PodcastSearchResult])] = []
    /// Your own episodes whose titles match, and what was said in them.
    @State private var myEpisodes: [Episode] = []
    @State private var transcriptHits: [LibraryIndex.TranscriptHit] = []
    /// Shows by a host of that name, and your episodes that name them as a
    /// host or guest (from the feed's `podcast:person` tags).
    @State private var peopleShows: [PodcastSearchResult] = []
    @State private var episodesWithPerson: [Episode] = []
    @Environment(AppSettings.self) private var settings
    @Environment(ProcessingPipeline.self) private var pipeline
    /// Where a tap goes. Buttons set this and one `navigationDestination`
    /// follows it: a `NavigationLink` inside a list row makes the list draw a
    /// disclosure chevron beside it, and the first screenshot of this page had
    /// a column of stray chevrons down the middle of the category grid.
    @State private var route: DiscoverRoute?
    /// Apple's own page for this tab — New, or Search's categories — when it
    /// can be read. PodSkipper's own shelves stand in when it can't.
    @State private var applePage: StorePage?
    @State private var appleLoading = true
    @State private var storeLink: StoreLink?

    private var appleAddress: URL? { StoreClient.url(forPath: mode == .new ? "new" : "search") }

    private func loadApplePage(force: Bool) async {
        guard let url = appleAddress else {
            appleLoading = false; return
        }
        if applePage == nil { applePage = StoreClient.cached(url) }
        if let applePage, !force, StoreClient.isFresh(applePage) { appleLoading = false; return }
        if let fresh = try? await StoreClient.load(url, force: force) { applePage = fresh }
        appleLoading = false
    }

    @Environment(\.horizontalSizeClass) private var sizeClass

    private var subscribed: Set<String> { Set(podcasts.map(\.feedURL)) }
    private var trimmed: String { search.trimmingCharacters(in: .whitespaces) }
    private var searching: Bool { !trimmed.isEmpty }
    private var showResults: [PodcastSearchResult] { showSearch.items }
    private var episodeResults: [DiscoverService.EpisodeResult] { episodeSearch.items }
    private var recent: [String] { recentRaw.split(separator: "\n").map(String.init) }
    private var favorites: [DiscoverService.Category] {
        let ids = favoriteRaw.split(separator: ",").compactMap { Int($0) }
        return ids.compactMap { id in DiscoverService.categories.first { $0.id == id } }
    }

    private func toggleFavorite(_ category: DiscoverService.Category) {
        var ids = favoriteRaw.split(separator: ",").compactMap { Int($0) }
        if let at = ids.firstIndex(of: category.id) { ids.remove(at: at) } else { ids.append(category.id) }
        favoriteRaw = ids.map(String.init).joined(separator: ",")
        Haptics.select()
        Task { await loadFavoriteShelves() }
    }

    private var categoryGrid: [GridItem] {
        // Keep two comfortably readable columns on iPhone. The previous
        // minimum plus Dynamic Type could leave tiles narrower than their
        // text, producing the reported overlap/compression in Search.
        AdaptiveGrid.columns(compactMinimum: 160, regularMinimum: 220,
                             spacing: 12, isRegular: sizeClass == .regular)
    }

    var body: some View {
        switch mode {
        case .new:
            page
                .navigationTitle("New")
                .watchName("New")
                // Pass 48: tab roots take Apple's inline large title.
                .tabRootTitle()
                .task {
                    // The directory's charts only feed the fallback page.
                    await loadApplePage(force: false)
                    if applePage == nil {
                        async let shows: Void = loadChart()
                        async let episodes: Void = loadTopEpisodes()
                        _ = await (shows, episodes)
                    }
                    if recommendations.isEmpty { await loadRecommendations() }
                    await loadFavoriteShelves()
                    if becauseShelves.isEmpty { await loadBecauseShelves() }
                }
                .refreshable {
                    await loadApplePage(force: true)
                    if applePage == nil {
                        await loadChart()
                        await loadTopEpisodes()
                    }
                    Feel.selection.play()
                }
        case .search:
            page
                .navigationTitle("Search")
                .watchName("Search")
                // Apple's iOS 27 Search tab: a large title on the bar's own
                // line, the field always under it. (A pinned field held a
                // plain large title collapsed to a small one; the automatic
                // drawer hid the field until a pull.)
                .tabRootTitle()
                // Pass 48: the field always shown under the title, named for
                // where it searches (Apple's iOS 27 Search tab: "Apple
                // Podcasts"; 27.2 `SEARCH_SOURCE_STORE`/`SEARCH_LIBRARY_PLACEHOLDER`).
                // It was a minimized button at the top right, so the Search
                // tab opened on categories with no field to type in.
                .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                            prompt: Text(searchScope == .store ? "Apple Podcasts" : "Library"))
                .searchFocused($searchFieldFocused)
                // Pass 89: Find from the menu bar or ⌘F, also when it opened
                // this page — after the tab switch has drawn the field.
                .onChange(of: AppRouter.shared.focusSearchPending, initial: true) { _, pending in
                    guard pending else { return }
                    AppRouter.shared.focusSearchPending = false
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        searchFieldFocused = true
                    }
                }
                .searchScopes($searchScope, activation: .onSearchPresentation) {
                    Text("Apple Podcasts").tag(SearchScope.store)
                    Text("Library").tag(SearchScope.library)
                }
                .searchSuggestions {
                    // Apple's "Recently Searched" with its Clear (27.2
                    // `RECENTLY_SEARCHED_HEADER_TITLE`, `_CLEAR_ALL`).
                    if trimmed.isEmpty, !recent.isEmpty {
                        Section {
                            ForEach(recent, id: \.self) { term in
                                // Plain text, not the accent: Apple's recent
                                // searches read as rows, not links.
                                Label {
                                    Text(term).foregroundStyle(.primary)
                                } icon: {
                                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(.quiet)
                                }
                                // A suggestion row is a button the system
                                // tints; its own text colour alone lost.
                                .tint(.primary)
                                .searchCompletion(term)
                                // Apple's "Remove" for one of them (27.3 `RECENTLY_SEARCHED_REMOVE_ITEM`).
                                .swipeActions(edge: .trailing) {
                                    Button("Remove", role: .destructive) { forget(term) }
                                }
                                .contextMenu {
                                    Button("Remove", systemImage: "trash", role: .destructive) { forget(term) }
                                }
                            }
                        } header: {
                            HStack {
                                Text("Recently Searched")
                                Spacer()
                                Button("Clear") { recentRaw = "" }
                                    .accessibilityIdentifier("search.recent.clear")
                            }
                        }
                    }
                }
                .onSubmit(of: .search) { remember(trimmed) }
                // Opening a result counts as a search too: most searches end
                // on a tap, not on the keyboard's Search key, so the recent
                // list stayed empty.
                .onChange(of: route) { _, new in if new != nil, searching { remember(trimmed) } }
                .onChange(of: search) { _, value in scheduleSearch(value) }
                .onDisappear { searchTask?.cancel(); isSearching = false }
                .onAppear {
                    if searching, showSearch.state == .idle || episodeSearch.state == .idle {
                        scheduleSearch(search)
                    }
                }
        }
    }

    private var page: some View {
        List {
            switch mode {
            case .new:
                if let applePage {
                    // Apple's New page itself — see `StoreClient`.
                    StoreShelves(page: applePage) { storeLink = $0 }
                    // PodSkipper's own, built from what you play, after
                    // Apple's.
                    recommendationsShelf
                    favoriteShelvesSection
                    becauseShelvesSection
                } else if appleLoading {
                    ProgressView().frame(maxWidth: .infinity).plainRow(top: 80, bottom: 40)
                } else {
                    errorLine
                    browse
                }
            case .search:
                if searching {
                    errorLine
                    results
                } else if let applePage {
                    StoreShelves(page: applePage) { storeLink = $0 }
                } else if appleLoading {
                    ProgressView().frame(maxWidth: .infinity).plainRow(top: 80, bottom: 40)
                } else {
                    categories
                }
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .measuresListWidth()
        .amoledScreen()
        .task { if mode == .search { await loadApplePage(force: false) } }
        .keepsCurrent(appleAddress?.absoluteString, page: $applePage)
        .background {
            if active {
                LiveQuery(FetchDescriptor<Podcast>()) { followed = $0 }
            }
        }
        .navigationDestination(item: $storeLink) { StoreDestination(link: $0) }
        .navigationDestination(item: $route) { route in
            switch route {
            case .show(let show):              ShowPreviewView(show: show)
            case .previewEpisode(let preview): PreviewEpisodeDetailView(route: preview)
            case .category(let category):      CategoryView(category: category)
            case .chart:                       ChartListView(title: "Top Shows", shows: chart)
            case .episodeChart(let episodes):  EpisodeChartListView(episodes: episodes)
            case .searchShows(let shows):      ChartListView(title: "Shows", shows: shows, ranked: false)
            case .searchEpisodes(let episodes): SearchEpisodeListView(episodes: episodes)
            case .library(let link):
                if let podcast = context.model(for: link.id) as? Podcast {
                    ShowDetailView(podcast: podcast)
                } else {
                    ContentUnavailableView("Show not found", systemImage: "questionmark")
                }
            }
        }
    }

    @ViewBuilder
    private var errorLine: some View {
        if let message = mode == .search ? searchErrorMessage : errorMessage {
            VStack(alignment: .leading, spacing: 8) {
                Label(message, systemImage: "wifi.exclamationmark")
                    .foregroundStyle(.quiet)
                Button("Retry") {
                    if mode == .search { scheduleSearch(search) }
                    else { Task { await loadChart(); await loadTopEpisodes() } }
                }
                .accessibilityIdentifier("catalog.search.retry")
            }
            .font(.callout)
            .accessibilityIdentifier("catalog.search.error")
            .plainRow()
        }
    }

    // MARK: Browse

    @ViewBuilder
    private var browse: some View {
        recommendationsShelf
        favoriteShelvesSection
        becauseShelvesSection

        if !chart.isEmpty {
            SectionHeader(title: "Top Shows") {
                Button("See All") { route = .chart }
                    .font(.subheadline)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accentHot)
            }
            NavigationShelf(items: Array(chart.prefix(15).enumerated().map { RankedShow(rank: $0.offset + 1, show: $0.element) }),
                       artwork: { $0.show.artworkURL },
                       size: Metrics.artStrip) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(item.rank)")
                        .font(.system(size: Metrics.metaSize, weight: .bold).monospacedDigit())
                        .foregroundStyle(.quiet)
                    Text(item.show.title)
                        .font(.footnote.weight(.medium))
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    Text(item.show.author)
                        .font(.system(size: UIScale.pt(12)))
                        .lineLimit(1)
                        .foregroundStyle(.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            } onTap: { item in
                route = .show(item.show)
            }
            .fullWidthRow()
        } else if errorMessage == nil {
            ProgressView().messageRow()
        }

        if !topEpisodes.isEmpty {
            SectionHeader(title: "Top Episodes") {
                Button("See All") { route = .episodeChart(topEpisodes) }
                    .font(.subheadline)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accentHot)
            }
            ForEach(Array(topEpisodes.prefix(6).enumerated()), id: \.element.id) { index, episode in
                Button { route = .previewEpisode(PreviewEpisodeRoute(chartEpisode: episode)) } label: {
                    ChartEpisodeRow(rank: index + 1, episode: episode)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contentRow(top: 10, bottom: 10)
            }
        }

    }

    /// The Search tab before anything is typed: the categories and nothing
    /// else, as the Podcasts app has it.
    @ViewBuilder
    private var categories: some View {
        SectionHeader("Categories")
        LazyVGrid(columns: categoryGrid, spacing: 12) {
            ForEach(Array(DiscoverService.categories.enumerated()), id: \.element.id) { index, item in
                Button { route = .category(item) } label: {
                    CategoryTile(category: item, index: index,
                                 isFavorite: favorites.contains(item))
                }
                .buttonStyle(.plain)
                // Pin a category and its chart becomes a shelf at the top of
                // New — Apple's "favourite categories", kept on this phone.
                // Pass 89: with a preview of its own, so touch and hold lifts
                // this tile rather than the list row holding the whole grid.
                .contextMenu {
                    Button(favorites.contains(item) ? "Remove from Favourites" : "Add to Favourites",
                           systemImage: favorites.contains(item) ? "star.slash" : "star") {
                        toggleFavorite(item)
                    }
                } preview: {
                    CategoryTile(category: item, index: index, isFavorite: favorites.contains(item))
                        .frame(width: UIScale.pt(220), height: UIScale.pt(110))
                }
            }
        }
        .plainRow(top: 2, bottom: 10)
    }

    @ViewBuilder
    private var favoriteShelvesSection: some View {
        ForEach(favorites) { category in
            if let shows = favoriteShelves[category.id], !shows.isEmpty {
                SectionHeader(title: "Top in \(category.name)") {
                    Button("See All") { route = .category(category) }
                        .font(.subheadline)
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accentHot)
                }
                NavigationShelf(items: Array(shows.prefix(15)), artwork: { $0.artworkURL },
                                size: Metrics.artStrip) { show in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(show.title)
                            .font(.footnote.weight(.medium))
                            .lineLimit(2)
                            .foregroundStyle(.primary)
                        Text(subscribed.contains(show.feedURL) ? "Following" : show.author)
                            .font(.system(size: UIScale.pt(12)))
                            .lineLimit(1)
                            .foregroundStyle(subscribed.contains(show.feedURL) ? .green : Color.quietLabel)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                } onTap: { show in
                    route = .show(show)
                }
                .fullWidthRow()
            }
        }
    }

    @ViewBuilder
    private var becauseShelvesSection: some View {
        ForEach(becauseShelves, id: \.show) { shelf in
            SectionHeader("Because You Listen to \(shelf.show)")
            NavigationShelf(items: shelf.results, artwork: { $0.artworkURL }, size: Metrics.artStrip) { show in
                VStack(alignment: .leading, spacing: 2) {
                    Text(show.title)
                        .font(.footnote.weight(.medium))
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    Text(show.author)
                        .font(.system(size: UIScale.pt(12)))
                        .lineLimit(1)
                        .foregroundStyle(.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            } onTap: { show in
                route = .show(show)
            }
            .fullWidthRow()
        }
    }

    private func loadBecauseShelves() async {
        let top = podcasts.filter { !$0.isArchived }
            .sorted { CountsCache.counts(for: $0).listened > CountsCache.counts(for: $1).listened }
            .prefix(2)
        var shelves: [(show: String, results: [PodcastSearchResult])] = []
        for show in top where CountsCache.counts(for: show).listened > 0 {
            if let found = try? await DiscoverService.related(to: show, limit: 16) {
                let fresh = found.filter { !subscribed.contains($0.feedURL) }
                if fresh.count >= 3 { shelves.append((show.title, Array(fresh.prefix(12)))) }
            }
        }
        becauseShelves = shelves
    }

    private func loadFavoriteShelves() async {
        for category in favorites where favoriteShelves[category.id] == nil {
            if let shows = try? await DiscoverService.topShows(genre: category.id, limit: 25) {
                favoriteShelves[category.id] = shows
            }
        }
    }

    /// Ranked on the device, against what you actually listen to.
    @ViewBuilder
    private var recommendationsShelf: some View {
        if !recommendations.isEmpty {
            SectionHeader(title: "For You") {
                if let note = recommendationNote {
                    Text(note).font(.footnote).foregroundStyle(.quiet).lineLimit(1)
                }
            }
            NavigationShelf(items: recommendations, artwork: { $0.show.artworkURL },
                       size: Metrics.artStrip) { suggestion in
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.show.title)
                        .font(.footnote.weight(.medium))
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    if subscribed.contains(suggestion.show.feedURL) {
                        Label("Following", systemImage: "checkmark")
                            .font(.system(size: UIScale.pt(12), weight: .semibold))
                            .foregroundStyle(.green)
                    } else if !suggestion.becauseOf.isEmpty {
                        Text("Because you like \(suggestion.becauseOf)")
                            .font(.system(size: UIScale.pt(12)))
                            .foregroundStyle(.quiet)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            } onTap: { suggestion in
                route = .show(suggestion.show)
            }
            .fullWidthRow()
        }
    }

    // MARK: Results

    private var libraryMatches: [Podcast] {
        podcasts.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.author.localizedCaseInsensitiveContains(trimmed)
        }
        .prefix(5).map { $0 }
    }

    @ViewBuilder
    private var results: some View {
        let library = searchScope == .library
        let mine = library ? libraryMatches : []
        let myEpisodes = library ? self.myEpisodes : []
        let transcriptHits = library ? self.transcriptHits : []
        let episodesWithPerson = library ? self.episodesWithPerson : []
        let peopleShows = library ? [] : self.peopleShows
        let showResults = library ? [] : self.showResults
        let episodeResults = library ? [] : self.episodeResults
        if !mine.isEmpty {
            SectionHeader("In Your Library")
            ForEach(mine) { podcast in
                Button { route = .library(ShowRoute(podcast)) } label: {
                    ShowRow(podcast: podcast).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contentRow(top: 10, bottom: 10)
            }
        }

        if !peopleShows.isEmpty {
            SectionHeader("Hosted by \(trimmed)")
            NavigationShelf(items: peopleShows, artwork: { $0.artworkURL }, size: Metrics.artStrip) { show in
                VStack(alignment: .leading, spacing: 2) {
                    Text(show.title)
                        .font(.footnote.weight(.medium))
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    Text(show.author)
                        .font(.system(size: UIScale.pt(12)))
                        .lineLimit(1)
                        .foregroundStyle(.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            } onTap: { show in
                route = .show(show)
            }
            .fullWidthRow()
        }

        if !episodesWithPerson.isEmpty {
            SectionHeader("With \(trimmed)")
            ForEach(episodesWithPerson) { episode in
                EpisodeListRow(episode: episode)
            }
        }

        if !myEpisodes.isEmpty {
            SectionHeader("Your Episodes")
            ForEach(myEpisodes) { episode in
                EpisodeListRow(episode: episode)
            }
        }

        // Words said in episodes PodSkipper has transcribed — something only
        // an app that keeps the transcripts can offer. Tapping plays from
        // that moment.
        if !transcriptHits.isEmpty {
            SectionHeader("Said in Your Episodes")
            ForEach(transcriptHits) { hit in
                Button { playHit(hit) } label: {
                    TranscriptHitRow(hit: hit, term: trimmed).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contentRow(top: 10, bottom: 10)
            }
        }

        // Pass 49: Apple's results open on "Top Results" (27.2
        // `SEARCH_RESULTS_TOP_RESULTS`) — the closest shows and episodes in
        // one short list — before the Shows and Episodes sections.
        let top = library ? [] : SearchTopResults.pick(shows: showResults, episodes: episodeResults, term: trimmed)
        if !top.isEmpty {
            SectionHeader("Top Results")
            ForEach(top) { item in
                Button {
                    switch item {
                    case .show(let show):       route = .show(show)
                    case .episode(let episode): route = .previewEpisode(PreviewEpisodeRoute(episodeResult: episode))
                    }
                } label: {
                    TopResultRow(item: item, isSubscribed: item.feedURL.map(subscribed.contains) ?? false)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.top")
                .contentRow(top: 8, bottom: 8)
            }
        }

        if !showResults.isEmpty {
            SectionHeader(title: "Shows") {
                if showResults.count > 3 {
                    Button("See All") { route = .searchShows(showResults) }
                        .font(.subheadline)
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accentHot)
                }
            }
            NavigationShelf(items: showResults, artwork: { $0.artworkURL }, size: Metrics.artStrip) { show in
                VStack(alignment: .leading, spacing: 2) {
                    Text(show.title)
                        .font(.footnote.weight(.medium))
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    Text(subscribed.contains(show.feedURL) ? "Following" : show.author)
                        .font(.system(size: UIScale.pt(12)))
                        .lineLimit(1)
                        .foregroundStyle(subscribed.contains(show.feedURL) ? .green : Color.quietLabel)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            } onTap: { show in
                route = .show(show)
            }
            .fullWidthRow()
        }

        // The episodes Top Results already holds aren't listed twice, and the
        // rest stop at six with See All, as Apple's sections do.
        let shownAbove = Set(top.compactMap(\.episodeID))
        let moreEpisodes = episodeResults.filter { !shownAbove.contains($0.id) }
        if !moreEpisodes.isEmpty {
            SectionHeader(title: "Episodes") {
                if moreEpisodes.count > SearchTopResults.episodeRows {
                    Button("See All") { route = .searchEpisodes(episodeResults) }
                        .font(.subheadline)
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accentHot)
                }
            }
            ForEach(moreEpisodes.prefix(SearchTopResults.episodeRows)) { episode in
                Button { route = .previewEpisode(PreviewEpisodeRoute(episodeResult: episode)) } label: {
                    EpisodeResultRow(episode: episode).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contentRow(top: 10, bottom: 10)
            }
        }

        if showResults.isEmpty && episodeResults.isEmpty && mine.isEmpty
            && myEpisodes.isEmpty && transcriptHits.isEmpty && peopleShows.isEmpty
            && episodesWithPerson.isEmpty {
            if isSearching {
                ProgressView().messageRow()
            } else if searchErrorMessage == nil {
                // Apple's words (27.2 `NO_SEARCH_RESULTS_CONTENT_UNAVAILABLE_VIEW_*`).
                ContentUnavailableView("No Results", systemImage: "magnifyingglass",
                                       description: Text("We couldn’t find anything for “\(trimmed)”. Try something else."))
                    .accessibilityIdentifier("catalog.search.empty")
                    .messageRow()
            }
        }
    }

    // MARK: Loading

    private func scheduleSearch(_ value: String) {
        searchTask?.cancel()
        let term = value.trimmingCharacters(in: .whitespaces)
        if term != activeSearchTerm {
            showSearch.reset(); episodeSearch.reset(); hostSearch.reset()
            myEpisodes = []; transcriptHits = []; peopleShows = []; episodesWithPerson = []
            activeSearchTerm = term
        }
        searchErrorMessage = nil
        guard term.count >= 2 else {
            isSearching = false
            myEpisodes = []; transcriptHits = []; peopleShows = []; episodesWithPerson = []
            return
        }
        isSearching = true
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            // Your own library first — it answers instantly and offline.
            // Pass 93: every title is compared, thousands of them, so off the main thread; only the few found are read here.
            let found = await LibrarySearch.episodes(term, container: context.container)
            guard !Task.isCancelled else { return }
            myEpisodes = LibrarySearch.read(found.titled, in: context)
            // Episodes that name this person as a host or guest. Many feeds
            // don't tag people, so titles are searched too ("… feat. Sam
            // Tallent") — and those already show under Your Episodes.
            episodesWithPerson = LibrarySearch.read(found.naming, in: context)
            async let said = LibraryIndexStatus.shared.searchTranscripts(term)
            async let shows: Void = showSearch.load { try await PodcastSearch.search(term, limit: 30) }
            async let episodes: Void = episodeSearch.load { try await DiscoverService.searchEpisodes(term, limit: 25) }
            async let hosts: Void = hostSearch.load { try await PodcastSearch.searchPeople(term, limit: 12) }
            let (_, _, foundSaid, _) = await (shows, episodes, said, hosts)
            guard !Task.isCancelled else { return }
            // Only when the name reads as a person's — two words or more — and
            // only shows whose listed author actually carries that name: the
            // directory's author search also returns shows that merely
            // mention it (a guest on The Joe Rogan Experience).
            let words = term.lowercased().split(separator: " ").map(String.init)
            let byPerson = hostSearch.items.filter { show in
                let author = show.author.lowercased()
                return words.allSatisfy { author.contains($0) }
            }
            peopleShows = words.count >= 2 ? byPerson : []
            transcriptHits = foundSaid
            let failures = [showSearch.failure, episodeSearch.failure, hostSearch.failure].compactMap { $0 }
            if !failures.isEmpty {
                searchErrorMessage = "The online catalog couldn't finish this search. Your library results are still available."
            }
            isSearching = false
        }
    }

    private func playHit(_ hit: LibraryIndex.TranscriptHit) {
        guard let episode = context.model(for: hit.id) as? Episode else { return }
        // A couple of seconds early, so the sentence is heard from its start.
        let start = max(0, hit.at - 2)
        PlayCoordinator.play(episode, settings: settings, pipeline: pipeline, startingAt: start)
        Haptics.select()
    }

    private func remember(_ term: String) {
        guard term.count >= 2 else { return }
        var list = recent.filter { $0.caseInsensitiveCompare(term) != .orderedSame }
        list.insert(term, at: 0)
        recentRaw = list.prefix(8).joined(separator: "\n")
    }

    private func forget(_ term: String) { recentRaw = recent.filter { $0 != term }.joined(separator: "\n") }

    private func loadChart() async {
        do {
            chart = try await DiscoverService.topShows(genre: nil)
            errorMessage = nil
        } catch {
            if chart.isEmpty { errorMessage = error.localizedDescription }
        }
    }

    private func loadTopEpisodes() async {
        if let found = try? await DiscoverService.topEpisodes(limit: 25) {
            topEpisodes = found
        }
    }

    /// Builds the taste profile, gathers candidates, and ranks them here.
    private func loadRecommendations() async {
        let seeds = podcasts.filter { !$0.isArchived }.map { show in
            TasteProfile.ShowSeed(
                title: show.title,
                author: show.author,
                category: show.category,
                summary: show.plainSummary,
                // From the background count: summing every episode of every
                // show here walked the whole library on the main thread.
                secondsListened: CountsCache.counts(for: show).listened
            )
        }
        guard !seeds.isEmpty else { return }

        let profile = await Task.detached(priority: .utility) {
            TasteProfile.build(shows: seeds)
        }.value
        guard profile.isUsable else { return }

        var candidates: [PodcastSearchResult] = []
        for genre in profile.genres.prefix(2) {
            if let found = try? await PodcastSearch.search(genre, limit: 25) {
                candidates.append(contentsOf: found)
            }
        }
        let biggest = podcasts
            .filter { !$0.isArchived }
            .sorted { CountsCache.counts(for: $0).listened > CountsCache.counts(for: $1).listened }
            .prefix(3)
        for show in biggest {
            if let found = try? await DiscoverService.related(to: show, limit: 20) {
                candidates.append(contentsOf: found)
            }
        }
        guard !candidates.isEmpty else { return }

        let pool = candidates
        let following = subscribed
        recommendations = await Task.detached(priority: .utility) {
            TasteProfile.rank(pool, against: profile, excluding: following, limit: 14)
        }.value
        recommendationNote = profile.usedFallback ? "matched on your library" : "ranked on this device"
    }
}

private struct RankedShow: Identifiable {
    let rank: Int
    let show: PodcastSearchResult
    var id: Int { show.id }
}

extension View {
    /// A horizontal shelf runs edge to edge; its own padding does the gutter.
    func fullWidthRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 10, trailing: 0))
    }
}

// MARK: - Shelf

/// A horizontal row of covers with captions that line up on the left.
struct NavigationShelf<Item: Identifiable, Caption: View>: View {
    let items: [Item]
    let artwork: (Item) -> String?
    var size: CGFloat = Metrics.artStrip
    @ViewBuilder var caption: (Item) -> Caption
    var onTap: (Item) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(items) { item in
                    Button { onTap(item) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Artwork(url: artwork(item), size: size)
                            caption(item).frame(width: size, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .rowScrollTransition(axis: .horizontal)
                }
            }
            .padding(.horizontal, Metrics.gutter)
        }
        .scrollClipDisabled()
    }
}

enum DiscoverRoute: Hashable {
    case show(PodcastSearchResult)
    /// A chart or search-result episode, before it's known whether you
    /// already follow the show — `PreviewEpisodeDetailView` itself opens the
    /// real episode page instead when you do.
    case previewEpisode(PreviewEpisodeRoute)
    case category(DiscoverService.Category)
    case chart
    /// "See All" on the Top Episodes shelf — distinct from `chart`, which is
    /// the shows chart.
    case episodeChart([DiscoverService.ChartEpisode])
    /// By id, as the other show links go: the model itself here stopped the build whenever the compiler read this file
    /// before `Podcast`'s macro (Pass 93).
    case library(ShowRoute)
    /// See All under a search's Shows and Episodes.
    case searchShows([PodcastSearchResult])
    case searchEpisodes([DiscoverService.EpisodeResult])
}

/// Apple's "Top Results": the few results whose titles answer what was
/// typed, shows first, ahead of the full Shows and Episodes sections.
enum SearchTopResults {
    static let limit = 4
    /// Rows the Episodes section shows before See All.
    static let episodeRows = 6

    enum Item: Hashable, Identifiable {
        case show(PodcastSearchResult)
        case episode(DiscoverService.EpisodeResult)

        var id: String {
            switch self {
            case .show(let show):       "show-\(show.id)"
            case .episode(let episode): "episode-\(episode.id)"
            }
        }
        var episodeID: Int? { if case .episode(let episode) = self { episode.id } else { nil } }
        var feedURL: String? { if case .show(let show) = self { show.feedURL } else { nil } }
    }

    /// How closely a title answers the words typed: 3 it is them, 2 it
    /// starts with them, 1 it holds every word, 0 not at all. Case, accents
    /// and punctuation don't count.
    static func closeness(_ title: String, to term: String) -> Int {
        let title = fold(title), term = fold(term)
        guard !term.isEmpty else { return 0 }
        if title == term { return 3 }
        if title.hasPrefix(term + " ") { return 2 }
        let words = Set(title.split(separator: " "))
        return term.split(separator: " ").allSatisfy(words.contains) ? 1 : 0
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Up to two shows, then episodes, then more shows, each kind closest
    /// first and in the directory's order among equals. When no title holds
    /// the words, the directory's first show and episode stand in.
    static func pick(shows: [PodcastSearchResult], episodes: [DiscoverService.EpisodeResult],
                     term: String) -> [Item] {
        func ranked<T>(_ items: [T], _ title: (T) -> String) -> [T] {
            var scored: [(at: Int, score: Int, item: T)] = []
            for (at, item) in items.enumerated() {
                let score = closeness(title(item), to: term)
                if score > 0 { scored.append((at, score, item)) }
            }
            scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.at < $1.at }
            return scored.map(\.item)
        }
        let closeShows = ranked(shows, \.title)
        let closeEpisodes = ranked(episodes, \.title)
        guard !closeShows.isEmpty || !closeEpisodes.isEmpty else {
            return (shows.first.map { [.show($0)] } ?? []) + (episodes.first.map { [.episode($0)] } ?? [])
        }
        var items = closeShows.prefix(2).map(Item.show)
        items += closeEpisodes.prefix(limit - items.count).map(Item.episode)
        items += closeShows.dropFirst(2).prefix(limit - items.count).map(Item.show)
        return items
    }
}

/// A Top Results row: what it is ("Show", "Episode") beside who made it.
struct TopResultRow: View {
    let item: SearchTopResults.Item
    var isSubscribed = false

    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: artwork, size: UIScale.pt(56))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: Metrics.subtitleSize, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(subtitle)
                    .font(.system(size: Metrics.metaSize))
                    .foregroundStyle(isSubscribed ? .green : Color.quietLabel)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var artwork: String? {
        switch item {
        case .show(let show):       show.artworkURL
        case .episode(let episode): episode.artworkURL
        }
    }
    private var title: String {
        switch item {
        case .show(let show):       show.title
        case .episode(let episode): episode.title
        }
    }
    private var subtitle: String {
        switch item {
        case .show(let show):       isSubscribed ? "Show · Following" : "Show · \(show.author)"
        case .episode(let episode): "Episode · \(episode.showTitle)"
        }
    }
}

/// See All under a search's Episodes.
struct SearchEpisodeListView: View {
    let episodes: [DiscoverService.EpisodeResult]

    var body: some View {
        List {
            ForEach(episodes) { episode in
                NavigationLink {
                    PreviewEpisodeDetailView(route: PreviewEpisodeRoute(episodeResult: episode))
                } label: {
                    EpisodeResultRow(episode: episode)
                }
                .contentRow(top: 10, bottom: 10)
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .navigationTitle("Episodes")
        .watchName("Episodes")
        .amoledScreen()
    }
}

// MARK: - Rows and tiles

struct ChartEpisodeRow: View {
    let rank: Int
    let episode: DiscoverService.ChartEpisode

    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: episode.artworkURL, size: UIScale.pt(64))
            VStack(alignment: .leading, spacing: 3) {
                Text("\(rank) · \(episode.showName)")
                    .font(.system(size: Metrics.metaSize, weight: .medium))
                    .foregroundStyle(.quiet)
                    .lineLimit(1)
                Text(episode.title)
                    .font(.system(size: Metrics.subtitleSize, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
    }
}

struct EpisodeResultRow: View {
    let episode: DiscoverService.EpisodeResult

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Artwork(url: episode.artworkURL, size: UIScale.pt(64))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let date = episode.releaseDate {
                        Text(date, format: .dateTime.month(.abbreviated).day().year())
                    }
                    if episode.duration > 0 {
                        Text("·").accessibilityHidden(true)
                        Text(formatDuration(episode.duration))
                    }
                }
                .font(.system(size: Metrics.metaSize, weight: .medium))
                .foregroundStyle(.quiet)
                Text(episode.title)
                    .font(.system(size: Metrics.subtitleSize, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(episode.showTitle)
                    .font(.system(size: Metrics.metaSize))
                    .foregroundStyle(.quiet)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

/// A category as a big colour tile, the way the Podcasts app browses them.
struct CategoryTile: View {
    let category: DiscoverService.Category
    let index: Int
    var isFavorite = false

    private var tint: Color {
        Color(hue: Double((index * 37) % 360) / 360, saturation: 0.62, brightness: 0.52)
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous)
                .fill(LinearGradient(colors: [tint, tint.opacity(0.65)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: category.symbol)
                .font(.system(size: UIScale.pt(44), weight: .semibold))
                .foregroundStyle(.white.opacity(0.22))
                .rotationEffect(.degrees(-12))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(10)
                .accessibilityHidden(true)
            Text(category.name)
                .font(.system(size: Metrics.bodySize, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(12)
            if isFavorite {
                Image(systemName: "star.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .accessibilityLabel("Favourite")
            }
        }
        .frame(minHeight: 108)
        .contentShape(RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
    }
}

// MARK: - Category page

struct CategoryView: View {
    let category: DiscoverService.Category
    @State private var catalog = CatalogLoader<PodcastSearchResult>()
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var shows: [PodcastSearchResult] { catalog.items }

    private var grid: [GridItem] {
        AdaptiveGrid.columns(compactMinimum: 158, regularMinimum: 200,
                             spacing: 14, isRegular: sizeClass == .regular)
    }

    var body: some View {
        ScrollView {
            if shows.isEmpty {
                if let failure = catalog.failure {
                    VStack(spacing: 12) {
                        ContentUnavailableView("Couldn't Load \(category.name)",
                            systemImage: "wifi.exclamationmark", description: Text(failure))
                        Button("Retry") { Task { await load() } }
                            .accessibilityIdentifier("category.retry")
                    }
                    .accessibilityIdentifier("category.error")
                    .padding(.top, 60)
                } else if catalog.state == .loaded {
                    ContentUnavailableView("No Shows Available", systemImage: category.symbol,
                        description: Text("The public catalog returned no shows in \(category.name)."))
                        .accessibilityIdentifier("category.empty")
                        .padding(.top, 60)
                } else {
                    ProgressView("Loading \(category.name)…")
                        .accessibilityIdentifier("category.loading")
                        .padding(.top, 80)
                }
            } else {
                LazyVGrid(columns: grid, alignment: .leading, spacing: 18) {
                    ForEach(Array(shows.enumerated()), id: \.element.id) { index, show in
                        NavigationLink {
                            ShowPreviewView(show: show)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Artwork(url: show.artworkURL, size: Metrics.artTile)
                                    .frame(maxWidth: .infinity)
                                Text("\(index + 1)")
                                    .font(.system(size: Metrics.metaSize, weight: .bold).monospacedDigit())
                                    .foregroundStyle(.quiet)
                                Text(show.title)
                                    .font(.footnote.weight(.semibold))
                                    .lineLimit(2)
                                    .foregroundStyle(.primary)
                                Text(show.author)
                                    .font(.system(size: UIScale.pt(12)))
                                    .lineLimit(1)
                                    .foregroundStyle(.quiet)
                            }
                            .multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 8)
                if let failure = catalog.failure {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Showing the previous chart. \(failure)", systemImage: "wifi.exclamationmark")
                            .foregroundStyle(.quiet)
                        Button("Retry") { Task { await load() } }
                            .accessibilityIdentifier("category.retry")
                    }
                    .font(.callout)
                    .padding(.horizontal, Metrics.gutter)
                }
                BottomClearance()
            }
        }
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.large)
        .background(Theme.background.ignoresSafeArea())
        .task(id: category.id) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        let id = category.id
        await catalog.load { try await DiscoverService.topShows(genre: id) }
    }
}

/// The whole chart as a list.
struct ChartListView: View {
    let title: String
    let shows: [PodcastSearchResult]
    /// A chart numbers its shows; search results aren't a ranking.
    var ranked = true
    @Query private var podcasts: [Podcast]

    var body: some View {
        let subscribed = Set(podcasts.map(\.feedURL))
        List {
            ForEach(Array(shows.enumerated()), id: \.element.id) { index, show in
                NavigationLink {
                    ShowPreviewView(show: show)
                } label: {
                    HStack(spacing: 12) {
                        if ranked {
                            Text("\(index + 1)")
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.quiet)
                                .frame(width: 26, alignment: .trailing)
                        }
                        SearchResultRow(show: show, isSubscribed: subscribed.contains(show.feedURL))
                    }
                }
                .contentRow(top: 10, bottom: 10)
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .navigationTitle(title)
        .amoledScreen()
    }
}

/// "See All" for the Top Episodes shelf.
struct EpisodeChartListView: View {
    let episodes: [DiscoverService.ChartEpisode]

    var body: some View {
        List {
            ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                NavigationLink {
                    PreviewEpisodeDetailView(route: PreviewEpisodeRoute(chartEpisode: episode))
                } label: {
                    ChartEpisodeRow(rank: index + 1, episode: episode)
                }
                .contentRow(top: 10, bottom: 10)
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .navigationTitle("Top Episodes")
        .watchName("Top Episodes")
        .amoledScreen()
    }
}

// MARK: - Show preview

/// A show you have not followed, the way its own page would look.
///
/// Before this, tapping a search result or a chart entry subscribed to it on
/// the spot. There was no way to look at a show — its description, what its
/// episodes are like, how often it comes out — before it was in your library.
struct ShowPreviewView: View {
    private let seed: Seed

    struct Seed {
        var feedURL: String?
        var showID: Int?
        var title: String
        var author: String
        var artworkURL: String?
        var genre: String?
        var highlightTitle: String?
        var highlightGUID: String? = nil
        var highlightAudioURL: String? = nil
    }

    init(show: PodcastSearchResult) {
        seed = Seed(feedURL: show.feedURL, showID: show.id, title: show.title,
                    author: show.author, artworkURL: show.artworkURL, genre: show.genre)
    }

    /// Anything tapped on one of Apple's pages: a show, a hero card, an
    /// episode (which opens its show with that episode picked out).
    init(storeItem item: StoreItem) {
        let showID = Int(item.showAdamID ?? "") ?? (item.kind == .episode ? nil : Int(item.adamID ?? ""))
            ?? StoreClient.showID(in: item.destination)
        let isEpisode = item.kind == .episode || (item.destination?.contains("?i=") ?? false)
        seed = Seed(feedURL: item.feedURL, showID: showID,
                    title: item.showTitle ?? item.title, author: "",
                    artworkURL: (item.icon ?? item.artwork)?.squareURL(600),
                    genre: item.genre,
                    highlightTitle: isEpisode && item.kind == .episode ? item.title : nil,
                    highlightAudioURL: isEpisode ? item.streamURL : nil)
    }

    /// The show behind a `PreviewEpisodeDetailView`'s "show name" tap, for a
    /// show nobody follows — that page already resolved a library show
    /// itself, so this only ever runs for a stranger's.
    init(previewEpisode route: PreviewEpisodeRoute) {
        seed = Seed(feedURL: route.feedURL, showID: route.showID, title: route.showName,
                    author: "", artworkURL: route.showArtworkURL, genre: nil,
                    highlightTitle: route.title, highlightGUID: route.guid,
                    highlightAudioURL: route.audioURL)
    }

    @Environment(\.modelContext) private var context
    @Query private var podcasts: [Podcast]
    @State private var feed: ParsedFeed?
    @State private var feedURL: String?
    @State private var failed: String?
    @State private var following = false
    @State private var summaryExpanded = false
    @State private var previewEpisode: PreviewEpisodeRoute?

    private var existing: Podcast? {
        guard let feedURL else { return nil }
        let identity = PreviewEpisodeRoute(feedURL: feedURL, showID: seed.showID, showName: title,
            showArtworkURL: artwork, title: "", artworkURL: nil, publishedAt: nil, duration: nil, summary: nil, audioURL: nil)
        return PreviewEpisodeIdentity.podcast(for: identity, resolvedFeedURL: feedURL, in: podcasts)
    }

    private var title: String { feed?.title.isEmpty == false ? feed!.title : seed.title }
    private var author: String { feed?.author.isEmpty == false ? feed!.author : seed.author }
    private var artwork: String? { feed?.artworkURL ?? seed.artworkURL }

    var body: some View {
        List {
            header
            if let highlighted {
                SectionHeader("Episode")
                Button { previewEpisode = route(for: highlighted) } label: {
                    PreviewEpisodeRow(item: highlighted)
                }
                .buttonStyle(.plain)
                .contentRow()
            }
            if let feed {
                if let failed {
                    Label(failed, systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(.quiet).contentRow()
                }
                SectionHeader(title: "Episodes") {
                    Text("\(feed.items.count)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.quiet)
                }
                ForEach(uniqueItems(feed.items), id: \.audioURL) { item in
                    Button { previewEpisode = route(for: item) } label: {
                        PreviewEpisodeRow(item: item)
                    }
                    .buttonStyle(.plain)
                    .contentRow()
                }
            } else if let failed {
                VStack(spacing: 12) {
                    ContentUnavailableView("Couldn't Load This Show",
                        systemImage: "wifi.exclamationmark", description: Text(failed))
                    Button("Retry") { Task { await load() } }
                        .accessibilityIdentifier("preview.show.retry")
                }
                .messageRow(30)
            } else {
                ProgressView().frame(maxWidth: .infinity).messageRow(30)
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .amoledScreen()
        .background(alignment: .top) {
            ArtworkBackdrop(url: artwork, variant: .header)
                .frame(height: 460)
                .ignoresSafeArea(edges: .top)
        }
        .task { await load() }
        .navigationDestination(item: $previewEpisode) { PreviewEpisodeDetailView(route: $0) }
    }

    /// Library episodes are matched by `PreviewEpisodeDetailView` itself, so
    /// this only has to carry enough to find the episode again: the show and
    /// the item's own title, date, length, notes and enclosure.
    private func route(for item: ParsedItem) -> PreviewEpisodeRoute {
        PreviewEpisodeRoute(item: item, feedURL: feedURL ?? seed.feedURL, showID: seed.showID,
                            showName: title, showArtworkURL: artwork)
    }

    private var highlighted: ParsedItem? {
        guard let wanted = seed.highlightTitle, let feed else { return nil }
        let identity = PreviewEpisodeRoute(feedURL: feedURL ?? seed.feedURL, showID: seed.showID,
            showName: title, showArtworkURL: artwork, title: wanted, artworkURL: nil,
            publishedAt: nil, duration: nil, summary: nil, audioURL: seed.highlightAudioURL, guid: seed.highlightGUID)
        return PreviewEpisodeIdentity.item(for: identity, in: feed.items)
    }

    private func uniqueItems(_ items: [ParsedItem]) -> [ParsedItem] {
        var sources = Set<String>()
        return items.filter { !$0.audioURL.isEmpty && sources.insert($0.audioURL).inserted }
    }

    private var header: some View {
        VStack(spacing: 14) {
            Artwork(url: artwork, size: Metrics.artHero)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                .padding(.top, 4)
            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: Metrics.titleSize, weight: .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                if !author.isEmpty {
                    Text(author)
                        .font(.system(size: Metrics.bodySize))
                        .foregroundStyle(.quiet)
                        .lineLimit(1)
                }
                if let genre = seed.genre {
                    Text(genre).font(.footnote).foregroundStyle(.quiet)
                }
            }

            followButton

            if let summary = feed?.summary, !summary.isEmpty {
                let plain = HTMLText.strip(summary)
                Text(plain)
                    .font(.system(size: Metrics.subtitleSize))
                    .foregroundStyle(.quiet)
                    .lineLimit(summaryExpanded ? nil : 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.snappy) { summaryExpanded.toggle() } }
            }
        }
        .frame(maxWidth: .infinity)
        .readableWidth(520)
        .plainRow(top: 2, bottom: 8)
    }

    @ViewBuilder
    private var followButton: some View {
        if let existing {
            // A link on the stack's path (ShowRoute, registered at the tab's
            // root), not a presented destination: the show page's episode
            // rows push onto the path, and from a screen that isn't on it
            // they didn't open (pass 18).
            NavigationLink(value: ShowRoute(existing)) {
                Label("Following · Open", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: 240, minHeight: 24)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .navigationLinkIndicatorVisibility(.hidden)
        } else {
            Button {
                Task { await follow() }
            } label: {
                HStack(spacing: 7) {
                    if following { ProgressView().controlSize(.small) }
                    else { Image(systemName: "plus") }
                    Text("Follow")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: 240, minHeight: 24)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .tint(Theme.accentHot)
            .disabled(feed == nil || following)
        }
    }

    private func load() async {
        guard feed == nil else { return }
        failed = nil
        do {
            guard let url = try await PreviewFeedAddress.resolve(feedURL: seed.feedURL, showID: seed.showID) else {
                failed = "This show's feed isn't listed in the directory."
                return
            }
            feedURL = url
            let parsed = try await FeedParser.fetch(url)
            try Task.checkCancellation()
            feed = parsed
        } catch {
            if !Task.isCancelled && !(error is CancellationError) { failed = error.localizedDescription }
        }
    }

    private func follow() async {
        guard let feed, let feedURL, existing == nil else { return }
        following = true
        defer { following = false }
        let podcast = Podcast(feedURL: feedURL,
                              title: feed.title.isEmpty ? seed.title : feed.title,
                              author: feed.author.isEmpty ? seed.author : feed.author,
                              summary: feed.summary,
                              artworkURL: feed.artworkURL ?? seed.artworkURL,
                              category: seed.genre ?? "")
        context.insert(podcast)
        do { try context.save() }
        catch {
            context.delete(podcast)
            failed = "The show couldn't be followed: \(error.localizedDescription)"
            return
        }
        await EpisodeCatalogue.fill(podcast, from: feed, context: context)
        Haptics.success()
    }
}

private struct PreviewEpisodeRow: View {
    let item: ParsedItem

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(item.publishedAt, format: .dateTime.month(.abbreviated).day().year())
                if item.duration > 0 {
                    Text("·").accessibilityHidden(true)
                    Text(formatDuration(item.duration))
                }
            }
            .font(.system(size: Metrics.metaSize, weight: .medium))
            .foregroundStyle(.quiet)
            Text(item.title)
                .font(.system(size: Metrics.bodySize, weight: .semibold))
                .lineLimit(2)
            let plain = HTMLText.strip(item.description)
            if !plain.isEmpty {
                Text(plain)
                    .font(.system(size: Metrics.subtitleSize))
                    .foregroundStyle(.quiet)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


/// One place a word was said, in an episode PodSkipper has transcribed.
struct TranscriptHitRow: View {
    let hit: LibraryIndex.TranscriptHit
    let term: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Artwork(url: hit.artwork, size: UIScale.pt(56))
            VStack(alignment: .leading, spacing: 3) {
                Text(hit.show).font(.footnote).foregroundStyle(.quiet).lineLimit(1)
                Text(hit.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(highlighted)
                    .font(.footnote)
                    .foregroundStyle(.quiet)
                    .lineLimit(3)
                Label("Play from \(formatDuration(hit.at))", systemImage: "play.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accentHot)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
    }

    /// The snippet with the searched words in bold.
    private var highlighted: AttributedString {
        var text = AttributedString("“" + hit.snippet + "”")
        if let range = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].font = .footnote.weight(.bold)
            text[range].foregroundColor = .primary
        }
        return text
    }
}
