import XCTest
@testable import PodSkipper

/// Pass 96: Home, New, Search and their subpages keep themselves current and survive Apple's changes.
final class Pass96StorePageTests: XCTestCase {
    private let new = URL(string: "https://podcasts.apple.com/us/new")!
    private let art: [String: Any] = ["template": "https://is1-ssl.mzstatic.com/a/{w}x{h}{c}.{f}", "width": 100, "height": 100]
    private var savedDownload: (@Sendable (URLRequest) async throws -> (Data, URLResponse))!
    private var savedCatalogue: (@Sendable (String) async -> [String: Any]?)!

    override func setUp() {
        savedDownload = StoreClient.download
        savedCatalogue = StoreClient.catalogue
        StoreRules.use(.builtIn)
        StoreClient.forget(new, onDisk: true)
        StoreWatch.clear()
    }

    override func tearDown() {
        StoreClient.download = savedDownload
        StoreClient.catalogue = savedCatalogue
        StoreRules.use(nil)
        StoreClient.forget(new, onDisk: true)
        StoreWatch.clear()
    }

    // MARK: Pages made for the tests

    private func show(_ n: Int) -> [String: Any] {
        ["$kind": "LegacyLockup", "id": "\(1000 + n)", "adamId": "\(1000 + n)", "title": "Show \(n)", "artwork": art,
         "clickAction": ["$kind": "FlowAction", "pageUrl": "https://podcasts.apple.com/us/podcast/show/id\(1000 + n)"]]
    }

    private func shelf(_ title: String, _ type: String = "largeLockup", items: [[String: Any]]? = nil, number: Int = 1) -> [String: Any] {
        ["id": "LegacyShelf#\(number)", "contentType": type, "title": title, "isHorizontal": true, "items": items ?? (0..<4).map(show)]
    }

    private func answer(_ shelves: [[String: Any]], status: Int = 200) -> @Sendable (URLRequest) async throws -> (Data, URLResponse) {
        let json = try! JSONSerialization.data(withJSONObject: ["data": [["data": ["title": "New", "shelves": shelves]]]])
        let html = Data(#"<html><script type="application/json" id="serialized-server-data">"#.utf8) + json + Data("</script></html>".utf8)
        return { request in (html, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!) }
    }

    /// The catalogue's answer for New: one collection of two shows.
    private let grouping: @Sendable (String) async -> [String: Any]? = { path in
        guard path.hasPrefix("/v1/editorial/us/groupings?name=podcasts") else { return nil }
        let shows: [[String: Any]] = (1...2).map {
            ["id": "\($0)", "type": "podcasts", "attributes": ["name": "Catalogue show \($0)", "artistName": "Someone",
             "url": "https://podcasts.apple.com/us/podcast/x/id\($0)", "artwork": ["url": "https://x/{w}x{h}.jpg", "width": 10, "height": 10]]]
        }
        func one(_ id: String, _ relation: String, _ inner: [[String: Any]], _ attributes: [String: Any] = [:]) -> [String: Any] {
            ["id": id, "type": "editorial-elements", "attributes": attributes, "relationships": [relation: ["data": inner]]]
        }
        let element: [String: Any] = ["id": "e", "type": "editorial-elements", "attributes": ["name": "From the catalogue"],
                                      "relationships": ["contents": ["data": shows], "room": ["data": [["id": "77", "type": "rooms"]]]]]
        return ["data": [one("g", "tabs", [one("t", "children", [one("c", "children", [one("b", "children", [element])])])], ["name": "Podcasts"])]]
    }

    // MARK: Fetching

    func testAGoodPageIsKeptOutsideTheCachesAndAnnounced() async throws {
        StoreClient.download = answer((1...5).map { shelf("Section \($0)") })
        let announced = expectation(forNotification: StoreClient.pageChanged, object: new.absoluteString)
        let page = try await StoreClient.load(new)
        await fulfillment(of: [announced], timeout: 5)
        XCTAssertEqual(page.shelves.count, 5)
        XCTAssertEqual(page.source, .web)
        let kept = try FileManager.default.contentsOfDirectory(atPath: StoreClient.keptDirectory.path)
        XCTAssertTrue(kept.contains { $0.hasSuffix(".json") && $0 != "watch.json" && $0 != "rules.json" })
        StoreClient.forget(new, onDisk: false)
        XCTAssertEqual(StoreClient.cached(new)?.shelves, page.shelves, "a new launch finds it on disk")
    }

    func testTheSamePageAgainIsNotAnnounced() async throws {
        StoreClient.download = answer([shelf("A"), shelf("B")])
        try await StoreClient.load(new)
        // Apple numbers the same sections afresh.
        StoreClient.download = answer([shelf("A", number: 900), shelf("B", number: 901)])
        let silent = expectation(forNotification: StoreClient.pageChanged, object: new.absoluteString)
        silent.isInverted = true
        try await StoreClient.load(new, force: true)
        await fulfillment(of: [silent], timeout: 0.5)
    }

    func testABrokenWebPageIsReplacedByTheCatalogue() async throws {
        StoreClient.download = { request in (Data("<html>A new design</html>".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!) }
        StoreClient.catalogue = grouping
        let page = try await StoreClient.load(new)
        XCTAssertEqual(page.source, .catalogue)
        XCTAssertEqual(page.shelves.first?.title, "From the catalogue")
        XCTAssertEqual(page.shelves.first?.items.map(\.title), ["Catalogue show 1", "Catalogue show 2"])
        XCTAssertEqual(page.shelves.first?.seeAll, "https://podcasts.apple.com/us/room/77")
        XCTAssertNotNil(StoreWatch.entries["us/new"]?.problem)
    }

    func testAnEmptyOrShrunkenPageNeverReplacesAGoodOne() async throws {
        StoreClient.catalogue = { _ in nil }
        StoreClient.download = answer((1...6).map { shelf("Section \($0)") })
        let good = try await StoreClient.load(new)
        for bad in [[], [shelf("Only one")]] {
            StoreClient.download = answer(bad)
            do { _ = try await StoreClient.load(new, force: true); XCTFail("took a page of \(bad.count) sections") } catch {}
            XCTAssertEqual(StoreClient.cached(new)?.shelves, good.shelves)
        }
        StoreClient.download = answer([], status: 500)
        do { _ = try await StoreClient.load(new, force: true); XCTFail("took a server error") } catch {}
        XCTAssertEqual(StoreClient.cached(new)?.shelves, good.shelves)
    }

    func testAShrunkenPageIsApplesOwnChangeAfterTwoDays() {
        func page(_ count: Int, _ at: Date) -> StorePage {
            StorePage(title: nil, shelves: (0..<count).map { StoreShelf(id: "\($0)", kind: .largeLockup, title: nil, subtitle: nil, rowsPerColumn: 1, items: [], seeAll: nil) },
                      fetchedAt: at, reading: StoreReading(items: count))
        }
        let now = Date.now
        XCTAssertNotEqual(StoreJudge.judge(page(2, now), last: page(8, now.addingTimeInterval(-3600)), now: now), .good)
        XCTAssertEqual(StoreJudge.judge(page(2, now), last: page(8, now.addingTimeInterval(-49 * 3600)), now: now), .good)
        XCTAssertEqual(StoreJudge.judge(page(5, now), last: page(8, now), now: now), .good)
        XCTAssertNotEqual(StoreJudge.judge(page(0, now), last: nil, now: now), .good)
    }

    // MARK: Reading

    func testNamesStayTheSameWhenAppleRenumbers() {
        let brick: (Int) -> [String: Any] = { ["$kind": "Brick", "id": "Brick#\($0)", "title": "Tile", "artwork": self.art,
                                               "clickAction": ["$kind": "FlowAction", "pageUrl": "https://podcasts.apple.com/us/room/5"]] }
        func ids(_ start: Int) -> [String] {
            let page = StoreClient.parse(["shelves": [shelf("Same", number: start), shelf("Same", number: start + 1), shelf("Tiles", "brick", items: [brick(start), brick(start + 7)])]])
            return page.shelves.flatMap { [$0.id] + $0.items.map(\.id) }
        }
        XCTAssertEqual(ids(1), ids(14_912_253))
        let page = StoreClient.parse(["shelves": [shelf("Same"), shelf("Same"), shelf("Tiles", "brick", items: [brick(1), brick(2)])]])
        XCTAssertEqual(Set(page.shelves.map(\.id)).count, 3)
        XCTAssertTrue(page.shelves.allSatisfy { Set($0.items.map(\.id)).count == $0.items.count })
    }

    func testApplesSectionTypesGetTheirStyle() {
        func kind(_ type: String) -> StoreShelf.Kind? { StoreClient.parse(["shelves": [shelf("X", type)]]).shelves.first?.kind }
        XCTAssertEqual(kind("verticalLargeLockup"), .verticalLargeLockup)
        XCTAssertEqual(kind("episodeSwoosh"), .episodeChartLockup)
        XCTAssertNil(kind("upsellBanner"))
        XCTAssertEqual(kind("somethingNew"), .unknown)
        XCTAssertEqual(StoreClient.parse(["shelves": [shelf("X", "somethingNew")]]).reading?.unknown, ["section “somethingNew”"])
    }

    func testAChannelsPageHasItsHeaderAndWebsite() throws {
        let page = StoreClient.parse(["shelves": [
            shelf("", "channelHeader", items: [["$kind": "ChannelHeader", "id": "h", "title": "A channel", "subtitle": "3 Shows", "description": "About it",
                                                "primaryArtwork": ["artwork": art], "backgroundColor": "112233"]]),
            shelf("", "externalLinkListInline", items: [["$kind": "Link", "id": "l", "title": "Website", "artwork": art,
                                                         "clickAction": ["$kind": "ExternalUrlAction", "url": "https://example.com/"]]]),
        ]])
        let header = try XCTUnwrap(page.shelves.first?.items.first)
        XCTAssertEqual(header.kind, .channelHeader)
        XCTAssertEqual(header.summary, "About it")
        XCTAssertEqual(header.artwork?.background, "112233")
        XCTAssertEqual(page.shelves.last?.items.first?.webAddress, "https://example.com/")
    }

    func testALogoKeepsItsSeeThroughParts() {
        let logo = "https://is1-ssl.mzstatic.com/image/thumb/x/logo.png/864x216bb.png"
        XCTAssertEqual(ArtworkStore.sized(logo), logo)
        XCTAssertEqual(ArtworkStore.sized("https://is1-ssl.mzstatic.com/image/thumb/x/cover.png/300x300bb.jpg"),
                       "https://is1-ssl.mzstatic.com/image/thumb/x/cover.png/1200x1200bb.jpg")
    }

    // MARK: Links

    func testLinksReachTheirOwnPage() {
        func to(_ address: String) -> String? { StoreClient.fetchable(address)?.absoluteString }
        let api = "https://amp-api.podcasts.apple.com"
        XCTAssertEqual(to("\(api)/v1/editorial/us/rooms/6759305407?l=en-US"), "https://podcasts.apple.com/us/room/6759305407")
        XCTAssertEqual(to("\(api)/v1/catalog/us/charts?genre=1303&types=podcasts&chart=top&l=en-US"), "\(api)/v1/catalog/us/charts?chart=top&genre=1303&types=podcasts")
        XCTAssertEqual(to("x-as3-internal:/channel/viewRoom/%7B%22title%22%3A%22Top%20Episodes%22%2C%22href%22%3A%22%2Fv1%2Fcatalog%2Fus%2Fpodcast-channels%2F6442%2Fview%2Ftop-episodes%3Fl%3Den-US%22%7D"),
                       "\(api)/v1/catalog/us/podcast-channels/6442/view/top-episodes")
        for refused in ["\(api)/v1/me/library", "\(api)/v1/catalog/us/search?term=x", "https://example.com/v1/catalog/us/charts", "x-as3-internal:/channel/viewRoom/%7B%22href%22%3A%22https%3A%2F%2Fexample.com%22%7D"] {
            XCTAssertNil(to(refused), refused)
        }
    }

    func testTheLanguageTilesLeadToTheirCollection() {
        let tile: [String: Any] = ["$kind": "Link", "id": "Link#1", "title": "Podcasts in Spanish", "artwork": art,
                                   "segue": ["$kind": "FlowAction", "pageUrl": "https://podcasts.apple.com/us/new",
                                             "destination": ["$kind": "MultiplexPageIntent", "pageId": "6759305407", "storefront": "us"]]]
        let item = StoreClient.parse(["shelves": [shelf("", "searchLanding", items: [tile])]]).shelves.first?.items.first
        XCTAssertEqual(item?.destination, "https://podcasts.apple.com/us/multiplex/6759305407")
    }

    // MARK: The reading table

    func testThePublishedTableIsValidAndSaysWhatTheAppAlreadyDoes() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Rules/store-rules.json")
        let rules = try XCTUnwrap(StoreRules.validated(Data(contentsOf: file)))
        XCTAssertGreaterThanOrEqual(rules.version, StoreRules.builtIn.version)
        if rules.version == StoreRules.builtIn.version { XCTAssertEqual(rules, .builtIn) }
    }

    func testANewTableTeachesANewSection() throws {
        let rules = try XCTUnwrap(StoreRules.validated(Data(#"{"version":2,"shelves":{"somethingNew":"largeLockup"},"items":{"NewLockup":"LegacyLockup"},"openers":["id=\"page-data\">"]}"#.utf8)))
        var item = show(1)
        item["$kind"] = "NewLockup"
        let page = StoreClient.parse(["shelves": [shelf("X", "somethingNew", items: [item])]], rules: rules)
        XCTAssertEqual(page.shelves.first?.kind, .largeLockup)
        XCTAssertEqual(page.shelves.first?.items.first?.kind, .show)
        XCTAssertEqual(page.reading?.unknown, [])
        XCTAssertNotNil(StoreClient.extractJSON(from: Data(#"<script id="page-data">{}</script>"#.utf8), rules: rules))
        XCTAssertNotNil(StoreClient.extractJSON(from: Data(#"<script id="serialized-server-data">{}</script>"#.utf8), rules: rules))
    }

    func testABadTableIsIgnoredWhole() {
        let opener = #""openers":["id=\"x-data\">"]"#
        for bad in [#"{"version":2}"#, "not json",
                    #"{"version":0,"shelves":{},"items":{},"# + opener + "}",
                    #"{"version":2,"shelves":{"a":"webView"},"items":{},"# + opener + "}",
                    #"{"version":2,"shelves":{"a b<script>":"brick"},"items":{},"# + opener + "}",
                    #"{"version":2,"shelves":{},"items":{"X":"Anything"},"# + opener + "}",
                    #"{"version":2,"shelves":{},"items":{},"openers":["<"]}"#] {
            XCTAssertNil(StoreRules.validated(Data(bad.utf8)), bad)
        }
    }

    // MARK: Noticing changes, and what is refreshed

    func testTheLogSpeaksOnlyWhenSomethingChanges() {
        let now = Date.now
        var page = StorePage(title: nil, shelves: [StoreShelf(id: "a", kind: .largeLockup, title: nil, subtitle: nil, rowsPerColumn: 1, items: [], seeAll: nil)], fetchedAt: now)
        page.reading = StoreReading(items: 3)
        let (first, quiet) = StoreWatch.next(nil, name: "us/new", .read(page), now: now)
        XCTAssertEqual(quiet, [])
        page.reading?.unknown = ["section “x”"]
        let (second, new) = StoreWatch.next(first, name: "us/new", .read(page), now: now)
        XCTAssertEqual(new.count, 1)
        XCTAssertEqual(StoreWatch.next(second, name: "us/new", .read(page), now: now).1, [])
        let (third, lost) = StoreWatch.next(second, name: "us/new", .kept(problem: "its layout changed"), now: now)
        XCTAssertEqual(lost.count, 1)
        XCTAssertEqual(third.goodAt, second.goodAt)
        XCTAssertEqual(StoreWatch.next(third, name: "us/new", .kept(problem: "its layout changed"), now: now).1, [])
        XCTAssertEqual(StoreWatch.next(third, name: "us/new", .read(page), now: now).1.count, 1)
    }

    func testLatelyOpenedCategoriesAreRefreshedOthersAreNot() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "Pass96Visits"))
        defaults.removePersistentDomain(forName: "Pass96Visits")
        let now = Date.now
        func url(_ path: String) -> URL { URL(string: "https://podcasts.apple.com/us/\(path)")! }
        StoreVisits.note(url("genre/1"), defaults: defaults, now: now.addingTimeInterval(-15 * 86_400))
        for n in 2...12 { StoreVisits.note(url("genre/\(n)"), defaults: defaults, now: now.addingTimeInterval(Double(n) - 100)) }
        StoreVisits.note(url("podcast/x/id5"), defaults: defaults, now: now)
        let due = StoreVisits.due(defaults: defaults, now: now) { $0 == url("genre/12") ? now : nil }
        XCTAssertEqual(due, [11, 10, 9, 8].map { url("genre/\($0)") })
    }

    // MARK: Against Apple itself, on request

    /// Asked for with `store-live` in `build/lab-tests.txt` (needs the network): Apple's live pages read both ways. The
    /// catalogue must have at least half of each page's items.
    func testBothSourcesAgreeOnApplesLivePages() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let asked = (try? String(contentsOf: root.appending(path: "build/lab-tests.txt"), encoding: .utf8)) ?? ""
        guard asked.contains("store-live") else { throw XCTSkip("Live check not asked for (build/lab-tests.txt)") }
        for path in ["new", "search", "home", "charts", "charts/1303", "genre/1303", "genre/1324", "grouping/199603", "multiplex/6759305407", "channel/x/id6769050772"] {
            let url = try XCTUnwrap(URL(string: "https://podcasts.apple.com/us/\(path)"))
            StoreClient.forget(url, onDisk: true)
            StoreClient.catalogue = { _ in nil }
            let web = try await StoreClient.load(url, force: true)
            let made = await StoreCatalog.page(for: url, get: { await AppleCatalog.get($0) })
            let second = try XCTUnwrap(made, "\(path): nothing from the catalogue")
            func name(_ item: StoreItem) -> String { item.title.isEmpty ? item.showTitle ?? item.adamID ?? "" : item.title }
            let theirs = Set(second.shelves.flatMap(\.items).flatMap { [name($0), $0.adamID ?? "-", $0.showTitle ?? "-"] })
            let items = web.shelves.flatMap(\.items).filter { ![.paragraph, .label, .categoryHeader].contains($0.kind) }
            let found = items.filter { theirs.contains(name($0)) || theirs.contains($0.adamID ?? "") }.count
            print("STORE-LIVE \(path): web \(web.shelves.count) sections, catalogue \(second.shelves.count); \(found) of \(items.count) items in both; unknown \(web.reading?.unknown ?? []), dropped \(web.reading?.dropped ?? 0)")
            print("STORE-LIVE   only on the web: \(web.shelves.compactMap(\.title).filter { title in !second.shelves.contains { $0.title == title } })")
            // The catalogue has no signed-out Home, and lists a channel's shows once: those pages are a stand-in, not a copy.
            if path == "home" || path.hasPrefix("channel") { XCTAssertGreaterThan(theirs.count, 10, path) }
            else { XCTAssertGreaterThanOrEqual(found * 2, items.count, path) }
            XCTAssertEqual(web.reading?.unknown, [], path)
            StoreClient.forget(url, onDisk: true)
        }
    }
}
