import XCTest
@testable import PodSkipper

/// Apple's Search page has tiles whose page is only on the web ("Replay '26"). Their link was dropped and the tile did nothing.
final class Pass93StoreLinkTests: XCTestCase {
    private func tile(_ segue: [String: Any]) throws -> StoreItem {
        let art: [String: Any] = ["template": "https://is1-ssl.mzstatic.com/a/{w}x{h}{c}.{f}", "width": 100, "height": 50]
        let page: [String: Any] = ["shelves": [["id": "1", "contentType": "searchLanding", "items": [
            ["$kind": "Link", "id": "t", "title": "Replay '26", "artwork": art, "segue": segue]]]]]
        return try XCTUnwrap(StoreClient.parse(page).shelves.first?.items.first)
    }

    func testABrowserPageIsKept() throws {
        let item = try tile(["$kind": "LegacyExternalUrlAction", "url": "https://podcasts.apple.com/replay"])
        XCTAssertNil(StoreLink.to(item))
        XCTAssertEqual(StoreClient.webPage(item.webAddress)?.absoluteString, "https://podcasts.apple.com/replay")
    }

    func testOnlyApplesOwnSecurePagesAreOpened() throws {
        for address in ["http://podcasts.apple.com/replay", "https://example.com/replay", "https://notapple.com", "tel:123"] {
            let item = try tile(["$kind": "LegacyExternalUrlAction", "url": address])
            XCTAssertNil(item.webAddress, address)
        }
    }

    func testAPageTheAppCanReadStaysInTheApp() throws {
        let item = try tile(["$kind": "FlowAction", "pageUrl": "https://podcasts.apple.com/us/genre/1"])
        XCTAssertNil(item.webAddress)
        XCTAssertNotNil(StoreLink.to(item))
    }
}
