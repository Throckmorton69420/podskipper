import Foundation

/// The second source for Apple's pages (Pass 96): the catalogue its web pages are built from.
///
/// `StoreClient` reads the finished page. When that can't be read, or a list is longer than the page shows, the same
/// sections are put together here from the catalogue: New and Search by name, a category by its number, a collection, a
/// chart, a channel. It is Apple's own choice and order; a few captions differ from the page's.
enum StoreCatalog {
    typealias Get = (String) async -> [String: Any]?
    typealias Object = [String: Any]

    static let host = "amp-api.podcasts.apple.com"
    private static let extras = "extend%5Bpodcasts%5D=editorialArtwork%2CfeedUrl&include%5Bpodcast-episodes%5D=podcast&with=showHero"
    /// Apple's own limits for one request.
    private static let chartLimit = 100, roomLimit = 32, roomPages = 4

    // MARK: Which request makes a page

    enum Source: Equatable {
        case grouping(name: String), genre(String), groupingID(String), multiroom(String), room(String), multiplex(String)
        case charts(genre: String?), chart(name: String, types: String, genre: String), channel(String)
        case channelView(channel: String, view: String), home
    }

    /// The country and the request behind an address of Apple's site or of the catalogue; nil when there is none.
    static func source(of url: URL) -> (country: String, source: Source)? {
        let parts = url.path.split(separator: "/").map(String.init)
        func number(_ text: String?) -> String? {
            guard var text else { return nil }
            if text.hasPrefix("id") { text.removeFirst(2) }
            return !text.isEmpty && text.allSatisfy { $0.isASCII && $0.isNumber } ? text : nil
        }
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") },
                               uniquingKeysWith: { first, _ in first })
        if url.host == host {
            guard parts.count >= 4, parts[0] == "v1", parts[1] == "catalog", StoreClient.isCountry(parts[2]) else { return nil }
            if parts[3] == "charts", let chart = query["chart"], let types = query["types"],
               ["podcasts", "podcast-episodes", "podcast-channels"].contains(types),
               chart.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "-") }) {
                return (parts[2], .chart(name: chart, types: types, genre: number(query["genre"]) ?? "26"))
            }
            if parts.count == 7, parts[3] == "podcast-channels", let id = number(parts[4]), parts[5] == "view",
               parts[6].allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "-") }) {
                return (parts[2], .channelView(channel: id, view: parts[6]))
            }
            return nil
        }
        guard url.host == "podcasts.apple.com", parts.count >= 2, StoreClient.isCountry(parts[0]) else { return nil }
        let id = number(parts.last)
        switch parts[1] {
        case "home":       return (parts[0], .home)
        case "new":        return (parts[0], .grouping(name: "podcasts"))
        case "search":     return (parts[0], .grouping(name: "search-landing"))
        case "charts":     return (parts[0], .charts(genre: id))
        case "genre":      return id.map { (parts[0], .genre($0)) }
        case "grouping":   return id.map { (parts[0], .groupingID($0)) }
        case "multi-room": return id.map { (parts[0], .multiroom($0)) }
        case "room":       return id.map { (parts[0], .room($0)) }
        case "multiplex":  return id.map { (parts[0], .multiplex($0)) }
        case "channel":    return id.map { (parts[0], .channel($0)) }
        default:           return nil
        }
    }

    // MARK: Making the page

    static func page(for url: URL, get: Get) async -> StorePage? {
        guard let (country, source) = source(of: url) else { return nil }
        return await page(country, source, get: get)
    }

    private static func page(_ country: String, _ source: Source, get: Get, depth: Int = 0) async -> StorePage? {
        let editorial = "/v1/editorial/\(country)", catalog = "/v1/catalog/\(country)"
        switch source {
        case .grouping(let name):
            return sections(await get("\(editorial)/groupings?name=\(name)&platform=web&\(extras)"), country, isSearch: name == "search-landing")
        case .genre(let id):
            return sections(await get("\(editorial)/groupings?genre=\(id)&platform=web&\(extras)"), country)
        case .groupingID(let id):
            return sections(await get("\(editorial)/groupings/\(id)?platform=web&\(extras)"), country)
        case .multiroom(let id):
            guard let room = first(await get("\(editorial)/multirooms/\(id)?\(extras)")) else { return nil }
            let shelves = related(room, "children").compactMap { shelf($0, country) }
            return made(text(room, "title") ?? text(room, "name"), shelves)
        case .multiplex(let id):
            guard depth == 0, let answer = await get("\(editorial)/multiplex/\(id)?platform=web"),
                  let target = (answer["results"] as? Object)?["target"] as? Object, let to = target["id"] as? String else { return nil }
            switch target["type"] as? String {
            case "multirooms": return await page(country, .multiroom(to), get: get, depth: 1)
            case "rooms":      return await page(country, .room(to), get: get, depth: 1)
            case "groupings":  return await page(country, .groupingID(to), get: get, depth: 1)
            default:           return nil
            }
        case .room(let id):
            guard let room = first(await get("\(editorial)/rooms/\(id)?\(extras)")) else { return nil }
            var items: [StoreItem] = []
            for part in 0..<roomPages {
                guard let answer = await get("\(editorial)/rooms/\(id)/contents?limit=\(roomLimit)&offset=\(part * roomLimit)&\(extras)") else { break }
                items += data(answer).compactMap { item($0) }
                if answer["next"] == nil { break }
            }
            if items.isEmpty { items = related(room, "contents").compactMap { item($0) } }
            return made(text(room, "title"), [list(items, id: "room")].compactMap { $0 })
        case .charts(let genre):
            let answer = await get("\(catalog)/charts?types=podcasts,podcast-episodes,podcast-channels&genre=\(genre ?? "26")&limit=24&\(extras)")
            let shelves = charts(answer).compactMap { chart -> StoreShelf? in
                var shelf = chartShelf(chart.title, chart.items)
                shelf?.seeAll = "https://\(host)\(catalog)/charts?chart=\(chart.name)&genre=\(genre ?? "26")&types=\(chart.types)"
                return shelf
            }
            return made(nil, shelves)
        case .chart(let name, let types, let genre):
            let answer = await get("\(catalog)/charts?chart=\(name)&types=\(types)&genre=\(genre)&limit=\(chartLimit)&\(extras)")
            guard let chart = charts(answer).first else { return nil }
            return made(nil, [StoreShelf(id: "chart", kind: .rankedList, title: nil, subtitle: nil, rowsPerColumn: 1,
                                         items: ranked(chart.items), seeAll: nil, isVertical: true)])
        case .channelView(let channel, let view):
            let answer = await get("\(catalog)/podcast-channels/\(channel)/view/\(view)?limit=50&\(extras)")
            return made(nil, [list(data(answer).compactMap { item($0) }, id: view)].compactMap { $0 })
        case .channel(let id):
            guard let channel = first(await get("\(catalog)/podcast-channels/\(id)?include=podcasts&\(extras)")), var header = item(channel) else { return nil }
            header.kind = .channelHeader
            let attributes = channel["attributes"] as? Object
            header.summary = (attributes?["description"] as? Object)?["standard"] as? String
            let shows = related(channel, "podcasts").compactMap { item($0) }
            let episodes = data(await get("\(catalog)/podcast-channels/\(id)/view/top-episodes?limit=12&\(extras)")).compactMap { item($0) }
            return made(header.title, [
                StoreShelf(id: "channelHeader", kind: .channelHeader, title: nil, subtitle: nil, rowsPerColumn: 1, items: [header], seeAll: nil),
                episodes.isEmpty ? nil : StoreShelf(id: "episodes", kind: .episodeWithArtwork, title: "Top Episodes", subtitle: nil, rowsPerColumn: 3, items: episodes,
                                                    seeAll: "https://\(host)\(catalog)/podcast-channels/\(id)/view/top-episodes"),
                shows.isEmpty ? nil : StoreShelf(id: "shows", kind: .verticalLargeLockup, title: "Shows", subtitle: nil, rowsPerColumn: 1,
                                                 items: shows, seeAll: nil, isVertical: true),
            ].compactMap { $0 })
        case .home:
            // Apple's signed-out Home is popular and video shows; the charts have both.
            let answer = await get("\(catalog)/charts?types=podcasts&genre=26&limit=12&\(extras)")
            return made(nil, charts(answer).prefix(3).compactMap { chart in
                chart.items.isEmpty ? nil : StoreShelf(id: "home-" + chart.name, kind: .largeLockup, title: chart.title, subtitle: nil,
                                                      rowsPerColumn: 1, items: chart.items, seeAll: nil)
            })
        }
    }

    private static func made(_ title: String?, _ shelves: [StoreShelf]) -> StorePage? {
        guard !shelves.isEmpty else { return nil }
        return StorePage(title: title, shelves: StoreClient.steady(shelves), fetchedAt: .now, source: .catalogue,
                         reading: StoreReading(items: shelves.reduce(0) { $0 + $1.items.count }))
    }

    // MARK: Sections

    /// New, Search and the category pages: one tab, one column, then the sections in Apple's order.
    private static func sections(_ answer: Object?, _ country: String, isSearch: Bool = false) -> StorePage? {
        guard let grouping = first(answer) else { return nil }
        let blocks = related(grouping, "tabs").flatMap { related($0, "children") }.flatMap { related($0, "children") }
        let shelves = blocks.flatMap { block -> [StoreShelf] in
            let children = related(block, "children")
            // Tiles and banners are one section; everything else brings a section each.
            if let tiles = linked(children, block, country, isSearch: isSearch) { return [tiles] }
            return children.compactMap { shelf($0, country) }
        }
        return made(isSearch ? nil : text(grouping, "name"), shelves)
    }

    private static func linked(_ children: [Object], _ block: Object, _ country: String, isSearch: Bool) -> StoreShelf? {
        let isBanner = children.contains { text($0, "designLabel") != nil || text($0, "designBadge") != nil }
        let items = children.compactMap { child -> StoreItem? in
            guard let a = child["attributes"] as? Object, let picture = artwork(a["artwork"], wide: true) else { return nil }
            let link = a["link"] as? Object
            let inside = related(child, "contents").first.flatMap { item($0) }
            let label = (link?["label"] as? String) ?? (a["designLabel"] as? String) ?? (a["name"] as? String) ?? inside?.title ?? ""
            var made = StoreItem(id: child["id"] as? String ?? label, kind: isBanner ? .showcase : isSearch ? .link : .brick)
            made.title = label
            made.eyebrow = a["designBadge"] as? String
            made.artwork = picture
            made.destination = address(link?["url"] as? String, country) ?? inside?.destination
            return made.destination == nil ? nil : made
        }
        guard !items.isEmpty else { return nil }
        return StoreShelf(id: block["id"] as? String ?? "links", kind: isBanner ? .showcase : isSearch ? .searchLanding : .brick,
                          title: text(block, "name"), subtitle: nil, rowsPerColumn: 1, items: items, seeAll: nil)
    }

    private static func shelf(_ element: Object, _ country: String) -> StoreShelf? {
        let items = related(element, "contents").compactMap { item($0) }
        guard let kind = items.first?.kind else { return nil }
        let title = text(element, "name") ?? text(element, "title")
        if let chart = text(element, "chart") {
            var shelf = chartShelf(title, items)
            if let href = text(element, "chartHref"), let url = URL(string: "https://\(host)\(href)"), source(of: url) != nil { shelf?.seeAll = url.absoluteString }
            shelf?.id = "\(chart)-\(title ?? "")"
            return shelf
        }
        let rows = (element["attributes"] as? Object)?["rows"] as? Int ?? 1
        let style: StoreShelf.Kind = switch (text(element, "displayKind"), kind) {
        case ("showHero", .show):       .showHero
        case ("episodeHero", .episode): .episodeHero
        case (_, .episode):             .episodeWithArtwork
        case (_, .channel):             .channel
        default:                        .largeLockup
        }
        let hero = style == .showHero
        let room = related(element, "room").first?["id"] as? String
        return StoreShelf(id: element["id"] as? String ?? title ?? "", kind: style, title: title, subtitle: text(element, "tagline"),
                          rowsPerColumn: style == .episodeWithArtwork ? 2 : max(1, min(3, rows)),
                          items: hero ? items.map { var card = $0; card.kind = .showHero; card.buttonTitle = "Latest Episode"; return card } : items,
                          seeAll: room.map { "https://podcasts.apple.com/\(country)/room/\($0)" })
    }

    private static func chartShelf(_ title: String?, _ items: [StoreItem]) -> StoreShelf? {
        guard let kind = items.first?.kind else { return nil }
        return StoreShelf(id: title ?? "chart", kind: kind == .episode ? .episodeChartLockup : kind == .channel ? .channelOrdinal : .largeChartLockup,
                          title: title, subtitle: nil, rowsPerColumn: kind == .episode ? 3 : 1, items: ranked(items), seeAll: nil)
    }

    private static func ranked(_ items: [StoreItem]) -> [StoreItem] {
        items.enumerated().map { index, item in var item = item; item.ordinal = String(index + 1); return item }
    }

    /// A whole page of one list: covers in a grid, episodes and channels as rows.
    private static func list(_ items: [StoreItem], id: String) -> StoreShelf? {
        guard let kind = items.first?.kind else { return nil }
        return StoreShelf(id: id, kind: kind == .episode ? .episodeWithArtwork : kind == .channel ? .channel : .verticalLargeLockup,
                          title: nil, subtitle: nil, rowsPerColumn: 1, items: items, seeAll: nil, isVertical: true)
    }

    private static func charts(_ answer: Object?) -> [(name: String, types: String, title: String?, items: [StoreItem])] {
        let results = answer?["results"] as? Object ?? [:]
        return ["podcasts", "podcast-episodes", "podcast-channels"].flatMap { types in
            (results[types] as? [Object] ?? []).map { chart in
                (chart["chart"] as? String ?? "top", types, chart["name"] as? String, data(chart).compactMap { item($0) })
            }
        }
    }

    // MARK: Shows, episodes and channels

    static func item(_ resource: Object) -> StoreItem? {
        guard let id = resource["id"] as? String, let a = resource["attributes"] as? Object, let name = a["name"] as? String else { return nil }
        let genre = (a["genreNames"] as? [String])?.first
        switch resource["type"] as? String {
        case "podcasts":
            var item = StoreItem(id: id, kind: .show)
            item.title = name
            item.showTitle = name
            item.subtitles = [a["artistName"] as? String, a["releaseFrequency"] as? String].compactMap { $0 }
            item.artwork = artwork(a["artwork"])
            let editorial = a["editorialArtwork"] as? Object
            item.uber = artwork(editorial?["showPageTall"])
            item.summary = (a["description"] as? Object)?["standard"] as? String
            item.genre = genre
            item.adamID = id
            item.feedURL = a["feedUrl"] as? String
            item.isExplicit = a["contentRating"] as? String == "explicit"
            item.isVideo = (a["mediaKinds"] as? [String] ?? []).contains("video")
            item.destination = a["url"] as? String
            return item
        case "podcast-episodes":
            let show = related(resource, "podcast").first
            let about = show?["attributes"] as? Object
            var item = StoreItem(id: id, kind: .episode)
            item.title = name
            item.showTitle = about?["name"] as? String ?? a["artistName"] as? String
            item.showAdamID = show?["id"] as? String ?? StoreClient.showID(in: a["url"] as? String).map(String.init)
            item.adamID = id
            item.eyebrow = (a["releaseDateTime"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
                .map { $0.formatted(.dateTime.month(.abbreviated).day()) }
            item.summary = (a["description"] as? Object)?["standard"] as? String
            item.duration = (a["durationInMilliseconds"] as? Double).map { $0 / 1000 }
            item.isExplicit = a["contentRating"] as? String == "explicit"
            item.isVideo = a["mediaKind"] as? String == "video"
            item.episodeType = a["kind"] as? String
            item.feedURL = about?["feedUrl"] as? String
            item.icon = artwork(about?["artwork"])
            item.artwork = artwork(a["artwork"]) ?? item.icon
            item.streamURL = a["assetUrl"] as? String
            item.destination = a["url"] as? String
            return item
        case "podcast-channels":
            var item = StoreItem(id: id, kind: .channel)
            item.title = name
            if let count = a["showCount"] as? Int { item.subtitles = [count == 1 ? "1 Show" : "\(count) Shows"] }
            item.artwork = artwork(a["artwork"]) ?? artwork(a["logoArtwork"])
            item.adamID = id
            item.destination = a["url"] as? String
            return item
        default:
            return nil
        }
    }

    private static func artwork(_ value: Any?, wide: Bool = false) -> StoreArtwork? {
        guard let o = value as? Object, let url = o["url"] as? String else { return nil }
        return StoreArtwork(template: url, width: o["width"] as? Double ?? 1, height: o["height"] as? Double ?? 1,
                            background: o["bgColor"] as? String, textPrimary: o["textColor1"] as? String,
                            textSecondary: o["textColor2"] as? String, crop: wide ? "sr" : nil)
    }

    /// The catalogue's links are the iTunes Store's old ones; the page each means on Apple's site.
    static func address(_ link: String?, _ country: String) -> String? {
        guard let link, let url = URL(string: link), let host = url.host, host == "apple.com" || host.hasSuffix(".apple.com") else { return nil }
        let query = Dictionary((URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") },
                               uniquingKeysWith: { first, _ in first })
        let site = "https://podcasts.apple.com/\(country)/"
        func number(_ key: String) -> String? { query[key].flatMap { !$0.isEmpty && $0.allSatisfy(\.isNumber) ? $0 : nil } }
        switch url.lastPathComponent {
        case "viewGenre":     return number("id").map { site + "genre/" + $0 }
        case "viewGrouping":  return number("id").map { site + "grouping/" + $0 }
        case "viewFeature":   return number("id").map { site + "multiplex/" + $0 }
        case "viewMultiRoom": return number("fcId").map { site + "multi-room/" + $0 }
        case "viewRoom":      return number("fcId").map { site + "room/" + $0 }
        case "top-charts":    return site + "charts"
        default:
            if url.path.contains("/collection/"), let id = number("fcId") { return site + "room/" + id }
            return host == "podcasts.apple.com" && source(of: url) != nil || StoreClient.isShowPage(link) ? link : nil
        }
    }

    // MARK: The catalogue's shape

    private static func data(_ answer: Object?) -> [Object] { answer?["data"] as? [Object] ?? [] }
    private static func first(_ answer: Object?) -> Object? { data(answer).first }
    private static func related(_ resource: Object, _ name: String) -> [Object] {
        data((resource["relationships"] as? Object)?[name] as? Object)
    }
    private static func text(_ resource: Object, _ key: String) -> String? {
        guard let value = (resource["attributes"] as? Object)?[key] as? String, !value.isEmpty else { return nil }
        return value
    }
}
