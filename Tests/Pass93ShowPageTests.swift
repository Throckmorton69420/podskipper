import SwiftData
import XCTest
@testable import PodSkipper

/// Pass 93, B5d: a show's page read its episodes one at a time on the main thread (his longest shows have over a thousand).
@MainActor
final class Pass93ShowPageTests: XCTestCase {
    private var folder: URL!
    private let count = 1_400

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "pass93-show-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let context = ModelContext(try open())
        let show = Podcast(feedURL: "https://example.com/long", title: "Long"), other = Podcast(feedURL: "https://example.com/other", title: "Other")
        context.insert(show); context.insert(other)
        for i in 0..<count {
            let e = Episode(guid: "long-\(i)", title: "Episode \(i)", episodeDescription: String(repeating: "Words about this episode. ", count: 40), audioURL: "https://example.com/\(i).mp3", publishedAt: Date(timeIntervalSince1970: Double((i * 7919) % count) * 86_400), duration: 60)
            e.seasonNumber = i % 5; e.people = i % 10 == 0 ? "Guest \(i % 30)" : ""
            context.insert(e); e.podcast = show
        }
        let stray = Episode(guid: "stray", title: "Stray", episodeDescription: "", audioURL: "https://example.com/s.mp3", publishedAt: .now, duration: 60)
        stray.seasonNumber = 9; stray.people = "Nobody"
        context.insert(stray); stray.podcast = other
        try context.save()
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder); super.tearDown() }

    private func open() throws -> ModelContainer {
        try ModelContainer(for: LibraryStore.schema, configurations: ModelConfiguration(url: folder.appending(path: "library.store"), cloudKitDatabase: .none))
    }
    private func show(_ context: ModelContext) throws -> Podcast {
        try XCTUnwrap(context.fetch(FetchDescriptor<Podcast>(predicate: #Predicate { $0.feedURL == "https://example.com/long" })).first)
    }

    func testOneQueryReadsALongShowFasterThanItsEpisodesOneByOne() async throws {
        let clock = ContinuousClock()
        let firstLibrary = try open(), first = firstLibrary.mainContext
        let a = try show(first)
        let before = clock.measure { _ = a.sortedEpisodes.filter { !$0.isArchived }.map(\.seasonNumber) }
        let secondLibrary = try open(), second = secondLibrary.mainContext
        let b = try show(second)
        var list: [Episode] = []
        let after = clock.measure { list = ShowEpisodes.all(of: b, in: second).filter { !$0.isArchived } }
        print("SHOW-PAGE \(count) episodes on the main thread: one by one \(before), one query \(after)")
        XCTAssertEqual(list.map(\.guid), a.sortedEpisodes.map(\.guid))
        XCTAssertLessThan(after, before)
        withExtendedLifetime((firstLibrary, secondLibrary)) {}
    }

    func testSeasonsAndPeopleComeFromThisShowOnly() async throws {
        let container = try open()
        let found = await ShowEpisodes.summary(of: try show(container.mainContext).persistentModelID, in: container)
        XCTAssertEqual(found.seasons, [1, 2, 3, 4])
        XCTAssertEqual(Set(found.people), ["Guest 0", "Guest 10", "Guest 20"])
    }

    func testUnsavedChangesAreInTheList() throws {
        let library = try open(), context = library.mainContext
        let s = try show(context)
        s.newestFirst = false
        let e = Episode(guid: "new", title: "New", episodeDescription: "", audioURL: "https://example.com/n.mp3", publishedAt: .now, duration: 60)
        context.insert(e); e.podcast = s
        XCTAssertEqual(ShowEpisodes.all(of: s, in: context).last?.guid, "new")
        XCTAssertEqual(ShowEpisodes.all(of: s, in: context).count, count + 1)
        withExtendedLifetime(library) {}
    }
}
