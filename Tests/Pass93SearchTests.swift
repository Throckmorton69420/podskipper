import XCTest
import SwiftData
@testable import PodSkipper

/// Pass 93: Search compares titles and guests off the main thread and shows what it did before.
@MainActor
final class Pass93SearchTests: XCTestCase {
    private func library() throws -> ModelContainer {
        let container = try ModelContainer(for: LibraryStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        func add(_ guid: String, _ title: String, day: Double, people: String = "", archived: Bool = false) {
            let e = Episode(guid: guid, title: title, episodeDescription: "", audioURL: "https://example.invalid/\(guid).mp3",
                            publishedAt: Date(timeIntervalSince1970: day * 86_400), duration: 60)
            e.people = people; e.isArchived = archived
            container.mainContext.insert(e)
        }
        add("old", "A Quiet Café", day: 1)
        add("new", "The quiet cafe returns", day: 3, people: "Sam Quiet Cafe")
        add("gone", "Quiet cafe, archived", day: 4, archived: true)
        add("guest", "Something else", day: 2, people: "Quiet Cafe")
        add("other", "Loud", day: 5)
        try container.mainContext.save()
        return container
    }

    func testFindsTitlesThenGuestsNewestFirst() async throws {
        let container = try library()
        let found = await LibrarySearch.episodes("quiet cafe", container: container)
        XCTAssertEqual(LibrarySearch.read(found.titled, in: container.mainContext).map(\.guid), ["new", "old"])
        // One that already shows by its title isn't listed again under the name.
        XCTAssertEqual(LibrarySearch.read(found.naming, in: container.mainContext).map(\.guid), ["guest"])
    }

    func testAnEpisodeDeletedMeanwhileIsLeftOut() async throws {
        let container = try library()
        let found = await LibrarySearch.episodes("quiet cafe", container: container)
        let context = container.mainContext
        let old = try XCTUnwrap(try context.fetch(FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == "old" })).first)
        context.delete(old)
        try context.save()
        XCTAssertEqual(LibrarySearch.read(found.titled, in: context).map(\.guid), ["new"])
    }
}
