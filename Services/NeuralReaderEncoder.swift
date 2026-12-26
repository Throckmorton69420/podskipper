import CoreML
import Foundation

/// Pass 90: a Reader's encoder as a Core ML model on the Neural Engine.
///
/// Why: the Readers that separate best (T400, Ettin-400M) are ~6× the work of the shipped 68M per window, too much for
/// the CPU off screen, and his signing profile has no background-GPU entitlement. iOS lets an app use the Neural
/// Engine in the background, and there the 400M costs ~0.005 CPU-seconds per 2,048-token window (Mac M1 Pro: 0.68 s
/// wall; `build/p90/p1/bench-t400-ne16v4.json`), so `ReaderPacing` never has to hold it back.
///
/// The model (`build/p90/p1/convert_ne.py`) takes one fixed window — `ids` and `mask`, int32 [1, 2048] — and returns
/// `h`, the final layer's states [1, 2048, hidden]. It is the plain-ops ModernBERT encoder with the fp16 fixes the
/// Neural Engine needs (LayerNorm inputs divided by each token's max; MLP and residual scaled by powers of two): 0 of
/// 2,048 tokens below 0.99 cosine with float32 on the Mac's Neural Engine, where the unscaled package had tokens at −0.27.
///
/// Everything after the encoder (sentence pooling, side facts, head) stays `SentenceTagger`'s, on the CPU in Float32.
///
/// The first load on a device compiles the model for the Neural Engine (343 s on the Mac for the 400M; the OS caches
/// it). `prepare()` does that once, in the foreground, and marks the reader ready; a background reading never loads an
/// unprepared model (`SentenceTagger.weightURLs` leaves it out until then).
final class NeuralReaderEncoder: @unchecked Sendable {
    let modelURL: URL
    let hidden: Int
    let length: Int
    let padID: Int32
    private let lock = NSLock()
    private var model: MLModel?
    private var failed = false
    /// The compute units the loaded model runs on (Neural Engine first; CPU only if that load fails).
    private(set) var units: MLComputeUnits = .cpuAndNeuralEngine

    init(modelURL: URL, hidden: Int, length: Int, padID: Int32) {
        self.modelURL = modelURL
        self.hidden = hidden
        self.length = length
        self.padID = padID
    }

    /// Loads the model (compiling it for the Neural Engine the first time on this device). Neural Engine first, then
    /// CPU only. Returns false if neither loads.
    @discardableResult
    func prepare() -> Bool {
        lock.withLock { loadedModel() != nil }
    }

    private func loadedModel() -> MLModel? {
        if let model { return model }
        if failed { return nil }
        // `LAB_NEURAL_UNITS=cpu`: the detection lab's parity check runs the encoder on the CPU only. Without a Neural
        // Engine (the simulator) Core ML would quietly run `.cpuAndNeuralEngine` on the CPU, so ask for the CPU and say so.
        let cpuOnly = ProcessInfo.processInfo.environment["LAB_NEURAL_UNITS"] == "cpu" || !Self.hasNeuralEngine
        let order: [MLComputeUnits] = cpuOnly ? [.cpuOnly] : [.cpuAndNeuralEngine, .cpuOnly]
        for units in order {
            let configuration = MLModelConfiguration()
            configuration.computeUnits = units
            if let loaded = try? MLModel(contentsOf: modelURL, configuration: configuration) {
                model = loaded
                self.units = units
                return loaded
            }
        }
        failed = true
        return nil
    }

    /// Lets the model go (the reader cache's idle release); the next reading loads it again from the OS's cache.
    func release() {
        lock.withLock { model = nil }
    }

    /// The final layer's state of each of `tokens` (row-major, tokens.count × hidden), or nil when the model can't
    /// run or returns anything non-finite — the reading then goes ahead without this reader.
    func hiddenStates(_ tokens: [Int32]) -> [Float]? {
        guard !tokens.isEmpty, tokens.count <= length else { return nil }
        return lock.withLock { () -> [Float]? in
            guard let model = loadedModel(),
                  let ids = try? MLMultiArray(shape: [1, NSNumber(value: length)], dataType: .int32),
                  let mask = try? MLMultiArray(shape: [1, NSNumber(value: length)], dataType: .int32) else { return nil }
            ids.withUnsafeMutableBufferPointer(ofType: Int32.self) { buffer, _ in
                for i in 0..<length { buffer[i] = i < tokens.count ? tokens[i] : padID }
            }
            mask.withUnsafeMutableBufferPointer(ofType: Int32.self) { buffer, _ in
                for i in 0..<length { buffer[i] = i < tokens.count ? 1 : 0 }
            }
            guard let input = try? MLDictionaryFeatureProvider(dictionary: ["ids": ids, "mask": mask]),
                  let output = try? model.prediction(from: input),
                  let h = output.featureValue(for: "h")?.multiArrayValue else { return nil }
            return Self.rows(h, count: tokens.count, hidden: hidden)
        }
    }

    /// The first `count` rows of an [1, length, hidden] array as Float32, whatever its element type and strides.
    static func rows(_ h: MLMultiArray, count: Int, hidden: Int) -> [Float]? {
        let shape = h.shape.map(\.intValue), strides = h.strides.map(\.intValue)
        guard shape.count == 3, shape[0] == 1, shape[1] >= count, shape[2] == hidden else { return nil }
        let rowStride = strides[1], colStride = strides[2]
        var out = [Float](repeating: 0, count: count * hidden)
        var finite = true
        func copy<T: MLShapedArrayScalar>(_ type: T.Type, _ widen: (T) -> Float) {
            h.withUnsafeBufferPointer(ofType: type) { src in
                for r in 0..<count {
                    for c in 0..<hidden {
                        let v = widen(src[r * rowStride + c * colStride])
                        if !v.isFinite { finite = false }
                        out[r * hidden + c] = v
                    }
                }
            }
        }
        switch h.dataType {
        case .float16: copy(Float16.self) { Float($0) }
        case .float32: copy(Float.self) { $0 }
        case .double: copy(Double.self) { Float($0) }
        default: return nil
        }
        return finite ? out : nil
    }
}

/// Pass 90: where downloaded Neural Engine readers live, and which are ready to read with.
///
/// `Application Support/Readers/<name>.bin` (head + tokenizer, `encoder: "coreml"`) beside `<name>.mlmodelc` (the
/// compiled encoder). `<name>.ready` is written once the encoder has been loaded in the foreground, which compiles it
/// for this device's Neural Engine; only ready readers join the ensemble, so a background reading never triggers that
/// compile. Foundation only: the lab tools compile this file with `SentenceTagger.swift`.
enum NeuralReaderStore {
    /// Its name in Application Support. Backups leave it out and a restore keeps it (`BackupService.keptOutOfBackups`).
    static let folderName = "Readers"

    static var folder: URL {
        if let path = ProcessInfo.processInfo.environment["LAB_NEURAL_READERS"] { return URL(fileURLWithPath: path) }
        return URL.applicationSupportDirectory.appendingPathComponent(folderName, isDirectory: true)
    }

    /// Pass 95: readers that were only measured beside another added reader, and which one. ReaderT400B passed its gate
    /// with T400 and S3b together; with S3b alone it read worse than the pair (`build/p91/PLAN.md`), so without its
    /// partner it stays out of the ensemble.
    static let partners = ["ReaderT400B": "ReaderT400"]

    static func weightsURL(_ name: String, in folder: URL = folder) -> URL { folder.appendingPathComponent(name + ".bin") }
    static func modelURL(_ name: String, in folder: URL = folder) -> URL { folder.appendingPathComponent(name + ".mlmodelc") }
    static func readyMarker(_ name: String, in folder: URL = folder) -> URL { folder.appendingPathComponent(name + ".ready") }

    /// Readers whose weights, compiled model and ready marker are all present, and whose partner's are too, in name order.
    static func readyURLs(in folder: URL = folder) -> [URL] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter { $0.hasSuffix(".bin") }.sorted().compactMap { file in
            let name = String(file.dropLast(4))
            guard isReady(name, in: folder), partners[name].map({ isReady($0, in: folder) }) ?? true else { return nil }
            return weightsURL(name, in: folder)
        }
    }

    static func isInstalled(_ name: String, in folder: URL = folder) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: weightsURL(name, in: folder).path) && fm.fileExists(atPath: modelURL(name, in: folder).path)
    }

    static func isReady(_ name: String, in folder: URL = folder) -> Bool {
        isInstalled(name, in: folder) && FileManager.default.fileExists(atPath: readyMarker(name, in: folder).path)
    }

    /// Whether `folder` holds any reader, ready or not. The folder itself stays behind when a reader is removed.
    static func holdsReader(in folder: URL) -> Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).contains { $0.hasSuffix(".bin") }
    }

    /// Deletes a reader's files (ready marker first, so no reading picks up a half-removed reader).
    static func remove(_ name: String, in folder: URL = folder) {
        let fm = FileManager.default
        for url in [readyMarker(name, in: folder), weightsURL(name, in: folder), modelURL(name, in: folder)] {
            try? fm.removeItem(at: url)
        }
    }

    /// Loads an installed reader's encoder once (the Neural Engine compile: minutes the first time) and marks it
    /// ready. Call in the foreground only. Returns whether it is ready.
    @discardableResult
    static func prepare(_ name: String, in folder: URL = folder) -> Bool {
        guard isInstalled(name, in: folder) else { return false }
        if isReady(name, in: folder) { return true }
        guard let reader = SentenceTagger(url: weightsURL(name, in: folder)), let neural = reader.neural,
              neural.prepare(), neural.hiddenStates([Int32(reader.config.cls_id), Int32(reader.config.sep_id)]) != nil else { return false }
        FileManager.default.createFile(atPath: readyMarker(name, in: folder).path, contents: Data(neural.unitsLabel.utf8))
        ReaderCache.shared.releaseNow()
        return true
    }
}

extension NeuralReaderEncoder {
    /// Which hardware the loaded model runs on, for Settings and Diagnostics. "Neural Engine" only where this device has
    /// one: Core ML's compute plan for ReaderT400 on the Mac's Neural Engine puts 99.2 % of its cost there (1,665 of
    /// 1,675 operations; `build/p90/p1/plan`). The plan isn't built on the phone: it compiles the model a second time.
    var unitsLabel: String { units == .cpuOnly ? "CPU" : "Neural Engine" }

    /// Whether this device has a Neural Engine Core ML can use (none in the simulator).
    static var hasNeuralEngine: Bool {
        MLModel.availableComputeDevices.contains { if case .neuralEngine = $0 { true } else { false } }
    }
}
