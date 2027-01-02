import XCTest
@testable import PodSkipper

/// Pass 83: where the paid reads are is decoded from the Reader in one pass (`SegmentDetector.decodeBreaks` /
/// `spanDecoded`, `Tuning.spanDecoder`), in place of the reads the stages assembled from votes, walks and word rules.
final class Pass83DecoderTests: XCTestCase {
    private func sentences(_ n: Int, length: Double = 5, gap: Double = 0.5, at: Double = 0) -> [Sentence] {
        (0..<n).map { Sentence(text: "line \($0)", start: at + Double($0) * (length + gap), end: at + Double($0) * (length + gap) + length) }
    }

    private let show = [0.97, 0.02, 0.01, 0, 0, 0]
    private let ad = [0.03, 0.95, 0.01, 0.01, 0, 0]
    private let promo = [0.03, 0.02, 0.01, 0.94, 0, 0]
    /// Banter between two reads the Reader leans to the show on, not surely (Hard v6's Tucson questions: 70–89 %).
    private let banter = [0.8, 0.2, 0, 0, 0, 0]

    func testTheBestPathIsTheBreakAndNothingAroundIt() {
        let ev = [-3.0, -3, 2, 2, 2, -3, -3]
        XCTAssertEqual(SegmentDetector.decodeBreaks(ev, tau: 1), [2...4])
        // Opening a break must pay for itself: two lines worth 2 each don't pay a 5.
        XCTAssertEqual(SegmentDetector.decodeBreaks([-3, 2, 2, -3], tau: 5), [])
        XCTAssertEqual(SegmentDetector.decodeBreaks([-3, 2, 2, -3], tau: 3.9), [1...2])
        // A break may run to the end, and may start the episode.
        XCTAssertEqual(SegmentDetector.decodeBreaks([2, 2, -3, -3, 2, 2], tau: 1), [0...1, 4...5])
        XCTAssertEqual(SegmentDetector.decodeBreaks([], tau: 1), [])
    }

    /// A short dip inside a read is bridged when it costs less than opening a second break; a real stretch of show is not.
    func testADipCheaperThanASecondBreakIsBridged() {
        XCTAssertEqual(SegmentDetector.decodeBreaks([-5, 4, 4, -1, 4, 4, -5], tau: 3), [1...5])
        XCTAssertEqual(SegmentDetector.decodeBreaks([-5, 4, 4, -4, 4, 4, -5], tau: 3), [1...2, 4...5])
    }

    /// Brute force over every labelling of short sequences: the decoder's path is the best one.
    func testTheDecoderFindsTheOptimum() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let n = Int.random(in: 1...9, using: &rng)
            let ev = (0..<n).map { _ in Double.random(in: -4...4, using: &rng) }
            let tau = Double.random(in: 0...6, using: &rng)
            func score(_ mask: Int) -> Double {
                var s = 0.0, prev = false
                for i in 0..<n {
                    let on = mask & (1 << i) != 0
                    if on { s += ev[i]; if !prev { s -= tau } }
                    prev = on
                }
                return s
            }
            let best = (0..<(1 << n)).map(score).max()!
            var mask = 0
            for r in SegmentDetector.decodeBreaks(ev, tau: tau) { for i in r { mask |= 1 << i } }
            XCTAssertEqual(score(mask), best, accuracy: 1e-9, "\(ev) τ \(tau)")
        }
    }

    /// Evidence is the promotion log-odds (paid read + other show's promo) weighted by length, with a floor.
    func testEvidenceWeighsLengthWithAFloor() {
        let s = [Sentence(text: "a", start: 0, end: 10), Sentence(text: "b", start: 10, end: 12.5)]
        let e = SegmentDetector.promotionEvidence(s, tag: [ad, banter], minSeconds: 0.2)
        XCTAssertEqual(e[0], log(0.96 / 0.04) * 2, accuracy: 1e-9)
        XCTAssertEqual(e[1], log(0.2 / 0.8) * 0.5, accuracy: 1e-9)
        XCTAssertEqual(SegmentDetector.promotionEvidence(s, tag: [ad, banter], minSeconds: 5)[1], log(0.2 / 0.8), accuracy: 1e-9)
    }

    /// Hard v6's case: eight short banter lines between two reads end the first read when each line counts 5 s.
    func testShortBanterBetweenTwoReadsEndsTheFirstWithTheFloor() {
        var s: [Sentence] = []
        var t = 0.0
        var tag: [[Double]] = []
        func add(_ count: Int, _ p: [Double], length: Double) {
            for _ in 0..<count { s.append(Sentence(text: "x", start: t, end: t + length)); t += length + 0.3; tag.append(p) }
        }
        add(6, show, length: 5); add(8, ad, length: 5); add(8, banter, length: 2.5); add(4, ad, length: 5); add(6, show, length: 5)
        let raw = SegmentDetector.decodeBreaks(SegmentDetector.promotionEvidence(s, tag: tag, minSeconds: 0.2), tau: 10)
        XCTAssertEqual(raw.count, 1, "raw length weighting bridges the banter: \(raw)")
        let floored = SegmentDetector.decodeBreaks(SegmentDetector.promotionEvidence(s, tag: tag, minSeconds: 5), tau: 10)
        XCTAssertEqual(floored, [6...13, 22...25])
    }

    /// Pass 98: two breaks with 20 wordless minutes between them (a Spanish show transcribed as English) stay two;
    /// they used to become one ad of 21 minutes, which the last check drops. A pause inside a spot changes nothing.
    func testALongWordlessStretchEndsABreak() {
        var s: [Sentence] = []
        for start in [0.0, 5, 10, 15, 20, 26, 1_220, 1_225, 1_230, 1_235, 1_240] {
            s.append(Sentence(text: "x", start: start, end: start + 5))
        }
        let tag = [[Double]](repeating: ad, count: s.count)
        XCTAssertEqual(SegmentDetector.spokenStretches(s, quiet: 20), [0..<6, 6..<11])
        XCTAssertEqual(SegmentDetector.spokenStretches(s, quiet: 0), [0..<11])
        XCTAssertEqual(SegmentDetector.spokenStretches([], quiet: 20), [])
        var log: [String] = []
        let out = SegmentDetector.spanDecoded([], sentences: s, tag: tag, tau: 10, log: &log)
        XCTAssertEqual(out.map(\.start), [0, 1_220], log.joined(separator: "\n"))
        XCTAssertEqual(out.map(\.end), [31, 1_245])
        XCTAssertEqual(SegmentDetector.plausible(out, log: &log).count, 2)
    }

    /// Each side of the stretch has to be worth a break by itself: one unsure line beyond it is no ad.
    func testALineBeyondAWordlessStretchNeedsItsOwnEvidence() {
        let ev = [4.0, 4, 4, 2, -5]
        XCTAssertEqual(SegmentDetector.decodeBreaks(ev, tau: 10, stretches: [0..<5]), [0...3])
        XCTAssertEqual(SegmentDetector.decodeBreaks(ev, tau: 10, stretches: [0..<3, 3..<5]), [0...2])
    }

    /// The app's operating point replaces the one in the reader's file, for the reader that has one only.
    func testTheOperatingPointOverridesTheFilesBias() throws {
        let json = #"{"vocab_size":1,"hidden":1,"layers":1,"heads":1,"intermediate":1,"max_pos":1,"emb_size":1,"ln_eps":1e-5,"nfeat":22,"mid":1,"sent_cap":96,"maxlen":2048,"cls_id":0,"sep_id":0,"unk_id":0,"arch":"modernbert","show_bias":1.25}"#
        let modern = try JSONDecoder().decode(SentenceTagger.Config.self, from: Data(json.utf8))
        let p = [[0.5, 0.5, 0, 0, 0, 0]]
        let file = SentenceTagger.combine([p], modern: [true], configs: [modern])
        let app = SentenceTagger.combine([p], modern: [true], configs: [modern], showBias: 1.0)
        XCTAssertEqual(file[0][0] / file[0][1], exp(1.25), accuracy: 1e-9)
        XCTAssertEqual(app[0][0] / app[0][1], exp(1.0), accuracy: 1e-9)
        var electra = modern; electra.arch = nil; electra.show_bias = nil
        XCTAssertEqual(SentenceTagger.combine([p], modern: [false], configs: [electra], showBias: 1.0)[0], p[0])
    }

    /// Assembled reads go; exact-edge ads and every other kind keep, and a decoded break gives way to them.
    func testDecodedBreaksReplaceAssembledReadsAndKeepTheRest() {
        let s = sentences(20)
        let tag = [show, show, ad, ad, ad, ad, show, show, show, show, ad, ad, ad, ad, ad, show, show, promo, promo, promo]
        func f(_ kind: SegmentKind, _ a: Int, _ b: Int) -> SegmentFinding {
            SegmentFinding(kind: kind, start: s[a].start, end: s[b].end, sponsor: "", confidence: 80,
                           startConfidence: 80, endConfidence: 80, firstSentence: a, lastSentence: b)
        }
        let assembled = f(.ad, 1, 7)                 // too wide: walked into the show
        let plug = f(.selfPromo, 13, 15)               // a plug the stages found, overlapping the second read
        var inserted = f(.ad, 8, 9); inserted.insertedAtDownload = true
        var log: [String] = []
        let out = SegmentDetector.spanDecoded([assembled, plug, inserted], sentences: s, tag: tag, tau: 5, log: &log)
        let ads = out.filter { $0.kind == .ad && !$0.insertedAtDownload }
        XCTAssertEqual(ads.map(\.firstSentence), [2, 10], log.joined(separator: "\n"))
        XCTAssertEqual(ads.map(\.lastSentence), [5, 12])                     // stops where the kept plug starts
        XCTAssertTrue(out.contains { $0.insertedAtDownload && $0.firstSentence == 8 })
        XCTAssertTrue(out.contains { $0.kind == .selfPromo && $0.firstSentence == 13 })
        let other = out.first { $0.kind == .crossPromo }
        XCTAssertEqual(other?.firstSentence, 17)                             // another show's promo keeps its kind
        XCTAssertEqual(other?.lastSentence, 19)
        XCTAssertEqual(out.map(\.start), out.map(\.start).sorted())
        XCTAssertGreaterThanOrEqual(ads[0].confidence, 90)
    }

    /// Shipped on (version 70: τ 10, 5 s floor, the Reader at 1.00); nothing changes for a Reader that isn't loaded.
    /// Pass 85: version 71 keeps the decoder; the new Reader reads at −0.75 (`build/p85/PREREG.md`).
    /// Pass 86: version 72, the S3b Reader at 0.00 (PREREG Amendment C).
    func testShippedSettingsAndSafeOnMismatchedInput() {
        let t = SegmentDetector.Tuning()
        XCTAssertEqual(t.spanDecoder, 10)
        XCTAssertEqual(t.spanMinSeconds, 5)
        XCTAssertEqual(AdDetector.version, 72)
        XCTAssertEqual(SentenceTagger.operatingPoint, 0.0)
        let s = sentences(3)
        var log: [String] = []
        let a = SegmentFinding(kind: .ad, start: 0, end: 5, sponsor: "", confidence: 80, startConfidence: 80, endConfidence: 80,
                               firstSentence: 0, lastSentence: 0)
        XCTAssertEqual(SegmentDetector.spanDecoded([a], sentences: s, tag: [ad], tau: 5, log: &log).count, 1)
    }
}
