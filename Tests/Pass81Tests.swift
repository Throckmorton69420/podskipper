import XCTest
@testable import PodSkipper

/// Pass 81: the Ettin Reader (ModernBERT on the CPU, byte-level BPE), its blend with the ELECTRA pair and its
/// operating point; the detector's cut starts decided by the Reader; spots that sell through an app store; a crash
/// in `completeShortReads`; the Hard sample's version 6.
final class Pass81Tests: XCTestCase {

    /// Sentences six seconds apart from `at` (600 s: clear of the detector's pre-roll rule for the first 10 s).
    private func sentences(_ texts: [String], length: Double = 5.5, at: Double = 600) -> [Sentence] {
        texts.enumerated().map { Sentence(text: $1, start: at + Double($0) * 6, end: at + Double($0) * 6 + length) }
    }

    private func finding(_ kind: SegmentKind, _ first: Int, _ last: Int, in s: [Sentence], sponsor: String = "") -> SegmentFinding {
        SegmentFinding(kind: kind, start: s[first].start, end: s[last].end, sponsor: sponsor, confidence: 90,
                       startConfidence: 80, endConfidence: 80, firstSentence: first, lastSentence: last)
    }

    private let show = [0.97, 0.02, 0.01, 0, 0, 0]
    private let ad = [0.03, 0.95, 0.01, 0.01, 0, 0]

    // MARK: completeShortReads

    /// A short read completed onto the plug right after it swallows the plug; the loop over the findings used to
    /// keep the old count and read past the end (eval v2: a W2b reading at show bias +3 on a clean benchmark episode).
    func testCompletingAShortReadThatSwallowsAPlugDoesNotCrash() {
        let s = sentences(["We talked about the game.", "It went to overtime.", "Then the rain came.", "Anyway.",
                           "Okay.", "Acme makes the best boots.", "Find them at acme dot com.", "So, the rain."])
        let short = finding(.ad, 5, 5, in: s, sponsor: "Acme")
        let plug = finding(.selfPromo, 6, 6, in: s)
        var log: [String] = []
        let out = SegmentDetector.completeShortReads([short, plug], sentences: s, sureShow: nil, log: &log)
        XCTAssertEqual(out.count, 1, log.joined(separator: "\n"))
        XCTAssertEqual(out.first?.kind, .ad)
        XCTAssertEqual(out.first?.lastSentence, 6)
    }

    // MARK: The Reader decides where a break starts

    func testLeadingShowSentencesTheReaderHearsComeOffButSellingOnesStay() {
        let s = sentences(["My dad loved his truck.", "He drove it to the lake every summer.",
                           "This episode is brought to you by Acme.", "Acme boots last for years.",
                           "Go to acme dot com slash show."])
        let cut = finding(.ad, 0, 4, in: s, sponsor: "Acme")
        var log: [String] = []
        let tag = [show, show, ad, ad, ad]
        let out = SegmentDetector.readerStartsTheBreak([cut], sentences: s, tag: tag, floor: 0.5, log: &log)
        XCTAssertEqual(out.first?.firstSentence, 2, log.joined(separator: "\n"))
        XCTAssertEqual(out.first?.start ?? 0, s[2].start, accuracy: 1e-9)
        // A leading line that sells stays, whatever the Reader says of it.
        let selling = sentences(["Use code BOOTS at acme dot com.", "Acme boots last for years.", "Really."])
        let kept = SegmentDetector.readerStartsTheBreak([finding(.ad, 0, 2, in: selling)], sentences: selling,
                                                       tag: [show, ad, ad], floor: 0.5, log: &log)
        XCTAssertEqual(kept.first?.firstSentence, 0)
        // A cut the Reader hears as the show all through, with nothing selling, is not the Reader's to undo here.
        let talk = sentences(["My dad loved his truck.", "He drove it to the lake.", "Every summer.", "It rained."])
        let all = SegmentDetector.readerStartsTheBreak([finding(.ad, 0, 3, in: talk)], sentences: talk,
                                                      tag: Array(repeating: show, count: 4), floor: 0.5, log: &log)
        XCTAssertEqual(all.first?.firstSentence, 0)
        // Exact edges stay.
        var exact = cut; exact.insertedAtDownload = true
        XCTAssertEqual(SegmentDetector.readerStartsTheBreak([exact], sentences: s, tag: tag, floor: 0.5, log: &log)
            .first?.firstSentence, 0)
    }

    // MARK: The opening by its name

    /// "From Copperline Audio, this is Kitchen Table." after the pre-roll: a near tie for every Reader (show 0.49,
    /// opening 0.46), so Basic lost its intro. Named, in an opener, with the Reader's support, it is the intro.
    func testAnOpenerThatNamesTheShowStartsTheIntro() {
        let s = sentences(["Get your quote at harbor dot com.", "From Copperline Audio, this is Kitchen Table.",
                           "The show where two friends argue about food.", "Hi everybody, I'm Maya."], at: 20)
        let preroll = finding(.ad, 0, 0, in: s)
        let tag: [[Double]] = [ad, [0.49, 0.03, 0.01, 0.01, 0.46, 0], [0.63, 0.02, 0.01, 0, 0.34, 0], show]
        var log: [String] = []
        let out = SegmentDetector.introByName([preroll], sentences: s, tag: tag, showTitle: "Kitchen Table", log: &log)
        let intro = out.first { $0.kind == .intro }
        XCTAssertEqual(intro?.firstSentence, 1, log.joined(separator: "\n"))
        XCTAssertEqual(intro?.lastSentence, 2)
        // Another show's name, or no support from the Reader: nothing.
        XCTAssertNil(SegmentDetector.introByName([preroll], sentences: s, tag: tag, showTitle: "Morning Static", log: &log)
            .first { $0.kind == .intro })
        var flat = tag; flat[1][4] = 0.05
        XCTAssertNil(SegmentDetector.introByName([preroll], sentences: s, tag: flat, showTitle: "Kitchen Table", log: &log)
            .first { $0.kind == .intro })
        XCTAssertTrue(SegmentDetector.Tuning().namedIntro)
    }

    // MARK: Offers

    func testAnAppStoreIsAnOffer() {
        XCTAssertTrue(SegmentDetector.offersSomething("download tallyline free on the app store."))
        XCTAssertTrue(SegmentDetector.offersSomething("get it on google play today."))
        XCTAssertFalse(SegmentDetector.offersSomething("my dad still has the truck."))
    }

    /// A spot the Reader is sure of stands without offer words when `readerSureAd` is set; without it, it goes.
    func testAReadTheReaderIsSureOfNeedsNoOfferWords() {
        let s = sentences(["We were talking about lakes.", "The new Corsa is here.", "It drives like nothing else.",
                           "The Corsa. Built for the long way home.", "Okay, lakes."])
        let spot = finding(.ad, 1, 3, in: s, sponsor: "Corsa")
        let tag = [show, ad, ad, ad, show]
        let saved = SegmentDetector.tuning
        defer { SegmentDetector.tuning = saved }
        var log: [String] = []
        SegmentDetector.tuning.readerSureAd = nil
        XCTAssertTrue(SegmentDetector.settle([spot], sentences: s, tag: tag, log: &log).isEmpty, log.joined(separator: "\n"))
        SegmentDetector.tuning.readerSureAd = 0.9
        log = []
        XCTAssertEqual(SegmentDetector.settle([spot], sentences: s, tag: tag, log: &log).count, 1, log.joined(separator: "\n"))
        // …but not when the Reader wavers.
        let unsure = [show, [0.4, 0.6, 0, 0, 0, 0], [0.4, 0.6, 0, 0, 0, 0], [0.4, 0.6, 0, 0, 0, 0], show]
        XCTAssertTrue(SegmentDetector.settle([spot], sentences: s, tag: unsure, log: &log).isEmpty)
    }

    // MARK: The Ettin Reader's tokenizer

    /// A toy byte-level BPE: added tokens split out first (longest at the leftmost place), GPT-2's pattern, merges by
    /// rank. The real vocabulary is checked id for id against the Python tokenizer on all 338,364 benchmark sentences in
    /// the lab (`build/p81/parity/tok_parity.py`: 0 mismatches).
    func testByteLevelBPEMergesByRankAndSplitsAddedTokens() throws {
        // "Ġ" stands for a space in GPT-2's byte alphabet.
        let vocab = ["h", "e", "l", "o", "Ġ", "w", "r", "d", "he", "ll", "hell", "hello",
                     "Ġw", "Ġwo", "Ġwor", "Ġworl", "Ġworld", "!", "  "]
        let merges = ["h e", "l l", "he ll", "hell o", "Ġ w", "Ġw o", "Ġwo r", "Ġwor l", "Ġworl d"]
        let json = try JSONSerialization.data(withJSONObject: ["vocab": vocab, "merges": merges,
                                                               "added": [["  ", 18, false], ["[MASK]", 30, true]]])
        let bpe = try XCTUnwrap(ByteBPE(json: json))
        XCTAssertEqual(bpe.encode("hello world"), [11, 16])
        // The two-space added token is split out before the pattern; "world" then has no leading space to merge on.
        XCTAssertEqual(bpe.encode("hello  world"), [11, 18, 5, 3, 6, 2, 7])
        XCTAssertEqual(bpe.encode("[MASK]hello!"), [30, 11, 17])
        XCTAssertEqual(bpe.encode(""), [])
    }

    // MARK: Blend and operating point

    func testTheModernReaderBlendsGeometricallyWithThePairAndMovesTheShowOdds() throws {
        let json = #"{"vocab_size":1,"hidden":1,"layers":1,"heads":1,"intermediate":1,"max_pos":1,"emb_size":1,"ln_eps":1e-5,"nfeat":22,"mid":1,"sent_cap":96,"maxlen":2048,"cls_id":0,"sep_id":0,"unk_id":0,"arch":"modernbert","show_bias":0.5,"blend_weight":0.5}"#
        let modern = try JSONDecoder().decode(SentenceTagger.Config.self, from: Data(json.utf8))
        var electra = modern; electra.arch = nil; electra.show_bias = nil; electra.blend_weight = nil
        let pm: [[Double]] = [[0.2, 0.8, 0, 0, 0, 0]], pe: [[Double]] = [[0.8, 0.2, 0, 0, 0, 0]]
        let out = SentenceTagger.combine([pe, pe, pm], modern: [false, false, true], configs: [electra, electra, modern])
        // log-odds show:ad = 0.5·log(0.2/0.8) + 0.5·log(0.8/0.2) + 0.5 = 0.5
        XCTAssertEqual(log(out[0][0] / out[0][1]), 0.5, accuracy: 1e-9)
        XCTAssertEqual(out[0].reduce(0, +), 1, accuracy: 1e-9)
        // ELECTRA readers alone: their average, untouched (as since Pass 25).
        let classic = SentenceTagger.combine([pe, pm], modern: [false, false], configs: [electra, electra])
        XCTAssertEqual(classic[0][0], 0.5, accuracy: 1e-12)
        // The modern reader alone at its operating point.
        let alone = SentenceTagger.combine([pm], modern: [true], configs: [modern])
        XCTAssertEqual(log(alone[0][0] / alone[0][1]), log(0.2 / 0.8) + 0.5, accuracy: 1e-9)
    }

    /// The bundled Reader, whatever it is, reads a few sentences into proper probabilities.
    func testTheBundledReaderReadsIntoProbabilities() throws {
        try XCTSkipIf(SentenceTagger.identities().isEmpty, "this build has no reader")
        let s = sentences(["Welcome back to the show.", "This episode is brought to you by Acme.",
                           "Go to acme dot com slash show for twenty percent off.", "Okay, where were we?"])
        let p = try XCTUnwrap(SentenceTagger.probabilities(s))
        XCTAssertEqual(p.count, 4)
        for row in p { XCTAssertEqual(row.reduce(0, +), 1, accuracy: 1e-6) }
        XCTAssertGreaterThan(p[2][1], p[2][0], "the offer line reads as an ad")
    }

    // MARK: Hard, version 6

    func testHardVersionSixHasTheInsertedSpotAndTheBrandTraps() {
        XCTAssertEqual(BenchSample.hard.version, 6)
        let hard = BenchScript.hard
        XCTAssertTrue(hard.breaks.contains { $0.situations.contains("inserted mid-roll") })
        XCTAssertTrue(hard.traps.contains { $0.name == "the guest's side business" })
        XCTAssertTrue(hard.traps.contains { $0.name == "the company news" })
        // The inserted spot has no hand-off either side: the lines around it are the show.
        let spot = hard.breaks.first { $0.situations.contains("inserted mid-roll") }!.lines
        XCTAssertFalse(hard.either.contains(spot.lowerBound - 1))
        XCTAssertFalse(hard.either.contains(spot.upperBound + 1))
    }
}
