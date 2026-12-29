import Foundation
import os

// MARK: - Apple Podcasts' own pages
//
// The New tab, the Search tab's categories, a category's page, Top Charts and
// Apple's hand-made collections are all built by Apple's servers, not by the
// app: the Podcasts app downloads a page description — a list of "shelves",
// each with a content type and its items — and draws it. None of that layout
// is inside the app bundle, which is why comparing bundles never showed it.
//
// Apple's public web player (podcasts.apple.com) is sent the *same* page
// descriptions, written into each page as JSON so the site can draw without
// a second request. The shelf types match the ones compiled into the app's
// ShelfKit framework (`showcase`, `largeLockup`, `largeChartLockup`,
// `episodeChartLockup`, `episodeHero`, `showHero`, `brick`, `searchLanding`…),
// so reading that JSON gives PodSkipper Apple's actual New page — its
// editors' picks, in its order, with its artwork — rather than a guess.
//
// This depends on the web page keeping its current shape, which nobody promises. So (Pass 96) each page is judged before it
// replaces the last good one (`StoreJudge`), the same sections can come from Apple's catalogue instead (`StoreCatalog`),
// new section types are looked up in a table that updates by itself (`StoreRules`), and changes are written down for
// Diagnostics (`StoreWatch`). PodSkipper's own shelves stand in only when all of that fails.

/// A size-able image on Apple's image server: `…/{w}x{h}{c}.{f}`.
struct StoreArtwork: Codable, Hashable, Sendable {
    var template: String
    var width: Double
    var height: Double
    /// Hex, no "#". The colour Apple paints behind the image while it loads,
    /// and which the cards on New use as their background.
    var background: String?
    var textPrimary: String?
    var textSecondary: String?
    var crop: String?

    /// The URL for this image at `w`×`h` points' worth of pixels (the caller
    /// passes pixels). Apple's server crops and scales, so a 4320-pixel-wide
    /// banner arrives at the size it is drawn — which is also why the app
    /// never has to decode a picture bigger than the screen.
    func url(width w: Int, height h: Int, format: String = "jpg") -> String {
        let cropCode = (crop?.isEmpty == false) ? crop! : "bb"
        return template
            .replacingOccurrences(of: "{w}", with: String(w))
            .replacingOccurrences(of: "{h}", with: String(h))
            .replacingOccurrences(of: "{c}", with: cropCode)
            .replacingOccurrences(of: "{f}", with: format)
    }

    /// A square request, for covers.
    func squareURL(_ pixels: Int) -> String { url(width: pixels, height: pixels) }

    var aspect: Double { height > 0 ? width / height : 1 }
}

struct StoreItem: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case showcase, show, episode, showHero, brick, link, channel, categoryHeader, paragraph, channelHeader, label
    }
    var id: String
    var kind: Kind
    var title: String = ""
    /// Small capitals above a title ("NEW SEASON"), or an episode's "13h ago".
    var eyebrow: String?
    var subtitles: [String] = []
    var ordinal: String?
    var artwork: StoreArtwork?
    /// The tall editorial art behind a hero card.
    var uber: StoreArtwork?
    /// A show's cover, when `artwork` is something else (an episode's own art).
    var icon: StoreArtwork?
    var summary: String?
    var showTitle: String?
    var showAdamID: String?
    var adamID: String?
    var feedURL: String?
    var isExplicit = false
    var isVideo = false
    var duration: Double?
    var rating: Double?
    var ratingCount: Int?
    var genre: String?
    /// "Trailer" or "Latest Episode" on a show hero's button.
    var buttonTitle: String?
    var streamURL: String?
    var episodeType: String?
    /// Where tapping it goes, as a podcasts.apple.com address.
    var destination: String?
    /// A web page Apple's own app opens in the browser, because it needs you signed in there ("Replay").
    var webAddress: String?
    var meta: [String] = []
}

struct StoreShelf: Codable, Hashable, Identifiable, Sendable {
    /// Drawing styles, named after Apple's section types. `StoreRules` says which style each type Apple sends gets.
    enum Kind: String, Codable, CaseIterable, Sendable {
        case showcase, largeLockup, largeChartLockup, episodeChartLockup, episodeHero, showHero
        case brick, searchLanding, powerswoosh, channelOrdinal, categoryHeader, paragraph
        /// Pass 96: a "See All" page's covers, episodes with their own art, channels, a channel's page.
        case verticalLargeLockup, episodeWithArtwork, channel, channelHeader, externalLinkListInline, label
        /// A whole chart, first to last (only the catalogue has it).
        case rankedList
        case unknown
    }
    var id: String
    var kind: Kind
    var title: String?
    var subtitle: String?
    var rowsPerColumn: Int
    var items: [StoreItem]
    /// A podcasts.apple.com page for "See All", when there is one.
    var seeAll: String?
    /// The section fills the page downwards instead of scrolling sideways, as on a "See All" page.
    var isVertical = false
}

struct StorePage: Codable, Hashable, Sendable {
    var title: String?
    var shelves: [StoreShelf]
    var fetchedAt: Date
    /// Apple's web page, or the catalogue it is built from (`StoreCatalog`).
    enum Source: String, Codable, Sendable { case web, catalogue }
    var source: Source? = .web
    var reading: StoreReading?
}

// MARK: - Reading a page

enum StoreClient {

    enum Failure: LocalizedError {
        case badAddress, noData, unreadable
        var errorDescription: String? {
            switch self {
            case .badAddress: return "That page isn't on Apple Podcasts."
            case .noData:     return "Apple Podcasts didn't send a page."
            case .unreadable: return "Apple Podcasts' page has changed shape and couldn't be read."
            }
        }
    }

    /// Two-letter storefront from the phone's region; Apple's pages are
    /// per-country.
    static var storefront: String {
        let region = (Locale.current.region?.identifier ?? "US").lowercased()
        return isCountry(region) ? region : "us"
    }

    static func isCountry(_ text: String) -> Bool { text.count == 2 && text.allSatisfy { $0.isASCII && $0.isLowercase } }

    /// "new" → https://podcasts.apple.com/us/new
    static func url(forPath path: String) -> URL? {
        URL(string: "https://podcasts.apple.com/\(storefront)/\(path)")
    }

    /// Normalises a link found in a page into something fetchable, or nil when
    /// it points somewhere only Apple's own apps can read.
    static func fetchable(_ address: String?) -> URL? {
        guard let address, let url = URL(string: address) else { return nil }
        if url.host == "podcasts.apple.com" { return url }
        // Pass 96: "See All" often points at Apple's private catalogue. A collection there is also a public page; a chart
        // or a channel's list is asked for directly, and is longer than the page's.
        if url.host == StoreCatalog.host {
            let parts = url.path.split(separator: "/").map(String.init)
            if parts.count == 5, parts[1] == "editorial", isCountry(parts[2]), parts[3] == "rooms", parts[4].allSatisfy(\.isNumber) {
                return URL(string: "https://podcasts.apple.com/\(parts[2])/room/\(parts[4])")
            }
            return catalogued(url)
        }
        // A channel's lists: `x-as3-internal:/channel/viewRoom/{"title":…,"href":"/v1/catalog/…"}`.
        if url.scheme == "x-as3-internal", let start = address.range(of: "/viewRoom/")?.upperBound,
           let json = address[start...].removingPercentEncoding?.data(using: .utf8),
           let room = try? JSONSerialization.jsonObject(with: json) as? [String: Any], let href = room["href"] as? String, href.hasPrefix("/v1/catalog/") {
            return URL(string: "https://\(StoreCatalog.host)\(href)").flatMap(catalogued)
        }
        return nil
    }

    /// The one address for a list only the catalogue has, so it is kept once; nil when it isn't a list the app can ask for.
    private static func catalogued(_ url: URL) -> URL? {
        let base = "https://\(StoreCatalog.host)/v1/catalog/"
        switch StoreCatalog.source(of: url) {
        case (let country, .chart(let name, let types, let genre))?:
            return URL(string: base + "\(country)/charts?chart=\(name)&genre=\(genre)&types=\(types)")
        case (let country, .channelView(let channel, let view))?:
            return URL(string: base + "\(country)/podcast-channels/\(channel)/view/\(view)")
        default:
            return nil
        }
    }

    private static let memory = NSCache<NSString, Box>()
    private final class Box { let page: StorePage; init(_ p: StorePage) { page = p } }

    /// How long a page is trusted. Apple updates New a few times a day at
    /// most; fetching a two-megabyte page every time the tab is opened would
    /// cost data and battery for nothing. An older copy is still shown at
    /// once while the new one arrives.
    static let freshFor: TimeInterval = 2 * 60 * 60

    // MARK: Staying current (Pass 96)

    /// The pages behind the three tabs. Their last good copies are kept where iOS doesn't clear them.
    static let tabPaths = ["home", "new", "search"]

    /// How the pages are fetched; tests put their own here.
    nonisolated(unsafe) static var download: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    nonisolated(unsafe) static var catalogue: @Sendable (String) async -> [String: Any]? = { await AppleCatalog.get($0) }

    /// Posted on the main thread when a page's content changed; the object is its address. Screens showing it take the new
    /// one (`keepsCurrent`).
    static let pageChanged = Notification.Name("StoreClient.pageChanged")

    /// Keeps Home, New, Search and the categories lately opened current without anyone opening them: when the app comes to
    /// the front, every half hour while it stays there, and from the background feed refresh. Does nothing while the copies
    /// are fresh, in Low Data Mode, or in the background in Low Power Mode.
    static func refreshPages(inBackground: Bool) async {
        if inBackground, ProcessInfo.processInfo.isLowPowerModeEnabled { return }
        await StoreRules.refreshIfDue()
        for path in tabPaths {
            guard !Task.isCancelled else { return }
            if let url = url(forPath: path) { _ = try? await load(url, quietly: true) }
        }
        for url in StoreVisits.due(cached: { cached($0)?.fetchedAt }) {
            guard !Task.isCancelled else { return }
            _ = try? await load(url, quietly: true)
        }
    }

    @MainActor private static var keeping: Task<Void, Never>?

    @MainActor static func keepCurrent(_ active: Bool) {
        keeping?.cancel()
        keeping = nil
        guard active, !DemoData.isEnabled, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        keeping = Task(priority: .utility) {
            // Whatever is on screen first.
            try? await Task.sleep(for: .seconds(4))
            while !Task.isCancelled {
                await refreshPages(inBackground: false)
                try? await Task.sleep(for: .seconds(30 * 60))
            }
        }
    }

    /// Copies that must outlive iOS clearing caches: the tabs' pages, the reading table, the watch's notes.
    static var keptDirectory: URL {
        var dir = URL.applicationSupportDirectory.appendingPathComponent("StorePages", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
        }
        return dir
    }

    private static var cacheDirectory: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StorePages", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Part of every cache file's name. The cache holds pages already read
    /// into PodSkipper's own shape, so a new version of the reader must not
    /// be handed pages read by the old one — raise this when parsing changes.
    private static let cacheVersion = 5

    private static func cacheFile(for url: URL) -> URL {
        var hash: UInt64 = 5381 &+ UInt64(cacheVersion)
        for byte in url.absoluteString.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        let isTab = url.host == "podcasts.apple.com" && url.pathComponents.count == 3 && tabPaths.contains(url.lastPathComponent)
        return (isTab ? keptDirectory : cacheDirectory).appendingPathComponent(String(hash, radix: 36) + ".json")
    }

    /// Whatever is cached, however old — shown at once while a fresh copy
    /// is fetched.
    static func cached(_ url: URL) -> StorePage? {
        if DemoData.isEnabled, ProcessInfo.processInfo.arguments.contains("-UnknownShelfDemo") { return nil }
        if let box = memory.object(forKey: url.absoluteString as NSString) { return box.page }
        // (Disk copies from an older reader have a different name — see
        // `cacheVersion` — and are simply never found.)
        guard let data = try? Data(contentsOf: cacheFile(for: url)),
              let page = try? JSONDecoder().decode(StorePage.self, from: data) else { return nil }
        memory.setObject(Box(page), forKey: url.absoluteString as NSString)
        return page
    }

    static func isFresh(_ page: StorePage) -> Bool {
        Date.now.timeIntervalSince(page.fetchedAt) < freshFor
    }

    /// When a page last couldn't be read, so the half-hourly check and every visit don't ask again at once.
    private static let failedAt = OSAllocatedUnfairLock<[URL: Date]>(initialState: [:])
    private static let retryAfter: TimeInterval = 15 * 60

    /// Fetches and reads a page. The download, the JSON and the parsing all
    /// happen off the main thread; only the small result comes back.
    /// `quietly`: nobody asked for it, so not in Low Data Mode. Throws when nothing better than the copy already kept came.
    @discardableResult
    static func load(_ url: URL, force: Bool = false, quietly: Bool = false) async throws -> StorePage {
        let last = cached(url)
        if !force, let last {
            if isFresh(last) { return last }
            if let failed = failedAt.withLock({ $0[url] }), Date.now.timeIntervalSince(failed) < retryAfter { return last }
        }
        do {
            let page = try await Task.detached(priority: quietly ? .utility : .userInitiated) {
                try await obtain(url, last: last, quietly: quietly)
            }.value
            failedAt.withLock { $0[url] = nil }
            store(page, for: url)
            if page.shelves != last?.shelves {
                await MainActor.run { NotificationCenter.default.post(name: pageChanged, object: url.absoluteString) }
            }
            return page
        } catch {
            if !(error is CancellationError) { failedAt.withLock { $0[url] = .now } }
            throw error
        }
    }

    static func store(_ page: StorePage, for url: URL) {
        memory.setObject(Box(page), forKey: url.absoluteString as NSString)
        if let data = try? JSONEncoder().encode(page) {
            try? data.write(to: cacheFile(for: url), options: .atomic)
        }
    }

    /// For tests: as after a new launch, or with nothing kept at all.
    static func forget(_ url: URL, onDisk: Bool) {
        memory.removeObject(forKey: url.absoluteString as NSString)
        failedAt.withLock { $0[url] = nil }
        if onDisk { try? FileManager.default.removeItem(at: cacheFile(for: url)) }
    }

    /// Apple's web page when it is sound, else the same sections from the catalogue. Throws when neither will do: the last
    /// good copy then stays.
    private static func obtain(_ url: URL, last: StorePage?, quietly: Bool) async throws -> StorePage {
        if url.host == StoreCatalog.host {
            guard let page = await StoreCatalog.page(for: url, get: catalogue) else { throw Failure.noData }
            return page
        }
        var problem: String, doubtful: StorePage?
        do {
            let page = try await fetch(url, quietly: quietly)
            switch StoreJudge.judge(page, last: last) {
            case .good:
                await StoreWatch.record(url, .read(page))
                return page
            case .suspicious(let reason):
                problem = reason
                doubtful = page.shelves.isEmpty ? nil : page
            }
        } catch let failure as Failure {
            problem = failure == .unreadable ? "its layout changed" : "Apple sent no page"
        }
        // Anything else thrown above is the connection: the catalogue couldn't be reached either.
        try Task.checkCancellation()
        if let page = await StoreCatalog.page(for: url, get: catalogue), StoreJudge.judge(page, last: last) == .good {
            await StoreWatch.record(url, .second(page, problem: problem))
            return page
        }
        await StoreWatch.record(url, .kept(problem: problem))
        if last == nil, let doubtful { return doubtful }
        throw Failure.unreadable
    }

    private static func fetch(_ url: URL, quietly: Bool) async throws -> StorePage {
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.allowsConstrainedNetworkAccess = !quietly
        // The site sends the same page to any browser; this is Safari's.
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        let (data, response) = try await download(request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failure.noData
        }
        guard let json = extractJSON(from: data) else { throw Failure.unreadable }
        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let first = (object["data"] as? [[String: Any]])?.first,
              let pageObject = first["data"] as? [String: Any] else { throw Failure.unreadable }
        return parse(pageObject)
    }

    /// The JSON the site writes into the page for itself.
    static func extractJSON(from html: Data, rules: StoreRules = .current) -> Data? {
        let closer = Data("</script>".utf8)
        guard let start = rules.openers.lazy.compactMap({ html.range(of: Data($0.utf8))?.upperBound }).first,
              let end = html.range(of: closer, in: start..<html.endIndex)?.lowerBound
        else { return nil }
        return html.subdata(in: start..<end)
    }

    // MARK: Parsing

    static func parse(_ page: [String: Any], rules: StoreRules = .current) -> StorePage {
        var raw = page["shelves"] as? [[String: Any]] ?? []
        // Under test only: a copy of one of Apple's shelves under a type name
        // no version knows, to photograph how an unfamiliar shelf is drawn.
        if DemoData.isEnabled, ProcessInfo.processInfo.arguments.contains("-UnknownShelfDemo"),
           var sample = raw.first(where: { ($0["contentType"] as? String) == "largeLockup" }) {
            sample["contentType"] = "someShelfAppleAddsNextYear"
            sample["title"] = "Unfamiliar Shelf (test)"
            sample["id"] = "unknown-shelf-test"
            raw.insert(sample, at: min(1, raw.count))
        }
        var reading = StoreReading()
        let shelves = raw.compactMap { parseShelf($0, rules, &reading) }
        return StorePage(title: nonEmpty(page["title"]), shelves: steady(shelves), fetchedAt: .now, source: .web, reading: reading)
    }

    private static func parseShelf(_ s: [String: Any], _ rules: StoreRules, _ reading: inout StoreReading) -> StoreShelf? {
        let type = s["contentType"] as? String ?? ""
        let style = rules.shelves[type]
        if style == StoreRules.omit { return nil }
        // A kind of shelf this version doesn't know is kept, not dropped:
        // Apple adds new ones from its servers without an app update, and it
        // is drawn in the nearest familiar style (see `StoreShelfView`) until
        // `StoreRules` learns it.
        let kind = style.flatMap(StoreShelf.Kind.init) ?? .unknown
        func unfamiliar(_ name: String) { if !reading.unknown.contains(name) { reading.unknown.append(name) } }
        if kind == .unknown { unfamiliar("section “\(type)”") }
        let raw = s["items"] as? [[String: Any]] ?? []
        let items = raw.compactMap { object -> StoreItem? in
            let name = object["$kind"] as? String ?? ""
            if !StoreRules.readableItems.contains(rules.items[name] ?? name) { unfamiliar("item “\(name)”") }
            return parseItem(object, rules, isLinkList: kind == .externalLinkListInline)
        }
        reading.items += items.count
        reading.dropped += raw.count - items.count
        guard !items.isEmpty else { reading.emptyShelves.append(type); return nil }
        let seeAll = (s["seeAllAction"] as? [String: Any])?["pageUrl"] as? String
        return StoreShelf(id: s["id"] as? String ?? UUID().uuidString,
                          kind: kind,
                          title: nonEmpty(s["title"]),
                          subtitle: nonEmpty(s["subtitle"]),
                          rowsPerColumn: max(1, s["rowsPerColumn"] as? Int ?? 1),
                          items: items,
                          seeAll: seeAll,
                          isVertical: s["isHorizontal"] as? Bool == false)
    }

    /// Apple numbers sections, banners and tiles afresh each time it makes a page ("LegacyShelf#14912253"). A list that took
    /// those numbers would replace every row, and lose its place, whenever the page is refreshed. These names come from what
    /// each one is (Pass 96).
    static func steady(_ shelves: [StoreShelf]) -> [StoreShelf] {
        func unique(_ name: String, _ seen: inout [String: Int]) -> String {
            let count = seen[name, default: 0]
            seen[name] = count + 1
            return count == 0 ? name : "\(name) (\(count + 1))"
        }
        var sections: [String: Int] = [:]
        return shelves.map { shelf in
            var shelf = shelf, items: [String: Int] = [:]
            shelf.id = unique("\(shelf.kind.rawValue)|\(shelf.title ?? "")", &sections)
            shelf.items = shelf.items.map { item in
                var item = item
                let numbered = item.id.contains("#") || item.id.isEmpty
                item.id = unique(numbered ? [item.kind.rawValue, item.destination ?? item.webAddress ?? "", item.title].joined(separator: "|") : item.id, &items)
                return item
            }
            return shelf
        }
    }

    private static func parseItem(_ o: [String: Any], _ rules: StoreRules, isLinkList: Bool) -> StoreItem? {
        var item = readItem(o, rules)
        let click = (o["clickAction"] as? [String: Any]) ?? (o["segue"] as? [String: Any]) ?? (o["action"] as? [String: Any])
        if item?.destination == nil, let kind = click?["$kind"] as? String, kind.contains("ExternalUrl") {
            let address = click?["url"] as? String
            // A channel's own website, listed on its page, may be anywhere; other links only on Apple's site.
            let url = isLinkList ? address.flatMap(URL.init).flatMap { $0.scheme == "https" && $0.host != nil ? $0 : nil } : webPage(address)
            item?.webAddress = url?.absoluteString
        }
        return item
    }

    /// An address on Apple's own site, for the browser; nil for anything else.
    static func webPage(_ address: String?) -> URL? {
        guard let address, let url = URL(string: address), url.scheme == "https", let host = url.host,
              host == "apple.com" || host.hasSuffix(".apple.com") else { return nil }
        return url
    }

    /// Where a tap leads. Apple's page gives the language collections' tiles New's address; their real page is in the
    /// action's own numbers, and Apple's site knows it as `/multiplex/<number>` (Pass 96).
    private static func pageAddress(_ click: [String: Any]?) -> String? {
        if let to = click?["destination"] as? [String: Any], to["$kind"] as? String == "MultiplexPageIntent",
           let id = to["pageId"] as? String, !id.isEmpty, id.allSatisfy(\.isNumber) {
            let country = (to["storefront"] as? String).flatMap { isCountry($0) ? $0 : nil } ?? storefront
            return "https://podcasts.apple.com/\(country)/multiplex/\(id)"
        }
        return click?["pageUrl"] as? String
    }

    private static func readItem(_ o: [String: Any], _ rules: StoreRules) -> StoreItem? {
        let sent = o["$kind"] as? String ?? ""
        let kindName = rules.items[sent] ?? sent
        let id = (o["id"] as? String) ?? (o["adamId"] as? String) ?? UUID().uuidString
        let click = (o["clickAction"] as? [String: Any]) ?? (o["segue"] as? [String: Any])
        let destination = pageAddress(click)

        switch kindName {
        case "Showcase":
            var item = StoreItem(id: id, kind: .showcase)
            item.title = o["title"] as? String ?? ""
            item.eyebrow = nonEmpty(o["caption"])
            item.summary = nonEmpty(o["overlayingCaption"])
            item.artwork = artwork(o["artwork"])
            item.destination = destination
            for entry in o["showMetadata"] as? [[String: Any]] ?? [] {
                if let category = entry["category"] as? String { item.meta.append(category) }
                if let frequency = entry["updateFrequency"] as? String { item.meta.append(frequency) }
            }
            return item

        case "LegacyLockup":
            var item = StoreItem(id: id, kind: .show)
            item.title = o["title"] as? String ?? ""
            item.showTitle = nonEmpty(o["titleAccessibilityLabel"])
            item.subtitles = o["subtitles"] as? [String] ?? []
            item.ordinal = nonEmpty(o["ordinal"])
            item.artwork = artwork(o["icon"])
            item.adamID = o["adamId"] as? String
            item.isExplicit = o["isExplicit"] as? Bool ?? false
            item.isVideo = (o["mediaKinds"] as? [String] ?? []).contains("video")
            let offer = (o["contextAction"] as? [String: Any])?["podcastOffer"] as? [String: Any]
            item.feedURL = offer?["feedUrl"] as? String
            item.destination = destination
            return item

        case "LegacyEpisodeLockup":
            var item = StoreItem(id: id, kind: .episode)
            item.title = o["title"] as? String ?? ""
            item.showTitle = o["showTitle"] as? String
            item.showAdamID = o["showAdamId"] as? String
            item.adamID = o["adamId"] as? String
            item.eyebrow = nonEmpty(o["caption"])
            item.summary = nonEmpty(o["summary"])
            // A video episode reports 0 here and its length on the audio
            // enclosure.
            let enclosureLength = (o["mediaEnclosures"] as? [[String: Any]] ?? [])
                .compactMap { $0["duration"] as? Double }.max()
            let stated = o["duration"] as? Double ?? 0
            item.duration = stated > 0 ? stated : enclosureLength
            item.isExplicit = o["isExplicit"] as? Bool ?? false
            item.isVideo = (o["mediaType"] as? String) == "video"
            item.episodeType = o["episodeType"] as? String
            item.icon = artwork(o["icon"])
            item.artwork = artwork(o["episodeArtwork"]) ?? item.icon
            item.uber = artwork(o["showUberArtwork"])
            item.streamURL = (o["mediaEnclosures"] as? [[String: Any]])?.first?["streamUrl"] as? String
            item.destination = destination
            return item

        case "ShowHero":
            var item = StoreItem(id: id, kind: .showHero)
            item.title = o["title"] as? String ?? ""
            item.adamID = (o["adamId"] as? String) ?? id
            item.summary = nonEmpty(o["description"])
            item.artwork = artwork(o["artwork"])
            item.uber = artwork(o["uberArtwork"])
            item.rating = o["rating"] as? Double
            item.ratingCount = o["ratingCount"] as? Int
            item.genre = nonEmpty(o["genreName"])
            item.isExplicit = (o["contentRating"] as? String) == "explicit"
            let trailer = o["playTrailerAction"] as? [String: Any]
            let latest = o["playEpisodeAction"] as? [String: Any]
            item.buttonTitle = trailer != nil ? "Trailer" : (latest != nil ? "Latest Episode" : nil)
            let offer = (trailer ?? latest)?["episodeOffer"] as? [String: Any]
            let show = (offer?["showOffer"] as? [String: Any]) ?? (offer?["podcastOffer"] as? [String: Any])
            item.feedURL = show?["feedUrl"] as? String
            item.streamURL = (offer?["currentMediaEnclosure"] as? [String: Any])?["streamUrl"] as? String
            item.destination = destination
            return item

        case "Brick":
            var item = StoreItem(id: id, kind: .brick)
            item.title = o["accessibilityLabel"] as? String ?? ""
            item.artwork = artwork(o["artwork"])
            item.destination = destination
            return item

        case "Link":
            var item = StoreItem(id: id, kind: .link)
            item.title = o["title"] as? String ?? ""
            item.summary = nonEmpty(o["subtitle"])
            item.artwork = artwork(o["artwork"])
            item.showTitle = (o["artwork"] as? [String: Any])?["accessibilityTitle"] as? String
            item.destination = destination
            return item

        case "LegacyChannelLockup":
            var item = StoreItem(id: id, kind: .channel)
            item.title = o["title"] as? String ?? ""
            item.subtitles = o["subtitles"] as? [String] ?? []
            item.ordinal = nonEmpty(o["ordinal"])
            item.artwork = artwork(o["icon"])
            item.destination = destination
            return item

        case "CategoryHeader":
            var item = StoreItem(id: id, kind: .categoryHeader)
            let category = o["category"] as? [String: Any]
            item.title = category?["title"] as? String ?? ""
            item.artwork = artwork(o["artwork"])
            item.icon = artwork(category?["artwork"])
            return item

        case "Paragraph":
            var item = StoreItem(id: id, kind: .paragraph)
            item.summary = o["text"] as? String
            return item

        case "ChannelHeader":
            var item = StoreItem(id: id, kind: .channelHeader)
            item.title = o["title"] as? String ?? ""
            item.subtitles = [nonEmpty(o["subtitle"])].compactMap { $0 }
            item.summary = nonEmpty(o["description"])
            item.adamID = o["adamId"] as? String
            let logo = o["primaryArtwork"] as? [String: Any]
            item.artwork = artwork(logo?["artwork"]) ?? artwork(o["primaryArtwork"]) ?? artwork(o["artwork"])
            if let colour = nonEmpty(o["backgroundColor"]) { item.artwork?.background = colour }
            return item.title.isEmpty ? nil : item

        case "Label":
            let action = o["action"] as? [String: Any]
            var item = StoreItem(id: id, kind: .label)
            item.title = nonEmpty(o["text"]) ?? nonEmpty(action?["title"]) ?? ""
            return item.title.isEmpty ? nil : item

        default:
            return parseUnfamiliar(o, id: id, destination: destination)
        }
    }

    /// An item of a kind this version has never seen. Apple's items share
    /// their field names — title, artwork or icon, a click action — so the
    /// common ones are read and the rest ignored. A show (anything that
    /// offers a feed) becomes a show; anything else a plain link.
    private static func parseUnfamiliar(_ o: [String: Any], id: String, destination: String?) -> StoreItem? {
        let title = nonEmpty(o["title"]) ?? nonEmpty(o["accessibilityLabel"]) ?? nonEmpty(o["name"])
        guard let title else { return nil }
        let offer = ((o["contextAction"] as? [String: Any])?["podcastOffer"] as? [String: Any])
            ?? (o["podcastOffer"] as? [String: Any])
        let feed = offer?["feedUrl"] as? String
        var item = StoreItem(id: id, kind: feed != nil || isShowPage(destination) ? .show : .link)
        item.title = title
        item.summary = nonEmpty(o["subtitle"]) ?? nonEmpty(o["summary"]) ?? nonEmpty(o["caption"])
        item.subtitles = o["subtitles"] as? [String] ?? []
        item.artwork = artwork(o["artwork"]) ?? artwork(o["icon"]) ?? artwork(o["episodeArtwork"])
        item.adamID = o["adamId"] as? String
        item.feedURL = feed
        item.destination = destination
        guard item.artwork != nil || destination != nil else { return nil }
        return item
    }

    private static func artwork(_ value: Any?) -> StoreArtwork? {
        guard let o = value as? [String: Any], let template = o["template"] as? String else { return nil }
        let colours = o["textColors"] as? [String: Any]
        return StoreArtwork(template: template,
                            width: o["width"] as? Double ?? 1,
                            height: o["height"] as? Double ?? 1,
                            background: o["backgroundColor"] as? String,
                            textPrimary: colours?["primary"] as? String,
                            textSecondary: colours?["secondary"] as? String,
                            crop: o["crop"] as? String)
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The show id in a podcasts.apple.com show or episode address
    /// (`…/id1200361736?i=…`), for looking up its feed.
    static func showID(in address: String?) -> Int? {
        guard let address, let range = address.range(of: #"/id(\d+)"#, options: .regularExpression)
        else { return nil }
        return Int(address[range].dropFirst(3))
    }

    /// Whether an address is a show or episode page (handled by PodSkipper's
    /// own show preview) rather than a page of shelves.
    static func isShowPage(_ address: String?) -> Bool {
        guard let address else { return false }
        return address.contains("/podcast/")
    }
}

// MARK: - Pages lately opened

/// The categories and collections opened in the last two weeks, so those stay current too (Pass 96). Kept on this device.
enum StoreVisits {
    private static let key = "store.visits"
    static let keep = 8, refreshAtMost = 4
    static let fresh: TimeInterval = 12 * 3600, forgetAfter: TimeInterval = 14 * 24 * 3600
    private static let kinds: Set<String> = ["genre", "grouping", "charts", "multi-room", "multiplex", "channel"]

    static func note(_ url: URL, defaults: UserDefaults = .standard, now: Date = .now) {
        let parts = url.pathComponents
        guard url.host == "podcasts.apple.com", parts.count > 2, kinds.contains(parts[2]) else { return }
        var visits = all(defaults, now: now)
        visits[url.absoluteString] = now
        for extra in visits.sorted(by: { $0.value > $1.value }).dropFirst(keep) { visits[extra.key] = nil }
        defaults.set(visits, forKey: key)
    }

    private static func all(_ defaults: UserDefaults, now: Date) -> [String: Date] {
        (defaults.dictionary(forKey: key) as? [String: Date] ?? [:]).filter { now.timeIntervalSince($0.value) < forgetAfter }
    }

    /// The most recently opened ones whose copy is half a day old.
    static func due(defaults: UserDefaults = .standard, now: Date = .now, cached: (URL) -> Date?) -> [URL] {
        all(defaults, now: now).sorted { $0.value > $1.value }.compactMap { URL(string: $0.key) }
            .filter { cached($0).map { now.timeIntervalSince($0) > fresh } ?? true }
            .prefix(refreshAtMost).map { $0 }
    }
}
