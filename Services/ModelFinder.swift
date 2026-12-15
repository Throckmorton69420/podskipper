import Foundation

/// The on-device model as the ad finder (cloud task 05).
///
/// PodSkipper's reader still runs first on every job: it takes seconds,
/// locked or not, and its cuts are kept on the episode for comparison. When
/// the model is the chosen finder and downloaded, its parts then replace the
/// reader's cuts. This file holds the pieces that don't touch the pipeline's
/// state: which stretches a fast read looks at, the listener's past
/// corrections as a prompt block, and the model's parts turned into cuts.
enum ModelFinder {
    /// Stamped on an episode whose cuts the model made (`Episode.modelVersion`).
    /// Kept apart from `AdDetector.version` so a new reader doesn't send
    /// every old episode through the model.
    static let version = 1
    /// Tries per job before the reader's cuts are kept for now.
    static let attempts = 3
    static let retryWait: Duration = .seconds(8)
    /// Pass 27 (his request): catch-up tries an episode this many times in
    /// all, across launches, before leaving it with the reader's cuts. A
    /// read ended by leaving the app doesn't count.
    static let catchUpTries = 3
    /// Catch-up waits this long after the app opens, so loading 2 GB of
    /// model doesn't land on top of the app's own start (his phone closed
    /// the app twice on opening after install, 30 Sep).
    static let catchUpDelay: Duration = .seconds(15)

    /// Catch-up tries so far, per episode guid, kept across launches.
    static func catchUpTriesSoFar(_ guid: String) -> Int {
        (UserDefaults.standard.dictionary(forKey: "modelCatchUpTries") as? [String: Int])?[guid] ?? 0
    }

    static func setCatchUpTries(_ guid: String, _ value: Int?) {
        var all = (UserDefaults.standard.dictionary(forKey: "modelCatchUpTries") as? [String: Int]) ?? [:]
        all[guid] = value
        if all.count > 300 { all = all.filter { $0.value > 0 } }
        UserDefaults.standard.set(all, forKey: "modelCatchUpTries")
    }
    /// Pass 30: episodes the chosen MLX or Core AI model still owes a read
    /// (it had to stop because he left the app, or the phone was too hot).
    /// Read again, as a job in the line, when he next opens the app.
    static var owedReads: [String] {
        UserDefaults.standard.stringArray(forKey: "modelReadOwed") ?? []
    }

    static func owe(_ guid: String) {
        var all = owedReads.filter { $0 != guid }
        all.insert(guid, at: 0)
        UserDefaults.standard.set(Array(all.prefix(20)), forKey: "modelReadOwed")
    }

    static func settle(_ guid: String) {
        let all = owedReads
        guard all.contains(guid) else { return }
        UserDefaults.standard.set(all.filter { $0 != guid }, forKey: "modelReadOwed")
    }

    /// Old episodes re-read by the model on their own, per day, only while
    /// the app is open and charging.
    static let oldEpisodesPerDay = 5
    /// Corrections handed to the model, newest first.
    static let correctionLimit = 20

    enum Mode: String, Codable, Sendable {
        /// Every line, with the app open.
        case full
        /// Only the suspicious stretches, with the phone locked.
        case fast
        /// Pass 30: only the stretches the reader and the audio flagged, for
        /// models that hold ~1,000 tokens at a time on iPhone (a full read
        /// would take them most of an hour).
        case focused
    }

    /// One job's ad finding, for Diagnostics and the background log.
    struct Run: Codable, Sendable, Equatable {
        /// "model" or "reader": whose cuts were saved.
        var finder: String
        var mode: String?
        var windows = 0
        var seconds = 0.0
        var tokensPerSecond = 0.0
        var attempts = 0
        /// Why the model's cuts weren't used, in words.
        var failure: String?
        /// Pass 27: not tried because PodSkipper wasn't on screen (the model
        /// needs the GPU); it reads the episode when he next opens the app.
        var deferred: Bool?
        /// Pass 27d: which open-source model, when several are tested.
        var modelName: String?
        /// Pass 30: what the cut check changed in the model's answer
        /// (`ModelCutCheck`), and the model's own reading/writing numbers.
        var checkNotes: [String]?
        var droppedSeconds: Double?
        var promptTokens: Int?
        var generatedTokens: Int?
        var writeTokensPerSecond: Double?
        var loadSeconds: Double?
        /// Pass 39: each part's heat, rest and speeds; prompt tokens kept from
        /// the part before; time waiting for the phone to cool.
        var partReads: [String]?
        var reusedPromptTokens: Int?
        var cooledSeconds: Double?
        /// Pass 40: which heat policy ran ("keepReading" / "restBetweenParts"),
        /// iOS's heat states over the read with times, seconds in each; tokens
        /// read and written by attempts whose answers weren't used; and the
        /// read's throughput over the whole wall clock — whole-prompt tokens
        /// of the transcript classified per minute, waits and retries included.
        var heatPolicy: String?
        var heatTimeline: [String]?
        var secondsByHeat: [String: Double]?
        var wastedPromptTokens: Int?
        var wastedGeneratedTokens: Int?
        var classifiedTokensPerMinute: Double?
        /// Pass 32: the chosen engine failed, so the episode kept the result
        /// an earlier successful attempt saved (its method, e.g. "MLX ·
        /// Qwen3.5 4B"); this attempt's reader answer is only logged.
        var keptEarlier: String?
        /// Pass 32: not run, because this model closed the app the last time
        /// it read this episode and this job only resumed after that.
        var closedBefore: Bool?
        /// Pass 43: not started on its own again (it closed PodSkipper twice
        /// on this episode, or more than once lately): the episode keeps
        /// what it has and waits for him to tap Find Ads Again.
        var waitsForYou: Bool?

        var byModel: Bool { finder == "model" || finder == "coreAI" }

        /// "Ads found in 94 s by the on-device model (full read)".
        func logLine(totalSeconds: Double) -> String {
            let seconds = Int(totalSeconds.rounded())
            if byModel {
                let how = mode == Mode.fast.rawValue ? "fast read, \(Diagnostics.deviceName) locked"
                    : mode == Mode.focused.rawValue ? "read the flagged stretches" : "full read"
                var speed = "read \(Int(tokensPerSecond.rounded())) tok/s"
                if let writeTokensPerSecond, let generatedTokens {
                    speed += ", wrote \(generatedTokens) tokens at \(Int(writeTokensPerSecond.rounded())) tok/s"
                }
                var line = "Ads found in \(seconds) s by \(modelName ?? "the on-device model") (\(how), \(speed), \(windows) parts)"
                if let droppedSeconds, droppedSeconds >= 1 {
                    line += " · the cut check kept \(Int(droppedSeconds)) s of its cuts out"
                }
                return line

            }
            if finder == "apple" {
                return "Ads found in \(seconds) s with Apple Intelligence"
                    + (deferred == true ? " · \(modelName ?? "the chosen model") reads it when you're back" : "")
            }
            return "Ads found in \(seconds) s by PodSkipper's reader"
                + (failure.map { " · the on-device model wasn't used: \($0)" } ?? "")
        }
    }

    // MARK: What the model is shown

    /// «I» for audio the host's ad-free copy doesn't have, «R» for a
    /// recording that plays elsewhere too.
    static func evidence(inserted: [InsertedSpan], produced: [AdPrints.Produced]) -> [EvidenceSpan] {
        inserted.map { EvidenceSpan(start: $0.start, end: $0.end, kind: .inserted) }
            + produced.filter { !$0.negative }.map { EvidenceSpan(start: $0.start, end: $0.end, kind: .repeated) }
    }

    /// The lines a fast read looks at: every reader cut ±90 s, the first and
    /// last 3 minutes, every «I»/«R» span ±30 s and every SponsorBlock hint
    /// ±60 s. The engine adds 40 lines either side of each.
    static func fastRanges(lines: [TimedLine], readerCuts: [DetectedSegment], duration: Double,
                           evidence: [EvidenceSpan], hints: [ClosedRange<Double>]) -> [Range<Int>] {
        guard !lines.isEmpty else { return [] }
        let end = Swift.max(duration, lines.last?.end ?? 0)
        func span(_ a: Double, _ b: Double, _ pad: Double) -> ClosedRange<Double> {
            Swift.max(0, Swift.min(a, b) - pad)...(Swift.max(a, b) + pad)
        }
        var spans: [ClosedRange<Double>] = [span(0, 0, 180), span(end, end, 180)]
        spans += readerCuts.map { span($0.start, $0.end, 90) }
        spans += evidence.map { span($0.start, $0.end, 30) }
        spans += hints.map { span($0.lowerBound, $0.upperBound, 60) }

        var ranges: [Range<Int>] = []
        for time in spans.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            guard let first = lines.firstIndex(where: { $0.end >= time.lowerBound }),
                  let last = lines.lastIndex(where: { $0.start <= time.upperBound }),
                  first <= last else { continue }
            let range = first..<(last + 1)
            if let previous = ranges.last, range.lowerBound <= previous.upperBound {
                ranges[ranges.count - 1] = previous.lowerBound..<Swift.max(previous.upperBound, range.upperBound)
            } else {
                ranges.append(range)
            }
        }
        return ranges
    }

    /// Pass 31 (his 6 Oct report: MLX on whole episodes was too slow and
    /// hot to finish): what an open model reads of an episode. The flagged
    /// stretches `fastRanges` gives, plus every line that sells or hands off
    /// to a sponsor (±60 s) even where the reader made no cut, so an ad the
    /// reader missed outright is still put in front of the model.
    static func focusRanges(lines: [TimedLine], readerCuts: [DetectedSegment], duration: Double,
                            evidence: [EvidenceSpan], hints: [ClosedRange<Double>]) -> [Range<Int>] {
        var extra = hints
        for line in lines where strongOffer(line.text) {
            extra.append(Swift.max(0, line.start - 60)...(line.end + 60))
        }
        // Pass 37: a round of plugs ("let's do some plugs", "what are you
        // plugging?") runs for minutes and names no sponsor, so neither the
        // reader nor `strongOffer` flagged it: on his Legion of Skanks
        // (Pontoon Hound) he added 59:00–64:01 by hand. The model reads 30 s
        // before to 5 min after; it still decides what is cut. On his 43
        // exported transcripts this fires in 6 episodes, each a real round.
        for line in lines where plugRound(line.text) {
            extra.append(Swift.max(0, line.start - 30)...(line.end + 300))
        }
        return fastRanges(lines: lines, readerCuts: readerCuts, duration: duration, evidence: evidence, hints: extra)
    }

    /// A line that only an ad or a plug says: a code, a discount, a
    /// sponsorship hand-off. Narrow on purpose — on his 27 exported episodes
    /// the looser "sells" test (any ".com", "check out", "dates") flagged
    /// 77 % of every transcript, which is no focus at all; with this, and 15
    /// lines either side, a quarter (Mac estimate from that export).
    static func strongOffer(_ text: String) -> Bool {
        let lower = text.lowercased()
        let words = ["promo code", "use code", "use the code", "offer code", "discount code", "code at checkout",
                     "% off", "percent off", "brought to you by", "sponsored by", "is supported by", "support for this",
                     "free trial", "terms apply", "our sponsor", "thanks to our"]
        if words.contains(where: { lower.contains($0) }) { return true }
        return lower.range(of: #"\bcode [a-z]{3,}"#, options: .regularExpression) != nil
    }

    /// Pass 37: a host opening a round of plugs.
    static func plugRound(_ text: String) -> Bool {
        text.lowercased().range(of: #"\b(do (some|the|our|a few|your) plugs|(any|some) plugs|what are you plugging|what('?re| are| do) you (got )?(to )?plug|anything (you want )?to plug|plug (your|some|the|my|our) (dates|shows|tour|stuff|shit|things)|just plug|let'?s plug|where can (people|we|everyone|folks) find you)\b"#,
                                options: .regularExpression) != nil
    }

    /// Share of the transcript `ranges` cover (for the log line).
    static func share(_ ranges: [Range<Int>], of lines: [TimedLine]) -> Double {
        guard !lines.isEmpty else { return 0 }
        return Double(ranges.reduce(0) { $0 + $1.count }) / Double(lines.count)
    }

    /// "This listener's past corrections on this show", newest first, as a
    /// short block before the transcript. The rules themselves stay as
    /// benchmarked. Edge lessons (a dragged handle) are a few words at an
    /// edge, not an example of what a part is, so they are left out.
    static func correctionsBlock(_ corrections: [DetectionCorrection]) -> String {
        let passages = corrections.filter { $0.boundary == nil }
            .sorted { $0.addedAt > $1.addedAt }
            .prefix(correctionLimit)
        guard !passages.isEmpty else { return "" }
        var text = "This listener's past corrections on this show (newest first):"
        // Pass 79: the words that fired on passages that sold nothing, first,
        // so a profile that shortens this block (`correctionsLimit`) keeps it.
        let rule = FalseAlarmGuard(corrections: Array(passages)).promptRule
        if !rule.isEmpty { text += "\n" + rule }
        for correction in passages {
            // Short: twenty of these still leave the window its room.
            let excerpt = correction.excerpt.count > 200
                ? String(correction.excerpt.prefix(200)) + "…" : correction.excerpt
            if let kind = correction.kind {
                text += "\n- CUT, \(label(forKind: kind)): \"\(excerpt)\""
            } else if let reason = correction.notAdReason, reason == .mostlyShow {
                // Part of it was an ad: an edge lesson, not an example of the show.
                text += "\n- TOO LONG, \(reason.promptNote); cut only the selling part: \"\(excerpt)\""
            } else if let reason = correction.notAdReason {
                text += "\n- KEEP, not an ad or promo (\(reason.promptNote)): \"\(excerpt)\""
            } else {
                text += "\n- KEEP, not an ad or promo: \"\(excerpt)\""
            }
        }
        return text
    }

    /// The app's kind in the prompt's own label words.
    static func label(forKind kind: String) -> String {
        switch SegmentKind(rawValue: kind) {
        case .ad: return "PAID_AD or HOST_READ_AD"
        case .selfPromo: return "SELF_PROMO or GUEST_PLUG"
        case .crossPromo: return "NETWORK_PROMO"
        case .intro: return "INTRO"
        case .outro: return "OUTRO"
        case nil: return kind
        }
    }

    // MARK: What the model found, as cuts

    /// The model's parts as the app's cuts.
    ///
    /// Labels map to kinds as `KIND` in gemini_bench.py; CREDITS becomes an
    /// outro, which is the app's kind for "the sign-off and credits". Start
    /// and end are the first line's start and the last line's end (the
    /// engine has already anchored them on the quoted words), then the
    /// listener's padding and the snap to a measured pause, as the reader's
    /// cuts get. Stretches the ad-free comparison proved were stitched in are
    /// cut even if the model missed them. RECURRING_SEGMENT and MOCK_AD are
    /// kept: nothing is cut there but those proven stitched-in stretches.
    /// Pass 55 (his 31 Oct phone, Jared #954): Qwen3 4B called a produced
    /// Sheath ad — discount code, sponsor in the notes — PAID_AD and funny,
    /// and with Keep Funny Ads on its 3 minutes played. Across his exports
    /// 7 saved cuts were funny on a PAID_AD part. A model's funny flag now
    /// counts only on a host-read ad whose words don't sound produced (the
    /// rule Apple Intelligence's delivery question has kept since Pass 25:
    /// a produced commercial is never a bit).
    static func funnyCounts(_ part: JudgedPart, words: String, seconds: Double) -> Bool {
        part.funny && part.label == .hostReadAd && !AdDetector.soundsProduced(words.lowercased(), seconds: seconds)
    }

    static func cuts(from parts: [JudgedPart], lines: [TimedLine], readerCuts: [DetectedSegment],
                     inserted: [InsertedSpan], silences: [ClosedRange<Double>],
                     padding: Double, duration: Double) -> [DetectedSegment] {
        var cuts: [DetectedSegment] = []
        for part in parts where part.isCut {
            guard lines.indices.contains(part.firstLine), lines.indices.contains(part.lastLine),
                  part.firstLine <= part.lastLine else { continue }
            let kind = part.label.segmentKind ?? .outro
            var cut = DetectedSegment(start: lines[part.firstLine].start + padding,
                                      end: lines[part.lastLine].end - padding,
                                      kind: kind, sponsor: part.sponsor,
                                      confidence: Swift.min(100, Swift.max(0, part.confidence)),
                                      evidence: ["On-device model: \(part.why)"])
            // Pass 31: the finer kind the model named is kept (a guest's plug
            // used to become a plain "Promo"); otherwise read off the words.
            let words = lines[part.firstLine...part.lastLine].map(\.text).joined(separator: " ")
            if kind == .ad {
                cut.style = AdDetector.AdStyle(hostRead: part.label == .hostReadAd,
                                               comedyBit: Self.funnyCounts(part, words: words, seconds: cut.end - cut.start))
            }
            cut.detail = part.label == .guestPlug ? CutDetail.guest.rawValue
                : part.label == .credits ? CutDetail.credits.rawValue
                : CutDetail.classify(kind: kind, text: words)?.rawValue ?? ""
            cuts.append(AdDetector.snap(cut, to: silences, tolerance: 0.8))
        }
        cuts = AdDetector.extendBookends(cuts, duration: duration)

        // Proven stitched in: the reader's own cut for it when there is one
        // (it carries the sponsor and delivery), otherwise the span itself.
        var stitched = readerCuts.filter(\.insertedAtDownload)
        for span in inserted where !stitched.contains(where: { overlap($0, span.start, span.end) > 0.5 }) {
            stitched.append(DetectedSegment(start: span.start, end: span.end, kind: .ad, sponsor: "",
                                            confidence: 100, evidence: ["Not in the host's ad-free copy"],
                                            insertedAtDownload: true))
        }
        for cut in stitched where !cuts.contains(where: { overlap(cut, $0.start, $0.end) >= 0.9 }) {
            cuts.append(cut)
        }
        return cuts.filter { $0.end > $0.start + 1 }.sorted { $0.start < $1.start }
    }

    /// Pass 30: the model's parts as cuts, each checked against the
    /// episode's words and audio (`ModelCutCheck`) so one wild answer can't
    /// remove most of a show, and the reader's sure ads kept where the model
    /// said nothing.
    static func checkedCuts(from parts: [JudgedPart], lines: [TimedLine], readerCuts: [DetectedSegment],
                            inserted: [InsertedSpan], evidence: [EvidenceSpan], silences: [ClosedRange<Double>],
                            padding: Double, duration: Double,
                            corrections: [DetectionCorrection] = [],
                            globalCorrections: [DetectionCorrection] = [],
                            readerShow: [ReaderShowSpan] = []) -> ModelCutCheck.Outcome {
        let proposed = cuts(from: parts, lines: lines, readerCuts: readerCuts, inserted: inserted,
                            silences: silences, padding: padding, duration: duration)
        // Only an explicit "this is a joke ad / a regular bit" vetoes a reader
        // cut; a stretch the model called the show (SHOW) is not a veto.
        let keeps = parts.filter {
            ($0.label == .mockAd || $0.label == .recurringSegment)
                && lines.indices.contains($0.firstLine) && lines.indices.contains($0.lastLine)
                && $0.firstLine <= $0.lastLine
        }.map { lines[$0.firstLine].start...lines[$0.lastLine].end }
        var outcome = ModelCutCheck.verify(proposed, lines: lines, readerCuts: readerCuts, evidence: evidence,
                                           keeps: keeps, duration: duration,
                                           show: ModelCutCheck.lineShow(lines: lines, spans: readerShow))
        // Pass 63 (his 10 Nov Hard test: three 4B models cut "Pete's Back
        // Brace… use code OUCH for nothing off"): a short ad that says of
        // itself it isn't one — an offer of nothing, "not a sponsor", "this
        // show needs a sponsor" — with no web address and no sponsorship
        // hand-off, is the hosts' bit, whoever proposed it (the Reader
        // already leaves it: `SegmentDetector.saysItIsNotAnAd`).
        var jokeNotes: [String] = [], jokeSeconds = 0.0
        outcome.cuts.removeAll { cut in
            guard cut.kind == .ad, !cut.insertedAtDownload, cut.end - cut.start < 45 else { return false }
            let inside = lines.indices.filter { lines[$0].end > cut.start && lines[$0].start < cut.end }
            guard let first = inside.first else { return false }
            let text = inside.map { lines[$0].text }.joined(separator: " ").lowercased()
            guard ![".com", "dot com", " slash ", "brought to you", "sponsored by", "supported by"].contains(where: { text.contains($0) }) else { return false }
            let lead = first > 0 ? lines[first - 1].text.lowercased() : ""
            guard SegmentDetector.saysItIsNotAnAd(text) || SegmentDetector.saysItIsNotAnAd(lead) else { return false }
            jokeNotes.append("left \(ModelCutCheck.clock(cut.start)) alone: it says it isn't an ad (a bit)")
            jokeSeconds += cut.end - cut.start
            return true
        }
        outcome.notes += jokeNotes
        outcome.droppedSeconds += jokeSeconds
        // Pass 30 (his question: where does my feedback go?): the reader
        // already skips a cut that reads like a passage he marked "not an
        // ad"; now a model's cut does too. Same memory, same threshold.
        // The show's corrections and every show's (Pass 79: passed apart, so a
        // word another show's listener rejected counts half here).
        let own = Set(corrections.map(\.excerpt))
        let remembered = corrections + globalCorrections.filter { !own.contains($0.excerpt) }
        if !remembered.isEmpty, case let memory = FeedbackMemory(corrections: remembered), !memory.isEmpty {
            var notes: [String] = []
            var dropped = 0.0
            let kept = outcome.cuts.filter { cut in
                guard !cut.insertedAtDownload else { return true }
                let text = lines.filter { $0.end > cut.start && $0.start < cut.end }.map(\.text).joined(separator: " ")
                if case .rejected(let similarity) = memory.match(text) {
                    notes.append("left \(ModelCutCheck.clock(cut.start)) alone: it reads like a passage you marked not an ad (\(Int(similarity * 100))% alike)")
                    dropped += cut.end - cut.start
                    return false
                }
                return true
            }
            outcome.cuts = kept
            outcome.notes += notes
            outcome.droppedSeconds += dropped
        }
        // Pass 79: the promo words he said weren't selling on this show.
        let falseAlarms = FalseAlarmGuard(corrections: corrections, global: globalCorrections)
        if !falseAlarms.isEmpty {
            outcome.cuts.removeAll { cut in
                guard [.ad, .selfPromo, .crossPromo].contains(cut.kind), !cut.insertedAtDownload else { return false }
                let text = lines.filter { $0.end > cut.start && $0.start < cut.end }.map(\.text).joined(separator: " ")
                guard let words = falseAlarms.veto(text, seconds: cut.end - cut.start) else { return false }
                outcome.notes.append("left \(ModelCutCheck.clock(cut.start)) alone: its only promo words (\(words)) are ones you said weren't selling on this show")
                outcome.droppedSeconds += cut.end - cut.start
                return true
            }
        }
        return outcome
    }

    /// How much of `cut` lies inside start…end, 0–1.
    private static func overlap(_ cut: DetectedSegment, _ start: Double, _ end: Double) -> Double {
        let length = cut.end - cut.start
        guard length > 0 else { return 0 }
        return Swift.max(0, Swift.min(cut.end, end) - Swift.max(cut.start, start)) / length
    }

    // MARK: Stored on the episode

    /// The reader's cuts as saved on the episode (`readerSegmentsData`), so
    /// both answers exist for comparison.
    struct StoredCut: Codable, Sendable, Equatable {
        var start: Double
        var end: Double
        var kind: String
        var sponsor: String
        var confidence: Int
        var delivery: String
        var comedyBit: Bool
        var insertedAtDownload: Bool
        var evidence: String
    }

    static func encode(_ cuts: [DetectedSegment]) -> Data? {
        let stored = cuts.map { cut in
            StoredCut(start: cut.start, end: cut.end, kind: cut.kind.rawValue, sponsor: cut.sponsor,
                      confidence: cut.confidence,
                      delivery: cut.style.map { $0.hostRead ? "host" : "produced" } ?? "",
                      comedyBit: cut.style?.comedyBit ?? false,
                      insertedAtDownload: cut.insertedAtDownload,
                      evidence: cut.evidence.joined(separator: " · "))
        }
        return try? JSONEncoder().encode(stored)
    }
}
