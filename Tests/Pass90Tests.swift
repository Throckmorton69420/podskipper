import CoreML
import CryptoKit
import XCTest
@testable import PodSkipper

/// Pass 90: the larger reader (T400 on the Neural Engine) beside S3b — the pair's blend, the encoder's output
/// conversion, which readers count as ready, and the archive check that guards what gets unpacked.
final class Pass90NeuralReaderTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("pass90-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func modernConfig(bias: Double?) throws -> SentenceTagger.Config {
        let json = #"{"vocab_size":1,"hidden":1,"layers":1,"heads":1,"intermediate":1,"max_pos":1,"emb_size":1,"ln_eps":1e-5,"nfeat":22,"mid":1,"sent_cap":96,"maxlen":2048,"cls_id":0,"sep_id":0,"unk_id":0}"#
        var config = try JSONDecoder().decode(SentenceTagger.Config.self, from: Data(json.utf8))
        config.arch = "modernbert"
        config.show_bias = bias
        return config
    }

    /// Two ModernBERT readers: mean log-probability, renormalised, then log p(show) + b — the lab's `_avg` + `softmax_b`.
    func testPairBlendsGeometricallyAtTheOperatingPoint() throws {
        let a: [[Double]] = [[0.7, 0.2, 0.04, 0.03, 0.02, 0.01]]
        let b: [[Double]] = [[0.4, 0.5, 0.04, 0.03, 0.02, 0.01]]
        let config = try modernConfig(bias: 0.25)
        let got = SentenceTagger.combine([a, b], modern: [true, true], configs: [config, config], showBias: 0.25)[0]
        var z = (0..<6).map { (log(a[0][$0]) + log(b[0][$0])) / 2 }
        z[0] += 0.25
        let total = z.map { exp($0) }.reduce(0, +)
        for k in 0..<6 { XCTAssertEqual(got[k], exp(z[k]) / total, accuracy: 1e-12) }
        XCTAssertEqual(got.reduce(0, +), 1, accuracy: 1e-12)
    }

    /// One reader alone is not re-blended: only the operating point moves it.
    func testSingleModernReaderOnlyTakesTheOperatingPoint() throws {
        let a: [[Double]] = [[0.5, 0.3, 0.1, 0.05, 0.03, 0.02]]
        let config = try modernConfig(bias: nil)
        XCTAssertEqual(SentenceTagger.combine([a], modern: [true], configs: [config], showBias: 0), a)
        let moved = SentenceTagger.combine([a], modern: [true], configs: [config], showBias: 0.25)[0]
        XCTAssertEqual(moved[0] / moved[1], (0.5 / 0.3) * exp(0.25), accuracy: 1e-9)
    }

    func testRowsConvertHalfAndSingleAndRejectNonFinite() throws {
        let half = try MLMultiArray(shape: [1, 3, 2], dataType: .float16)
        let single = try MLMultiArray(shape: [1, 3, 2], dataType: .float32)
        for i in 0..<6 {
            half[i] = NSNumber(value: Float(i) * 0.5)
            single[i] = NSNumber(value: Float(i) * 0.25)
        }
        XCTAssertEqual(NeuralReaderEncoder.rows(half, count: 2, hidden: 2), [0, 0.5, 1, 1.5])
        XCTAssertEqual(NeuralReaderEncoder.rows(single, count: 3, hidden: 2), [0, 0.25, 0.5, 0.75, 1, 1.25])
        XCTAssertNil(NeuralReaderEncoder.rows(single, count: 4, hidden: 2), "more rows than the window")
        XCTAssertNil(NeuralReaderEncoder.rows(single, count: 2, hidden: 3), "wrong width")
        half[3] = NSNumber(value: Float.infinity)
        XCTAssertNil(NeuralReaderEncoder.rows(half, count: 2, hidden: 2), "an overflowed row drops the reader")
        XCTAssertNotNil(NeuralReaderEncoder.rows(half, count: 1, hidden: 2), "only the rows read count")
    }

    /// Only readers with weights, a compiled model and the foreground's ready marker join the ensemble.
    func testOnlyPreparedReadersAreReady() throws {
        let fm = FileManager.default
        for name in ["ReaderA", "ReaderB"] {
            fm.createFile(atPath: NeuralReaderStore.weightsURL(name, in: folder).path, contents: Data([1]))
            try fm.createDirectory(at: NeuralReaderStore.modelURL(name, in: folder), withIntermediateDirectories: true)
        }
        fm.createFile(atPath: NeuralReaderStore.readyMarker("ReaderB", in: folder).path, contents: Data("Neural Engine".utf8))
        XCTAssertEqual(NeuralReaderStore.readyURLs(in: folder).map(\.lastPathComponent), ["ReaderB.bin"])
        XCTAssertTrue(NeuralReaderStore.isInstalled("ReaderA", in: folder))
        XCTAssertFalse(NeuralReaderStore.isReady("ReaderA", in: folder))
        NeuralReaderStore.remove("ReaderB", in: folder)
        XCTAssertFalse(NeuralReaderStore.isInstalled("ReaderB", in: folder))
        XCTAssertEqual(NeuralReaderStore.readyURLs(in: folder), [])
    }

    func testCopyHashingMatchesCryptoKit() throws {
        let data = Data((0..<5_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let source = folder.appendingPathComponent("in.aar"), copy = folder.appendingPathComponent("out.aar")
        try data.write(to: source)
        let (hex, size) = try NeuralReaderInstaller.copyHashing(source, to: copy)
        XCTAssertEqual(hex, SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
        XCTAssertEqual(size, Int64(data.count))
        XCTAssertEqual(try Data(contentsOf: copy), data)
    }

    /// A file that isn't a pinned reader archive is refused before anything is unpacked, and leaves nothing behind.
    func testUnknownArchiveIsRefusedAndLeavesNothing() throws {
        let source = folder.appendingPathComponent("ReaderT400.aar")
        try Data("not a reader".utf8).write(to: source)
        let readers = folder.appendingPathComponent("Readers", isDirectory: true)
        XCTAssertThrowsError(try NeuralReaderInstaller.install(archive: source, into: readers)) { error in
            XCTAssertEqual(NeuralReaderInstaller.message(for: error), NeuralReaderInstaller.Failure.unknownFile.errorDescription)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: readers.path), [])
    }

    func testKnownPackagesArePinned() {
        for package in NeuralReaderPackage.known {
            XCTAssertEqual(package.archiveSHA256.count, 64)
            XCTAssertGreaterThan(package.bytes, 100_000_000)
            XCTAssertEqual(NeuralReaderPackage.matching(sha256: package.archiveSHA256, bytes: package.bytes), package)
            XCTAssertNil(NeuralReaderPackage.matching(sha256: package.archiveSHA256, bytes: package.bytes - 1))
        }
    }

    /// Mac only, asked for (`neural` in `build/lab-tests.txt`): the real archive (SSD p90/readers) passes the pin,
    /// unpacks, loads (the simulator has no Neural Engine, so the CPU) and reads a window.
    func testTheRealArchiveInstallsAndPrepares() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let asked = (try? String(contentsOf: root.appending(path: "build/lab-tests.txt"), encoding: .utf8)) ?? ""
        guard asked.contains("neural") else { throw XCTSkip("Lab check not asked for (build/lab-tests.txt)") }
        let archive = URL(fileURLWithPath: "/Volumes/Samsung PSSD T9 Media/PodSkipper/p90/readers/ReaderT400.aar")
        guard FileManager.default.fileExists(atPath: archive.path) else { throw XCTSkip("No archive at \(archive.path)") }
        let readers = folder.appendingPathComponent("Readers", isDirectory: true)
        let started = Date()
        XCTAssertEqual(try NeuralReaderInstaller.install(archive: archive, into: readers), "ReaderT400")
        print("installed in \(Date().timeIntervalSince(started)) s")
        XCTAssertTrue(NeuralReaderStore.isInstalled("ReaderT400", in: readers))
        XCTAssertEqual(NeuralReaderStore.readyURLs(in: readers), [], "not ready before the foreground load")
        XCTAssertTrue(NeuralReaderStore.prepare("ReaderT400", in: readers))
        XCTAssertEqual(NeuralReaderStore.readyURLs(in: readers).map(\.lastPathComponent), ["ReaderT400.bin"])
        let label = try String(contentsOf: readers.appending(path: "ReaderT400.ready"), encoding: .utf8)
        XCTAssertEqual(label, NeuralReaderEncoder.hasNeuralEngine ? "Neural Engine" : "CPU", "says where it really runs")
        #if targetEnvironment(simulator)
        XCTAssertEqual(label, "CPU", "the simulator has no Neural Engine")
        #endif
        let names = try FileManager.default.contentsOfDirectory(atPath: readers.path).sorted()
        XCTAssertEqual(names, ["ReaderT400.bin", "ReaderT400.mlmodelc", "ReaderT400.ready"], "no staging left")
    }
}
