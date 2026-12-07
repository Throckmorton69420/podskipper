import XCTest
@testable import PodSkipper

/// Pass 82 (his 5 Dec requests): the external drive found from any folder
/// above its models, a row's Import finding its model inside whatever folder
/// is picked, and Core AI imports that bring only the compiled copy.
@MainActor
final class Pass82Tests: XCTestCase {

    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "pass82-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func sparse(_ url: URL, bytes: Int64) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(bytes))
        try handle.close()
    }

    /// As `Scripts/ssd_models.py` leaves a build compiled for h17p: both graphs,
    /// a tokenizer, and (Gemma 4) word tables.
    private func compiledBundle(at bundle: URL, chip: String = "h17p", tables: Bool = false) throws {
        try write(#"{"assets":{"main":"m.aimodel"},"name":"m"}"#, to: bundle.appending(path: "metadata.portable.json"))
        try write(#"{"assets":{"main":"m.\#(chip).aimodelc"},"name":"m"}"#, to: bundle.appending(path: "metadata.json"))
        try write(String(repeating: "w", count: 40_000), to: bundle.appending(path: "m.aimodel/main.mlirb"))
        try write("hash", to: bundle.appending(path: "m.aimodel/main.hash"))
        try write(#"{"sourceHash":"AB"}"#, to: bundle.appending(path: "m.\(chip).aimodelc/metadata.json"))
        try write(String(repeating: "c", count: 30_000), to: bundle.appending(path: "m.\(chip).aimodelc/main-\(chip).mlirb"))
        try write(String(repeating: "x", count: 9_000), to: bundle.appending(path: "m.h18p.aimodelc/main-h18p.mlirb"))
        try write(#"{"model":"t"}"#, to: bundle.appending(path: "tokenizer/tokenizer.json"))
        if tables {
            for file in CoreAIModelLibrary.gemmaTableFiles {
                try write(String(repeating: "t", count: 5_000), to: bundle.appending(path: CoreAIModelLibrary.gemmaTablesFolder + "/" + file))
            }
        }
    }

    private let qwenPath = "mlboydaisuke/qwen3-4b-CoreAI-official/e40878f/ios"
    private var qwen: ModelImportTarget {
        ModelImportTarget(kind: .coreAI, modelID: "qwen3-4b", name: "Qwen3 4B", bundlePath: qwenPath, bundleTail: "e40878f/ios")
    }

    /// The drive as it is: Volume/PodSkipper/models/{coreai,gguf,mlx-community}, beside other folders.
    private func drive() throws -> URL {
        let volume = try temporaryFolder()
        for other in ["Adobe/Stuff", "Office", "PodSkipper/p76-s2/bench-clean", "PodSkipper/archive/old/models-not"] {
            try FileManager.default.createDirectory(at: volume.appending(path: other, directoryHint: .isDirectory), withIntermediateDirectories: true)
        }
        try compiledBundle(at: volume.appending(path: "PodSkipper/models/coreai/" + qwenPath, directoryHint: .isDirectory))
        try FileManager.default.createDirectory(at: volume.appending(path: "PodSkipper/models/gguf", directoryHint: .isDirectory),
                                                withIntermediateDirectories: true)
        return volume
    }

    // MARK: Finding the models under any folder

    func testTheModelsFolderIsFoundFromTheDrivesRootOrAnyFolderAboveIt() throws {
        let volume = try drive()
        let models = volume.appending(path: "PodSkipper/models", directoryHint: .isDirectory).standardizedFileURL.path
        for picked in [volume, volume.appending(path: "PodSkipper", directoryHint: .isDirectory),
                       volume.appending(path: "PodSkipper/models", directoryHint: .isDirectory)] {
            let layout = ModelsFolderFinder.find(under: picked)
            XCTAssertEqual(layout.models.map { $0.standardizedFileURL.path }, [models], picked.lastPathComponent)
            XCTAssertEqual(layout.coreAI.map { $0.standardizedFileURL.path }, [models + "/coreai"])
            XCTAssertEqual(layout.gguf.map { $0.standardizedFileURL.path }, [models + "/gguf"])
            XCTAssertEqual(ExternalModelInventory.coreAIItems(under: layout.coreAI[0], store: nil, architecture: "h17p").first?.id,
                           "coreai:" + qwenPath)
        }
        // The coreai folder picked by itself.
        let coreai = volume.appending(path: "PodSkipper/models/coreai", directoryHint: .isDirectory)
        XCTAssertEqual(ModelsFolderFinder.find(under: coreai).coreAI, [coreai])
        XCTAssertTrue(ModelsFolderFinder.find(under: coreai).gguf.isEmpty)
        // A folder with no models anywhere under it.
        XCTAssertTrue(ModelsFolderFinder.find(under: volume.appending(path: "Office", directoryHint: .isDirectory)).isEmpty)
        // Pass 64's rule still holds.
        XCTAssertEqual(ExternalModelLibrary.modelsFolder(volume.appending(path: "PodSkipper", directoryHint: .isDirectory))
                        .standardizedFileURL.path, models)
    }

    func testAnUppercaseModelsFolderAndAnMLXOnlyFolderAreFoundToo() throws {
        let volume = try temporaryFolder()
        let spec = try XCTUnwrap(LocalModelSpec.all.first)
        try write("{}", to: volume.appending(path: "Drive/Models/" + spec.id + "/config.json"))
        let layout = ModelsFolderFinder.find(under: volume)
        XCTAssertEqual(layout.models.map(\.lastPathComponent), ["Models"])
        XCTAssertEqual(layout.mlx.first?.appending(path: spec.id).standardizedFileURL.path,
                       volume.appending(path: "Drive/Models/" + spec.id).standardizedFileURL.path)
    }

    func testTheSearchNeverGoesDeeperThanItsLimit() throws {
        let volume = try temporaryFolder()
        try compiledBundle(at: volume.appending(path: "a/b/c/d/models/coreai/" + qwenPath, directoryHint: .isDirectory))
        XCTAssertTrue(ModelsFolderFinder.find(under: volume).isEmpty, "five levels down is past maxDepth")
        XCTAssertFalse(ModelsFolderFinder.find(under: volume.appending(path: "a/b", directoryHint: .isDirectory)).isEmpty)
    }

    // MARK: A row's Import finds its model in the picked folder

    func testARowsImportFindsItsModelInsideThePickedFolder() throws {
        let volume = try drive()
        let cpu = try XCTUnwrap(CPUReading.catalog.min { $0.bytes < $1.bytes })
        try sparse(volume.appending(path: "PodSkipper/models/gguf/" + cpu.file), bytes: cpu.bytes)
        let spec = try XCTUnwrap(LocalModelSpec.all.first)
        try write("{}", to: volume.appending(path: "PodSkipper/models/" + spec.id + "/config.json"))

        guard case .item(let core) = ChosenModel.classify(volume, for: qwen) else { return XCTFail("Core AI under the drive's root") }
        XCTAssertEqual(core.id, "coreai:" + qwenPath)
        XCTAssertEqual(core.graph, .compiled(chip: "h17p"))
        XCTAssertEqual(core.scope?.standardizedFileURL.path, volume.standardizedFileURL.path, "copied with the picked folder's permission")
        XCTAssertTrue(core.source.standardizedFileURL.path.hasSuffix("/models/coreai/" + qwenPath))

        let cpuRow = ModelImportTarget(kind: .gguf, modelID: cpu.id, name: cpu.name)
        guard case .item(let gguf) = ChosenModel.classify(volume.appending(path: "PodSkipper", directoryHint: .isDirectory), for: cpuRow)
        else { return XCTFail("the GGUF under PodSkipper") }
        XCTAssertEqual(gguf.id, cpuRow.itemID)
        XCTAssertEqual(gguf.source.lastPathComponent, cpu.file)

        let mlxRow = ModelImportTarget(kind: .mlx, modelID: spec.id, name: spec.name)
        guard case .item(let mlx) = ChosenModel.classify(volume, for: mlxRow) else { return XCTFail("the MLX folder under the root") }
        XCTAssertEqual(mlx.id, "mlx:" + spec.id)

        // A build copied somewhere else entirely, without its repo folders.
        let elsewhere = try temporaryFolder()
        try compiledBundle(at: elsewhere.appending(path: "Downloads/stuff/e40878f/ios", directoryHint: .isDirectory))
        guard case .item(let copied) = ChosenModel.classify(elsewhere, for: qwen) else { return XCTFail("a copied build") }
        XCTAssertEqual(copied.id, "coreai:" + qwenPath)

        // A folder without the model says so.
        guard case .refused(let why) = ChosenModel.classify(volume.appending(path: "Office", directoryHint: .isDirectory), for: qwen)
        else { return XCTFail("nothing there") }
        XCTAssertTrue(why.contains("isn't in Office"), why)
    }

    // MARK: Compiled-only Core AI imports

    func testACompiledImportBringsOnlyTheCompiledGraphAndWhatItNeeds() throws {
        let volume = try temporaryFolder()
        let source = volume.appending(path: "coreai/" + qwenPath, directoryHint: .isDirectory)
        try compiledBundle(at: source, tables: true)
        let item = try XCTUnwrap(ExternalModelInventory.coreAIItems(under: volume.appending(path: "coreai"), store: nil,
                                                                    architecture: "h17p").first)
        XCTAssertEqual(item.graph, .compiled(chip: "h17p"))
        let fm = FileManager.default
        let left = ["m.aimodel", CoreAICompiledCopy.portableMetadata, "m.h18p.aimodelc"]
        let leftBytes = left.reduce(Int64(0)) { $0 + ModelStorage.size(of: source.appending(path: $1)) }
        XCTAssertEqual(item.bytes, ModelStorage.size(of: source) - leftBytes, "the import's size counts only what it copies")

        let phone = try temporaryFolder().appending(path: qwenPath, directoryHint: .isDirectory)
        try ModelCopier.copy(source, to: phone, total: item.bytes, report: { _, _ in },
                             skip: { CoreAIBundleScan.leftOutOfCompiledImport($0, main: "m.h17p.aimodelc") })
        let copied = Set(try fm.contentsOfDirectory(atPath: phone.path))
        XCTAssertEqual(copied, ["metadata.json", "m.h17p.aimodelc", "tokenizer", CoreAIModelLibrary.gemmaTablesFolder])
        XCTAssertEqual(CoreAICompiledCopy.installed(in: phone), "m.h17p.aimodelc")
        XCTAssertTrue(CoreAIModelLibrary.tablesComplete(in: phone))
        XCTAssertEqual(ModelStorage.size(of: phone), item.bytes)
        // Nothing to go back to: removing the compiled copy is refused, the model stays loadable.
        XCTAssertFalse(CoreAICompiledCopy.hasPortableGraph(in: phone))
        XCTAssertThrowsError(try CoreAICompiledCopy.remove(from: phone))
        XCTAssertEqual(CoreAICompiledCopy.installed(in: phone), "m.h17p.aimodelc")
        // The drive's own bundle still holds both graphs.
        XCTAssertTrue(CoreAICompiledCopy.hasPortableGraph(in: source))
        XCTAssertTrue(fm.fileExists(atPath: source.appending(path: "m.aimodel/main.mlirb").path))
    }

    func testThePortableImportIsUnchanged() throws {
        let source = try temporaryFolder().appending(path: qwenPath, directoryHint: .isDirectory)
        try compiledBundle(at: source)
        let phone = try temporaryFolder().appending(path: "p", directoryHint: .isDirectory)
        try ModelCopier.copy(source, to: phone, total: 0, report: { _, _ in },
                             skip: CoreAIBundleScan.isCompiledCopy, finish: CoreAIBundleScan.restorePortable)
        XCTAssertEqual(CoreAICompiledCopy.mainAsset(in: phone), "m.aimodel")
        XCTAssertTrue(CoreAICompiledCopy.hasPortableGraph(in: phone))
        // The kept metadata comes across as metadata.json (one file fewer on the phone).
        XCTAssertEqual(CoreAIBundleScan.importBytes(source, graph: .portable),
                       ModelStorage.size(of: phone) + ModelStorage.size(of: source.appending(path: "metadata.json")))
    }

    func testTheDriveViewSaysWhereTheModelsWereFound() {
        var inventory = ExternalModelInventory()
        XCTAssertNil(ExternalModelLibraryView.foundLine(inventory))
        inventory.modelsFolders = ["/PodSkipper/models"]
        XCTAssertEqual(ExternalModelLibraryView.foundLine(inventory), "Models found in PodSkipper/models")
        inventory.modelsFolders = [""]
        XCTAssertEqual(ExternalModelLibraryView.foundLine(inventory), "Models found in this folder")
    }
}

/// Pass 82, detector version 69: where a break ends is the Reader's call (`tailFloor`), a paid read the Reader is sure
/// of for 15 s running keeps (`sureCore`), a plug's talk trim stops at promotion (`plugTrimReads`) and a paid read is
/// never folded into a plug (`joinKeepsReads`).
final class Pass82DetectorTests: XCTestCase {
    private func sentences(_ texts: [String], length: Double = 5.5, at: Double = 600) -> [Sentence] {
        texts.enumerated().map { Sentence(text: $1, start: at + Double($0) * 6, end: at + Double($0) * 6 + length) }
    }

    private func finding(_ kind: SegmentKind, _ first: Int, _ last: Int, in s: [Sentence], sponsor: String = "") -> SegmentFinding {
        SegmentFinding(kind: kind, start: s[first].start, end: s[last].end, sponsor: sponsor, confidence: 90,
                       startConfidence: 80, endConfidence: 80, firstSentence: first, lastSentence: last)
    }

    private let show = [0.97, 0.02, 0.01, 0, 0, 0]
    private let ad = [0.03, 0.95, 0.01, 0.01, 0, 0]
    /// A quiet ending the Reader half believes is promotion (0.4): over the 0.3 floor, under 0.5.
    private let quiet = [0.6, 0.38, 0.01, 0.01, 0, 0]

    func testTheShippedTuningIsVersion69s() {
        let t = SegmentDetector.Tuning()
        XCTAssertEqual(AdDetector.version, 69)
        XCTAssertEqual(t.tailFloor, 0.3)
        XCTAssertEqual(t.sureCore, 15)
        XCTAssertTrue(t.plugTrimReads)
        XCTAssertTrue(t.joinKeepsReads)
    }

    func testTrailingShowSentencesTheReaderHearsComeOff() {
        let s = sentences(["This episode is brought to you by Acme.", "Acme boots last for years.",
                           "Go to acme dot com slash show.", "Anyway, my dad loved his truck.", "He drove it to the lake."])
        let cut = finding(.ad, 0, 4, in: s, sponsor: "Acme")
        var log: [String] = []
        let out = SegmentDetector.readerEndsTheBreak([cut], sentences: s, tag: [ad, ad, ad, show, show], floor: 0.3, log: &log)
        XCTAssertEqual(out.first?.lastSentence, 2, log.joined(separator: "\n"))
        XCTAssertEqual(out.first?.end ?? 0, s[2].end, accuracy: 1e-9)
        // A trailing line that sells stays, whatever the Reader says of it.
        let selling = sentences(["Acme boots last for years.", "Really good boots.", "Use code BOOTS at acme dot com."])
        let kept = SegmentDetector.readerEndsTheBreak([finding(.ad, 0, 2, in: selling)], sentences: selling,
                                                     tag: [ad, ad, show], floor: 0.3, log: &log)
        XCTAssertEqual(kept.first?.lastSentence, 2)
        // Exact edges stay.
        var exact = cut; exact.repeatedAudio = true
        XCTAssertEqual(SegmentDetector.readerEndsTheBreak([exact], sentences: s, tag: [ad, ad, ad, show, show], floor: 0.3,
                                                          log: &log).first?.lastSentence, 4)
        // An outro is not trimmed here.
        XCTAssertEqual(SegmentDetector.readerEndsTheBreak([finding(.outro, 0, 4, in: s)], sentences: s,
                                                          tag: [ad, ad, ad, show, show], floor: 0.3, log: &log).first?.lastSentence, 4)
    }

    /// The reason for 0.3 over 0.5: a produced spot's quiet last line the Reader gives 0.4 stays at 0.3, goes at 0.5.
    func testAQuietEndingTheReaderHalfBelievesStaysAtThe03Floor() {
        let s = sentences(["This episode is brought to you by Acme.", "Acme boots last for years.",
                           "Acme. Built for the long way home."])
        let cut = finding(.ad, 0, 2, in: s, sponsor: "Acme")
        var log: [String] = []
        XCTAssertEqual(SegmentDetector.readerEndsTheBreak([cut], sentences: s, tag: [ad, ad, quiet], floor: 0.3,
                                                          log: &log).first?.lastSentence, 2)
        XCTAssertEqual(SegmentDetector.readerEndsTheBreak([cut], sentences: s, tag: [ad, ad, quiet], floor: 0.5,
                                                          log: &log).first?.lastSentence, 1)
    }

    /// Three show lines an edge walk pulled in drag the average under `readerSureAd`; 18 s the Reader is sure of keeps it.
    func testASureCoreKeepsAReadWhoseAverageTheEdgesPulledDown() {
        let s = sentences(["My dad loved his truck.", "He drove it to the lake.", "Every summer, rain or shine.",
                           "The new Corsa is here.", "It drives like nothing else.", "The Corsa. Built for the long way home.",
                           "Okay, lakes."])
        let spot = finding(.ad, 0, 5, in: s, sponsor: "Corsa")
        let tag = [show, show, show, ad, ad, ad, show]
        let saved = SegmentDetector.tuning
        defer { SegmentDetector.tuning = saved }
        var log: [String] = []
        SegmentDetector.tuning.sureCore = nil
        XCTAssertTrue(SegmentDetector.settle([spot], sentences: s, tag: tag, log: &log).isEmpty, log.joined(separator: "\n"))
        SegmentDetector.tuning.sureCore = 15
        log = []
        XCTAssertEqual(SegmentDetector.settle([spot], sentences: s, tag: tag, log: &log).count, 1, log.joined(separator: "\n"))
        // Two sure sentences (11.5 s) are not enough.
        let short = [show, show, show, show, ad, ad, show]
        XCTAssertTrue(SegmentDetector.settle([spot], sentences: s, tag: short, log: &log).isEmpty)
    }

    /// The talk trim at a plug's front stops at the first line the Reader calls promotion, not only at plug words.
    func testThePlugTrimStopsWhereTheReaderHearsPromotion() {
        let s = sentences(["We should wrap up.", "That was a great story.", "I loved that one.",
                           "Our members get every episode early.", "They get the extra notes too.",
                           "It is the best way to support the show.", "Thanks for listening."])
        let plug = finding(.selfPromo, 0, 6, in: s)
        let tag = [show, show, show, ad, ad, ad, show]
        let saved = SegmentDetector.tuning
        defer { SegmentDetector.tuning = saved }
        var log: [String] = []
        SegmentDetector.tuning.plugTrimReads = true
        let out = SegmentDetector.trimTalkBeforePlug(plug, sentences: s, tag: tag, log: &log)
        XCTAssertEqual(out.firstSentence, 3, log.joined(separator: "\n"))
        SegmentDetector.tuning.plugTrimReads = false
        XCTAssertEqual(SegmentDetector.trimTalkBeforePlug(plug, sentences: s, tag: tag, log: &log).firstSentence, 0,
                       "without the Reader's call the trim never finds plug words and leaves the cut alone")
    }

    /// A read the Reader calls a paid ad (with tour words but no sponsor) is not folded into the plug beside it.
    func testAPaidReadIsNeverJoinedIntoAPlug() {
        let s = sentences(["Get tickets for the tour at acme tickets.", "Acme gets you there.", "Seats from ten dollars.",
                           "Anyway.", "I am on tour this spring.", "Tickets at my site."])
        let read = finding(.ad, 0, 2, in: s)
        let plug = finding(.selfPromo, 3, 5, in: s)
        let tag = [ad, ad, ad, show, show, show]
        let saved = SegmentDetector.tuning
        defer { SegmentDetector.tuning = saved }
        var log: [String] = []
        SegmentDetector.tuning.joinKeepsReads = true
        XCTAssertEqual(SegmentDetector.joinPlugs([read, plug], sentences: s, tag: tag, log: &log).count, 2,
                       log.joined(separator: "\n"))
        SegmentDetector.tuning.joinKeepsReads = false
        log = []
        XCTAssertEqual(SegmentDetector.joinPlugs([read, plug], sentences: s, tag: tag, log: &log).count, 1,
                       log.joined(separator: "\n"))
    }
}
