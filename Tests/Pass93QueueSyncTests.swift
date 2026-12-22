import XCTest
import SwiftData
@testable import PodSkipper

/// Pass 93, D1: Up Next on two devices through one store.
@MainActor
final class Pass93QueueSyncTests: XCTestCase {
    private let store = CloudRecordsTests.FakeStore()
    private var suites: [String] = []
    private var clock: TimeInterval = 2_000_000_000

    @MainActor private struct Device { let container: ModelContainer; let defaults: UserDefaults; var context: ModelContext { container.mainContext } }

    override func tearDown() {
        for suite in suites { UserDefaults().removePersistentDomain(forName: suite) }
        super.tearDown()
    }

    private func device(_ guids: [String], queue: [String] = []) throws -> Device {
        let suite = "Pass93Queue." + UUID().uuidString
        suites.append(suite)
        let made = Device(container: try ModelContainer(for: LibraryStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true)),
                          defaults: UserDefaults(suiteName: suite)!)
        add(guids, to: made)
        set(queue, on: made)
        return made
    }

    private func add(_ guids: [String], to device: Device) {
        for guid in guids {
            device.context.insert(Episode(guid: guid, title: guid, episodeDescription: "", audioURL: "https://example.invalid/\(guid).mp3",
                                          publishedAt: .now, duration: 60))
        }
        XCTAssertTrue(device.context.saveOrReport())
    }

    private func set(_ queue: [String], on device: Device) {
        for episode in (try? device.context.fetch(FetchDescriptor<Episode>())) ?? [] {
            episode.isInQueue = queue.contains(episode.guid)
            episode.queueOrder = queue.firstIndex(of: episode.guid) ?? 0
        }
        XCTAssertTrue(device.context.saveOrReport())
    }

    private func queue(_ device: Device) -> [String] {
        ((try? device.context.fetch(FetchDescriptor<Episode>(predicate: #Predicate { $0.isInQueue }, sortBy: [SortDescriptor(\.queueOrder)]))) ?? []).map(\.guid)
    }

    @discardableResult private func sync(_ device: Device) -> CloudRecords.Outcome {
        clock += 60
        var outcome = CloudRecords.Outcome()
        QueueSync.sync(device.context, store: store, defaults: device.defaults, now: Date(timeIntervalSince1970: clock), outcome: &outcome)
        return outcome
    }

    func testTheFirstSyncBringsBothListsTogether() throws {
        let phone = try device(["a", "b", "c"], queue: ["a", "b"]), pad = try device(["a", "b", "c"], queue: ["c", "b"])
        sync(phone); sync(pad); sync(phone)
        XCTAssertEqual(Set(queue(phone)), ["a", "b", "c"])
        XCTAssertEqual(queue(phone), queue(pad))
    }

    func testChangesOnEitherSideTravelAndThenItIsQuiet() throws {
        let phone = try device(["a", "b", "c", "d"], queue: ["a", "b", "c"]), pad = try device(["a", "b", "c", "d"])
        sync(phone); sync(pad)
        XCTAssertEqual(queue(pad), ["a", "b", "c"])
        set(["c", "b"], on: pad)      // Played "a", moved "c" up.
        sync(pad); sync(phone)
        XCTAssertEqual(queue(phone), ["c", "b"])
        let before = store.values
        for _ in 0..<3 { XCTAssertEqual(sync(phone).applied, [:]); XCTAssertEqual(sync(pad).sent, [:]) }
        XCTAssertEqual(store.values, before, "nothing changed, so nothing is written")
    }

    func testBothChangedSinceTheLastSyncKeepsBothChanges() throws {
        let phone = try device(["a", "b", "c", "d", "e"], queue: ["a", "b", "c"]), pad = try device(["a", "b", "c", "d", "e"])
        sync(phone); sync(pad)
        set(["b", "c", "d"], on: phone)        // Finished "a", Play Last "d".
        set(["e", "a", "b"], on: pad)          // Play Next "e", removed "c".
        sync(phone); sync(pad); sync(phone)
        XCTAssertEqual(queue(pad), ["e", "b", "d"])
        XCTAssertEqual(queue(phone), queue(pad))
    }

    func testAnEpisodeNotHereYetJoinsLaterAndIsNotLost() throws {
        let phone = try device(["a", "b", "c"], queue: ["a", "b", "c"]), pad = try device(["a", "c"])
        sync(phone); sync(pad)
        XCTAssertEqual(queue(pad), ["a", "c"])
        set(["c", "a"], on: pad)
        sync(pad); sync(phone)
        XCTAssertEqual(Set(queue(phone)), ["a", "b", "c"], "the iPad never had b, so it didn't remove it")
        add(["b"], to: pad)
        sync(pad)
        XCTAssertEqual(queue(pad), queue(phone))
    }

    func testALibraryBeingRebuiltEmptiesNothingElsewhere() throws {
        let phone = try device(["a", "b"], queue: ["a", "b"]), pad = try device(["a", "b"])
        sync(phone); sync(pad)
        for episode in try pad.context.fetch(FetchDescriptor<Episode>()) { pad.context.delete(episode) }
        XCTAssertTrue(pad.context.saveOrReport())
        sync(pad); sync(phone)
        XCTAssertEqual(queue(phone), ["a", "b"])
        add(["a", "b"], to: pad); sync(pad)
        XCTAssertEqual(queue(pad), ["a", "b"])
    }

    func testARecordThatCannotBeReadIsLeftAlone() throws {
        let phone = try device(["a"], queue: ["a"])
        let theirs = Data("from a newer version".utf8)
        store.setData(theirs, forKey: CloudRecords.Kind.upNext.key)
        XCTAssertEqual(sync(phone).unreadKinds, [.upNext])
        XCTAssertEqual(store.values[CloudRecords.Kind.upNext.key], theirs)
        XCTAssertEqual(queue(phone), ["a"])
    }

    func testAClockThatIsBehindStillGetsThrough() throws {
        let phone = try device(["a", "b"], queue: ["a"]), pad = try device(["a", "b"])
        sync(phone); clock -= 3_600
        sync(pad)
        set(["a", "b"], on: pad)
        sync(pad); sync(phone)
        XCTAssertEqual(queue(phone), ["a", "b"])
    }
}
