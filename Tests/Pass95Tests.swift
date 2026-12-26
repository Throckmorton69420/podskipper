import XCTest
@testable import PodSkipper

/// Pass 95: the second added reader (round 1's stu1) beside T400: only with its partner, one large encoder at a time.
final class Pass95SecondReaderTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("p95-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func place(_ name: String, ready: Bool = true) throws {
        let fm = FileManager.default
        fm.createFile(atPath: NeuralReaderStore.weightsURL(name, in: folder).path, contents: Data([1]))
        try fm.createDirectory(at: NeuralReaderStore.modelURL(name, in: folder), withIntermediateDirectories: true)
        if ready { fm.createFile(atPath: NeuralReaderStore.readyMarker(name, in: folder).path, contents: Data("Neural Engine".utf8)) }
    }

    private var readyNames: [String] { NeuralReaderStore.readyURLs(in: folder).map(\.lastPathComponent) }

    /// With S3b alone the second reader failed its gate, so it reads only while T400 does.
    func testTheSecondReaderReadsOnlyBesideItsPartner() throws {
        try place("ReaderT400B")
        XCTAssertEqual(readyNames, [], "no partner here")
        try place("ReaderT400", ready: false)
        XCTAssertEqual(readyNames, [], "the partner isn't ready yet")
        try place("ReaderT400")
        XCTAssertEqual(readyNames, ["ReaderT400.bin", "ReaderT400B.bin"], "T400 first: its file sets the operating point")
        NeuralReaderStore.remove("ReaderT400B", in: folder)
        XCTAssertEqual(readyNames, ["ReaderT400.bin"], "the first reads without the second")
    }

    /// CPU readers run side by side; Neural Engine readers share one lane.
    func testNeuralEngineReadersTakeTurns() {
        XCTAssertEqual(SentenceTagger.lanes(neural: [false]), [[0]])
        XCTAssertEqual(SentenceTagger.lanes(neural: [false, true]), [[0], [1]])
        XCTAssertEqual(SentenceTagger.lanes(neural: [false, true, true]), [[0], [1, 2]])
        XCTAssertEqual(SentenceTagger.lanes(neural: [true, false, true, false]), [[1], [3], [0, 2]])
        XCTAssertEqual(SentenceTagger.lanes(neural: []), [])
    }

    func testEveryPartnerIsAKnownReaderListedFirst() throws {
        let names = NeuralReaderPackage.known.map(\.name)
        XCTAssertEqual(Set(names).count, names.count)
        for (name, partner) in NeuralReaderStore.partners {
            let at = try XCTUnwrap(names.firstIndex(of: name)), first = try XCTUnwrap(names.firstIndex(of: partner))
            XCTAssertLessThan(first, at)
            XCTAssertEqual(NeuralReaderPackage.known[at].needs?.name, partner)
            XCTAssertNil(NeuralReaderPackage.known[first].needs)
        }
    }

    @MainActor
    func testInstalledStateIsPerReader() throws {
        let first = try XCTUnwrap(NeuralReaderPackage.known.first { $0.name == "ReaderT400" })
        let second = try XCTUnwrap(NeuralReaderPackage.known.first { $0.name == "ReaderT400B" })
        XCTAssertEqual(NeuralReaderInstaller.installedState(first, in: folder), .absent)
        try place("ReaderT400")
        try place("ReaderT400B", ready: false)
        XCTAssertEqual(NeuralReaderInstaller.installedState(first, in: folder), .ready(units: "Neural Engine"))
        XCTAssertEqual(NeuralReaderInstaller.installedState(second, in: folder), .preparing)
    }

    /// Mac only, asked for (`neural` in `build/lab-tests.txt`): the real second archive is refused before the first is
    /// here, then unpacks, gets ready, and the two read a passage as their mean log-probability.
    func testTheRealSecondArchive() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let asked = (try? String(contentsOf: root.appending(path: "build/lab-tests.txt"), encoding: .utf8)) ?? ""
        guard asked.contains("neural") else { throw XCTSkip("Lab check not asked for (build/lab-tests.txt)") }
        let ssd = "/Volumes/Samsung PSSD T9 Media/PodSkipper"
        let first = URL(fileURLWithPath: "\(ssd)/p90/readers/ReaderT400.aar"), second = URL(fileURLWithPath: "\(ssd)/p91/readers/ReaderT400B.aar")
        guard [first, second].allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else { throw XCTSkip("No archives on the SSD") }
        XCTAssertThrowsError(try NeuralReaderInstaller.install(archive: second, into: folder)) { error in
            XCTAssertEqual(NeuralReaderInstaller.message(for: error), "This reader works alongside the first one. Add ReaderT400.aar first.")
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [], "nothing left behind")
        XCTAssertEqual(try NeuralReaderInstaller.install(archive: first, into: folder), "ReaderT400")
        XCTAssertEqual(try NeuralReaderInstaller.install(archive: second, into: folder), "ReaderT400B")
        XCTAssertTrue(NeuralReaderStore.prepare("ReaderT400", in: folder))
        XCTAssertTrue(NeuralReaderStore.prepare("ReaderT400B", in: folder))
        XCTAssertEqual(readyNames, ["ReaderT400.bin", "ReaderT400B.bin"])
        let urls = NeuralReaderStore.readyURLs(in: folder), kept = SentenceTagger.addedURLs
        let learned = LearnedReaderHeads.current   // a head this simulator learned would read in place of the built-in reader's
        SentenceTagger.addedURLs = urls
        LearnedReaderHeads.current = nil
        ReaderCache.shared.releaseNow()
        defer { SentenceTagger.addedURLs = kept; LearnedReaderHeads.current = learned; ReaderCache.shared.releaseNow() }
        let lines = ["So we moved to Portland that winter.", "This episode is brought to you by Squarespace.",
                     "Go to squarespace dot com slash show for ten percent off your first purchase.", "Anyway, the house had no heating."]
        let sentences = lines.enumerated().map { Sentence(text: $1, start: Double($0) * 4, end: Double($0) * 4 + 4) }
        let readers = SentenceTagger.ensemble
        XCTAssertEqual(readers.filter { $0.neural != nil }.count, 2)
        XCTAssertEqual(SentenceTagger.operatingPoint(for: readers), 0.25)
        let blended = try XCTUnwrap(SentenceTagger.probabilities(sentences))
        let alone = try readers.map { try XCTUnwrap($0.readings(sentences, head: nil)) }
        let expected = SentenceTagger.combine(alone, modern: readers.map(\.isModern), configs: readers.map(\.config), showBias: 0.25)
        for (got, want) in zip(blended, expected) { for (g, w) in zip(got, want) { XCTAssertEqual(g, w, accuracy: 1e-6) } }
        XCTAssertGreaterThan(blended[2][1] + blended[2][3], 0.5, "the sponsor's line")
        XCTAssertLessThan(blended[0][1] + blended[0][3], 0.5, "the story")
    }
}
