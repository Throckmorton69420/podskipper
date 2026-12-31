import Accelerate
import CryptoKit
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// PodSkipper's own reader, full strength (pass 25).
///
/// Why it exists: locked and on battery, iOS stops Apple's on-device model
/// answering an app in the background (his 29 Sep Diagnostics: 28 answers,
/// then refusals, on every job). Everything that decided where the ads were
/// went through that model, so a locked job could only finish as a "quick
/// check". He wants one process — the real one — whether the phone is locked
/// or not, and everything kept on the phone.
///
/// So the part Apple's model did — reading every sentence in context and
/// saying whether it is the show, a paid read, the show's own plug, another
/// show's promo, the opening or the closing — is done here by a small
/// transformer (ELECTRA-small, 14 M parameters) fine-tuned on the Mac
/// (`Tools/DetectionLab/tagger.py`) on the lab's labelled episodes of his
/// shows and his phone's own results. It reads 512 word-pieces at a time,
/// each window starting halfway through the one before, and each sentence
/// takes its answer from the window it sits most centrally in, so every
/// sentence is judged with about a minute of the conversation either side.
///
/// It runs on the CPU with Accelerate (no graphics chip, which iOS refuses a
/// backgrounded app, and no system model iOS can throttle): a 72-minute
/// episode in about 3 s on the Mac, per reader. The app carries four readers
/// (Pass 66: the same recipe from two pretrainings, two starting points each)
/// and averages them (`ensemble`); together they take ~5 s for that episode.
/// Swift and Python agree to 1e-6 on every sentence (`LAB_TAGDUMP`).
///
/// Pass 81: the bundled reader is one Ettin-68M (labelled episodes, then distilled over 9,997 shows; a ModernBERT
/// encoder: 19 layers, rotary positions, GeGLU, local
/// ±64-token attention with every third layer global) reading 2,048 tokens at a time, with the same windows, side
/// facts and head; its byte-level BPE tokenizer is `ByteBPE`. `TaggerWeights.bin` holds its config, encoder and
/// tokenizer, `TaggerWeights.emb.bin` its token table (one file over 100 MB can't be pushed). It reads an hour of
/// audio in about 15 s on the Mac's CPU and peaks near 256 MB (float16 matrices widened a layer at a time). Swift
/// and Python agree to 1.3e-6 (tokens: 0 mismatches over 338,364 benchmark sentences; `build/p81/parity`). ELECTRA
/// files still load (lab folds, `LAB_TAGGER`), and both kinds together blend geometrically (`combine`).
struct SentenceTagger: @unchecked Sendable {

    /// C, A, S, N, I, O — `SentenceLabel.allCases`' order, and the order the
    /// head's outputs are written in.
    static let labels: [SentenceLabel] = [.content, .advertisement, .selfPromotion, .networkPromotion, .opening, .closing]

    struct Config: Decodable {
        var vocab_size: Int
        var hidden: Int
        var layers: Int
        var heads: Int
        var intermediate: Int
        var max_pos: Int
        var emb_size: Int
        var ln_eps: Float
        var nfeat: Int
        var mid: Int
        var sent_cap: Int
        var maxlen: Int
        var cls_id: Int
        var sep_id: Int
        var unk_id: Int
        /// Pass 81: "modernbert" for the Ettin reader (ModernBERT encoder, byte-level BPE); nil for ELECTRA.
        var arch: String? = nil
        /// ModernBERT: every n-th layer (0, n, 2n, …) reads the whole window; the others ±`local_window`/2 tokens.
        var global_every: Int? = nil
        var local_window: Int? = nil
        var rope_global: Double? = nil
        var rope_local: Double? = nil
        /// Pass 81: the operating point chosen for this reader (added to the show's log-probability, then
        /// renormalised) and, read beside ELECTRA readers, its weight in their geometric blend (`combine`).
        var show_bias: Double? = nil
        var blend_weight: Double? = nil
        /// Pass 90: "coreml" when the encoder is a Core ML model beside this file (`encoder_model`, a compiled
        /// .mlmodelc run on the Neural Engine by `NeuralReaderEncoder`); the file then carries only the head and the
        /// tokenizer. nil: the encoder's weights are in the file and run on the CPU.
        var encoder: String? = nil
        var encoder_model: String? = nil
        var pad_id: Int? = nil
    }

    private struct TensorInfo: Decodable { var name: String; var shape: [Int]; var offset: Int }
    private struct Header: Decodable {
        var config: Config
        var tensors: [TensorInfo]
        var vocab_offset: Int
        var vocab_length: Int
        /// Pass 81: files beside this one holding more of its tensors (the token table: one file over 100 MB
        /// can't be pushed), and, in such a file, the reader it belongs to (never a reader on its own).
        var parts: [String]? = nil
        var part_of: String? = nil
    }

    let config: Config
    private let vocab: [String: Int32]
    private let t: [String: [Float]]
    /// Pass 81 (ModernBERT): the token table stays float16 in the mapped file (50,368 × 512; only the rows read are
    /// widened), the encoder's matrices stay float16 (transposed, widened one at a time while reading: ~85 MB held
    /// instead of ~170 MB), and the byte-level BPE tokenizer.
    private let tokenTable: Data
    private let half: [String: [UInt16]]
    private let bpe: ByteBPE?
    /// Pass 90: the Core ML encoder, for a reader whose config says `encoder: "coreml"`.
    let neural: NeuralReaderEncoder?
    var isModern: Bool { config.arch == "modernbert" }

    /// Whether this build carries the reader's weights, without loading them
    /// (for Settings and Diagnostics, on the main thread).
    static var isBundled: Bool {
        Bundle.main.url(forResource: "TaggerWeights", withExtension: "bin") != nil
    }

    /// The app's readers (bundle resources `TaggerWeights.bin`,
    /// `TaggerWeights-2.bin`, …: the same reader trained from different
    /// starting points), loaded on first use. Their answers are averaged: in
    /// the lab more readers together missed less and cut less than any one
    /// alone, because each is unsure in different places.
    /// `LAB_TAGGER` (paths joined by ":") points the detection lab at folds.
    ///
    /// Pass 57: let go `idleRelease` seconds after the last reading began
    /// (each reader holds ~55 MB as Float32, ~220 MB for the four; kept for
    /// the app's lifetime they sat beside every Core AI read). A caller keeps its own reference
    /// for as long as it reads, so letting go never pulls readers from under
    /// a reading; a batch of episodes read back to back loads them once.
    static var ensemble: [SentenceTagger] {
        let urls = weightURLs
        return ReaderCache.shared.readers(wanted: urls.count) { urls.compactMap(open) }
    }

    /// Pass 98: on 29 Dec the reader that ships in the app didn't open once, a minute after an update, and the episode
    /// was marked Failed for good. Tried again after a moment; what was wrong is kept for the log.
    static func open(_ url: URL) -> SentenceTagger? {
        for pause in [0, 0.3, 1.0] {
            if pause > 0 { Thread.sleep(forTimeInterval: pause) }
            if let reader = SentenceTagger(url: url) { return reader }
        }
        problem.set(reason(url))
        return nil
    }

    /// Why a reader's file didn't open, in the log's words.
    static func reason(_ url: URL) -> String {
        let name = url.lastPathComponent
        guard FileManager.default.fileExists(atPath: url.path) else { return "\(name) isn't where the app looks for it" }
        do {
            let data = try Data(contentsOf: url, options: .alwaysMapped)
            guard let (header, _) = header(of: data) else { return "\(name) (\(data.count) bytes) isn't a reader" }
            for part in header.parts ?? [] {
                _ = try Data(contentsOf: url.deletingLastPathComponent().appendingPathComponent(part), options: .alwaysMapped)
            }
            return "\(name) (\(data.count) bytes) opens, but its contents didn't load"
        } catch { return "\(name): \(error.localizedDescription)" }
    }

    private final class Problem: @unchecked Sendable {
        private let lock = NSLock()
        private var text: String?
        func set(_ new: String?) { lock.withLock { text = new } }
        var value: String? { lock.withLock { text } }
    }
    private static let problem = Problem()
    /// Why no reader answered the last time none did.
    static var lastProblem: String {
        problem.value ?? (bundledURLs.isEmpty ? "this build has no reader's file" : "it opened, but gave no answer")
    }

    static let idleRelease: TimeInterval = 60

    /// The readers' weight files, in `ensemble` order.
    static var weightURLs: [URL] {
        if let paths = ProcessInfo.processInfo.environment["LAB_TAGGER"] {
            return paths.split(separator: ":").map { URL(fileURLWithPath: String($0)) }
        }
        // Pass 90: downloaded Neural Engine readers, once prepared in the foreground (`NeuralReaderStore`).
        return bundledURLs + (addedURLs ?? NeuralReaderStore.readyURLs())
    }

    /// The readers this build ships, whatever has been added since.
    static var bundledURLs: [URL] {
        var urls: [URL] = []
        if let first = Bundle.main.url(forResource: "TaggerWeights", withExtension: "bin") { urls.append(first) }
        for n in 2...4 {
            if let more = Bundle.main.url(forResource: "TaggerWeights-\(n)", withExtension: "bin") { urls.append(more) }
        }
        return urls
    }

    /// Tests only (Pass 93): the added readers to read with instead of the ones installed on this device, so a
    /// reader left in the simulator's storage can't change what a test measures. Call `ReaderCache.shared.releaseNow()`
    /// after changing it.
    nonisolated(unsafe) static var addedURLs: [URL]?

    /// Pass 38: each reader's `identity` without loading it (a hash of the
    /// file, ~30 ms; loading the readers takes ~110 MB).
    static func identities() -> [String] {
        weightURLs.compactMap { url in
            (try? Data(contentsOf: url, options: .alwaysMapped)).map(identity(of:))
        }
    }

    static func identity(of data: Data) -> String {
        SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// Every sentence's label probabilities, averaged over the readers, or
    /// nil when this build has none. Pass 38: each reader through the head
    /// this iPhone has learned for it, when there is one
    /// (`OnDeviceReaderLearner`), else its own.
    static func probabilities(_ sentences: [Sentence]) -> [[Double]]? {
        let readers = ensemble
        guard !readers.isEmpty else { return nil }
        let learned = LearnedReaderHeads.current
        // The readers are independent: each on its own core, but Neural Engine readers one after another.
        let results = Results(count: readers.count)
        let lanes = lanes(neural: readers.map { $0.neural != nil })
        DispatchQueue.concurrentPerform(iterations: lanes.count) { lane in
            for r in lanes[lane] {
                let head = learned.flatMap { $0.head(base: readers[r].identity) }
                results.set(r, readers[r].readings(sentences, head: head) ?? [])
                // Pass 95: with two large encoders, one is let go before the next loads (~750 MB of weights each).
                if lanes[lane].count > 1 { readers[r].neural?.release() }
            }
        }
        // Pass 90: a reader that couldn't read this episode (Neural Engine model failed) is left out.
        let read = zip(results.values, readers).filter { !$0.0.isEmpty || sentences.isEmpty }
        guard !read.isEmpty else { return nil }
        return combine(read.map(\.0), modern: read.map(\.1.isModern), configs: read.map(\.1.config),
                       showBias: operatingPoint(for: read.map(\.1)))
    }

    /// Pass 95: which readers run side by side: every CPU reader in a lane of its own, all Neural Engine readers in one
    /// (the Neural Engine runs one model at a time, so side by side they would only hold more memory).
    static func lanes(neural: [Bool]) -> [[Int]] {
        let shared = neural.indices.filter { neural[$0] }
        return neural.indices.filter { !neural[$0] }.map { [$0] } + (shared.isEmpty ? [] : [shared])
    }

    /// Pass 83: the operating point the app reads at, in place of the `show_bias` written into the reader's file
    /// (1.25, chosen for the reads the stages assembled). With the reads decoded in one pass
    /// (`SegmentDetector.spanDecoded`), eval v8's cross-fitted pick over 941 episodes is 1.00 (a plateau from 0.75 to
    /// 1.25). Set here rather than in the file: new bytes would be a new reader to `identity(of:)`, and every head
    /// this iPhone has learned for it (`LearnedReaderHeads`) would be dropped.
    /// Pass 85: the new Reader (new bytes, so learned heads start again) reads at −0.75: eval v9's cross-fitted 1-SE
    /// plateau runs from −1.00 to −0.50 (`build/p85/PREREG.md`; v9's judged labels put every reader's best point below
    /// 1.0 — the old point left ~⅓ of the disputed seconds, which were real ads, unskipped).
    /// Pass 86: the S3b Reader (trained from the base model on 376,447 windows) reads at 0.00, its own eval v9
    /// cross-fitted plateau centre (plateau −0.50 to +0.25).
    static let operatingPoint: Double? = 0.0

    /// Pass 90: with a Neural Engine reader in the ensemble (R1: T400 beside S3b) the app reads at the pair's own
    /// operating point, written in that reader's file (`show_bias`, +0.25: the pair's eval v9 all-data plateau centre,
    /// `build/p89/RESULT-s4.md`); S3b alone keeps `operatingPoint`.
    static func operatingPoint(for readers: [SentenceTagger]) -> Double? {
        if let pair = readers.first(where: { $0.neural != nil }), let b = pair.config.show_bias { return b }
        return operatingPoint
    }

    /// Pass 81: the readers' answers as one. ELECTRA readers are averaged (as since Pass 25); a ModernBERT reader beside
    /// them is blended geometrically — p ∝ p_modern^w · p_electra^(1−w), each clipped at 1e-6 (`blend_weight`, 0.5) —
    /// and the ModernBERT reader's `show_bias` moves the operating point: log p(show) + b, renormalised. Exactly what
    /// `build/p81/evalv2.py` scores (`softmax_b`), so the lab's numbers are the app's.
    static func combine(_ all: [[[Double]]], modern: [Bool], configs: [Config], showBias: Double? = nil) -> [[Double]] {
        func mean(_ group: [[[Double]]]) -> [[Double]]? {
            guard var sum = group.first else { return nil }
            for p in group.dropFirst() {
                for i in sum.indices { for k in sum[i].indices { sum[i][k] += p[i][k] } }
            }
            let n = Double(group.count)
            return sum.map { $0.map { $0 / n } }
        }
        /// Pass 90: ModernBERT readers together (the T400 + S3b pair) blend geometrically — their mean log-probability,
        /// renormalised — exactly the pair the lab scored (`build/p85/p85cands.py` `_avg`, then `softmax_b`).
        func geometric(_ group: [[[Double]]]) -> [[Double]]? {
            guard let first = group.first else { return nil }
            guard group.count > 1 else { return first }
            let n = Double(group.count)
            return first.indices.map { i in
                let z = first[i].indices.map { k in group.reduce(0.0) { $0 + log(max($1[i][k], 1e-6)) } / n }
                let top = z.max() ?? 0
                let e = z.map { exp($0 - top) }
                let total = e.reduce(0, +)
                return e.map { $0 / total }
            }
        }
        let classic = mean(zip(all, modern).filter { !$0.1 }.map(\.0))
        let modernMean = geometric(zip(all, modern).filter { $0.1 }.map(\.0))
        let modernConfig = zip(configs, modern).first { $0.1 }?.0
        let bias = modernConfig == nil ? 0 : (showBias ?? modernConfig?.show_bias ?? 0)
        guard let modernMean else { return classic ?? [] }
        let w = classic == nil ? 1.0 : (modernConfig?.blend_weight ?? 0.5)
        if classic == nil && bias == 0 { return modernMean }
        return modernMean.indices.map { i in
            var z = modernMean[i].indices.map { k -> Double in
                let m = log(max(modernMean[i][k], 1e-6))
                guard let classic else { return m }
                return w * m + (1 - w) * log(max(classic[i][k], 1e-6))
            }
            z[0] += bias
            let top = z.max() ?? 0
            let e = z.map { exp($0 - top) }
            let total = e.reduce(0, +)
            return e.map { $0 / total }
        }
    }

    /// Each reader's answer, filled in from several threads.
    private final class Results: @unchecked Sendable {
        private let lock = NSLock()
        private var slots: [[[Double]]]
        init(count: Int) { slots = Array(repeating: [], count: count) }
        func set(_ index: Int, _ value: [[Double]]) { lock.withLock { slots[index] = value } }
        var values: [[[Double]]] { lock.withLock { slots } }
    }

    /// A weights file's header and where its tensors begin.
    private static func header(of data: Data) -> (Header, blob: Int)? {
        guard data.count > 12, data.prefix(4) == Data("PSTG".utf8) else { return nil }
        func u32(_ at: Int) -> Int {
            data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: UInt32.self))) }
        }
        guard u32(4) == 1 else { return nil }
        let jsonLength = u32(8)
        guard data.count > 12 + jsonLength,
              let header = try? JSONDecoder().decode(Header.self, from: data.subdata(in: 12..<(12 + jsonLength))) else { return nil }
        return (header, 12 + jsonLength)
    }

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped),
              let (header, blob) = Self.header(of: data), header.part_of == nil else { return nil }
        var tensors: [String: [Float]] = [:]
        var halves: [String: [UInt16]] = [:]
        var table = Data()
        let modern = header.config.arch == "modernbert"
        // Pass 81: the tensors of the part files too (same container, no tokenizer).
        var sources: [(Data, Header, Int)] = [(data, header, blob)]
        for name in header.parts ?? [] {
            guard let more = try? Data(contentsOf: url.deletingLastPathComponent().appendingPathComponent(name),
                                       options: .alwaysMapped),
                  let (h, b) = Self.header(of: more) else { return nil }
            sources.append((more, h, b))
        }
        for (data, header, blob) in sources {
        for info in header.tensors {
            let count = info.shape.reduce(1, *)
            let start = blob + info.offset, end = start + count * 2
            guard end <= data.count else { return nil }
            if info.name == "embeddings.tok_embeddings.weight" {
                table = data.subdata(in: start..<end)   // a slice of the mapped file: nothing copied
                continue
            }
            var out = [Float](repeating: 0, count: count)
            data.withUnsafeBytes { raw in
                let base = raw.baseAddress!.advanced(by: start)
                // Float16 in the file, Float32 to compute with.
                var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: base), height: 1,
                                        width: vImagePixelCount(count), rowBytes: count * 2)
                out.withUnsafeMutableBufferPointer { dst in
                    var d = vImage_Buffer(data: dst.baseAddress!, height: 1, width: vImagePixelCount(count), rowBytes: count * 4)
                    vImageConvert_Planar16FtoPlanarF(&src, &d, 0)
                }
            }
            // Layer weights are kept transposed (in × out), the shape
            // `vDSP_mmul` multiplies by; embedding tables stay as they are.
            if info.shape.count == 2, !info.name.hasPrefix("embeddings.") {
                let rows = info.shape[0], cols = info.shape[1]
                var transposed = [Float](repeating: 0, count: count)
                vDSP_mtrans(out, 1, &transposed, 1, vDSP_Length(cols), vDSP_Length(rows))
                if modern, info.name.hasPrefix("layers.") {
                    // Back to float16 (exact: the values came from float16), widened when its layer runs.
                    var narrow = [UInt16](repeating: 0, count: count)
                    transposed.withUnsafeMutableBufferPointer { tp in
                        narrow.withUnsafeMutableBufferPointer { np in
                            var src = vImage_Buffer(data: tp.baseAddress!, height: 1, width: vImagePixelCount(count), rowBytes: count * 4)
                            var dst = vImage_Buffer(data: np.baseAddress!, height: 1, width: vImagePixelCount(count), rowBytes: count * 2)
                            vImageConvert_PlanarFtoPlanar16F(&src, &dst, 0)
                        }
                    }
                    halves[info.name] = narrow
                } else {
                    tensors[info.name] = transposed
                }
            } else {
                tensors[info.name] = out
            }
        }
        }
        let vStart = blob + header.vocab_offset, vEnd = vStart + header.vocab_length
        guard vEnd <= data.count else { return nil }
        var vocab: [String: Int32] = [:]
        if header.config.arch == "modernbert" {
            guard let tokenizer = ByteBPE(json: data.subdata(in: vStart..<vEnd)) else { return nil }
            bpe = tokenizer
        } else {
            guard let text = String(data: data.subdata(in: vStart..<vEnd), encoding: .utf8) else { return nil }
            for (i, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                vocab[String(line)] = Int32(i)
            }
            bpe = nil
        }
        config = header.config
        if header.config.encoder == "coreml" {
            guard let name = header.config.encoder_model, !name.contains("/"), !name.hasPrefix(".") else { return nil }
            neural = NeuralReaderEncoder(modelURL: url.deletingLastPathComponent().appendingPathComponent(name),
                                         hidden: header.config.hidden, length: header.config.maxlen,
                                         padID: Int32(header.config.pad_id ?? 50283))
        } else {
            neural = nil
        }
        self.vocab = vocab
        t = tensors
        half = halves
        tokenTable = table
        identity = Self.identity(of: data)
        guard t["mid.weight"] != nil, t["out.weight"] != nil else { return nil }
        if neural != nil {
            guard bpe != nil else { return nil }
        } else if header.config.arch == "modernbert" {
            guard tokenTable.count == config.vocab_size * config.hidden * 2, t["embeddings.norm.weight"] != nil,
                  t["final_norm.weight"] != nil else { return nil }
        } else {
            guard t["embeddings.word_embeddings.weight"] != nil else { return nil }
        }
    }

    // MARK: Word-pieces
    //
    // BERT's uncased tokenizer, as the Python side's (Hugging Face's
    // BertTokenizerFast for ELECTRA): drop control characters, space out CJK
    // ideographs, strip accents, lower-case, split on white space and
    // punctuation, then the longest pieces of each word that are in the
    // vocabulary ("##" for a piece that continues a word).

    private static func isPunctuation(_ s: Unicode.Scalar) -> Bool {
        let v = s.value
        if (33...47).contains(v) || (58...64).contains(v) || (91...96).contains(v) || (123...126).contains(v) { return true }
        switch s.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation: return true
        default: return false
        }
    }

    private static func isWhitespace(_ s: Unicode.Scalar) -> Bool {
        s == " " || s == "\t" || s == "\n" || s == "\r" || s.properties.generalCategory == .spaceSeparator
    }

    private static func isControl(_ s: Unicode.Scalar) -> Bool {
        if s == "\t" || s == "\n" || s == "\r" { return false }
        switch s.properties.generalCategory {
        case .control, .format, .privateUse, .unassigned, .surrogate: return true
        default: return false
        }
    }

    private static func isCJK(_ v: UInt32) -> Bool {
        (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x20000...0x2A6DF).contains(v)
            || (0x2A700...0x2B73F).contains(v) || (0x2B740...0x2B81F).contains(v) || (0x2B820...0x2CEAF).contains(v)
            || (0xF900...0xFAFF).contains(v) || (0x2F800...0x2FA1F).contains(v)
    }

    /// The words and punctuation marks of a sentence, normalised.
    static func basicTokens(_ text: String) -> [String] {
        var cleaned = String.UnicodeScalarView()
        for s in text.unicodeScalars {
            if s.value == 0 || s.value == 0xFFFD || isControl(s) { continue }
            if isWhitespace(s) { cleaned.append(" "); continue }
            if isCJK(s.value) { cleaned.append(" "); cleaned.append(s); cleaned.append(" "); continue }
            cleaned.append(s)
        }
        // Accents off (NFD, then no combining marks), then lower case.
        let decomposed = String(cleaned).decomposedStringWithCanonicalMapping
        var plain = String.UnicodeScalarView()
        for s in decomposed.unicodeScalars where s.properties.generalCategory != .nonspacingMark { plain.append(s) }
        let lower = String(plain).lowercased()
        var out: [String] = []
        var current = String.UnicodeScalarView()
        func flush() { if !current.isEmpty { out.append(String(current)); current = String.UnicodeScalarView() } }
        for s in lower.unicodeScalars {
            if isWhitespace(s) { flush(); continue }
            if isPunctuation(s) { flush(); out.append(String(s)); continue }
            current.append(s)
        }
        flush()
        return out
    }

    /// Vocabulary ids of a sentence's word-pieces.
    func pieces(_ text: String) -> [Int32] {
        if let bpe { return bpe.encode(text) }
        var ids: [Int32] = []
        let unk = Int32(config.unk_id)
        for word in Self.basicTokens(text) {
            let chars = Array(word.unicodeScalars)
            if chars.count > 100 { ids.append(unk); continue }
            var start = 0
            var found: [Int32] = []
            var bad = false
            while start < chars.count {
                var end = chars.count
                var match: Int32?
                while start < end {
                    var piece = String(String.UnicodeScalarView(chars[start..<end]))
                    if start > 0 { piece = "##" + piece }
                    if let id = vocab[piece] { match = id; break }
                    end -= 1
                }
                guard let match else { bad = true; break }
                found.append(match)
                start = end
            }
            ids += bad ? [unk] : found
        }
        return ids
    }

    // MARK: What the words don't say

    /// Where the sentence falls in the episode, the pauses either side, its
    /// length and pace — as tagger.py's `side_features`.
    static func sideFeatures(_ sentences: [Sentence], count: Int) -> [[Float]] {
        guard let duration = sentences.last?.end else { return [] }
        func bucket(_ v: Double, _ edges: [Double]) -> Int { edges.firstIndex { v < $0 } ?? edges.count }
        return sentences.indices.map { i in
            let s = sentences[i]
            var f = [Float](repeating: 0, count: count)
            let n = Double(s.text.split(whereSeparator: { $0.isWhitespace }).count)
            f[0] = s.start < 120 ? 1 : 0
            f[1] = s.start < 600 ? 1 : 0
            f[2] = s.end > duration - 180 ? 1 : 0
            f[3] = s.end > duration - 600 ? 1 : 0
            let gb = i > 0 ? s.start - sentences[i - 1].end : 9
            let ga = i + 1 < sentences.count ? sentences[i + 1].start - s.end : 9
            f[4 + bucket(gb, [0.2, 0.5, 1.0, 2.0])] = 1
            f[9 + bucket(ga, [0.2, 0.5, 1.0, 2.0])] = 1
            let length = max(0.3, s.end - s.start)
            f[14 + bucket(n / length, [1.5, 2.5, 3.2, 4.0])] = 1
            f[19] = Float(min(1.0, n / 30.0))
            f[20] = Float(s.start / max(1.0, duration))
            f[21] = 1
            return f
        }
    }

    // MARK: Windows

    /// [first, last) sentence ranges of at most `room` word-pieces, each
    /// starting about halfway through the one before (tagger.py `windows`).
    static func windows(_ lengths: [Int], room: Int) -> [Range<Int>] {
        let n = lengths.count
        var out: [Range<Int>] = []
        var s = 0
        while s < n {
            var total = 0, e = s
            while e < n, total + lengths[e] <= room { total += lengths[e]; e += 1 }
            if e == s { e = s + 1 }
            out.append(s..<e)
            if e >= n { break }
            let half = Double(total) / 2
            var acc = 0, next = s
            while next < e, Double(acc + lengths[next]) <= half { acc += lengths[next]; next += 1 }
            s = max(s + 1, next)
        }
        return out
    }

    /// For every sentence, the window it sits most centrally in.
    static func centreWindow(_ windows: [Range<Int>], lengths: [Int]) -> [Int] {
        var best = [(window: Int, margin: Double)](repeating: (-1, -1), count: lengths.count)
        for (w, range) in windows.enumerated() {
            let total = Double(range.reduce(0) { $0 + lengths[$1] })
            var acc = 0.0
            for i in range {
                let L = Double(lengths[i])
                let margin = min(acc + L / 2, total - acc - L / 2)
                if margin > best[i].margin { best[i] = (w, margin) }
                acc += L
            }
        }
        return best.map(\.window)
    }

    // MARK: Reading

    /// The probability of each label (`SentenceTagger.labels` order) for
    /// every sentence, by this one reader (through `head`, or its own).
    func probabilities(_ sentences: [Sentence], head: ReaderHead? = nil) -> [[Double]] {
        readings(sentences, head: head) ?? []
    }

    /// Pass 90: each sentence's probabilities, or nil when this reader couldn't read the episode (its Neural Engine
    /// model failed to load or returned non-finite states): the ensemble then reads without it.
    func readings(_ sentences: [Sentence], head: ReaderHead? = nil) -> [[Double]]? {
        let use = head ?? baseHead
        let rows = features(sentences)
        guard rows.allSatisfy({ !$0.isEmpty }) else { return nil }
        return rows.map { use.probabilities($0) }
    }

    /// Pass 38: each sentence as this reader's head sees it — its summary
    /// (`hidden` numbers, the mean of its word-pieces' last states, read
    /// with the conversation either side) and its `nfeat` side facts. What
    /// the on-device learner trains the head on.
    func features(_ sentences: [Sentence], only: Set<Int>? = nil) -> [[Float]] {
        guard !sentences.isEmpty else { return [] }
        let cap = config.sent_cap
        let ids = sentences.map { s -> [Int32] in
            let p = pieces(s.text)
            return p.isEmpty ? [Int32(config.unk_id)] : Array(p.prefix(cap))
        }
        let lengths = ids.map(\.count)
        let side = Self.sideFeatures(sentences, count: config.nfeat)
        let wins = Self.windows(lengths, room: config.maxlen - 2)
        let centre = Self.centreWindow(wins, lengths: lengths)
        var out = [[Float]](repeating: only == nil ? [Float](repeating: 0, count: config.hidden + config.nfeat) : [],
                            count: sentences.count)
        for (w, range) in wins.enumerated() {
            // Pass 38: the learner asks for a few sentences; a window none
            // of them sits in is skipped (their entries stay empty).
            let wanted = range.filter { centre[$0] == w && (only?.contains($0) ?? true) }
            guard !wanted.isEmpty else { continue }
            var tokens: [Int32] = [Int32(config.cls_id)]
            var spans: [Int: Range<Int>] = [:]
            for i in range {
                spans[i] = tokens.count..<(tokens.count + ids[i].count)
                tokens += ids[i]
            }
            tokens.append(Int32(config.sep_id))
            let cpuStart = ReaderPacing.cpuSeconds(), wallStart = Date.now
            let hidden = encode(tokens)
            ReaderPacing.rest(after: cpuStart, wallStart: wallStart)
            guard hidden.count == tokens.count * config.hidden else {
                // Pass 90: the Neural Engine encoder failed: these sentences stay empty, which the ensemble and the
                // learner both read as "no answer from this reader".
                for i in wanted { out[i] = [] }
                continue
            }
            for i in wanted {
                guard let span = spans[i] else { continue }
                out[i] = pool(hidden, span: span) + side[i]
            }
        }
        return out
    }

    /// The head shipped with this reader.
    var baseHead: ReaderHead {
        ReaderHead(inputs: config.hidden + config.nfeat, mid: config.mid, outputs: Self.labels.count,
                   midWeight: tensor("mid.weight"), midBias: tensor("mid.bias"),
                   outWeight: tensor("out.weight"), outBias: tensor("out.bias"))
    }

    /// Which reader this is — the SHA-256 of its weights file (the first 16
    /// bytes, hex), as `tagger.py anchor` stamps it — so a head learned for
    /// it is never applied to another reader's summaries.
    let identity: String

    // MARK: The transformer (ELECTRA / BERT encoder), on the CPU

    private func tensor(_ name: String) -> [Float] { t[name] ?? [] }

    /// y[rows × outDim] = x[rows × inDim] · W + b, W kept in × out (see
    /// `init`).
    private static func linear(_ x: [Float], rows: Int, inDim: Int, weight: [Float], bias: [Float], outDim: Int) -> [Float] {
        var y = [Float](repeating: 0, count: rows * outDim)
        vDSP_mmul(x, 1, weight, 1, &y, 1, vDSP_Length(rows), vDSP_Length(outDim), vDSP_Length(inDim))
        y.withUnsafeMutableBufferPointer { yp in
            bias.withUnsafeBufferPointer { bp in
                for r in 0..<rows {
                    let row = yp.baseAddress! + r * outDim
                    vDSP_vadd(row, 1, bp.baseAddress!, 1, row, 1, vDSP_Length(outDim))
                }
            }
        }
        return y
    }

    private static func layerNorm(_ x: inout [Float], rows: Int, dim: Int, gamma: [Float], beta: [Float], eps: Float) {
        let n = vDSP_Length(dim)
        x.withUnsafeMutableBufferPointer { xp in
            gamma.withUnsafeBufferPointer { gp in
                beta.withUnsafeBufferPointer { bp in
                    for r in 0..<rows {
                        let row = xp.baseAddress! + r * dim
                        var mean: Float = 0
                        vDSP_meanv(row, 1, &mean, n)
                        var negative = -mean
                        vDSP_vsadd(row, 1, &negative, row, 1, n)
                        var squares: Float = 0
                        vDSP_svesq(row, 1, &squares, n)
                        var scale = 1 / (squares / Float(dim) + eps).squareRoot()
                        vDSP_vsmul(row, 1, &scale, row, 1, n)
                        vDSP_vma(row, 1, gp.baseAddress!, 1, bp.baseAddress!, 1, row, 1, n)
                    }
                }
            }
        }
    }

    /// GELU with the error function (as PyTorch's default), erf from
    /// Abramowitz & Stegun 7.1.26 (error under 1.5e-7).
    private static func gelu(_ x: inout [Float]) {
        let n = x.count
        var z = [Float](repeating: 0, count: n)
        var e = [Float](repeating: 0, count: n)
        for i in 0..<n { let u = x[i] * 0.707_106_78; z[i] = -u * u }
        var count = Int32(n)
        e.withUnsafeMutableBufferPointer { ep in z.withUnsafeBufferPointer { zp in vvexpf(ep.baseAddress!, zp.baseAddress!, &count) } }
        for i in 0..<n {
            let u = x[i] * 0.707_106_78
            let a = abs(u)
            let k = 1 / (1 + 0.327_591_1 * a)
            let poly = k * (0.254_829_592 + k * (-0.284_496_736 + k * (1.421_413_741 + k * (-1.453_152_027 + k * 1.061_405_429))))
            var erf = 1 - poly * e[i]
            if u < 0 { erf = -erf }
            x[i] = 0.5 * x[i] * (1 + erf)
        }
    }

    private static func softmaxRows(_ p: UnsafeMutablePointer<Float>, rows: Int, cols: Int) {
        let n = vDSP_Length(cols)
        var count = Int32(cols)
        for r in 0..<rows {
            let row = p + r * cols
            var top: Float = 0
            vDSP_maxv(row, 1, &top, n)
            var negative = -top
            vDSP_vsadd(row, 1, &negative, row, 1, n)
            vvexpf(row, row, &count)
            var total: Float = 0
            vDSP_sve(row, 1, &total, n)
            vDSP_vsdiv(row, 1, &total, row, 1, n)
        }
    }

    private func attention(q: [Float], k: [Float], v: [Float], rows T: Int) -> [Float] {
        let H = config.hidden, heads = config.heads, dh = H / heads
        var context = [Float](repeating: 0, count: T * H)
        var scores = [Float](repeating: 0, count: T * T)
        var qh = [Float](repeating: 0, count: T * dh), kh = qh, vh = qh, kt = qh, ch = qh
        var scale = 1 / Float(dh).squareRoot()
        let t = vDSP_Length(T), d = vDSP_Length(dh), h = vDSP_Length(H)
        for head in 0..<heads {
            // This head's columns, as contiguous T × dh matrices.
            q.withUnsafeBufferPointer { vDSP_mmov($0.baseAddress! + head * dh, &qh, d, t, h, d) }
            k.withUnsafeBufferPointer { vDSP_mmov($0.baseAddress! + head * dh, &kh, d, t, h, d) }
            v.withUnsafeBufferPointer { vDSP_mmov($0.baseAddress! + head * dh, &vh, d, t, h, d) }
            vDSP_mtrans(kh, 1, &kt, 1, d, t)
            vDSP_mmul(qh, 1, kt, 1, &scores, 1, t, t, d)
            scores.withUnsafeMutableBufferPointer { sp in
                vDSP_vsmul(sp.baseAddress!, 1, &scale, sp.baseAddress!, 1, vDSP_Length(T * T))
                Self.softmaxRows(sp.baseAddress!, rows: T, cols: T)
            }
            vDSP_mmul(scores, 1, vh, 1, &ch, 1, t, d, t)
            context.withUnsafeMutableBufferPointer { vDSP_mmov(ch, $0.baseAddress! + head * dh, d, t, d, h) }
        }
        return context
    }

    /// The last layer's state of every word-piece of one window.
    private func encode(_ tokens: [Int32]) -> [Float] {
        if let neural { return neural.hiddenStates(tokens) ?? [] }
        if isModern { return encodeModern(tokens) }
        let T = tokens.count, E = config.emb_size, H = config.hidden, I = config.intermediate
        let eps = config.ln_eps
        let word = tensor("embeddings.word_embeddings.weight")
        let position = tensor("embeddings.position_embeddings.weight")
        let type = tensor("embeddings.token_type_embeddings.weight")
        var x = [Float](repeating: 0, count: T * E)
        for (i, id) in tokens.enumerated() {
            let w = Int(id) * E, p = min(i, config.max_pos - 1) * E
            for j in 0..<E { x[i * E + j] = word[w + j] + position[p + j] + type[j] }
        }
        Self.layerNorm(&x, rows: T, dim: E, gamma: tensor("embeddings.LayerNorm.weight"),
                       beta: tensor("embeddings.LayerNorm.bias"), eps: eps)
        if E != H || t["embeddings_project.weight"] != nil {
            x = Self.linear(x, rows: T, inDim: E, weight: tensor("embeddings_project.weight"),
                            bias: tensor("embeddings_project.bias"), outDim: H)
        }
        for l in 0..<config.layers {
            let p = "encoder.layer.\(l)."
            let q = Self.linear(x, rows: T, inDim: H, weight: tensor(p + "attention.self.query.weight"),
                                bias: tensor(p + "attention.self.query.bias"), outDim: H)
            let k = Self.linear(x, rows: T, inDim: H, weight: tensor(p + "attention.self.key.weight"),
                                bias: tensor(p + "attention.self.key.bias"), outDim: H)
            let v = Self.linear(x, rows: T, inDim: H, weight: tensor(p + "attention.self.value.weight"),
                                bias: tensor(p + "attention.self.value.bias"), outDim: H)
            let context = attention(q: q, k: k, v: v, rows: T)
            var a = Self.linear(context, rows: T, inDim: H, weight: tensor(p + "attention.output.dense.weight"),
                                bias: tensor(p + "attention.output.dense.bias"), outDim: H)
            a = vDSP.add(a, x)
            Self.layerNorm(&a, rows: T, dim: H, gamma: tensor(p + "attention.output.LayerNorm.weight"),
                           beta: tensor(p + "attention.output.LayerNorm.bias"), eps: eps)
            var inner = Self.linear(a, rows: T, inDim: H, weight: tensor(p + "intermediate.dense.weight"),
                                    bias: tensor(p + "intermediate.dense.bias"), outDim: I)
            Self.gelu(&inner)
            var o = Self.linear(inner, rows: T, inDim: I, weight: tensor(p + "output.dense.weight"),
                                bias: tensor(p + "output.dense.bias"), outDim: H)
            o = vDSP.add(o, a)
            Self.layerNorm(&o, rows: T, dim: H, gamma: tensor(p + "output.LayerNorm.weight"),
                           beta: tensor(p + "output.LayerNorm.bias"), eps: eps)
            x = o
        }
        return x
    }

    /// A sentence's summary: the mean of its word-pieces' last states.
    private func pool(_ hidden: [Float], span: Range<Int>) -> [Float] {
        let H = config.hidden
        var z = [Float](repeating: 0, count: H)
        for r in span { for j in 0..<H { z[j] += hidden[r * H + j] } }
        let n = Float(max(1, span.count))
        for j in 0..<H { z[j] /= n }
        return z
    }

    static func linearRows(_ x: [Float], rows: Int, inDim: Int, weight: [Float], bias: [Float], outDim: Int) -> [Float] {
        linear(x, rows: rows, inDim: inDim, weight: weight, bias: bias, outDim: outDim)
    }

    static func geluInPlace(_ x: inout [Float]) { gelu(&x) }

    // MARK: Pass 81 — the ModernBERT encoder (Ettin-68M), on the CPU
    //
    // jhu-clsp/ettin-encoder-68m as tagger.py fine-tunes it: token table → LayerNorm (no bias); 19 pre-norm layers
    // (layer 0 has no attention norm), each Wqkv → rotary positions → attention → Wo, then LayerNorm → Wi → GELU(first
    // half) × second half → Wo; every `global_every`-th layer (0, 3, 6, …) reads the whole window, the others only
    // tokens within ±local_window/2; a final LayerNorm. No biases anywhere. Matrices go through BLAS with strides into
    // the packed Wqkv rows, so no head is copied out.

    /// y[rows × out] = x[rows × in] · W (W kept in × out), BLAS (multi-threaded, AMX on Apple silicon).
    private static func matmul(_ x: UnsafePointer<Float>, rows: Int, inDim: Int, _ w: UnsafePointer<Float>, outDim: Int,
                               into y: UnsafeMutablePointer<Float>) {
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, Int32(rows), Int32(outDim), Int32(inDim), 1,
                    x, Int32(inDim), w, Int32(outDim), 0, y, Int32(outDim))
    }

    private static func layerNormNoBias(_ x: UnsafeMutablePointer<Float>, into y: UnsafeMutablePointer<Float>,
                                        rows: Int, dim: Int, gamma: [Float], eps: Float) {
        let n = vDSP_Length(dim)
        gamma.withUnsafeBufferPointer { gp in
            for r in 0..<rows {
                let src = x + r * dim, dst = y + r * dim
                var mean: Float = 0
                vDSP_meanv(src, 1, &mean, n)
                var negative = -mean
                vDSP_vsadd(src, 1, &negative, dst, 1, n)
                var squares: Float = 0
                vDSP_svesq(dst, 1, &squares, n)
                var scale = 1 / (squares / Float(dim) + eps).squareRoot()
                vDSP_vsmul(dst, 1, &scale, dst, 1, n)
                vDSP_vmul(dst, 1, gp.baseAddress!, 1, dst, 1, n)
            }
        }
    }

    /// Rotary positions on q and k of every head, in place in the packed [T × 3H] Wqkv output (rotate-half form:
    /// dimension j pairs with j + dh/2).
    private static func rotary(_ qkv: UnsafeMutablePointer<Float>, rows T: Int, hidden H: Int, heads: Int, theta: Double) {
        let dh = H / heads, half = dh / 2
        var inv = [Double](repeating: 0, count: half)
        for j in 0..<half { inv[j] = 1 / pow(theta, Double(2 * j) / Double(dh)) }
        var cosT = [Float](repeating: 0, count: half), sinT = cosT
        for p in 0..<T {
            for j in 0..<half {
                let a = Double(p) * inv[j]
                cosT[j] = Float(cos(a)); sinT[j] = Float(sin(a))
            }
            for part in 0..<2 {                       // q, then k
                let row = qkv + p * 3 * H + part * H
                for h in 0..<heads {
                    let v = row + h * dh
                    for j in 0..<half {
                        let x1 = v[j], x2 = v[j + half]
                        v[j] = x1 * cosT[j] - x2 * sinT[j]
                        v[j + half] = x2 * cosT[j] + x1 * sinT[j]
                    }
                }
            }
        }
    }

    /// Softmax of `rows` rows of `cols`, keeping only columns [lo(r), hi(r)) of each (others 0).
    private static func softmaxBand(_ p: UnsafeMutablePointer<Float>, rows: Int, cols: Int, band: (Int) -> Range<Int>) {
        for r in 0..<rows {
            let row = p + r * cols
            let keep = band(r)
            for c in 0..<keep.lowerBound { row[c] = 0 }
            for c in keep.upperBound..<cols { row[c] = 0 }
            let start = row + keep.lowerBound, n = vDSP_Length(keep.count)
            var top: Float = 0
            vDSP_maxv(start, 1, &top, n)
            var negative = -top
            vDSP_vsadd(start, 1, &negative, start, 1, n)
            var count = Int32(keep.count)
            vvexpf(start, start, &count)
            var total: Float = 0
            vDSP_sve(start, 1, &total, n)
            vDSP_vsdiv(start, 1, &total, start, 1, n)
        }
    }

    /// Attention of every head over the packed, rotated Wqkv rows → context [T × H]. Local layers: query blocks of 64
    /// against their keys within ±reach (exactly the band, as tagger.py's ATTN=banded and the stock mask).
    private func attentionModern(_ qkv: UnsafePointer<Float>, rows T: Int, reach: Int?, into context: UnsafeMutablePointer<Float>) {
        let H = config.hidden, heads = config.heads, dh = H / heads
        let scale = 1 / Float(dh).squareRoot()
        // Query blocks: 64 rows against their band (local), 256 rows against every key (global) — a global layer's
        // scores are 256 × T per head, not T × T (16 MB a head at 2,048 tokens).
        let block = reach == nil ? 256 : 64
        let ld = Int32(3 * H)
        DispatchQueue.concurrentPerform(iterations: heads) { h in
            var scores = [Float](repeating: 0, count: reach == nil ? block * T : block * (block + 2 * (reach ?? 0)))
            scores.withUnsafeMutableBufferPointer { sp in
                let S = sp.baseAddress!
                var qs = 0
                while qs < T {
                    let qe = min(T, qs + block)
                    let ks = reach.map { max(0, qs - $0) } ?? 0
                    let ke = reach.map { min(T, qe + $0) } ?? T
                    let m = qe - qs, n = ke - ks
                    cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(m), Int32(n), Int32(dh), scale,
                                qkv + qs * 3 * H + h * dh, ld, qkv + ks * 3 * H + H + h * dh, ld, 0, S, Int32(n))
                    Self.softmaxBand(S, rows: m, cols: n) { r in
                        guard let reach else { return 0..<n }
                        let q = qs + r
                        return (max(ks, q - reach) - ks)..<(min(ke, q + reach + 1) - ks)
                    }
                    cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, Int32(m), Int32(dh), Int32(n), 1,
                                S, Int32(n), qkv + ks * 3 * H + 2 * H + h * dh, ld, 0, context + qs * H + h * dh, Int32(H))
                    qs = qe
                }
            }
        }
    }

    /// A float16 encoder matrix widened for use.
    private func wide(_ name: String) -> [Float] {
        guard let h = half[name] else { return tensor(name) }
        var out = [Float](repeating: 0, count: h.count)
        h.withUnsafeBufferPointer { hp in
            out.withUnsafeMutableBufferPointer { op in
                var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: hp.baseAddress!), height: 1,
                                        width: vImagePixelCount(h.count), rowBytes: h.count * 2)
                var dst = vImage_Buffer(data: op.baseAddress!, height: 1, width: vImagePixelCount(h.count), rowBytes: h.count * 4)
                vImageConvert_Planar16FtoPlanarF(&src, &dst, 0)
            }
        }
        return out
    }

    /// The last layer's state of every token of one window (ModernBERT).
    private func encodeModern(_ tokens: [Int32]) -> [Float] {
        let T = tokens.count, H = config.hidden, I = config.intermediate
        let eps = config.ln_eps, every = max(1, config.global_every ?? 3)
        let reach = (config.local_window ?? 128) / 2
        var x = [Float](repeating: 0, count: T * H)
        tokenTable.withUnsafeBytes { raw in
            let tp = raw.bindMemory(to: UInt16.self)
            x.withUnsafeMutableBufferPointer { xp in
                for (i, id) in tokens.enumerated() {
                    var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: tp.baseAddress! + Int(id) * H),
                                            height: 1, width: vImagePixelCount(H), rowBytes: H * 2)
                    var dst = vImage_Buffer(data: xp.baseAddress! + i * H, height: 1, width: vImagePixelCount(H), rowBytes: H * 4)
                    vImageConvert_Planar16FtoPlanarF(&src, &dst, 0)
                }
            }
        }
        var normed = [Float](repeating: 0, count: T * H)
        var qkv = [Float](repeating: 0, count: T * 3 * H)
        var context = [Float](repeating: 0, count: T * H)
        var out = [Float](repeating: 0, count: T * H)
        var inner = [Float](repeating: 0, count: T * 2 * I)
        var gated = [Float](repeating: 0, count: T * I)
        x.withUnsafeMutableBufferPointer { xb in
            let xp = xb.baseAddress!
            normed.withUnsafeMutableBufferPointer { nb in
                Self.layerNormNoBias(xp, into: nb.baseAddress!, rows: T, dim: H, gamma: tensor("embeddings.norm.weight"), eps: eps)
            }
            xp.update(from: normed, count: T * H)
            for l in 0..<config.layers {
                let p = "layers.\(l)."
                let global = l % every == 0
                normed.withUnsafeMutableBufferPointer { nb in
                    if l == 0 { nb.baseAddress!.update(from: xp, count: T * H) }
                    else { Self.layerNormNoBias(xp, into: nb.baseAddress!, rows: T, dim: H, gamma: tensor(p + "attn_norm.weight"), eps: eps) }
                }
                let wqkv = wide(p + "attn.Wqkv.weight")
                qkv.withUnsafeMutableBufferPointer { qb in
                    Self.matmul(normed, rows: T, inDim: H, wqkv, outDim: 3 * H, into: qb.baseAddress!)
                    Self.rotary(qb.baseAddress!, rows: T, hidden: H, heads: config.heads,
                                theta: (global ? config.rope_global : config.rope_local) ?? 160_000)
                }
                qkv.withUnsafeBufferPointer { qb in
                    context.withUnsafeMutableBufferPointer { cb in
                        attentionModern(qb.baseAddress!, rows: T, reach: global ? nil : reach, into: cb.baseAddress!)
                    }
                }
                let wo = wide(p + "attn.Wo.weight")
                out.withUnsafeMutableBufferPointer { ob in
                    Self.matmul(context, rows: T, inDim: H, wo, outDim: H, into: ob.baseAddress!)
                    vDSP_vadd(xp, 1, ob.baseAddress!, 1, xp, 1, vDSP_Length(T * H))
                }
                normed.withUnsafeMutableBufferPointer { nb in
                    Self.layerNormNoBias(xp, into: nb.baseAddress!, rows: T, dim: H, gamma: tensor(p + "mlp_norm.weight"), eps: eps)
                }
                let wi = wide(p + "mlp.Wi.weight")
                inner.withUnsafeMutableBufferPointer { ib in
                    Self.matmul(normed, rows: T, inDim: H, wi, outDim: 2 * I, into: ib.baseAddress!)
                }
                // GELU of the first half of each row times the second half.
                inner.withUnsafeBufferPointer { ib in
                    gated.withUnsafeMutableBufferPointer { gb in
                        vDSP_mmov(ib.baseAddress!, gb.baseAddress!, vDSP_Length(I), vDSP_Length(T), vDSP_Length(2 * I), vDSP_Length(I))
                    }
                }
                Self.gelu(&gated)
                inner.withUnsafeBufferPointer { ib in
                    gated.withUnsafeMutableBufferPointer { gb in
                        for r in 0..<T {
                            vDSP_vmul(gb.baseAddress! + r * I, 1, ib.baseAddress! + r * 2 * I + I, 1, gb.baseAddress! + r * I, 1, vDSP_Length(I))
                        }
                    }
                }
                let wo2 = wide(p + "mlp.Wo.weight")
                out.withUnsafeMutableBufferPointer { ob in
                    Self.matmul(gated, rows: T, inDim: I, wo2, outDim: H, into: ob.baseAddress!)
                    vDSP_vadd(xp, 1, ob.baseAddress!, 1, xp, 1, vDSP_Length(T * H))
                }
            }
            normed.withUnsafeMutableBufferPointer { nb in
                Self.layerNormNoBias(xp, into: nb.baseAddress!, rows: T, dim: H, gamma: tensor("final_norm.weight"), eps: eps)
            }
        }
        return normed
    }
}

/// Pass 81: the Ettin reader's tokenizer — Hugging Face's byte-level BPE as `tokenizer.json` describes it (NFC; added
/// tokens split out first, longest match leftmost; GPT-2's pre-tokenizing pattern; bytes as GPT-2's printable
/// characters; merges by rank). `tagger.py` tokenizes each sentence alone with no special tokens; an empty sentence
/// is [UNK] (SentenceTagger.features). Checked id for id against the Python tokenizer on every benchmark sentence
/// (`build/p81/parity`).
struct ByteBPE: @unchecked Sendable {
    private let vocab: [String: Int32]
    private let ranks: [String: Int]
    private let added: [(String, Int32)]           // longest first
    private let byteChar: [Character]
    private let pattern: NSRegularExpression

    init?(json: Data) {
        struct File: Decodable { var vocab: [String?]; var merges: [String]; var added: [AddedToken] }
        struct AddedToken: Decodable {
            var content: String; var id: Int
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                content = try c.decode(String.self); id = try c.decode(Int.self)
            }
        }
        guard let f = try? JSONDecoder().decode(File.self, from: json),
              let re = try? NSRegularExpression(pattern: #"'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+"#)
        else { return nil }
        var v: [String: Int32] = [:]
        for (i, t) in f.vocab.enumerated() { if let t { v[t] = Int32(i) } }
        var r: [String: Int] = [:]
        for (i, m) in f.merges.enumerated() where r[m] == nil { r[m] = i }
        vocab = v
        ranks = r
        added = f.added.map { ($0.content, Int32($0.id)) }.sorted { $0.0.count > $1.0.count }
        // GPT-2's bytes_to_unicode: printable bytes stand for themselves, the rest map to 256, 257, ….
        var chars = [Character](repeating: " ", count: 256)
        var n = 0
        for b in 0..<256 {
            if (33...126).contains(b) || (161...172).contains(b) || (174...255).contains(b) {
                chars[b] = Character(Unicode.Scalar(UInt8(b)))
            } else {
                chars[b] = Character(Unicode.Scalar(UInt32(256 + n))!); n += 1
            }
        }
        byteChar = chars
        pattern = re
    }

    func encode(_ text: String) -> [Int32] {
        let normal = text.precomposedStringWithCanonicalMapping
        var ids: [Int32] = []
        var cache: [String: [Int32]] = [:]
        var rest = Substring(normal)
        while !rest.isEmpty {
            // The leftmost added token (longest at that place), else the whole rest.
            var hit: (Range<Substring.Index>, Int32)?
            for (content, id) in added {
                if let r = rest.range(of: content), hit == nil || r.lowerBound < hit!.0.lowerBound {
                    hit = (r, id)
                }
            }
            let plain = hit.map { rest[rest.startIndex..<$0.0.lowerBound] } ?? rest
            if !plain.isEmpty { ids += words(String(plain), cache: &cache) }
            guard let (range, id) = hit else { break }
            ids.append(id)
            rest = rest[range.upperBound...]
        }
        return ids
    }

    private func words(_ text: String, cache: inout [String: [Int32]]) -> [Int32] {
        let ns = text as NSString
        var ids: [Int32] = []
        for m in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let piece = ns.substring(with: m.range)
            if let known = cache[piece] { ids += known; continue }
            let mapped = piece.utf8.map { String(byteChar[Int($0)]) }
            let out = bpe(mapped)
            cache[piece] = out
            ids += out
        }
        return ids
    }

    private func bpe(_ start: [String]) -> [Int32] {
        var symbols = start
        while symbols.count > 1 {
            var best = Int.max, at = -1
            for i in 0..<(symbols.count - 1) {
                if let r = ranks[symbols[i] + " " + symbols[i + 1]], r < best { best = r; at = i }
            }
            guard at >= 0 else { break }
            let a = symbols[at], b = symbols[at + 1]
            var merged: [String] = []
            merged.reserveCapacity(symbols.count)
            var i = 0
            while i < symbols.count {
                if i + 1 < symbols.count, symbols[i] == a, symbols[i + 1] == b {
                    merged.append(a + b); i += 2
                } else { merged.append(symbols[i]); i += 1 }
            }
            symbols = merged
        }
        return symbols.compactMap { vocab[$0] }
    }
}

/// Pass 38: a reader's head — its summary and side facts (`inputs`) to a
/// `mid`-wide layer, GELU, then the six labels. Weights kept in × out, as
/// `SentenceTagger.linear` multiplies by. The shipped one is the reader's
/// own; `OnDeviceReaderLearner` trains a copy on this iPhone.
struct ReaderHead: Sendable, Equatable {
    var inputs: Int
    var mid: Int
    var outputs: Int
    var midWeight: [Float]
    var midBias: [Float]
    var outWeight: [Float]
    var outBias: [Float]

    var parameterCount: Int { midWeight.count + midBias.count + outWeight.count + outBias.count }

    /// Logits for `rows` feature vectors laid end to end.
    func logits(_ z: [Float], rows: Int) -> (hidden: [Float], preActivation: [Float], logits: [Float]) {
        let pre = SentenceTagger.linearRows(z, rows: rows, inDim: inputs, weight: midWeight, bias: midBias, outDim: mid)
        var hidden = pre
        SentenceTagger.geluInPlace(&hidden)
        let out = SentenceTagger.linearRows(hidden, rows: rows, inDim: mid, weight: outWeight, bias: outBias, outDim: outputs)
        return (hidden, pre, out)
    }

    func probabilities(_ z: [Float]) -> [Double] {
        let l = logits(z, rows: 1).logits.map(Double.init)
        let top = l.max() ?? 0
        let e = l.map { exp($0 - top) }
        let total = e.reduce(0, +)
        return e.map { $0 / total }
    }
}

/// Pass 57: the loaded readers, held while they're in use and let go after
/// `SentenceTagger.idleRelease` seconds without a new reading.
final class ReaderCache: @unchecked Sendable {
    static let shared = ReaderCache()
    private let lock = NSLock()
    private var held: [SentenceTagger]?
    private var lastUse = Date.distantPast
    private var loadCount = 0

    /// Pass 66 audit: the four Readers' ~220 MB stayed for a minute after a
    /// reading — through the model load that usually follows it in the same
    /// job — and through memory warnings. Both now let them go (a reading
    /// under way keeps its own references; the next one loads them again).
    init() {
        #if canImport(UIKit)
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil, queue: nil) { [weak self] _ in self?.releaseNow() }
        #endif
    }

    func releaseNow() { lock.withLock { held = nil } }
    /// How many times the readers were loaded (tests).
    var loads: Int { lock.withLock { loadCount } }

    /// `wanted`: how many there should be. Pass 98: fewer are read with, but not held, so the next reading tries again.
    func readers(wanted: Int = 0, load: () -> [SentenceTagger]) -> [SentenceTagger] {
        let readers: [SentenceTagger] = lock.withLock {
            lastUse = Date()
            if let held { return held }
            let fresh = load()
            held = fresh.count < wanted ? nil : fresh
            loadCount += 1
            return fresh
        }
        let grace = SentenceTagger.idleRelease
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + grace + 0.5) { [weak self] in
            self?.releaseIfIdle(after: grace)
        }
        return readers
    }

    /// Lets the readers go when nothing has asked for them for `after` seconds.
    func releaseIfIdle(after: TimeInterval, now: Date = Date()) {
        lock.withLock {
            if now.timeIntervalSince(lastUse) >= after { held = nil }
        }
    }

    var isHolding: Bool { lock.withLock { held != nil } }
}

/// Pass 38: the heads this iPhone has learned, read by every reading
/// (`SentenceTagger.probabilities`) from any thread.
enum LearnedReaderHeads {
    struct Heads: Sendable {
        /// Per reader: the identity of the reader it was learned on, and the head.
        var heads: [(base: String, head: ReaderHead)]
        /// Pass 93: found by the reader's identity, not its place in the list: a reader added or removed since the
        /// head was learned moves the places, and a reader the learner can't check has no head here at all.
        func head(base: String) -> ReaderHead? { heads.first { $0.base == base }?.head }
    }
    /// The learner's file of heads ("PSRH", version 1, JSON header length,
    /// header, then each head's float32 tensors: mid weight, mid bias, out
    /// weight, out bias). Here, with the readers, so the detection lab can
    /// read a learned head too (`LAB_HEADS`).
    static func decode(_ data: Data) -> [(base: String, head: ReaderHead)]? {
        struct Entry: Codable { var base: String; var inputs: Int; var mid: Int; var outputs: Int }
        guard data.count > 12, data.prefix(4) == Data("PSRH".utf8) else { return nil }
        let length = Int(data.subdata(in: 8..<12).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        guard data.count >= 12 + length,
              let entries = try? JSONDecoder().decode([Entry].self, from: data.subdata(in: 12..<(12 + length))) else { return nil }
        var offset = 12 + length
        func floats(_ count: Int) -> [Float]? {
            let bytes = count * 4
            guard offset + bytes <= data.count else { return nil }
            let out = data.subdata(in: offset..<(offset + bytes)).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            offset += bytes
            return out
        }
        var heads: [(base: String, head: ReaderHead)] = []
        for e in entries {
            guard let w1 = floats(e.inputs * e.mid), let b1 = floats(e.mid),
                  let w2 = floats(e.mid * e.outputs), let b2 = floats(e.outputs) else { return nil }
            heads.append((e.base, ReaderHead(inputs: e.inputs, mid: e.mid, outputs: e.outputs,
                                             midWeight: w1, midBias: b1, outWeight: w2, outBias: b2)))
        }
        return heads
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stored: Heads?
    static var current: Heads? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}


/// Pass 87: the Reader read flat out whenever it ran — every head of every
/// layer on its own core — and off screen that is what iOS stopped: his
/// 3–11 Dec MetricKit reports show 90 s of CPU in 98–179 s, every stack in
/// the Reader's matrix products (`cpuExceptionDiagnostics` ×14), and two of
/// those runs ended the app (`cumulativeCPUResourceLimitExitCount` 2, 8 Dec),
/// taking playback with it. While PodSkipper isn't the app on screen each
/// 2,048-token window is followed by a rest long enough to keep the whole
/// app at `share` of one core — the CPU models' `CPUBudget` rule, which has
/// kept them under the limit since Pass 27. On screen, and in the overnight
/// task on a charger (where iOS lifts the limit), it reads at full speed.
enum ReaderPacing {
    /// CPU-seconds per wall second, the whole app counted, while paced.
    static let share = 0.4
    /// The longest single rest, so one slow window can't park the read. iOS ends a background app that uses over 80% of a
    /// core for a minute: with 30 s here, a window of more than 21 CPU-seconds went past that (6 s on four cores: 88%).
    /// At 60 s it holds up to 43, and a longer rest adds nothing (Pass 93).
    static let maxRest: Double = 60

    private static let lock = NSLock()
    nonisolated(unsafe) private static var pacedNow = false

    static var paced: Bool {
        get { lock.withLock { pacedNow } }
        set { lock.withLock { pacedNow = newValue } }
    }

    /// The app's CPU time so far, every thread counted.
    static func cpuSeconds() -> Double {
        var spec = timespec()
        guard clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &spec) == 0 else { return 0 }
        return Double(spec.tv_sec) + Double(spec.tv_nsec) / 1e9
    }

    /// How long to rest after a step that took `wall` seconds while the app
    /// used `cpu` CPU-seconds.
    static func restSeconds(cpu: Double, wall: Double, paced: Bool) -> Double {
        guard paced, cpu > 0 else { return 0 }
        return min(maxRest, max(0, cpu / share - wall))
    }

    // MARK: What was used before the app was left (Pass 98)

    /// iOS reports a background app that used 90 CPU-seconds within three minutes (his 24–27 Dec exports: five times, no exit).
    /// `restSeconds` holds each step to `share`, but a read begun on screen had already used most of that at full speed and
    /// carried on after he left. So the last three minutes count too, whichever speed they ran at.
    static let span: Double = 180
    static let spanBudget: Double = 84

    struct Mark: Equatable { var at: Double; var cpu: Double }
    nonisolated(unsafe) private static var marks: [Mark] = []

    /// How long to wait at `now` until the last `span` seconds and a next step of `next` CPU-seconds fit in `spanBudget`.
    static func restToFit(_ marks: [Mark], now: Mark, next: Double) -> Double {
        let line = marks.filter { $0.at < now.at } + [now]
        let floor = now.cpu + min(max(0, next), spanBudget / 2) - spanBudget
        guard let first = line.first, first.cpu < floor else { return 0 }
        for (a, b) in zip(line, line.dropFirst()) where b.cpu >= floor {
            let part = b.cpu > a.cpu ? (floor - a.cpu) / (b.cpu - a.cpu) : 1
            return max(0, a.at + part * (b.at - a.at) + span - now.at)
        }
        return 0
    }

    static func rest(after cpuStart: Double, wallStart: Date) {
        let cpu = cpuSeconds(), wall = Date.now.timeIntervalSince(wallStart)
        let now = Mark(at: ProcessInfo.processInfo.systemUptime, cpu: cpu)
        let owed: Double = lock.withLock {
            marks.append(Mark(at: now.at - wall, cpu: cpuStart))
            marks.sort { $0.at < $1.at }
            marks.append(now)
            marks.removeAll { $0.at < now.at - span * 2 }
            return pacedNow ? min(span, restToFit(marks, now: now, next: cpu - cpuStart)) : 0
        }
        let seconds = max(owed, restSeconds(cpu: cpu - cpuStart, wall: wall, paced: paced))
        wait(seconds) { paced && !Task.isCancelled }
    }

    /// Waits in short pieces: a rest is over as soon as he opens the app or stops the read.
    static func wait(_ seconds: Double, while needed: () -> Bool) {
        let end = ProcessInfo.processInfo.systemUptime + seconds
        while needed() {
            let left = end - ProcessInfo.processInfo.systemUptime
            guard left > 0 else { return }
            Thread.sleep(forTimeInterval: min(0.5, left))
        }
    }

    #if canImport(UIKit)
    /// Follows the app on and off screen. Called once at launch.
    @MainActor static func start() {
        let center = NotificationCenter.default
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification,
                     UIApplication.didEnterBackgroundNotification, UIApplication.willEnterForegroundNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { refresh() }
            }
        }
        refresh()
    }

    /// Paced unless PodSkipper is the active app or the overnight task on a
    /// charger is running.
    @MainActor static func refresh() {
        let away = UIApplication.shared.applicationState != .active && !OvernightWindow.allowsFullSpeed
        // Pass 100: nor flat out on a warm device, unless it is a job he asked for.
        let warm = ProcessInfo.processInfo.thermalState != .nominal && ProcessingPipeline.shared.currentOrigin != .user
        paced = away || warm
    }
    #endif
}
