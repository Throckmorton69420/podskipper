import SwiftData
import XCTest
@testable import PodSkipper

/// Pass 79: "Not an ad" says what it was (`NotAdReason`), and every detector
/// reads it — the Reader's probabilities and cuts, its learning on the
/// iPhone, the MLX / Core AI prompt and cut check, Apple Intelligence's
/// instructions and cut check. Saved feedback from before Pass 79 reads back.
final class Pass79CodecTests: XCTestCase {
    private func fixture() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Pre79Feedback.json")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try XCTUnwrap(object as? [String: Any])
    }

    private func data(_ key: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: try XCTUnwrap(fixture()[key]))
    }

    func testPre79ShowCorrectionsDecodeUnchanged() throws {
        let list = try JSONDecoder().decode([DetectionCorrection].self, from: data("showCorrections"))
        XCTAssertEqual(list.count, 3)
        XCTAssertNil(list[0].kind)
        XCTAssertNil(list[0].reason)
        XCTAssertNil(list[0].triggers)
        XCTAssertNil(list[0].notAdReason)
        XCTAssertEqual(list[0].addedAt.timeIntervalSinceReferenceDate, 783_000_000.5)
        XCTAssertEqual(list[1].segmentKind, .ad)
        XCTAssertEqual(list[2].boundary, "outsideStart")
        // A Podcast's stored corrections and the global list go through the same decoder.
        let reencoded = try JSONEncoder().encode(list)
        XCTAssertEqual(try JSONDecoder().decode([DetectionCorrection].self, from: reencoded), list)
    }

    func testNewCorrectionRoundTripsWithReasonAndTriggers() throws {
        let c = DetectionCorrection(excerpt: "we saw the new movie and the trailer was better than the film",
                                    kind: nil, reason: .mediaTalk)
        XCTAssertEqual(c.notAdReason, .mediaTalk)
        XCTAssertEqual(c.triggers, ["trailer", "movie", "film"])
        let back = try JSONDecoder().decode(DetectionCorrection.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back, c)
        // An edge lesson and a confirmation carry neither.
        XCTAssertNil(DetectionCorrection(excerpt: "tour dates", kind: .selfPromo, reason: .eventTalk).reason)
        XCTAssertNil(DetectionCorrection(excerpt: "tour dates", kind: nil, boundary: "insideEnd").triggers)
        // A reason a later build adds is kept, and read as none here.
        let future = Data(#"{"excerpt":"x y z","addedAt":1,"reason":"somethingNew","triggers":["tour"]}"#.utf8)
        let decoded = try JSONDecoder().decode(DetectionCorrection.self, from: future)
        XCTAssertEqual(decoded.reason, "somethingNew")
        XCTAssertNil(decoded.notAdReason)
    }

    func testPre79CorrectionLogDecodes() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let log = try decoder.decode([CorrectionDelta].self, from: data("correctionLog"))
        XCTAssertEqual(log.map(\.action), ["notAnAd", "confirm"])
        XCTAssertNil(log[0].reason)
        XCTAssertNil(log[0].triggers)
        XCTAssertEqual(log[0].predictions.first?.confidence, 71)
        let again = try decoder.decode([CorrectionDelta].self, from: JSONEncoder.iso.encode(log))
        XCTAssertEqual(again, log)
    }

    func testPre79CloudCutRecordDecodesAndMakesASegment() throws {
        let value = try JSONDecoder().decode(CloudRecords.CutValue.self, from: data("cutRecord"))
        XCTAssertNil(value.notAdReason)
        let segment = value.make()
        XCTAssertEqual(segment.userVerdict, .notAnAd)
        XCTAssertEqual(segment.notAdReasonRaw, "")
        var withReason = value
        withReason.notAdReason = NotAdReason.brandTalk.rawValue
        let back = try JSONDecoder().decode(CloudRecords.CutValue.self, from: JSONEncoder().encode(withReason))
        XCTAssertEqual(back.make().notAdReason, .brandTalk)
    }

    func testPre79ReportCutDecodes() throws {
        let cut = try JSONDecoder().decode(DetectionReport.Cut.self, from: data("reportCut"))
        XCTAssertNil(cut.notAdReason)
        XCTAssertEqual(cut.verdict, "notAnAd")
    }
}

/// The library on disk, upgraded.
@MainActor
final class Pass79StoreTests: XCTestCase {
    /// A copy of a library written before Pass 79 (the pre-Pass-76 copy in
    /// build/p76/migration, which predates `notAdReasonRaw` too) opens with
    /// the new field empty on every cut and keeps a value once set.
    func testALibraryFromBeforeOpensWithNoReasonsAndKeepsOne() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/p76/migration/pre76.store")
        guard FileManager.default.fileExists(atPath: fixture.path) else {
            throw XCTSkip("no pre-Pass-79 library copy at \(fixture.path)")
        }
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appendingPathComponent("library.store")
        for suffix in ["", "-wal", "-shm"] {
            let source = URL(fileURLWithPath: fixture.path + suffix)
            if FileManager.default.fileExists(atPath: source.path) {
                try FileManager.default.copyItem(at: source, to: URL(fileURLWithPath: copy.path + suffix))
            }
        }
        var marked: (Double, Double)?
        do {
            let opened = try LibraryStore.openContainer(at: copy).get()
            let cuts = try opened.mainContext.fetch(FetchDescriptor<AdSegment>())
            guard let first = cuts.first else { throw XCTSkip("the copied library has no cuts") }
            XCTAssertTrue(cuts.allSatisfy { $0.notAdReasonRaw.isEmpty })
            XCTAssertGreaterThan(try opened.mainContext.fetchCount(FetchDescriptor<Episode>()), 0)
            first.userVerdict = .notAnAd
            first.notAdReason = .eventTalk
            marked = (first.start, first.end)
            try opened.mainContext.save()
        }
        let reopened = try LibraryStore.openContainer(at: copy).get()
        let (start, end) = try XCTUnwrap(marked)
        let again = try reopened.mainContext.fetch(FetchDescriptor<AdSegment>())
            .first { $0.start == start && $0.end == end && $0.notAdReason != nil }
        XCTAssertEqual(again?.notAdReason, .eventTalk)
    }
}

/// What the reason changes, detector by detector.
final class Pass79BehaviourTests: XCTestCase {
    private let tourChat = "we went on tour last summer and the crowds were great, honestly the best tour we have done"
    private let movieChat = "we finally saw that movie and the trailer gave away the whole film, which was a shame"

    private func reject(_ text: String, _ reason: NotAdReason?) -> DetectionCorrection {
        DetectionCorrection(excerpt: text, kind: nil, reason: reason)
    }

    // MARK: The shared guard

    func testGuardWeighsByReasonAndCountsEachPassageOnce() {
        let explained = FalseAlarmGuard(corrections: [reject(tourChat, .eventTalk)])
        XCTAssertEqual(explained.cues["tour"], 1)
        let quick = FalseAlarmGuard(corrections: [reject(tourChat, nil)])
        XCTAssertEqual(quick.cues["tour"], 0.5)
        XCTAssertTrue(FalseAlarmGuard(corrections: [reject(tourChat, .mostlyShow)]).isEmpty)
        // Filed with the show and with every show: still once.
        let doubled = FalseAlarmGuard(corrections: [reject(tourChat, .eventTalk)], global: [reject(tourChat, .eventTalk)])
        XCTAssertEqual(doubled.cues["tour"], 1)
        // Another show's rejection counts half.
        XCTAssertEqual(FalseAlarmGuard(corrections: [], global: [reject(tourChat, .eventTalk)]).cues["tour"], 0.5)
    }

    func testGuardVetoesTalkButNeverSomethingThatSells() {
        let guardrail = FalseAlarmGuard(corrections: [reject(tourChat, .eventTalk)])
        XCTAssertEqual(guardrail.veto("we are going back on tour in the spring, it will be fun", seconds: 40), "tour")
        XCTAssertNil(guardrail.veto("we are on tour this spring, tickets at bertkreischer.com", seconds: 40))
        XCTAssertNil(guardrail.veto("the tour is going great and the podcast is too", seconds: 40), "podcast was never rejected")
        XCTAssertNil(guardrail.veto("we are going back on tour in the spring", seconds: 400), "a long break is left alone")
        // A quick reject alone isn't enough to veto a cut; two are.
        XCTAssertNil(FalseAlarmGuard(corrections: [reject(tourChat, nil)]).veto("back on tour soon", seconds: 30))
        XCTAssertNotNil(FalseAlarmGuard(corrections: [reject(tourChat, nil), reject(tourChat + " again", nil)])
            .veto("back on tour soon", seconds: 30))
    }

    // MARK: PodSkipper's Reader

    private func probabilities(_ n: Int) -> [[Double]] { Array(repeating: [0.3, 0.6, 0.05, 0.05, 0, 0], count: n) }

    func testReaderProbabilitiesForTalkAboutARejectedWordGoDown() {
        let texts = ["so anyway", "we are going back on tour in the spring", "it should be fun", "anyway"]
        let none = FalseAlarmGuard(corrections: []).damp(probabilities(4), texts: texts)
        let quick = FalseAlarmGuard(corrections: [reject(tourChat, nil)]).damp(probabilities(4), texts: texts)
        let explained = FalseAlarmGuard(corrections: [reject(tourChat, .eventTalk)]).damp(probabilities(4), texts: texts)
        XCTAssertEqual(none[1][1], 0.6, accuracy: 1e-9)
        XCTAssertLessThan(quick[1][1], 0.6)
        XCTAssertLessThan(explained[1][1], quick[1][1], "an explained rejection counts more")
        XCTAssertGreaterThan(explained[1][0], 0.3)
        XCTAssertEqual(explained[0], probabilities(1)[0], "a sentence without the word is untouched")
        // A sentence near a web address is selling: untouched.
        let selling = ["so anyway", "we are going back on tour in the spring", "tickets at bertkreischer.com", "anyway"]
        XCTAssertEqual(FalseAlarmGuard(corrections: [reject(tourChat, .eventTalk)])
                        .damp(probabilities(4), texts: selling)[1], probabilities(1)[0])
    }

    func testReaderDropsACutOfOnlyRejectedWordsAndKeepsARealPlug() {
        let sentences = [Sentence(text: "we are going back on tour in the spring", start: 0, end: 5),
                         Sentence(text: "the tour should be a lot of fun", start: 5, end: 10),
                         Sentence(text: "and I'm on tour in March, tickets at bertkreischer.com", start: 100, end: 108)]
        func finding(_ first: Int, _ last: Int) -> SegmentFinding {
            SegmentFinding(kind: .selfPromo, start: sentences[first].start, end: sentences[last].end, sponsor: "",
                           confidence: 80, startConfidence: 60, endConfidence: 60, firstSentence: first, lastSentence: last)
        }
        var log: [String] = []
        let found = [finding(0, 1), finding(2, 2)]
        let plain = SegmentDetector.vetoFalseAlarms(found, sentences: sentences, falseAlarms: FalseAlarmGuard(corrections: []), log: &log)
        XCTAssertEqual(plain.count, 2)
        let kept = SegmentDetector.vetoFalseAlarms(found, sentences: sentences,
                                                   falseAlarms: FalseAlarmGuard(corrections: [reject(tourChat, .eventTalk)]), log: &log)
        XCTAssertEqual(kept.map(\.start), [100])
        XCTAssertTrue(log.contains { $0.contains("weren't selling") })
        // Stitched in at download: never touched.
        let inserted = SegmentDetector.vetoFalseAlarms(found, sentences: sentences,
                                                       falseAlarms: FalseAlarmGuard(corrections: [reject(tourChat, .eventTalk)]),
                                                       inserted: [0...10], log: &log)
        XCTAssertEqual(inserted.count, 2)
    }

    func testMostlyTheShowIsNotRememberedAsTheShow() throws {
        let ad = "this episode is brought to you by Liquid IV, one stick in water hydrates you faster, go to liquidiv.com and use code BF"
        let talk = reject("we were talking about the game last night and he would not stop yelling at the referee " + ad, .conversation)
        guard !FeedbackMemory(corrections: [talk]).isEmpty else { throw XCTSkip("No sentence embedding on this simulator") }
        let spill = reject("we were talking about the game last night and he would not stop yelling at the referee " + ad, .mostlyShow)
        XCTAssertTrue(FeedbackMemory(corrections: [spill]).isEmpty, "its ad words must not become an example of the show")
    }

    // MARK: The Reader's learning on this iPhone

    private func delta(_ reason: NotAdReason?) -> CorrectionDelta {
        CorrectionDelta(date: .now, action: "notAnAd", start: 0, end: 40, kind: "show", contains: [], predictions: [],
                        grade: CutGrade(recall: 0, precision: 0, labelAgreement: 0, fragments: 1, score: 0),
                        finder: "", absorbed: 0, key: "0.00-40.00", reason: reason?.rawValue)
    }

    func testLearnerWeighsRejectionsByWhatTheyWere() {
        let sentences = [Sentence(text: "so we finally saw that movie", start: 0, end: 9),
                         Sentence(text: "and honestly it was long", start: 10, end: 19),
                         Sentence(text: "go to liquidiv.com and use code BF", start: 20, end: 29),
                         Sentence(text: "anyway back to the story", start: 30, end: 39)]
        let plain = OnDeviceReaderLearner.goldLabels(sentences: sentences, deltas: [delta(nil)], current: [])
        let media = OnDeviceReaderLearner.goldLabels(sentences: sentences, deltas: [delta(.mediaTalk)], current: [])
        let spill = OnDeviceReaderLearner.goldLabels(sentences: sentences, deltas: [delta(.mostlyShow)], current: [])
        XCTAssertEqual(plain[0]?.label, 0)
        XCTAssertEqual(plain[0]?.weight, OnDeviceReaderLearner.goldWeight)
        // The sentence with the word that fired is the hard example.
        XCTAssertEqual(media[0]?.weight ?? 0, OnDeviceReaderLearner.goldWeight * 1.5 * OnDeviceReaderLearner.hardNegativeBoost,
                       accuracy: 1e-4)
        XCTAssertEqual(media[1]?.weight ?? 0, OnDeviceReaderLearner.goldWeight * 1.5, accuracy: 1e-4)
        // Part of it was an ad: the selling line isn't taught as the show, the rest only lightly.
        XCTAssertNil(spill[2])
        XCTAssertEqual(plain[2]?.label, 0)
        XCTAssertEqual(spill[1]?.weight ?? 0, OnDeviceReaderLearner.goldWeight * 0.4, accuracy: 1e-4)
    }

    // MARK: MLX and Core AI

    func testModelPromptSaysWhatEachRejectionWasAndWhichWordsDontCount() {
        let block = ModelFinder.correctionsBlock([reject(tourChat, .eventTalk), reject(movieChat, .mostlyShow)])
        XCTAssertTrue(block.contains("talk about a tour or event, not selling tickets"), block)
        XCTAssertTrue(block.contains("NOT ads: tour"), block)
        XCTAssertTrue(block.contains("TOO LONG"), block)
        // The rule comes before the examples, so a shortened block keeps it.
        let rule = block.range(of: "NOT ads")!, firstExample = block.range(of: "\n- ")!
        XCTAssertLessThan(rule.lowerBound, firstExample.lowerBound)
        // Before Pass 79 nothing changes.
        XCTAssertEqual(ModelFinder.correctionsBlock([reject(tourChat, nil)]),
                       "This listener's past corrections on this show (newest first):\n- KEEP, not an ad or promo: \"\(tourChat)\"")
    }

    private func tourEpisode() -> [TimedLine] {
        let talk = ["so we were at the game last night and it was wild", "he kept yelling at the referee the whole time",
                    "and then my brother shows up with a giant sandwich", "honestly the best part was the parking lot"]
        return (0..<200).map { i in
            var text = talk[i % talk.count]
            switch i {
            case 100: text = "Oh and we're going back on tour in the spring."
            case 101...104: text = "The tour is going to be so much fun, we are going everywhere on the tour."
            case 150: text = "I'm on tour in March, tickets are at bertkreischer.com."
            case 151: text = "Tickets at bertkreischer.com, come see the tour."
            default: break
            }
            return TimedLine(text: text, start: Double(i) * 5, end: Double(i) * 5 + 4.8)
        }
    }

    func testModelCutOfOnlyRejectedWordsIsLeftAloneAndARealPlugStays() {
        let lines = tourEpisode()
        let parts = [JudgedPart(firstLine: 100, lastLine: 104, label: .selfPromo, sponsor: "", funny: false, confidence: 90, why: "tour"),
                     JudgedPart(firstLine: 150, lastLine: 151, label: .selfPromo, sponsor: "", funny: false, confidence: 90, why: "tour")]
        let plain = ModelFinder.checkedCuts(from: parts, lines: lines, readerCuts: [], inserted: [], evidence: [],
                                            silences: [], padding: 0, duration: 1000)
        let corrected = ModelFinder.checkedCuts(from: parts, lines: lines, readerCuts: [], inserted: [], evidence: [],
                                                silences: [], padding: 0, duration: 1000,
                                                corrections: [reject(tourChat, .eventTalk)])
        XCTAssertTrue(plain.cuts.contains { $0.start < 520 && $0.end > 500 }, "\(plain.cuts.map { ($0.start, $0.end) })")
        XCTAssertFalse(corrected.cuts.contains { $0.start < 520 && $0.end > 500 }, "\(corrected.cuts.map { ($0.start, $0.end) })")
        XCTAssertTrue(corrected.cuts.contains { $0.start < 760 && $0.end > 750 }, "the plug that sells stays")
        XCTAssertTrue(corrected.notes.contains { $0.contains("weren't selling") })
    }

    // MARK: Apple Intelligence

    func testAppleIntelligenceInstructionsCarryTheReasonAndLeaveOutAnAdsWords() {
        let notes = AdDetector.correctionNotes([reject(tourChat, .eventTalk), reject(movieChat, .mostlyShow)])
        XCTAssertTrue(notes.contains("talk about a tour or event"), notes)
        XCTAssertTrue(notes.contains("NOT ads: tour"), notes)
        XCTAssertFalse(notes.contains("saw that movie"), "a passage that held an ad is not shown as the show")
        XCTAssertEqual(AdDetector.correctionNotes([]), "")
    }
}

/// From the editor to the detectors, through `Episode.apply`.
@MainActor
final class Pass79ApplyTests: XCTestCase {
    private var container: ModelContainer!
    private var saved: Data?
    private let key = "globalDetectionCorrections"

    override func setUpWithError() throws {
        container = try ModelContainer(for: LibraryStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        saved = UserDefaults.standard.data(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
    }

    override func tearDown() {
        if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        container = nil
        super.tearDown()
    }

    func testTheReasonReachesTheShowTheLedgerAndTheNextEpisodesCuts() throws {
        let context = container.mainContext
        let show = Podcast(feedURL: "https://example.invalid/p79.xml", title: "Show")
        let episode = Episode(guid: "p79-" + UUID().uuidString, title: "Episode", episodeDescription: "",
                              audioURL: "https://example.invalid/1.mp3", publishedAt: .now, duration: 600)
        episode.podcast = show
        context.insert(show); context.insert(episode)
        episode.storeTranscript([TimedLine(text: "so we are going back on tour in the spring", start: 100, end: 105),
                                 TimedLine(text: "the tour is going to be so much fun this year", start: 105, end: 110)])
        let cut = AdSegment(start: 100, end: 110, kind: .selfPromo)
        cut.episode = episode
        context.insert(cut)

        episode.apply(.notAnAd, to: cut, reason: .eventTalk)
        XCTAssertEqual(cut.notAdReason, .eventTalk)
        XCTAssertEqual(show.corrections.last?.notAdReason, .eventTalk)
        XCTAssertEqual(show.corrections.last?.triggers, ["tour"])
        XCTAssertEqual(GlobalCorrections.all.last?.notAdReason, .eventTalk)
        let delta = try XCTUnwrap(CorrectionLedger.deltas(for: episode).last)
        XCTAssertEqual(delta.action, "notAnAd")
        XCTAssertEqual(delta.notAdReason, .eventTalk)
        XCTAssertEqual(delta.triggers, ["tour"])

        // The next episode's talk about the tour isn't cut; its plug is.
        let guardrail = FalseAlarmGuard(corrections: show.corrections, global: GlobalCorrections.all)
        XCTAssertNotNil(guardrail.veto("we leave for the tour on friday", seconds: 30))
        XCTAssertNil(guardrail.veto("tour dates and tickets at bertkreischer.com", seconds: 30))

        // Changing the reason re-files it; "mostly the show" stops the veto.
        episode.setNotAdReason(.mostlyShow, on: cut)
        XCTAssertEqual(cut.notAdReason, .mostlyShow)
        XCTAssertEqual(show.corrections.filter { $0.kind == nil }.count, 1)
        XCTAssertEqual(CorrectionLedger.deltas(for: episode).last?.notAdReason, .mostlyShow)
        XCTAssertNil(FalseAlarmGuard(corrections: show.corrections).veto("we leave for the tour on friday", seconds: 30))

        // Undoing "Not an ad" clears the reason and the lesson.
        episode.apply(.unreviewed, to: cut)
        XCTAssertNil(cut.notAdReason)
        XCTAssertTrue(show.corrections.filter { $0.kind == nil }.isEmpty)
        XCTAssertNil(CorrectionLedger.deltas(for: episode).last { $0.action == "notAnAd" })

        // The reason doesn't stick to anything but a rejection.
        episode.setNotAdReason(.brandTalk, on: cut)
        XCTAssertNil(cut.notAdReason)
    }
}
