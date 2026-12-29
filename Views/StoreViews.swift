import SwiftUI
import SwiftData

// MARK: - Drawing Apple's pages
//
// Each shelf type Apple's servers send is drawn the way the Podcasts app and
// its web player draw it (see `StoreClient` for where the data comes from).
// Sizes were taken from the web player at iPhone width: a hero banner with its
// eyebrow and headline above it; chart covers with a rank number; two-row
// grids of covers; episode charts in columns of three; tall "hero" cards
// coloured from their artwork; wide "bricks"; and the Search tab's grid of
// category tiles.

/// Where a tap on something in a store page goes.
enum StoreLink: Hashable, Identifiable {
    case page(url: String, title: String?)
    case show(StoreItem)
    /// An episode-kind item — its own page, not its show's, the way tapping
    /// an episode anywhere else in the app opens the episode.
    case episode(StoreItem)
    case shelf(StoreShelf)

    var id: String {
        switch self {
        case .page(let url, _): return "page:" + url
        case .show(let item):   return "show:" + item.id
        case .episode(let item): return "episode:" + item.id
        case .shelf(let shelf): return "shelf:" + shelf.id
        }
    }

    static func to(_ item: StoreItem) -> StoreLink? {
        switch item.kind {
        case .episode:
            return .episode(item)
        case .show, .showHero:
            return .show(item)
        default:
            if StoreClient.isShowPage(item.destination) { return .show(item) }
            if let url = StoreClient.fetchable(item.destination) {
                return .page(url: url.absoluteString, title: item.title.isEmpty ? nil : item.title)
            }
            return nil
        }
    }
}

/// The screen a store link opens.
struct StoreDestination: View {
    let link: StoreLink

    var body: some View {
        switch link {
        case .page(let url, let title):
            StorePageView(address: url, fallbackTitle: title)
        case .show(let item):
            ShowPreviewView(storeItem: item)
        case .episode(let item):
            PreviewEpisodeDetailView(route: PreviewEpisodeRoute(storeItem: item))
        case .shelf(let shelf):
            StoreSeeAllView(shelf: shelf)
        }
    }
}

// MARK: - A whole page

/// Any podcasts.apple.com page of shelves: a category, a collection, Top
/// Charts, a "More to Discover" tile.
struct StorePageView: View {
    let address: String
    var fallbackTitle: String?

    @State private var page: StorePage?
    @State private var failed: String?
    @State private var link: StoreLink?

    var body: some View {
        List {
            if let page {
                StoreShelves(page: page, skipFirstTitle: false) { link = $0 }
            } else if let failed {
                ContentUnavailableView("Couldn't Load", systemImage: "wifi.exclamationmark",
                                       description: Text(failed))
                    .plainRow(top: 60, bottom: 40)
            } else {
                ProgressView().frame(maxWidth: .infinity).plainRow(top: 80, bottom: 40)
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .measuresListWidth()
        .amoledScreen()
        .navigationTitle(page?.title ?? fallbackTitle ?? "")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(item: $link) { StoreDestination(link: $0) }
        .task(id: address) {
            if let url = URL(string: address) { StoreVisits.note(url) }
            await load(force: false)
        }
        .keepsCurrent(address, page: $page)
        .refreshable {
            await load(force: true)
            Feel.selection.play()
        }
    }

    private func load(force: Bool) async {
        guard let url = URL(string: address) else { failed = StoreClient.Failure.badAddress.localizedDescription; return }
        if page == nil { page = StoreClient.cached(url) }
        do { page = try await StoreClient.load(url, force: force) }
        catch { if page == nil { failed = error.localizedDescription } }
    }
}

/// "See All" for a shelf whose own page only Apple's apps can open: the same
/// items, as a list.
struct StoreSeeAllView: View {
    let shelf: StoreShelf
    @State private var link: StoreLink?

    var body: some View {
        List {
            ForEach(shelf.items) { item in
                Button { link = StoreLink.to(item) } label: {
                    if item.kind == .episode {
                        StoreEpisodeRow(item: item)
                    } else {
                        StoreListRow(item: item)
                    }
                }
                .buttonStyle(.plain)
                .contentRow(top: 10, bottom: 10)
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .amoledScreen()
        .navigationTitle(shelf.title ?? "")
        .navigationDestination(item: $link) { StoreDestination(link: $0) }
    }
}

/// Takes a page's new content while it is on screen, when `StoreClient` has refreshed it (Pass 96). Rows keep their place:
/// sections and items have steady names, and nothing changes when the content is the same.
private struct StorePageUpdates: ViewModifier {
    let address: String?
    @Binding var page: StorePage?

    func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(for: StoreClient.pageChanged)) { note in
            guard let address, note.object as? String == address, let url = URL(string: address),
                  let new = StoreClient.cached(url), new.shelves != page?.shelves else { return }
            page = new
        }
    }
}

extension View {
    func keepsCurrent(_ address: String?, page: Binding<StorePage?>) -> some View {
        modifier(StorePageUpdates(address: address, page: page))
    }
}

// MARK: - Shelves, as rows of a List

/// Every shelf of a page, each as one or more list rows.
struct StoreShelves: View {
    let page: StorePage
    /// New's own title is the navigation title; nothing to skip elsewhere.
    var skipFirstTitle = false
    var open: (StoreLink) -> Void

    var body: some View {
        ForEach(page.shelves) { shelf in
            StoreShelfView(shelf: shelf, open: open)
        }
    }
}

struct StoreShelfView: View {
    let shelf: StoreShelf
    var open: (StoreLink) -> Void
    @Environment(\.storeListWidth) private var listWidth

    @Environment(\.openURL) private var openURL

    /// A page of its own in the app, or in the browser when Apple's page is only there.
    private func go(_ item: StoreItem) {
        if let link = StoreLink.to(item) { open(link) }
        // Checked when the page was read (`StoreClient.parseItem`).
        else if let web = item.webAddress.flatMap(URL.init) { openURL(web) }
    }

    private func rowTapped(_ item: StoreItem) {
        if item.kind == .episode { open(.episode(item)) } else { go(item) }
    }

    /// Every item as a row of the page's own list, first to last.
    private var rows: some View {
        ForEach(shelf.items) { item in
            Button { rowTapped(item) } label: {
                if item.kind == .episode { StoreEpisodeRow(item: item) } else { StoreListRow(item: item) }
            }
            .buttonStyle(.plain)
            .contentRow(top: 10, bottom: 10)
        }
    }

    /// Covers, round for channels, scrolling sideways.
    private var covers: some View {
        StoreGridShelf(items: shelf.items, rows: max(1, shelf.rowsPerColumn), width: metrics.coverWidth, spacing: 14) { item in
            CoverLockup(item: item, round: item.kind == .channel)
        } onTap: { go($0) }
    }

    private var episodeColumns: some View {
        StoreGridShelf(items: shelf.items, rows: max(1, min(3, shelf.rowsPerColumn)), width: metrics.columnWidth, spacing: 16, divided: true) { item in
            StoreEpisodeRow(item: item)
        } onTap: { open(.episode($0)) }
    }

    private var metrics: StoreMetrics { StoreMetrics(listWidth: listWidth) }

    var body: some View {
        if shelf.kind != .showcase, shelf.kind != .searchLanding,
           shelf.kind != .categoryHeader, let title = shelf.title {
            header(title)
        }
        content
    }

    private func header(_ title: String) -> some View {
        Button {
            if let url = StoreClient.fetchable(shelf.seeAll) {
                open(.page(url: url.absoluteString, title: title))
            } else if shelf.seeAll != nil || shelf.items.count > 6 {
                open(.shelf(shelf))
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: Metrics.titleSize, weight: .bold))
                        .foregroundStyle(.primary)
                    if shelf.seeAll != nil || shelf.items.count > 6 {
                        Image(systemName: "chevron.forward")
                            .font(.system(size: UIScale.pt(15), weight: .bold))
                            .foregroundStyle(.quiet)
                    }
                }
                if let subtitle = shelf.subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.quiet)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("StoreSection")
        .plainRow(top: Metrics.sectionTop, bottom: 8)
    }

    @ViewBuilder
    private var content: some View {
        switch shelf.kind {
        case .showcase:
            StoreCarousel(items: shelf.items, width: metrics.heroWidth, spacing: 14) { item in
                ShowcaseCard(item: item)
            } onTap: { open(StoreLink.to($0) ?? .show($0)) }
        case .largeChartLockup, .largeLockup, .channelOrdinal:
            StoreGridShelf(items: shelf.items, rows: shelf.kind == .largeLockup ? shelf.rowsPerColumn : 1,
                           width: metrics.coverWidth, spacing: 14) { item in
                CoverLockup(item: item, round: shelf.kind == .channelOrdinal)
            } onTap: { go($0) }
        case .verticalLargeLockup:
            StoreCoverGrid(items: shelf.items) { go($0) }
        case .rankedList:
            rows
        case .episodeChartLockup, .episodeWithArtwork:
            if shelf.isVertical { rows } else { episodeColumns }
        case .channel:
            if shelf.isVertical { rows } else { covers }
        case .channelHeader:
            if let item = shelf.items.first { ChannelHeaderView(item: item).plainRow(top: 4, bottom: 12) }
        case .externalLinkListInline:
            ForEach(shelf.items) { item in
                Button { go(item) } label: {
                    Label(item.title, systemImage: "safari")
                        .foregroundStyle(Theme.accentHot)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens in the browser")
                .plainRow(top: 2, bottom: 2)
            }
        case .label:
            ForEach(shelf.items) { item in
                Group {
                    if item.webAddress != nil {
                        Button(item.title) { go(item) }.buttonStyle(.plain).foregroundStyle(Theme.accentHot)
                            .frame(minHeight: 44, alignment: .leading)
                    } else {
                        Text(item.title).foregroundStyle(.quiet)
                    }
                }
                .font(.footnote)
                .plainRow(top: 8, bottom: 8)
            }
        case .episodeHero:
            StoreCarousel(items: shelf.items, width: metrics.cardWidth, spacing: 12) { item in
                EpisodeHeroCard(item: item)
            } onTap: { open(.episode($0)) }
        case .showHero:
            // Pass 76: its follow and play buttons take their own taps.
            StoreCarousel(items: shelf.items, width: metrics.showHeroWidth, spacing: 12, cellHasControls: true) { item in
                ShowHeroCard(item: item, open: { open(.show(item)) })
            } onTap: { open(.show($0)) }
        case .brick:
            StoreCarousel(items: shelf.items, width: metrics.heroWidth, spacing: 12) { item in
                StoreImage(artwork: item.artwork, width: metrics.heroWidth,
                           height: metrics.heroWidth / 2.04, corner: 12)
                    .accessibilityLabel(item.title)
            } onTap: { go($0) }
        case .powerswoosh:
            StoreCarousel(items: shelf.items, width: 104, spacing: 16) { item in
                VStack(spacing: 8) {
                    StoreImage(artwork: item.artwork, width: 104, height: 104, corner: 52)
                    Text(item.showTitle ?? item.title)
                        .font(.footnote)
                        .foregroundStyle(.quiet)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            } onTap: { go($0) }
        case .searchLanding:
            SearchLandingGrid(items: shelf.items) { go($0) }
        case .categoryHeader:
            if let item = shelf.items.first {
                StoreImage(artwork: item.artwork, width: metrics.contentWidth, height: metrics.contentWidth / 2.33, corner: 14)
                    .frame(maxWidth: .infinity)
                    .plainRow(top: 4, bottom: 8)
            }
        case .paragraph:
            if let text = shelf.items.first?.summary {
                Text(text)
                    .font(.body)
                    .foregroundStyle(.quiet)
                    .plainRow(top: 4, bottom: 12)
            }
        case .unknown:
            // A shelf Apple added after this version was written. Drawn in
            // the nearest familiar style by what it holds, rather than left
            // out: shows as covers, episodes as episode rows, anything else
            // as a list.
            if shelf.items.allSatisfy({ $0.kind == .show || $0.kind == .channel }) {
                if shelf.isVertical { StoreCoverGrid(items: shelf.items) { go($0) } } else { covers }
            } else if shelf.items.allSatisfy({ $0.kind == .episode }) {
                if shelf.isVertical { rows } else { episodeColumns }
            } else {
                ForEach(shelf.items.prefix(8)) { item in
                    Button {
                        go(item)
                    } label: { StoreListRow(item: item) }
                    .buttonStyle(.plain)
                    .plainRow(top: 4, bottom: 4)
                }
            }
        }
    }
}

// MARK: - Metrics

/// The sizes of a store page's cards, all from one width: the list's, measured. Read from the window one card at a time, they
/// could disagree while the device was turning, and stay that way (Pass 93).
struct StoreMetrics {
    /// The page's width between its margins, held to a readable line.
    let contentWidth: CGFloat
    /// The list's own width.
    let pageWidth: CGFloat

    /// `listWidth` is `\.storeListWidth`; before the first layout, or outside a list, the window's width stands in.
    @MainActor init(listWidth: CGFloat) {
        pageWidth = listWidth > 0 ? listWidth : (UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.bounds.width }
            .first ?? 402)
        contentWidth = min(Metrics.readableMax, pageWidth - Metrics.gutter * 2)
    }

    /// A banner the width of the page less a peek of the next one.
    var heroWidth: CGFloat { min(560, contentWidth - 30) }
    /// Three covers across with the fourth peeking, as on New.
    var coverWidth: CGFloat { min(170, (contentWidth - 28) / 2.75) }
    /// A column of episode rows, most of the width.
    var columnWidth: CGFloat { min(520, contentWidth - 34) }
    var cardWidth: CGFloat { min(320, contentWidth * 0.72) }
    var showHeroWidth: CGFloat { min(260, contentWidth * 0.56) }
}

extension EnvironmentValues {
    /// The width of the list a store page's shelves are in, inside the safe area; 0 until it is laid out (`measuresListWidth`).
    @Entry var storeListWidth: CGFloat = 0
}

/// Measures the list, not its rows. A row of fixed-width tiles can't get narrower than its tiles, and rows off the screen keep
/// old widths, so Search kept its landscape layout after the device was turned back upright (Pass 93).
private struct ListWidthReader: ViewModifier {
    @State private var width: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .environment(\.storeListWidth, width)
    }
}

extension View {
    /// For the `List` around `StoreShelves`.
    func measuresListWidth() -> some View { modifier(ListWidthReader()) }
}

// MARK: - Building blocks

/// One horizontal row of fixed-width cells.
struct StoreCarousel<Cell: View>: View {
    let items: [StoreItem]
    let width: CGFloat
    var spacing: CGFloat = 14
    /// Pass 76: a cell with buttons of its own (the show hero card's follow
    /// and play). A whole-cell `Button` swallowed their taps; the cell opens
    /// on a tap gesture instead, which a button inside it takes first, and
    /// says how VoiceOver opens it itself.
    var cellHasControls = false
    @ViewBuilder var cell: (StoreItem) -> Cell
    var onTap: (StoreItem) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing) {
                ForEach(items) { item in
                    if cellHasControls {
                        cell(item).frame(width: width, alignment: .topLeading).contentShape(Rectangle())
                            .onTapGesture { onTap(item) }
                            .rowScrollTransition(axis: .horizontal)
                    } else {
                        Button { onTap(item) } label: {
                            cell(item).frame(width: width, alignment: .topLeading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .rowScrollTransition(axis: .horizontal)
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, Metrics.gutter)
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
        .fullWidthRow()
    }
}

/// Columns of `rows` cells, scrolling sideways — Apple's two-row cover grids
/// and three-row episode charts.
struct StoreGridShelf<Cell: View>: View {
    let items: [StoreItem]
    let rows: Int
    let width: CGFloat
    var spacing: CGFloat = 14
    var divided = false
    @ViewBuilder var cell: (StoreItem) -> Cell
    var onTap: (StoreItem) -> Void

    private var columns: [[StoreItem]] {
        stride(from: 0, to: items.count, by: rows).map { Array(items[$0..<min($0 + rows, items.count)]) }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing) {
                ForEach(columns, id: \.first?.id) { column in
                    VStack(alignment: .leading, spacing: divided ? 0 : 18) {
                        ForEach(Array(column.enumerated()), id: \.element.id) { index, item in
                            Button { onTap(item) } label: {
                                cell(item).frame(width: width, alignment: .topLeading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, divided ? 10 : 0)
                            .overlay(alignment: .bottom) {
                                if divided && index < column.count - 1 {
                                    Rectangle().fill(Theme.hairline).frame(height: 0.5)
                                }
                            }
                        }
                    }
                    .rowScrollTransition(axis: .horizontal)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, Metrics.gutter)
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
        .fullWidthRow()
    }
}

/// A picture from Apple's image server at exactly the size it is drawn.
struct StoreImage: View {
    let artwork: StoreArtwork?
    let width: CGFloat
    let height: CGFloat
    var corner: CGFloat = 8
    /// A logo with see-through parts, on whatever is behind it: not cropped, and with nothing painted under it.
    var isLogo = false

    @State private var image: UIImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var address: String? {
        guard let artwork else { return nil }
        let scale = ImageCache.screenScale
        return artwork.url(width: Int(width * scale), height: Int(height * scale), format: isLogo ? "png" : "jpg")
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(isLogo ? .clear : artwork?.background.map { Color(hex: $0) } ?? Theme.surface)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: isLogo ? .fit : .fill)
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                    // Clipping hides the picture's overhang but leaves it taking taps, over whatever is beside it (Pass 93).
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .frame(width: width, height: height)
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Color.white.opacity(isLogo ? 0 : 0.08), lineWidth: 0.5)
        )
        .task(id: address) {
            guard let address else { return }
            if let hit = ImageCache.shared.cached(address, size: max(width, height)) {
                image = hit
                return
            }
            let loaded = await ImageCache.shared.load(address, size: max(width, height))
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { image = loaded }
        }
    }
}

/// E and TV marks, as Apple puts them beside a caption.
struct StoreBadges: View {
    var explicit: Bool
    var video: Bool

    var body: some View {
        HStack(spacing: 4) {
            if video {
                Image(systemName: "tv").accessibilityLabel("Video")
            }
            if explicit {
                Image(systemName: "e.square.fill").accessibilityLabel("Explicit")
            }
        }
        .font(.caption)
        .foregroundStyle(.quiet)
    }
}

// MARK: - Cells

/// The banner at the top of New: small capitals, a headline, a wide picture.
struct ShowcaseCard: View {
    let item: StoreItem
    @Environment(\.storeListWidth) private var listWidth

    var body: some View {
        let width = StoreMetrics(listWidth: listWidth).heroWidth
        VStack(alignment: .leading, spacing: 4) {
            Text(item.eyebrow?.uppercased() ?? " ")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.quiet)
                .lineLimit(1)
            Text(item.title)
                .font(.title3)
                .foregroundStyle(.primary)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
                .padding(.bottom, 6)
            StoreImage(artwork: item.artwork, width: width, height: width / 1.75, corner: 12)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A cover with its caption: a rank on charts, the genre and how often it
/// updates on the other grids — exactly the lines Apple sends.
struct CoverLockup: View {
    let item: StoreItem
    var round = false
    /// A size of its own, in a grid; otherwise a shelf's.
    var side: CGFloat?
    @Environment(\.storeListWidth) private var listWidth

    var body: some View {
        let side = self.side ?? StoreMetrics(listWidth: listWidth).coverWidth
        VStack(alignment: .leading, spacing: 3) {
            StoreImage(artwork: item.artwork, width: side, height: side, corner: round ? side / 2 : 8)
                .padding(.bottom, 5)
            if let rank = item.ordinal {
                Text(rank)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.primary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(item.title)
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                StoreBadges(explicit: item.isExplicit, video: item.isVideo)
            }
            ForEach(item.subtitles.prefix(2), id: \.self) { line in
                Text(line)
                    .font(.footnote)
                    .foregroundStyle(.quiet)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(([item.showTitle ?? item.title] + item.subtitles).joined(separator: ", "))
    }
}

/// An episode row as Apple's episode charts draw it.
struct StoreEpisodeRow: View {
    let item: StoreItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StoreImage(artwork: item.artwork, width: 88, height: 88, corner: 8)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    if let caption = item.eyebrow { Text(caption) }
                    if item.isExplicit { Text("·").accessibilityHidden(true); Image(systemName: "e.square.fill") }
                    if item.isVideo { Text("·").accessibilityHidden(true); Image(systemName: "tv") }
                }
                .font(.caption)
                .foregroundStyle(.quiet)
                .lineLimit(1)
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack {
                    DurationPill(seconds: item.duration)
                    Spacer()
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.quiet)
                }
                .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct DurationPill: View {
    let seconds: Double?

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "play.fill").font(.caption2)
            Text(seconds.map { RelativeDate.duration($0) } ?? "Play")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(Theme.accentHot)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.white.opacity(0.1)))
    }
}

/// "The Moment" and "Worth the Watch": the show's cover (or, for video, a
/// wide still) over a blurred copy of the episode's artwork, in a colour
/// taken from that artwork (Pass 72: 27.3's `heroBlur` hero card).
struct EpisodeHeroCard: View {
    let item: StoreItem
    @Environment(\.storeListWidth) private var listWidth

    private var color: HeroCardColor { HeroCardColor(artwork: item.artwork) }
    private var wideArtwork: StoreArtwork? { item.artwork.map { var wide = $0; wide.crop = "sr"; return wide } }

    var body: some View {
        HeroCardLookReader { look in card(look) }
    }

    private func card(_ look: HeroCardLook) -> some View {
        let width = StoreMetrics(listWidth: listWidth).cardWidth
        let color = self.color
        let primary = color.textStyle(.primary, increasedContrast: look.increasedContrast)
        let secondary = color.textStyle(.secondary, increasedContrast: look.increasedContrast)
        let tertiary = color.textStyle(.tertiary, increasedContrast: look.increasedContrast)
        let blurSource: (StoreArtwork?, CGSize) = item.isVideo
            ? (wideArtwork, CGSize(width: width, height: width * 0.56))
            : (item.icon ?? item.artwork, CGSize(width: 60, height: 60))
        return VStack(alignment: .leading, spacing: 6) {
            if item.isVideo {
                // The episode's own picture, cropped wide by Apple's image
                // server ("sr"), as the web player shows it.
                StoreImage(artwork: wideArtwork, width: width, height: width * 0.56, corner: 0)
                    .mask { HeroArtworkFade(reduceTransparency: look.reduceTransparency) }
                    .overlay(alignment: .topTrailing) {
                        Label("Video", systemImage: "tv")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(look.reduceTransparency ? AnyShapeStyle(Color.black.opacity(0.6))
                                                                : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
                            .padding(8)
                    }
            } else {
                StoreImage(artwork: item.icon ?? item.artwork, width: 60, height: 60, corner: 8)
                    .padding([.top, .leading], 14)
            }
            // 27.3 with heroBlur: 2 pt between the caption, title and summary.
            VStack(alignment: .leading, spacing: HeroContainer.episodeTextZoneSpacing) {
                HStack(spacing: 4) {
                    if let caption = item.eyebrow { Text(caption) }
                    if item.isExplicit { Text("·").accessibilityHidden(true); Image(systemName: "e.square.fill") }
                }
                .font(.caption)
                .foregroundStyle(tertiary)
                Text(item.title)
                    .font(.headline)
                    .foregroundStyle(primary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                if item.isVideo, let summary = item.summary {
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: HeroContainer.episodeSpaceBetweenTextAndButtons)
                HStack {
                    DurationPill(seconds: item.duration)
                        .environment(\.colorScheme, .dark)
                    Spacer()
                    Image(systemName: "ellipsis").foregroundStyle(secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .frame(width: width, height: item.isVideo ? width * 0.56 + 170 : 290, alignment: .topLeading)
        .background {
            HeroCardBackgroundView(artwork: blurSource.0, sourceSize: blurSource.1, color: color, look: look)
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The top artwork's lower edge: faded into the blurred background, or a
/// plain edge when the background is a solid colour (Reduce Transparency).
struct HeroArtworkFade: View {
    let reduceTransparency: Bool

    var body: some View {
        if reduceTransparency {
            Rectangle()
        } else {
            LinearGradient(stops: [.init(color: .black, location: 0),
                                   .init(color: .black, location: 0.62),
                                   .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

/// "New Trailers" and "Essentials": the show's tall editorial art (or its
/// cover, inset) over a blurred copy of it, a line about the show, its rating
/// and category, a Trailer / Latest Episode button and a follow circle
/// (Pass 72: 27.3's `heroBlur` hero card and its spacing).
struct ShowHeroCard: View {
    let item: StoreItem
    /// Pass 76: opens the show. The card is no longer one big button (its
    /// follow and play buttons have to take their own taps), so VoiceOver's
    /// activate on the card's text does this.
    var open: (() -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(ProcessingPipeline.self) private var pipeline
    @State private var followed = false
    @State private var working: Working?
    @State private var failure: String?

    private enum Working { case follow, play }

    private var art: StoreArtwork? { item.uber ?? item.artwork }

    var body: some View {
        HeroCardLookReader { look in card(look) }
            .task(id: item.id) { followed = HeroCardActions.followed(item, context: context) != nil }
            .alert("Couldn't Do That", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
    }

    private func follow() {
        guard working == nil, !followed else { return }
        working = .follow
        Task {
            defer { working = nil }
            do {
                _ = try await HeroCardActions.follow(item, context: context)
                followed = true
                Haptics.success()
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func buttonRow(label: String?, color: HeroCardColor, look: HeroCardLook) -> some View {
        HStack(spacing: HeroContainer.spaceBetweenPlayButtonAndContextMenu) {
            if let label, let full = item.buttonTitle {
                Button(action: play) {
                    HeroPlayCapsule(title: label, color: color, look: look, isWorking: working == .play)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(full)
                .accessibilityHint("Plays it without following the show")
                .accessibilityIdentifier("hero.play")
            }
            Spacer(minLength: 0)
            Button(action: follow) {
                ShowHeroFollowCircle(color: color, look: look, isFollowing: followed, isWorking: working == .follow)
            }
            .buttonStyle(.plain)
            .disabled(followed)
            .accessibilityLabel(followed ? "Following" : "Follow")
            .accessibilityIdentifier("hero.follow")
        }
    }

    private func play() {
        guard working == nil else { return }
        working = .play
        Feel.selection.play()
        Task {
            defer { working = nil }
            do {
                try await HeroCardActions.play(item, context: context, settings: settings, pipeline: pipeline)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    @Environment(\.storeListWidth) private var listWidth

    private func card(_ look: HeroCardLook) -> some View {
        let width = StoreMetrics(listWidth: listWidth).showHeroWidth
        let artHeight = width * 0.78
        let color = HeroCardColor(artwork: art)
        let primary = color.textStyle(.primary, increasedContrast: look.increasedContrast)
        let secondary = color.textStyle(.secondary, increasedContrast: look.increasedContrast)
        let blurSize = item.uber != nil ? CGSize(width: width, height: artHeight)
                                        : CGSize(width: width * 0.6, height: width * 0.6)
        return VStack(alignment: .leading, spacing: HeroContainer.showInsetArtworkTextGap) {
            if let uber = item.uber {
                StoreImage(artwork: uber, width: width, height: artHeight, corner: 0)
                    .mask { HeroArtworkFade(reduceTransparency: look.reduceTransparency) }
                    .overlay(alignment: .bottom) {
                        if look.reduceTransparency {
                            LinearGradient(colors: [.clear, color.backgroundColor], startPoint: .top, endPoint: .bottom)
                                .frame(height: 40)
                        }
                    }
            } else {
                StoreImage(artwork: item.artwork, width: width * 0.6, height: width * 0.6, corner: 8)
                    .shadow(color: .black.opacity(look.reduceTransparency ? 0 : 0.25), radius: 10, y: 4)
                    .frame(width: width, height: artHeight)
            }
            VStack(alignment: .leading, spacing: HeroContainer.showMetadataSpacing) {
                VStack(alignment: .leading, spacing: HeroContainer.showMetadataSpacing) {
                if let summary = item.summary {
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(primary)
                        .lineLimit(3, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 4) {
                    if let rating = item.rating {
                        Image(systemName: "star.fill")
                        Text(String(format: "%.1f", rating))
                        if let count = item.ratingCount { Text("(\(count))") }
                    }
                    if let genre = item.genre {
                        if item.rating != nil { Text("·").accessibilityHidden(true) }
                        Text(genre)
                    }
                }
                .font(.caption)
                .foregroundStyle(secondary)
                .lineLimit(1)
                }
                // Pass 76: the words are one element that opens the show;
                // the two buttons below are their own.
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { open?() }
                // 27.3 with heroBlur: 10 pt from the text to the buttons
                // (`showSpaceBetweenTextAndButtons`; 14 with the flag off).
                // The buttons' 44-point touch areas overlap the spacing they
                // sit in, as Apple's `showPlayButtonInsets` reach past theirs.
                // 27.3's short fallback: the whole row tries the full label
                // first (a row's ideal width ignores its spacer), then "Play".
                ViewThatFits(in: .horizontal) {
                    buttonRow(label: item.buttonTitle, color: color, look: look)
                    buttonRow(label: item.buttonTitle.map { _ in "Play" }, color: color, look: look)
                }
                .padding(.top, HeroContainer.showSpaceBetweenTextAndButtons - HeroContainer.showMetadataSpacing)
            }
            .padding(.horizontal, HeroContainer.chinGeneralPadding)
            .padding(.bottom, HeroContainer.chinGeneralPadding)
        }
        .frame(width: width, alignment: .topLeading)
        .background {
            HeroCardBackgroundView(artwork: art, sourceSize: blurSize, color: color, look: look)
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.title)
    }
}

/// One line per show in a "See All" list.
struct StoreListRow: View {
    let item: StoreItem

    var body: some View {
        HStack(spacing: 12) {
            StoreImage(artwork: item.artwork, width: 64, height: 64,
                       corner: item.kind == .channel ? 32 : 8)
            VStack(alignment: .leading, spacing: 2) {
                if let rank = item.ordinal {
                    Text(rank).font(.footnote.weight(.bold)).foregroundStyle(.quiet)
                }
                Text(item.showTitle ?? item.title)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                Text(((item.showTitle != nil && item.showTitle != item.title) ? [item.title] : [])
                     .appending(contentsOf: item.subtitles).joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(.quiet)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            StoreBadges(explicit: item.isExplicit, video: item.isVideo)
        }
        .contentShape(Rectangle())
    }
}

private extension Array where Element == String {
    func appending(contentsOf other: [String]) -> [String] { self + other }
}

/// A "See All" page of shows: covers in columns, as many as fit, two on a phone (Apple's `verticalLargeLockup`).
struct StoreCoverGrid: View {
    let items: [StoreItem]
    var onTap: (StoreItem) -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.storeListWidth) private var listWidth
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let spacing: CGFloat = 16
        let gutter = sizeClass == .regular ? Metrics.gutterWide : Metrics.gutter
        let width = max(1, StoreMetrics(listWidth: listWidth).pageWidth - gutter * 2)
        let columns = typeSize.isAccessibilitySize ? max(1, Int(width / 300)) : max(2, Int((width + spacing) / (180 + spacing)))
        let side = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        ForEach(rows, id: \.first?.id) { row in
            HStack(alignment: .top, spacing: spacing) {
                ForEach(row) { item in
                    Button { onTap(item) } label: {
                        CoverLockup(item: item, round: item.kind == .channel, side: side)
                            .frame(width: side, alignment: .topLeading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("CoverGridItem")
                }
                if row.count < columns { Spacer(minLength: 0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: gutter, bottom: 20, trailing: gutter))
            .listRowSeparator(.hidden)
        }
    }
}

/// The top of a channel's page: its logo on its own colour, how many shows it has, and what it says about itself. Its name
/// is the page's title.
struct ChannelHeaderView: View {
    let item: StoreItem
    @State private var expanded = false
    @Environment(\.storeListWidth) private var listWidth

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let logo = item.artwork {
                // Apple's logos are up to four times as wide as high; a square one is the channel's picture.
                let height: CGFloat = logo.aspect > 1.5 ? 72 : 104
                StoreImage(artwork: logo, width: min(StoreMetrics(listWidth: listWidth).pageWidth * 0.7, height * logo.aspect),
                           height: height, corner: 0, isLogo: true)
                    .frame(maxWidth: .infinity, minHeight: 136)
                    .background(logo.background.map { Color(hex: $0) } ?? Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
            }
            ForEach(item.subtitles, id: \.self) { line in
                Text(line).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            }
            .accessibilityIdentifier("channel.header")
            if let about = item.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !about.isEmpty {
                Button { expanded.toggle() } label: {
                    Text(about)
                        .font(.subheadline)
                        .foregroundStyle(.quiet)
                        .multilineTextAlignment(.leading)
                        .lineLimit(expanded ? nil : 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(expanded ? "Shows less" : "Shows all of it")
            }
        }
    }
}

/// The Search tab before anything is typed: Apple's category tiles, two to a
/// row, each Apple's own picture with its name in the corner.
struct SearchLandingGrid: View {
    let items: [StoreItem]
    var onTap: (StoreItem) -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The iPad's sidebar narrows it, and turning the device changes it.
    @Environment(\.storeListWidth) private var listWidth

    var body: some View {
        let spacing: CGFloat = 12
        // Pass 58 (iPad tour): two columns held to the readable width left a
        // third of an iPad's screen empty. A tile grid takes the full width
        // between the gutters, with as many ~240 pt columns as fit — two on
        // a phone, as before.
        let gutter = sizeClass == .regular ? Metrics.gutterWide : Metrics.gutter
        let width = max(1, StoreMetrics(listWidth: listWidth).pageWidth - gutter * 2)
        let columns = max(2, Int((width + spacing) / (240 + spacing)))
        let tileWidth = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let tileHeight = tileWidth / 1.78
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        ForEach(rows, id: \.first?.id) { row in
            HStack(spacing: spacing) {
                ForEach(row) { item in
                    Button { onTap(item) } label: {
                        StoreImage(artwork: item.artwork, width: tileWidth, height: tileHeight, corner: 10)
                            // Pass 58: a shade under the name — white on the
                            // lighter tiles (Comedy's and Video's orange) failed
                            // the contrast audit.
                            .overlay {
                                LinearGradient(stops: [.init(color: .clear, location: 0.35),
                                                       .init(color: .black.opacity(0.42), location: 1)],
                                               startPoint: .top, endPoint: .bottom)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .accessibilityHidden(true)
                            }
                            .overlay(alignment: .bottomLeading) {
                                Text(item.title)
                                    .font(.system(size: UIScale.pt(16), weight: .semibold))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 10)
                            }
                            .contentShape([.interaction, .accessibility], Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityIdentifier("CategoryTile")
                }
                if row.count < columns { Spacer(minLength: 0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: gutter, bottom: spacing, trailing: gutter))
            .listRowSeparator(.hidden)
        }
    }
}
