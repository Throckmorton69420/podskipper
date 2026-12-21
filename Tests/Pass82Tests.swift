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

    func testTheShippedTuningKeepsVersion69s() {
        let t = SegmentDetector.Tuning()
        XCTAssertGreaterThanOrEqual(AdDetector.version, 69)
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

/// Pass 82 P5 (his Pass 82 request): Compare Models' status badges and the Alone/Checked tiles.
final class Pass82CompareTests: XCTestCase {
    private func state(downloaded: Bool, local: Bool? = nil, compatible: Bool = true, heavy: Bool = false,
                       enabled: Bool = true, downloading: Bool = false, importing: Bool = false,
                       onDrive: Bool = false, compiled: Bool = false) -> ModelRowState {
        ModelRowState.make(downloaded: downloaded, local: local ?? downloaded, compatible: compatible, heavy: heavy,
                           enabled: enabled, downloading: downloading, removing: false, importing: importing,
                           inUse: false, onDrive: onDrive, anotherDownload: false, unsupported: nil, compiled: compiled)
    }

    func testEveryPlaceAModelCanBeHasItsBadge() {
        XCTAssertEqual(state(downloaded: false).badges, [.notDownloaded])
        XCTAssertEqual(state(downloaded: false, onDrive: true).badges, [.onDrive, .notDownloaded])
        XCTAssertEqual(state(downloaded: true).badges, [.onIPhone])
        // A Core AI model compiled on a Mac, copied in.
        XCTAssertEqual(state(downloaded: true, compiled: true).badges, [.onIPhone, .compiled])
        // Read straight from the drive's compiled copy: compiled, on the drive, not on the iPhone.
        XCTAssertEqual(state(downloaded: true, local: false, compiled: true).badges, [.compiled, .onDrive])
        // A copy on the iPhone and another on the drive.
        XCTAssertEqual(state(downloaded: true, onDrive: true).badges, [.onIPhone, .onDrive])
    }

    func testOffHeavyAndUnsupportedAreSaid() {
        XCTAssertEqual(state(downloaded: true, enabled: false).badges, [.onIPhone, .turnedOff])
        XCTAssertEqual(state(downloaded: false, heavy: true).badges, [.notDownloaded, .heavy])
        XCTAssertEqual(state(downloaded: false, compatible: false).badges, [.notDownloaded, .unsupported])
        // A model that can't run here is never called Off: it can't be turned on.
        XCTAssertFalse(state(downloaded: true, compatible: false, enabled: false).badges.contains(.turnedOff))
    }

    func testATransferInProgressIsNotNotDownloaded() {
        XCTAssertEqual(state(downloaded: false, downloading: true).badges, [.downloading])
        XCTAssertEqual(state(downloaded: false, importing: true, onDrive: true).badges, [.importing, .onDrive])
    }

    func testEveryBadgeHasPlainWordsAndASymbol() {
        for badge in ModelBadge.allCases {
            XCTAssertFalse(badge.title.isEmpty)
            XCTAssertFalse(badge.symbol.isEmpty)
        }
        XCTAssertEqual(Set(ModelBadge.allCases.map(\.title)).count, ModelBadge.allCases.count)
        XCTAssertEqual([ModelBadge.onIPhone, .compiled, .onDrive, .notDownloaded].map(\.title),
                       ["On \(Diagnostics.deviceName)", "Compiled", "On Drive", "Not Downloaded"])
    }

    func testTheTwoTilesComeFromTheSameTest() {
        var row = Scoreboard.Row(id: "m", name: "Model")
        row.test = 71; row.testAlone = 12; row.hard = 0.9; row.hardRaw = 0.4
        XCTAssertEqual(row.headlineSource, "Test")
        XCTAssertEqual(row.headline, "12")
        XCTAssertEqual(row.checked, "71")
        // No Alone on the Test: Hard's pair, not Hard alone beside the Test checked.
        row.testAlone = nil
        XCTAssertEqual(row.headlineSource, "Hard")
        XCTAssertEqual(row.headline, "40")
        XCTAssertEqual(row.checked, "90")
    }

    func testAFinderNothingChecksHasOneTile() {
        var row = Scoreboard.Row(id: "reader", name: "Reader", isReader: true, isUnchecked: true)
        row.test = 88
        XCTAssertEqual(row.headline, "88")
        XCTAssertNil(row.checkedValue)
    }
}

/// Pass 82 P4 (his Pass 82 request): every model in every catalog is asked a way chosen for it, never the generic plan.
final class Pass82PromptPlanTests: XCTestCase {
    /// coreai-kit's built-in chat models (`ModelCatalog.builtin`, kind .chat), which simulator builds don't link.
    static let coreAIChat: [(id: String, name: String)] = [
        ("qwen3-0.6b", "Qwen3 0.6B"), ("qwen3-4b", "Qwen3 4B"), ("mistral-7b-v0.3", "Mistral 7B v0.3"),
        ("gemma-3-4b-it", "Gemma 3 4B"), ("qwen3.5-0.8b", "Qwen3.5 0.8B"), ("qwen3.5-2b", "Qwen3.5 2B"),
        ("youtu-llm-2b", "Youtu-LLM 2B"), ("lfm2.5-1.2b", "LFM2.5 1.2B"), ("lfm2.5-2.6b", "LFM2.5 2.6B"),
        ("granite-4.0-h-1b", "Granite 4.0-H 1B"), ("nemotron-3-nano-4b", "Nemotron-3-Nano 4B"),
        ("minicpm5-1b", "MiniCPM5 1B"), ("minicpm5-2b", "MiniCPM5 2B"), ("nanbeige4.1-3b", "Nanbeige4.1 3B"),
        ("nanbeige4.2-3b", "Nanbeige4.2 3B"), ("qwen3-8b", "Qwen3 8B"), ("gemma-3-12b-it", "Gemma 3 12B"),
        ("qwen3.6-35b-a3b", "Qwen3.6-35B-A3B (MoE)"), ("qwen3.6-27b", "Qwen3.6-27B (dense)"),
        ("qwen3.8-27b", "Qwen3.8-27B (dense)"), ("glm-4.7-flash", "GLM-4.7-Flash (MoE+MLA)"),
        ("lfm2.5-8b-a1b", "LFM2.5-8B-A1B (MoE)"), ("gemma-4-12b", "Gemma 4 12B"), ("gemma-4-31b", "Gemma 4 31B"),
        ("gemma-4-e2b", "Gemma 4 E2B"), ("gemma-4-e4b", "Gemma 4 E4B"),
    ]

    func testEveryMLXModelHasAPlanOfItsOwn() {
        for spec in LocalModelSpec.all {
            let plan = ModelPromptPlan.plan(for: spec, folder: nil)
            XCTAssertFalse(plan.isFallback, "\(spec.id) fell to the generic plan (\(plan.family))")
        }
    }

    func testEveryCPUModelHasAPlanOfItsOwn() {
        for model in CPUReading.catalog {
            let plan = ModelPromptPlan.cpu(model)
            XCTAssertFalse(plan.isFallback, "\(model.id) fell to the generic plan (\(plan.family))")
        }
    }

    func testEveryCoreAIModelHasAPlanOfItsOwn() {
        let all = Self.coreAIChat + CoreAIExtraModels.list.map { (id: $0.id, name: $0.name) }
        for model in all {
            for context in [2_047, 4_096, 32_768] {
                let plan = ModelPromptPlan.coreAI(id: model.id, name: model.name, template: "", context: context)
                XCTAssertFalse(plan.isFallback, "\(model.id) at \(context) fell to the generic plan (\(plan.family))")
            }
        }
        // Mistral 7B is Mistral, not Ministral.
        XCTAssertEqual(ModelPromptPlan.coreAI(id: "mistral-7b-v0.3", name: "Mistral 7B v0.3", template: "", context: 4_096).family, "Mistral")
    }

    func testAnUnknownModelIsMarkedAsTheGenericPlan() {
        let plan = ModelPromptPlan.plan(id: "someone/brand-new-7b", modelType: "", template: "", downloadBytes: 0)
        XCTAssertTrue(plan.isFallback)
    }
}

/// Pass 82 P4: the listener's block reading — what the model hears, and how its odds become the usual answer.
final class Pass82BlockReadingTests: XCTestCase {
    private func lines(_ count: Int, every seconds: Double = 5, text: (Int) -> String = { "Line \($0)." }) -> [TimedLine] {
        (0..<count).map { TimedLine(text: text($0), start: Double($0) * seconds, end: Double($0 + 1) * seconds) }
    }

    func testAStretchIsCutIntoBlocksOfAbout20Seconds() {
        let all = lines(20)
        let blocks = JudgePrompt.blocks(lines: all, window: 2..<20)
        XCTAssertEqual(blocks.first, 2..<6)
        XCTAssertEqual(blocks.flatMap { Array($0) }, Array(2..<20), "every line in exactly one block, in order")
        XCTAssertTrue(blocks.allSatisfy { $0.count <= JudgePrompt.blockMaxLines })
        // Short lines: at most six to a block.
        XCTAssertTrue(JudgePrompt.blocks(lines: lines(30, every: 1), window: 0..<30).allSatisfy { $0.count == 6 })
    }

    func testTheListenerHearsEachBlockWithItsTimeAndNoNumbers() {
        let all = lines(12, text: { "Sentence \($0) here." })
        let user = JudgePrompt.userLocal(profile: .blocks, show: "Show", title: "Ep", notes: "", lines: all,
                                         window: 0..<12, spans: [])
        let pieces = JudgePrompt.listenPieces(lines: all, window: 0..<12)
        XCTAssertEqual(pieces.count, 3)
        XCTAssertTrue(pieces[1].hasPrefix("[0 min] Sentence 4 here."), pieces[1])
        // The pieces sit in the message joined as they are, so the reader can find and replace them.
        XCTAssertNotNil(user.range(of: pieces.joined()))
        XCTAssertTrue(user.hasSuffix(JudgePrompt.listenQuestion))
        XCTAssertFalse(user.contains("b0"), "no block numbers")
        XCTAssertEqual(JudgePrompt.Profile.blocks.system, JudgePrompt.listenRules)
    }

    /// Pass 84: asked about on its own, a block is just its words inside the question, with no time or number.
    func testEachBlockAskedOnItsOwnIsJustItsWords() {
        let all = lines(12, text: { " Sentence \($0) here. " })
        let pieces = JudgePrompt.askPieces(lines: all, window: 0..<12)
        XCTAssertEqual(pieces.count, JudgePrompt.blocks(lines: all, window: 0..<12).count)
        XCTAssertEqual(pieces[1], "Sentence 4 here. Sentence 5 here. Sentence 6 here. Sentence 7 here.")
        let question = JudgePrompt.askQuestion(pieces[1])
        XCTAssertTrue(question.contains("\"\"\"\n" + pieces[1] + "\n\"\"\""), question)
        XCTAssertTrue(question.hasSuffix("Answer with one word: yes or no."))
        XCTAssertFalse(question.contains("[0 min]"))
    }

    func testAPlanAskingEachBlockIsSavedApartFromTheListenersPlan() {
        var plan = ModelPromptPlan.plan(for: .miniCPM5_1B, folder: nil)
        XCTAssertEqual(plan.blockStyle, .listen)
        let listening = plan.identity
        plan.blockStyle = .each
        XCTAssertNotEqual(plan.identity, listening, "an answer read one way is never reused for the other")
        XCTAssertTrue(plan.summary.contains("on its own"), plan.summary)
    }

    func testTheOddsBecomeWordsAtTheMargin() {
        let show = BlockScorer.Block(logProbs: [-0.1, -3, -5, -6, -7])
        let close = BlockScorer.Block(logProbs: [-1.0, -0.6, -5, -6, -7])   // "ad" by 0.4
        let plug = BlockScorer.Block(logProbs: [-4, -5, -6, -0.2, -7])      // "plug" by 3.8
        XCTAssertEqual(close.margin, 0.4, accuracy: 1e-5)
        XCTAssertEqual(BlockScorer.answer([show, close, plug], margin: 0),
                       #"{"b0": "show", "b1": "ad", "b2": "plug"}"#)
        XCTAssertEqual(BlockScorer.answer([show, close, plug], margin: 1),
                       #"{"b0": "show", "b1": "show", "b2": "plug"}"#)
        // Below zero a block "show" leads can still be cut.
        XCTAssertEqual(BlockScorer.answer([close], margin: -1), #"{"b0": "ad"}"#)
    }

    func testRunsOfBlocksBecomePartsWithStretchLineNumbers() throws {
        let all = lines(40)
        let window = 4..<40
        let blocks = JudgePrompt.blocks(lines: all, window: window)
        var words = Array(repeating: "show", count: blocks.count)
        words[2] = "ad"; words[3] = "ad"; words[5] = "theme"
        let answer = "{" + words.enumerated().map { "\"b\($0.offset)\": \"\($0.element)\"" }.joined(separator: ", ") + "}"
        let text = try XCTUnwrap(JudgePrompt.answerText(answer, profile: .blocks, lines: all, window: window))
        let parts = try XCTUnwrap(JudgePrompt.parse(text))
        // The two "ad" blocks are one part; a theme in the first five minutes is the intro.
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0].label, .paidAd)
        XCTAssertEqual(parts[0].firstLine, blocks[2].lowerBound - window.lowerBound)
        XCTAssertEqual(parts[0].lastLine, blocks[3].upperBound - 1 - window.lowerBound)
        XCTAssertEqual(parts[1].label, .intro)
        // Any other profile's answer is left as written.
        XCTAssertEqual(JudgePrompt.answerText(answer, profile: .lean, lines: all, window: window), answer)
    }

    func testOnlyMLXGetsTheBlockReading() {
        for model in CPUReading.catalog {
            XCTAssertNotEqual(ModelPromptPlan.cpu(model).profile, .blocks, model.id)
            XCTAssertNil(ModelPromptPlan.cpu(model).blockMargin, model.id)
        }
        for model in Pass82PromptPlanTests.coreAIChat {
            let plan = ModelPromptPlan.coreAI(id: model.id, name: model.name, template: "", context: 4_096)
            XCTAssertNotEqual(plan.profile, .blocks, model.id)
            XCTAssertNil(plan.blockMargin, model.id)
        }
        for spec in LocalModelSpec.all {
            let plan = ModelPromptPlan.plan(for: spec, folder: nil)
            XCTAssertEqual(plan.profile == .blocks, plan.blockMargin != nil, "\(spec.id): a block plan reads odds, and only it")
        }
    }
}

/// Pass 82 P5: a model's latest Basic or Hard result as a headline and one block of details.
final class Pass82LatestLineTests: XCTestCase {
    private func quality(cut: Double) -> PodTestScore.Quality {
        PodTestScore.Quality(skippable: 300, heard: 300 * (1 - cut), showSeconds: 900, showSecondsCut: 0,
                             breaks: 1, breaksFound: 1, edgesChecked: 2, edgesRight: 2, kindsChecked: 1, kindsRight: 1)
    }

    func testTheScoresLeadAndTheSamePartsAreSaidOnce() {
        var result = BenchResult(engine: "m", name: "M", sample: .basic, date: .now, score: 0.91, readTPS: 492, seconds: 14)
        result.rawScore = 0.4
        result.rawQuality = quality(cut: 0.5); result.quality = quality(cut: 0.5)
        let parts = BenchLatestLine.parts(result, lastScored: nil)
        XCTAssertEqual(parts.headline, "\(BenchSample.basic.title) · Alone 40% · Checked 91%")
        XCTAssertTrue(parts.detail.hasPrefix("14 s · 492 tok/s · "), parts.detail)
        XCTAssertFalse(parts.detail.contains("Alone:"), "the same parts alone and checked are said once")
        // Different parts: both, each named.
        result.quality = quality(cut: 1)
        let both = BenchLatestLine.parts(result, lastScored: nil).detail
        XCTAssertTrue(both.contains("Alone: ") && both.contains("Checked: "), both)
    }

    func testAFailureSaysWhatWentWrongAndTheLastScore() {
        let failed = BenchResult(engine: "m", name: "M", sample: .hard, date: .now, score: nil, error: "Load failed")
        let last = BenchResult(engine: "m", name: "M", sample: .hard, date: .now, score: 0.8)
        let parts = BenchLatestLine.parts(failed, lastScored: last)
        XCTAssertTrue(parts.headline.hasPrefix(BenchSample.hard.title + " · "), parts.headline)
        XCTAssertTrue(parts.detail.contains("Load failed") && parts.detail.contains("Last score: 80%"), parts.detail)
    }
}

/// Pass 82 P4: which MLX families hear the stretch block by block, and at what margin.
final class Pass82BlockFamilyTests: XCTestCase {
    func testTheFamiliesItHelpedReadBlocksFromTheirOdds() {
        for spec in [LocalModelSpec.miniCPM5_1B, .miniCPM5_2B] {
            let plan = ModelPromptPlan.plan(for: spec, folder: nil)
            XCTAssertEqual(plan.profile, .blocks, spec.name)
            XCTAssertEqual(plan.blockMargin, ModelPromptPlan.blockReading(family: plan.family, billions: plan.billions ?? 0)?.margin)
            XCTAssertTrue(plan.identity.contains("|margin "), "a saved answer is reused only at the same margin")
            XCTAssertTrue(plan.summary.contains("20 seconds"), plan.summary)
        }
        XCTAssertEqual(ModelPromptPlan.plan(for: .miniCPM5_1B, folder: nil).blockMargin, -0.5)
        XCTAssertEqual(ModelPromptPlan.plan(for: .miniCPM5_2B, folder: nil).blockMargin, 0.0)
    }

    /// Pass 84: the four families whose listener odds were no better than chance ask each block on its own.
    func testTheFamiliesThatCouldNotListenAskEachBlockOnItsOwn() {
        let expected: [(LocalModelSpec, Float)] = [(.llama32_3B, 0.5), (.qwen35_2B, 1.25), (.granite1B, -1.0), (.ternaryBonsai1_7B, 1.0),
                                                   (.miniCPM5_2B, 0.0), (.lfm25_350M, 4.0)]
        for (spec, margin) in expected {
            let plan = ModelPromptPlan.plan(for: spec, folder: nil)
            XCTAssertEqual(plan.profile, .blocks, spec.name)
            XCTAssertEqual(plan.blockStyle, .each, spec.name)
            XCTAssertEqual(plan.blockMargin, margin, spec.name)
            XCTAssertTrue(plan.identity.hasSuffix("|each"), plan.identity)
            XCTAssertTrue(plan.summary.contains("on its own"), plan.summary)
        }
        // MiniCPM5 1B keeps listening; the larger and other-runtime siblings are untouched.
        XCTAssertEqual(ModelPromptPlan.plan(for: .miniCPM5_1B, folder: nil).blockStyle, .listen)
        for spec in [LocalModelSpec.ternaryBonsai4B, .graniteMicro, .dolphinLlama3B, .qwen35_4B_instruct] {
            XCTAssertNil(ModelPromptPlan.plan(for: spec, folder: nil).blockMargin, spec.name)
        }
    }

    func testTheOtherFamiliesKeepTheirPlans() {
        XCTAssertEqual(ModelPromptPlan.plan(for: .qwen35_4B, folder: nil).profile, .listener)
        XCTAssertNotEqual(ModelPromptPlan.plan(for: .qwen35_4B, folder: nil).profile, .blocks)
        // The same families on Core AI keep theirs: no odds to read there.
        XCTAssertNotEqual(ModelPromptPlan.coreAI(id: "minicpm5-1b", name: "MiniCPM5 1B", template: "", context: 2_047).profile, .blocks)
    }
}
