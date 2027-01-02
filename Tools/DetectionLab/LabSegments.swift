import Foundation

// Runs the sentence-level detector (Services/SegmentDetector.swift) on a lab
// transcript and prints its findings in the same form as LabDetect, so
// `lab.sh score` reads either.
//
// Every question and answer is kept in <transcript>.replies.json, so a change
// to one stage only asks the questions that changed. LAB_RELABEL=1 starts
// afresh. LAB_TRACE="690-800,1840-2020" prints every sentence in those
// seconds with the span that covers it.

struct Line: Codable { let text: String; let start: Double; let end: Double; var words: [TranscriptWord]? }

final class ReplyStore: @unchecked Sendable {
    private var replies: [String: String]
    private let url: URL
    private let lock = NSLock()
    private(set) var hits = 0, misses = 0
    init(url: URL, fresh: Bool) {
        self.url = url
        replies = fresh ? [:] : ((try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))) ?? [:])
    }
    func get(_ key: String) -> String? {
        lock.withLock {
            if let r = replies[key] { hits += 1; return r }
            misses += 1; return nil
        }
    }
    func set(_ key: String, _ value: String) { lock.withLock { replies[key] = value } }
    func save() { lock.withLock { try? JSONEncoder().encode(replies).write(to: url) } }
}

@main struct LabSegments {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count >= 2 else { print("usage: segments transcript.json [notes.txt] [show] [title]"); return }
        let path = args[1]
        let lines = try! JSONDecoder().decode([Line].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        let segments = lines.map { TranscriptSegment(text: $0.text, start: $0.start, end: $0.end, words: $0.words ?? []) }
        let notes = args.count >= 3 ? ((try? String(contentsOfFile: args[2], encoding: .utf8)) ?? "") : ""
        let show = args.count >= 4 ? args[3] : ""
        let title = args.count >= 5 ? args[4] : ""
        setvbuf(stdout, nil, _IONBF, 0)
        let env = ProcessInfo.processInfo.environment
        let store = ReplyStore(url: URL(fileURLWithPath: path.replacingOccurrences(of: ".json", with: ".replies.json")),
                               fresh: env["LAB_RELABEL"] != nil)
        AdDetector.replyCache = (get: { store.get($0) }, set: { store.set($0, $1) })
        // Tuning from the environment, for sweeps.
        var tuning = SegmentDetector.Tuning()
        if let v = env["LAB_SIZE"].flatMap(Int.init) { tuning.labelSize = v }
        if let v = env["LAB_STEP"].flatMap(Int.init) { tuning.labelStep = v }
        if let v = env["LAB_PAD"].flatMap(Double.init) { tuning.hitPad = v }
        if let v = env["LAB_CUEPAD"].flatMap(Double.init) { tuning.cuePad = v }
        if let v = env["LAB_WALK"].flatMap(Int.init) { tuning.walkBelow = v }
        if let v = env["LAB_PAR"].flatMap(Int.init) { tuning.parallel = v }
        // Pass 23: the fast reader. LAB_FAST=<weights> (run-four.sh hands
        // each fixture the fold that never saw its show); LAB_NOFAST=1 turns
        // it off; LAB_FASTSCREEN=off asks the model about every window again.
        if env["LAB_NOFAST"] != nil { tuning.useFast = false }
        if let v = env["LAB_FASTSCREEN"] { tuning.fastScreen = v == "off" ? nil : Double(v) }
        if let v = env["LAB_FASTVOTE"].flatMap(Double.init) { tuning.fastVote = v }
        if let v = env["LAB_FASTBOOST"].flatMap(Double.init) { tuning.fastBoost = v }
        if env["LAB_SKIPSURE"] != nil { tuning.skipSureBatches = true }
        // LAB_NOMODEL=1: every model question refused — what a locked phone
        // on battery gets.
        if env["LAB_NOMODEL"] != nil { AdDetector.simulateRefusal = true }
        // Pass 25: PodSkipper's own reader. On unless LAB_OWN=0 (the old
        // model-driven detector, for comparison). LAB_TAGGER=<weights> (a
        // fold's) or LAB_TAGPROBS=<tagger.py out-of-fold file>.
        if env["LAB_OWN"] == "0" { tuning.ownReader = false }
        if let v = env["LAB_TAGBOOST"].flatMap(Double.init) { tuning.tagBoost = v }
        if let v = env["LAB_JOINFLOOR"].flatMap(Double.init) { tuning.joinFloor = v }
        if let v = env["LAB_KEEPFLOOR"].flatMap(Double.init) { tuning.keepFloor = v }
        if let v = env["LAB_SWITCH"].flatMap(Double.init) { tuning.switchCost = v }
        if let v = env["LAB_BETWEEN"].flatMap(Double.init) { tuning.betweenCost = v }
        if let v = env["LAB_SHOWFLOOR"] { tuning.showFloor = v == "off" ? nil : Double(v) }
        if let v = env["LAB_SHOWRUN"].flatMap(Double.init) { tuning.showRunSeconds = v }
        if let v = env["LAB_LEADFLOOR"] { tuning.leadFloor = v == "off" ? nil : Double(v) }
        if let v = env["LAB_SURE"] { tuning.readerSureAd = v == "off" ? nil : Double(v) }
        if let v = env["LAB_JOKELEN"].flatMap(Double.init) { tuning.jokeAdLongest = v }
        if env["LAB_NAMEDINTRO"] == "0" { tuning.namedIntro = false }
        if let v = env["LAB_SPAN"] { tuning.spanDecoder = v == "off" ? nil : Double(v) }   // Pass 83
        if let v = env["LAB_SPANMIN"].flatMap(Double.init) { tuning.spanMinSeconds = v }
        if let v = env["LAB_SPANGAP"].flatMap(Double.init) { tuning.spanGapSeconds = v }       // Pass 87
        if let v = env["LAB_SPANGAPP"].flatMap(Double.init) { tuning.spanGapBelow = v }
        if let v = env["LAB_QUIETGAP"].flatMap(Double.init) { tuning.quietGapSeconds = v }   // Pass 98
        if let v = env["LAB_PLUGGAP"] { tuning.plugGapShow = v == "off" ? nil : Double(v) }
        if env["LAB_ENDS"] == "0" { tuning.endsWhereItSells = false }
        if let v = env["LAB_TAILWAVERS"].flatMap(Double.init) { tuning.tailWavers = v }
        if let v = env["LAB_TAILMEAN"].flatMap(Double.init) { tuning.tailMean = v }
        if let v = env["LAB_TAIL"].flatMap(Double.init) { tuning.longestTail = v }
        if env["LAB_JOKES"] == "0" { tuning.keepsJokeAds = false }
        if env["LAB_CREDITS"] == "0" { tuning.splitsAfterCredits = false }
        if env["LAB_KINDS"] == "0" { tuning.splitsKinds = false }
        if env["LAB_CREDITWORDS"] == "0" { tuning.cutsSpokenCredits = false }
        if let v = env["LAB_KINDSURE"].flatMap(Double.init) { tuning.wordlessAdSure = v }
        // Pass 82
        if let v = env["LAB_SURECORE"] { tuning.sureCore = v == "off" ? nil : Double(v) }
        if let v = env["LAB_TAILFLOOR"] { tuning.tailFloor = v == "off" ? nil : Double(v) }
        if env["LAB_PLUGTRIM"] == "0" { tuning.plugTrimReads = false }
        if env["LAB_JOINREADS"] == "0" { tuning.joinKeepsReads = false }
        if let file = env["LAB_TAGPROBS"],
           let rows = try? JSONDecoder().decode([[Double]].self, from: Data(contentsOf: URL(fileURLWithPath: file))) {
            SegmentDetector.labTagRows = rows
            FileHandle.standardError.write("reader probabilities from \(file): \(rows.count) rows\n".data(using: .utf8)!)
        }
        SegmentDetector.tuning = tuning
        // Pass 63: LAB_HEADS=<UserTaggerHead.bin> — a head learned on the
        // phone (or by the learning lab check), in use as the app uses it.
        if let file = env["LAB_HEADS"], let data = try? Data(contentsOf: URL(fileURLWithPath: file)),
           let heads = LearnedReaderHeads.decode(data) {
            LearnedReaderHeads.current = LearnedReaderHeads.Heads(heads: heads)
            FileHandle.standardError.write("learned heads from \(file): \(heads.count)\n".data(using: .utf8)!)
        }
        // Pass 81: LAB_TOKDUMP=<texts.json> <out.json> — the first reader's
        // token ids for each text (tokenizer parity with Python), then stop.
        if let file = env["LAB_TOKDUMP"], let out = env["LAB_TOKOUT"],
           let texts = try? JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: file))) {
            guard let reader = SentenceTagger.weightURLs.first.flatMap({ SentenceTagger(url: $0) }) else { print("no reader loaded"); return }
            let started = Date()
            let ids = texts.map { reader.pieces($0).map(Int.init) }
            try? JSONEncoder().encode(ids).write(to: URL(fileURLWithPath: out))
            print("tokenized \(texts.count) texts in \(String(format: "%.2f", Date().timeIntervalSince(started))) s")
            return
        }
        // LAB_TAGDUMP=<file>: the Swift reader's probabilities for every
        // sentence, for checking against tagger.py's `dump`.
        if let dump = env["LAB_TAGDUMP"] {
            let sentences = SegmentDetector.sentences(from: segments)
            let started = Date()
            guard let probabilities = SentenceTagger.probabilities(sentences) else { print("no reader loaded"); return }
            let rows = zip(sentences, probabilities).map { [$0.start, $0.end] + $1 }
            try? JSONEncoder().encode(rows).write(to: URL(fileURLWithPath: dump))
            print("wrote \(rows.count) rows to \(dump) in \(String(format: "%.2f", Date().timeIntervalSince(started))) s")
            return
        }
        // Pass 38: LAB_FEATDUMP=<file> with LAB_FEATPICK=<json list of
        // sentence start times>: each picked sentence's features as every
        // reader's head sees them ([start, reader 0's 278…, reader 1's 278…]),
        // for the on-device learner's anchor set (`tagger.py anchor`).
        if let dump = env["LAB_FEATDUMP"], let pickFile = env["LAB_FEATPICK"],
           let starts = try? JSONDecoder().decode([Double].self, from: Data(contentsOf: URL(fileURLWithPath: pickFile))) {
            let sentences = SegmentDetector.sentences(from: segments)
            let wanted = Set(starts.map { Int(($0 * 100).rounded()) })
            let picked = Set(sentences.indices.filter { wanted.contains(Int((sentences[$0].start * 100).rounded())) })
            let features = SentenceTagger.ensemble.map { $0.features(sentences, only: picked) }
            let rows = picked.sorted().map { i in [sentences[i].start] + features.flatMap { $0[i].map(Double.init) } }
            try? JSONEncoder().encode(rows).write(to: URL(fileURLWithPath: dump))
            print("wrote \(rows.count) rows to \(dump) · readers \(SentenceTagger.ensemble.map(\.identity))")
            return
        }
        FileHandle.standardError.write("fast reader: \(FastReader.shared == nil ? "none" : "loaded")\n".data(using: .utf8)!)
        // LAB_FASTDUMP=<file>: the fast reader's probabilities for every
        // sentence, as JSON, for checking against fastreader.py's (the
        // features and hash must match exactly).
        if let dump = env["LAB_FASTDUMP"], let reader = FastReader.shared {
            let sentences = SegmentDetector.sentences(from: segments)
            let probabilities = reader.probabilities(sentences)
            try? JSONEncoder().encode(probabilities).write(to: URL(fileURLWithPath: dump))
            print("wrote \(probabilities.count) rows to \(dump)")
            return
        }
        FileHandle.standardError.write("tuning \(tuning)\n".data(using: .utf8)!)
        // LAB_INSERTED=1: the cheap evidence (dai.py cuts → <key>.cheap.json:
        // the ad-free comparison plus repeated-ad fingerprints) is handed to
        // the detector as the app hands it the comparison's spans.
        var inserted: [ClosedRange<Double>] = []
        if env["LAB_INSERTED"] != nil {
            let base = path.replacingOccurrences(of: "-pub.json", with: ".json")
            if env["LAB_HISTORICAL_EVIDENCE"] == "1" {
                // Explicit historical replay only; unversioned truth/caches
                // are not accepted by the current app's evidence policy.
                let url = URL(fileURLWithPath: base.replacingOccurrences(of: ".json", with: ".cheap.json"))
                if let data = try? Data(contentsOf: url),
                   let spans = try? JSONDecoder().decode([InsertedSpan].self, from: data) {
                    inserted = spans.map { $0.start...$0.end }
                }
            } else {
                let url = URL(fileURLWithPath: base.replacingOccurrences(of: ".json", with: ".adfree.json"))
                if let data = try? Data(contentsOf: url),
                   let outcome = try? JSONDecoder().decode(AdFreeCopy.Outcome.self, from: data) {
                    inserted = AdFreeCopy.trustedInserted(outcome.inserted, policyVersion: outcome.policyVersion,
                                                         duration: segments.last?.end ?? 0).map { $0.start...$0.end }
                }
            }
            FileHandle.standardError.write("current confident inserted spans: \(inserted.count)\n".data(using: .utf8)!)
        }
        // LAB_PRODUCED=1: audio that plays again (lab-prints produced →
        // <key>.produced.json), handed over as the app hands AdPrints' result.
        var produced: [AdPrints.Produced] = []
        if env["LAB_PRODUCED"] != nil {
            struct P: Decodable { var start: Double; var end: Double; var acrossEpisodes: Bool; var known: String?; var negative: Bool?; var evidenceProvenance: String?; var evidencePolicyVersion: Int? }
            let url = URL(fileURLWithPath: path.replacingOccurrences(of: "-pub.json", with: ".json")
                .replacingOccurrences(of: ".json", with: ".produced.json"))
            if let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([P].self, from: data) {
                produced = list.map { AdPrints.Produced(start: $0.start, end: $0.end, acrossEpisodes: $0.acrossEpisodes,
                                                        known: $0.known, negative: $0.negative ?? false,
                                                        evidenceProvenance: $0.evidenceProvenance,
                                                        evidencePolicyVersion: $0.evidencePolicyVersion) }
                if env["LAB_HISTORICAL_EVIDENCE"] != "1" {
                    produced = AdPrints.detectionEvidence(produced, duration: segments.last?.end ?? 0)
                }
            }
            FileHandle.standardError.write("produced spans: \(produced.count)\n".data(using: .utf8)!)
        }
        let started = Date()
        do {
            let (findings, log) = try await SegmentDetector().detect(
                segments: segments, showTitle: show, episodeTitle: title, showNotes: notes,
                inserted: inserted, produced: produced) { p in
                    FileHandle.standardError.write("progress \(Int(p * 100)) at \(Int(Date().timeIntervalSince(started)))s\n".data(using: .utf8)!)
                }
            store.save()
            print("detection seconds:", Int(Date().timeIntervalSince(started)), "segments:", findings.count,
                  "questions asked:", store.misses, "answered from cache:", store.hits)
            let sentences = SegmentDetector.sentences(from: segments)
            for f in findings {
                print("\n[\(f.kind.rawValue)] \(SegmentDetector.clock(f.start))–\(SegmentDetector.clock(f.end)) (\(Int(f.end - f.start))s) conf \(f.confidence) edges \(f.startConfidence)/\(f.endConfidence) sponsor '\(f.sponsor)'\(f.detail.isEmpty ? "" : " class " + f.detail)\(f.insertedAtDownload ? " inserted" : "")")
                let text = sentences[f.firstSentence...f.lastSentence].map(\.text).joined(separator: " ")
                print("   " + String(text.prefix(400)))
            }
            if let trace = env["LAB_TRACE"] {
                for part in trace.split(separator: ",") {
                    let b = part.split(separator: "-").compactMap { Double($0) }
                    guard b.count == 2 else { continue }
                    print("\n---- trace \(SegmentDetector.clock(b[0]))–\(SegmentDetector.clock(b[1])) ----")
                    for (i, s) in sentences.enumerated() where s.end > b[0] && s.start < b[1] {
                        let covering = findings.first { $0.firstSentence <= i && i <= $0.lastSentence }
                        let tag = covering.map { String($0.kind.rawValue.prefix(6)) } ?? "  .   "
                        let votes = i < SegmentDetector.lastVotes.count
                            ? SegmentDetector.lastVotes[i].sorted { $0.value > $1.value }.map { "\($0.key.rawValue)\($0.value)" }.joined()
                            : ""
                        print("\(SegmentDetector.clock(s.start)) \(tag.padding(toLength: 6, withPad: " ", startingAt: 0)) \(votes.padding(toLength: 5, withPad: " ", startingAt: 0)) \(s.text.prefix(90))")
                    }
                }
            }
            print("\n---- log ----")
            log.forEach { print($0) }
        } catch { store.save(); print("error:", error) }
    }
}
