import Foundation

// MARK: - The sentence-level detector (pass 13)
//
// Replaces the window detector's structure; see claude/DETECTION-AUDIT.md for
// why. The short version: the old detector decided in 45-second windows and
// 12-second pieces, let single keywords overrule the model, pulled edges back
// to any line with a cue word, and fused neighbouring cuts. On Matt and Shane's
// Secret Podcast 633 that turned a 20-second ad into a 47-second cut, a
// BlueChew read plus the hosts' own tour dates into one three-minute "ad", and
// "Let's do the Patreon. Goodbye everybody." into a Patreon promotion.
//
// This one works on sentences, with the time of every word:
//
// 1. Sentences, built from word times (a recognizer chunk can hold the end of
//    one thing and the start of the next).
// 2. Candidates: cheap signals decide which stretches are worth reading —
//    permissive on purpose, because a stretch not read here is never cut.
// 3. Labels: the model labels numbered sentences in overlapping batches, with
//    unlabelled context either side, using a fuller set of types than before.
//    Keywords never overrule it.
// 4. Smoothing: a Viterbi pass over the labels, so the answer is a sensible
//    sequence — conversation, ad, self-promotion, conversation — not a
//    flicker of independent guesses.
// 5. Spans: runs of one type, edged on the first and last word, each with a
//    confidence for its type and for each edge.

/// What a sentence is doing. Richer than `SegmentKind`: conversation is a
/// label in its own right, and so is the show's own sign-off.
enum SentenceLabel: Character, CaseIterable, Sendable {
    /// The show itself, including jokes about sponsors, mentions of Patreon,
    /// "let's take a break" and the hosts' own goodbye.
    case content = "C"
    /// A paid read, host-read or produced, including the hosts joking about
    /// that product straight after it.
    case advertisement = "A"
    /// The show's own things: tour dates, merch, Patreon, bonus episodes.
    case selfPromotion = "S"
    /// Another show, a network, an app: "watch us on Spotify", "download the
    /// SiriusXM app".
    case networkPromotion = "N"
    /// The opening before the conversation: theme, network ident, "welcome to".
    case opening = "I"
    /// After the goodbye: credits, theme, "thanks for listening".
    case closing = "O"

    var kind: SegmentKind? {
        switch self {
        case .content: return nil
        case .advertisement: return .ad
        case .selfPromotion: return .selfPromo
        case .networkPromotion: return .crossPromo
        case .opening: return .intro
        case .closing: return .outro
        }
    }
}

/// One sentence, from its first word to its last.
struct Sentence: Sendable {
    var text: String
    var start: Double
    var end: Double
}

/// A span the detector is offering, with what it is unsure of.
struct SegmentFinding: Sendable {
    var kind: SegmentKind
    var start: Double
    var end: Double
    var sponsor: String
    /// How consistently its sentences were given its type, 0–100.
    var confidence: Int
    /// How clear the change is at each edge, 0–100: the labels either side
    /// agree, and the sentence just outside was read as conversation.
    var startConfidence: Int
    var endConfidence: Int
    /// First and last sentence indexes, for the review screen's transcript.
    var firstSentence: Int
    var lastSentence: Int
    /// Plain-English facts behind it, for the review screen. See
    /// `SegmentEvidence`.
    var evidence: [String] = []
    /// Stitched in at download: found by the ad-free comparison (or, in the
    /// lab, a repeated-ad fingerprint). Its edges are exact; nothing moves them.
    var insertedAtDownload = false
    /// Audio that plays again — in the show's other episodes or twice in
    /// this one (`AdPrints`). Its edges are exact too.
    var repeatedAudio = false
    /// `CutDetail` raw value, or "".
    var detail = ""
    /// Where the sentence labels started it, before any edge walk (pass 21b):
    /// the walk may only add lines before this if one of them sells.
    var labelFirst: Int?
    /// An ad's delivery — host-read or produced, played for laughs or not —
    /// from the own reader (pass 25). Nil when unknown.
    var style: AdDetector.AdStyle?

    /// Under this, the listener is asked to look rather than told it is right.
    var needsReview: Bool { confidence < 70 || min(startConfidence, endConfidence) < 50 }
}

actor SegmentDetector {

    /// The last run's votes, for the detection lab's trace. Never read in the app.
    private static let lastVotesValue = LockedValue<[[SentenceLabel: Int]]>([])
    static var lastVotes: [[SentenceLabel: Int]] { get { lastVotesValue.value } set { lastVotesValue.value = newValue } }

    /// The costs that trade speed against care, in one place so the lab can
    /// measure them (see `Tools/DetectionLab`). The defaults are what the app
    /// runs; each was chosen by measurement on the regression episodes.
    struct Tuning: Sendable {
        /// Sentences per labelling question, and how far apart questions
        /// start. A step equal to the size labels each sentence once.
        var labelSize = 12
        var labelStep = 6
        /// Seconds read either side of a window the screen flagged, and of a
        /// sentence holding a web address or code.
        var hitPad: Double = 60
        var cuePad: Double = 30
        /// Edges whose labels were at least this clear are not walked
        /// sentence by sentence. 101 walks every edge.
        var walkBelow = 101
        /// Independent questions asked at once (screening, labelling).
        var parallel = 3
        /// Pass 23: PodSkipper's own reader (`FastReader`) on every
        /// sentence. Off only in the lab, to compare.
        var useFast = true
        /// A 45-second window is read closely when one of its sentences is
        /// at least this likely to be promotion, by the fast reader, instead
        /// of asking the model about the window. Nil (the default): the
        /// model is asked, as before. Measured leave-one-show-out, the fast
        /// reader reaches only 40 of 49 host-read ads and 13 of 19
        /// self-promotions at 0.15 (DETECTION-AUDIT §17), so it doesn't
        /// replace the window question yet.
        var fastScreen: Double? = nil
        /// What the fast reader's opinion of a sentence counts for beside
        /// one model label (a sentence the model reads gets about two).
        var fastVote: Double = 0.5
        /// Multiplies the fast reader's promotion labels before they vote.
        /// 1: where only it reads, it cuts only what it's more sure is
        /// promotion than conversation — a provisional result misses ads
        /// rather than cutting the show.
        var fastBoost: Double = 1
        /// Ask the model to label only the batches the fast reader isn't
        /// sure of.
        var skipSureBatches = false
        /// Pass 25: PodSkipper's own full reader (`SentenceTagger`) labels
        /// every sentence and Apple's model is asked nothing — the same
        /// process on screen, locked, on battery or charging. Off only in the
        /// lab, to compare with the old model-driven detector.
        var ownReader = true
        /// Multiplies the reader's promotion probabilities before they vote
        /// (1: as trained). Pass 44: 0.9 for the retrained readers — on 38 of
        /// his labelled episodes they never saw, 1.4 s an hour more ad time
        /// heard for 2.2 s an hour less of the show cut (18.6 → 20.0 heard,
        /// 19.6 → 17.4 cut); his targets weigh show cut twice as heavily.
        var tagBoost: Double = 0.9
        /// Two pieces of one kind are one read when the reader gives the
        /// stretch between them at least this much promotion on average
        /// (the old detector asked the model about the whole).
        var joinFloor: Double = 0.25
        /// A span the reader gives less than this much promotion on
        /// average, taken whole, is dropped.
        var keepFloor: Double = 0.3
        /// The smoothing's price (log units) for going between the show and
        /// something else, and between two kinds of promotion. Nil: 1 for the
        /// own reader, whose probabilities are calibrated (measured on the 17
        /// fixtures: 3 lost short produced spots of two or three long
        /// sentences), and 3 for the model's labels, as before.
        var switchCost: Double?
        var betweenCost: Double = 1.2
        /// Pass 56: a cut's first and last sentences — and any run inside it
        /// of at least `showRunSeconds` — that the reader gives less than
        /// this chance of being anything but the show, and that sell nothing,
        /// are left uncut. Nil: off.
        /// Off: on held-out fold readers it cut less show (41.5 heard / 15.7
        /// cut → 42.8 / 14.1 s/h), but with the shipped readers on the 13
        /// episodes they never saw it only added heard time (11.7 → 13.0,
        /// show cut 10.1 both). Kept for the lab (`LAB_SHOWFLOOR`).
        var showFloor: Double? = nil
        /// Splitting inside a cut at such runs was measured too: it gave
        /// back more ad time than show (20 s runs: 45.1 heard / 14.1 cut
        /// against 42.8 / 14.1 for edges alone), so it is off.
        var showRunSeconds: Double = .infinity
        /// Pass 81: where a break starts is the Reader's call. After every edge walk, a paid read's, a promo's or a
        /// plug's leading sentences that the Reader gives under this chance of being promotion, and that sell
        /// nothing (no opener, offer, address or code), come off the cut (`readerStartsTheBreak`). Pass 80 measured
        /// the cut starts: about half of the show seconds cut before a real break were sentences the Reader itself
        /// called the show, pulled in by the word-driven walks (brand named up to 45 s back, openers 90 s back). Nil: off.
        /// Measured (eval v2, 313 channel-held-out episodes, cross-fitted, paired bootstrap; `build/p81/decision.json`):
        /// with the Ettin readers, at matched show cut, +1.3 % of ad seconds cut and −2.3 s/h of cost (heard + 2 × show
        /// cut), both CIs clear of zero; with finalv4 neutral (−0.9 s/h, CI across zero). On.
        var leadFloor: Double? = 0.5
        /// Pass 81: a paid read the Reader gives at least this much promotion on average is kept even when its words
        /// offer nothing the word lists know (`settle`): spots that sell with no address or code ("search Tallyline
        /// on your phone", a car ad, a drug ad's "ask your doctor") were dropped as "offers nothing" however sure the
        /// Reader was. Nil: off. Measured at 0.9 (eval v2, finalv4): +1.3 % of ad seconds at matched show cut,
        /// −1.9 s/h of cost, both CIs clear of zero, show cut unchanged. On.
        var readerSureAd: Double? = 0.9
        /// Pass 56: two plugs within 30 s are one run only if the reader's
        /// average chance of the show between them is under this. Nil: always.
        /// Pass 56 measured 0.5: it kept the Hard test's guest plug apart from
        /// the credits, but on his held-out episodes it split real runs of
        /// tour dates with banter between them (heard 42.8 → 43.3 s/h).
        /// Pass 63: 0.7 — on all 71 labelled episodes (show-held-out Reader)
        /// it changes nothing (PodSkipper Test 77.3 both ways, the same
        /// breaks noticed), and two plugs are never joined across talk the
        /// Reader reads as the show at 70 % or more.
        var plugGapShow: Double? = 0.7
        /// Pass 63: a paid read or a plug ends at its last line that sells or
        /// plugs something (`endWhereItSells`). Off only in the lab, to compare.
        var endsWhereItSells = true
        /// …only where the Reader wavers on the lines after it: one of them
        /// under `tailWavers` of being that kind, or all of them under
        /// `tailMean` on average.
        var longestTail: Double = 30
        var tailWavers = 0.8
        var tailMean = 0.9
        /// Pass 63: a short "ad" that says of itself it isn't one is a bit
        /// (`saysItIsNotAnAd`). Off only in the lab.
        var keepsJokeAds = true
        /// …for a cut under this many seconds. Pass 81: the Ettin Reader runs a joke ad on into the banter after it
        /// (Hard v6: "Pete's Back Brace… nothing off" and the tour stories, one 68 s cut), past Pass 63's 45 s.
        var jokeAdLongest: Double = 90
        /// Pass 81: an opener that names the show ("From Copperline Audio, this is Kitchen Table.", "Welcome to …")
        /// in the first two minutes, which the Reader gives real weight as the opening, starts the intro
        /// (`introByName`). Basic's intro was a near tie for every Reader (show 0.49, opening 0.46). Off only in the lab.
        var namedIntro = true
        /// Pass 63: what follows the credits keeps its own kind (`credits`).
        var splitsAfterCredits = true
        /// Pass 64: a cut holding back-to-back breaks of different kinds —
        /// a plug then an ad, an ad then another show's promo — is cut where
        /// the kind changes (`kindsApart`). Off only in the lab (`LAB_KINDS=0`).
        var splitsKinds = true
        /// In `kindsApart`, a sentence whose words say nothing counts as ad
        /// when the Reader gives it at least this (`LAB_KINDSURE`). Pass 64
        /// set 0.95, the pair's certainty; the four Readers' average is
        /// flatter (the Hard sample's "Taxes done in an afternoon? With
        /// Ledgerly, yes." after another show's promo: 0.96 with the pair,
        /// 0.73–0.77 with four), so the ad went with the promo before it.
        /// Pass 66, measured: Hard 97 → 98 with four (the pair stays 98;
        /// 0.7 would cost the pair a kind), Basic 93; 71 show-held-out
        /// episodes 78.7 → 78.7 (one plug/ad boundary 5 s nearer the label);
        /// 11 test episodes unchanged (`build/p66/kindsure.txt`).
        var wordlessAdSure = 0.75
        /// Pass 66: spoken credits at the end of an episode that no
        /// cut covers are an outro (`creditsAtTheEnd`). Off only in the lab
        /// (`LAB_CREDITWORDS=0`).
        var cutsSpokenCredits = true
        /// Pass 82: a paid read keeps when a run of sentences the Reader is sure of (each at `readerSureAd` or more)
        /// lasts at least this many seconds inside it, whatever the lines the edge walks added around it. The
        /// average over the whole span let three show lines a brand walk had pulled in drop a 50 s read the Reader
        /// held at 0.98 ("This video is supported by G.Skill…", eval v2). Nil: the average only.
        var sureCore: Double? = 15
        /// Pass 82: where a break ends is the Reader's call too: a paid read's, a promo's or a plug's last sentences the
        /// Reader gives under this chance of being promotion, and that sell or plug nothing, come off
        /// (`readerEndsTheBreak`, the mirror of `leadFloor`). Nil: off. 0.3, not 0.5: at 0.5 it gave back the last
        /// 11 s of a tour plug (CumTown) and 9 s of a produced spot's quiet ending (Stavvy's World) on his phone; eval v2
        /// is the same at both (cross-fitted cost −2.37 vs −2.40 s an hour against 0dcae74, `build/p82/decision82.json`).
        var tailFloor: Double? = 0.3
        /// Pass 82: `trimTalkBeforePlug` stops at the first line the Reader calls promotion (`leadFloor`, else 0.5): it
        /// gave back 51 s of a membership pitch the Reader held at 0.95–0.99 (The Peter Attia Drive) and 24 s of a
        /// Liquid IV spot (Whiskey Ginger) on his phone, because their words named no tickets, dates or website.
        var plugTrimReads = true
        /// Pass 82: `joinPlugs` never folds a read the Reader calls a paid ad (its sentences' mean ad probability at
        /// least 0.5) into a plug: the joined cut became self-promotion and the plug trim then cut its start.
        var joinKeepsReads = true
        /// Pass 83: where the paid reads are is decoded from the Reader in one pass over the whole episode (`spanDecoded`):
        /// a two-state best path (show / promotion) whose evidence is each sentence's promotion log-odds weighted by its
        /// length, and which pays this much to open a break. It replaces the reads and other shows' promos the stages
        /// above assembled from votes, edge walks and word rules; ads stitched in at download or heard again keep, and so
        /// do plugs, intros and credits. Nil: off (the stages' own reads). Needs the own reader. Shipped at 10 (version 70).
        var spanDecoder: Double? = 10
        /// …each sentence's evidence counts at least this many seconds' worth: short banter lines between two reads
        /// (Hard v6: eight 2–3 s lines the Reader holds at 70–89 % show) end a break as surely as long ones.
        var spanMinSeconds: Double = 5
        /// Pass 87 (lab, off until eval v9 says otherwise): inside a decoded break, a run of sentences the Reader holds
        /// below `spanGapBelow` promotion for at least this many seconds is the show between two reads, not part of
        /// one (Hard v6: seven lines of Tucson Q&A at 35–67 % between Hushwell's close and a produced spot, bridged
        /// because τ 10 outweighs 20 s of weak evidence). 0: off.
        var spanGapSeconds: Double = 0
        var spanGapBelow: Double = 0.7
        /// Pass 98: a stretch longer than this with no words in it ends a break; each side has to be worth one by itself.
        /// A show in another language (or music) has nothing between its ads for the Reader to call show: two breaks
        /// 20 minutes apart became one 21-minute ad, dropped as too long, and a shorter stretch would have been cut.
        /// In 354 exactly known ad stretches the longest wordless pause is 6.3 s (`build/p98/quiet.py`). 0: off.
        var quietGapSeconds: Double = 20
    }

    /// The reader's probabilities (`SentenceTagger.labels` order) for the
    /// sentences being read, when the own reader is in use (pass 25).
    private var tag: [[Double]]?
    /// Pass 64: each sentence read and the Reader's show probability.
    private(set) var readerShow: [ReaderShowSpan] = []

    /// Lab only: the reader's probabilities read from a file (rows of
    /// start, end, then the six probabilities) instead of computed —
    /// tagger.py's out-of-fold answers (`LAB_TAGPROBS`).
    nonisolated(unsafe) static var labTagRows: [[Double]]?

    /// A model label, in vote units; the fast reader's votes are fractions
    /// of this (pass 23).
    static let modelVote = 10
    nonisolated(unsafe) static var tuning = Tuning()

    /// What the listener's dragged handles taught about this show's edges:
    /// words they cut away (outside) and words they pulled in (inside).
    private var lessons: (inside: [String], outside: [String]) = ([], [])

    private static func lessonMatch(_ sentence: String, _ phrases: [String]) -> Bool {
        let plain = AdDetector.normalise(sentence)
        guard plain.split(separator: " ").count >= 2 else { return false }
        return phrases.contains { p in
            (p.split(separator: " ").count >= 3 && plain.contains(p)) || (plain.split(separator: " ").count >= 3 && p.contains(plain))
        }
    }

    // MARK: Sentences

    /// Recognizer chunks split into sentences at . ? ! using each word's time.
    /// A chunk with no word times (a transcript stored before pass 13) is kept
    /// whole.
    static func sentences(from segments: [TranscriptSegment]) -> [Sentence] {
        var out: [Sentence] = []
        for segment in segments {
            guard !segment.words.isEmpty else {
                // A transcript made before word times were kept stays in its
                // recognizer chunks. Splitting them at sentence ends with times
                // shared out by length was tried in pass 15 and measured worse
                // on both lab episodes without word times: Legion of Skanks lost
                // most of two host-reads and Conan lost a pre-roll. The labels
                // are asked twelve sentences at a time, and shorter sentences
                // meant each question saw too little of the break.
                let text = segment.text.trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { out.append(Sentence(text: text, start: segment.start, end: segment.end)) }
                continue
            }
            var current: [TranscriptWord] = []
            func flush() {
                guard let first = current.first, let last = current.last else { return }
                let text = current.map(\.text).joined(separator: " ")
                    .replacingOccurrences(of: " ,", with: ",")
                out.append(Sentence(text: text, start: first.start, end: last.end))
                current = []
            }
            for word in segment.words {
                // A long pause is a boundary even without punctuation.
                if let last = current.last, word.start - last.end > 1.2 { flush() }
                current.append(word)
                if let mark = word.text.last, ".?!".contains(mark), current.count >= 2 { flush() }
            }
            flush()
        }
        return out.sorted { $0.start < $1.start }
    }

    // MARK: Candidates

    /// Words that make a window worth asking about. Only ever a reason to
    /// look — never, as before, a reason to cut.
    static let cues = [
        "sponsor", "brought to you", "support for", "promo code", "use code", "offer code",
        "code ", ".com", "dot com", " slash ", "percent off", "% off", "free trial", "terms apply",
        "restrictions apply", "offer details", "patreon", "merch", "tickets", "tour", "on sale",
        "subscribe", "rate and review", "wherever you get", "spotify", "download the", "app store",
        "free shipping", "first order", "first purchase", "save ", "drink responsibly", "21 plus",
        "must be 21", "visit ", "go to ", "head to ", "sign up", "limited time", "new episodes",
        "listen to", "this episode", "today's episode", "thanks for listening", "produced by",
        "welcome to", "goodbye", "see you next", "you've been listening to", "you have been listening to",
        "you are listening to", "you're listening to"
    ]

    // MARK: Labelling

    static let labelInstructions = """
    You label every numbered sentence of a podcast transcript with one letter.

    Reply with a single line of number-letter pairs and nothing else, like this:
    1C 2C 3C 4A 5A 6A 7S 8C

    C  the show itself: the hosts and guests talking. This includes joking about a sponsor or about doing an ad, mentioning Patreon or a product as part of the conversation, "let's take a break", "let's do the Patreon", and the hosts saying goodbye.
    A  an advertisement: a paid read for a company's product, read by a host or a produced commercial, from its first sentence about the product through the offer, the code or website and any legal line. The hosts joking about that same product right after the read are still A.
    S  the show promoting itself: its own tour dates and tickets, merch, Patreon or membership, bonus or ad-free episodes, a host's own special or book.
    N  promoting something else that is not a paid product read: another podcast, a network, or an app or platform ("new episodes on Spotify", "download the SiriusXM app").
    I  the opening before the conversation: theme song, network announcement, "welcome to the show".
    O  after the goodbye: closing theme, credits, "thanks for listening".

    Judge each sentence by what it is doing where it is, never by a single word. The sentences marked BEFORE and AFTER are context only; do not label them.
    """

    private struct Batch {
        let indexes: Range<Int>
    }

    /// Overlapping batches of `size` sentences, `step` apart, covering the
    /// sentences inside `ranges`.
    private static func batches(_ sentences: [Sentence], ranges: [ClosedRange<Double>],
                                size: Int = 12, step: Int = 6) -> [Batch] {
        var out: [Batch] = []
        for range in ranges {
            guard let first = sentences.firstIndex(where: { $0.end > range.lowerBound }),
                  let last = sentences.lastIndex(where: { $0.start < range.upperBound }),
                  first <= last else { continue }
            var cursor = first
            while cursor <= last {
                let upper = min(cursor + size, last + 1)
                out.append(Batch(indexes: cursor..<upper))
                if upper > last { break }
                cursor += step
            }
        }
        return out
    }

    private static func prompt(_ batch: Batch, sentences: [Sentence], showTitle: String) -> String {
        let before = sentences[max(0, batch.indexes.lowerBound - 5)..<batch.indexes.lowerBound]
            .map(\.text).joined(separator: " ")
        let after = sentences[batch.indexes.upperBound..<min(sentences.count, batch.indexes.upperBound + 5)]
            .map(\.text).joined(separator: " ")
        var lines: [String] = []
        let show = AdDetector.scrub(showTitle)
        if !show.isEmpty { lines.append("Show: \(show).") }
        lines.append("BEFORE: \(before.isEmpty ? "(start of episode)" : before)")
        for (n, index) in batch.indexes.enumerated() {
            lines.append("\(n + 1). \(sentences[index].text)")
        }
        lines.append("AFTER: \(after.isEmpty ? "(end of episode)" : after)")
        return lines.joined(separator: "\n")
    }

    /// "1C 2A 3a" → [0: C, 1: A, 2: A].
    static func parseLabels(_ reply: String, count: Int) -> [Int: SentenceLabel] {
        var out: [Int: SentenceLabel] = [:]
        let pattern = CompiledPattern.of(#"(\d+)\s*[\.:=\-]?\s*([A-Za-z])\b"#)
        for match in reply.matches(of: pattern) {
            guard let n = Int(match.output[1].substring ?? ""), n >= 1, n <= count,
                  let letter = match.output[2].substring?.uppercased().first,
                  let label = SentenceLabel(rawValue: letter) else { continue }
            if out[n - 1] == nil { out[n - 1] = label }
        }
        return out
    }

    // MARK: Smoothing

    /// The most likely sequence of labels given the votes.
    ///
    /// Each sentence's votes give it a score for each label; changing label
    /// costs something, so a single odd vote inside a run doesn't split it,
    /// but a change the votes agree on goes through. Sentences nobody read
    /// (outside every candidate stretch) are conversation.
    static func smooth(_ votes: [[SentenceLabel: Int]], sentences: [Sentence]) -> [SentenceLabel] {
        let labels = SentenceLabel.allCases
        let n = votes.count
        guard n > 0 else { return [] }
        let duration = sentences.last?.end ?? 0

        func emission(_ i: Int, _ label: SentenceLabel) -> Double {
            let v = votes[i]
            let total = v.values.reduce(0, +)
            // Position: an opening can only be near the start, a closing
            // only near the end.
            if label == .opening, sentences[i].start > 240 { return -30 }
            if label == .closing, sentences[i].end < duration - 360 { return -30 }
            guard total > 0 else { return label == .content ? 0 : -8 }
            let share = Double(v[label] ?? 0) / Double(total)
            // Laplace-ish, in log space: agreement is cheap, disagreement dear.
            return log(0.03 + 0.97 * share)
        }
        let switchCost = tuning.switchCost ?? (tuning.ownReader ? 1.0 : 3.0), betweenCost = tuning.betweenCost
        func transition(_ a: SentenceLabel, _ b: SentenceLabel) -> Double {
            if a == b { return 0 }
            if a == .content || b == .content { return -switchCost }
            return -betweenCost  // ad → self-promotion needs no conversation between
        }

        var score = [[Double]](repeating: [Double](repeating: -.infinity, count: labels.count), count: n)
        var back = [[Int]](repeating: [Int](repeating: 0, count: labels.count), count: n)
        for (k, label) in labels.enumerated() {
            score[0][k] = emission(0, label) + (label == .content ? 0 : -1)
        }
        for i in 1..<n {
            for (k, label) in labels.enumerated() {
                let e = emission(i, label)
                var best = -Double.infinity, arg = 0
                for (j, previous) in labels.enumerated() {
                    let s = score[i - 1][j] + transition(previous, label)
                    if s > best { best = s; arg = j }
                }
                score[i][k] = best + e
                back[i][k] = arg
            }
        }
        var k = score[n - 1].indices.max { score[n - 1][$0] < score[n - 1][$1] } ?? 0
        var path = [SentenceLabel](repeating: .content, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) {
            path[i] = labels[k]
            k = back[i][k]
        }
        return path
    }

    // MARK: Detection

    /// Every stage, start to finish.
    func detect(segments: [TranscriptSegment],
                knownSponsors: [String] = [],
                corrections: [DetectionCorrection] = [],
                globalCorrections: [DetectionCorrection] = [],
                showTitle: String = "",
                episodeTitle: String = "",
                showNotes: String = "",
                minimumConfidence: Int = 60,
                hints: [ClosedRange<Double>] = [],
                inserted: [ClosedRange<Double>] = [],
                produced: [AdPrints.Produced] = [],
                progress: (@Sendable (Double) -> Void)? = nil) async throws -> (findings: [SegmentFinding], log: [String]) {
        // Pass 25: the own reader needs nothing from Apple Intelligence.
        let ownReader = Self.tuning.ownReader
        if !ownReader, let reason = AdDetector.availability() { throw AdDetectorError.modelUnavailable(reason) }
        let edgeLessons = corrections.filter { $0.boundary != nil }
        // Pass 79: promo words the listener said came up in passages that
        // weren't ads, read by the Reader's probabilities and the final cuts.
        let falseAlarms = FalseAlarmGuard(corrections: corrections, global: globalCorrections)
        lessons = (edgeLessons.filter { $0.boundary?.hasPrefix("inside") == true }.map { AdDetector.normalise($0.excerpt) },
                   edgeLessons.filter { $0.boundary?.hasPrefix("outside") == true }.map { AdDetector.normalise($0.excerpt) })
        // Stretches the ad-free copy doesn't have are ads already, to the
        // frame. The model reads the episode as the host uploaded it: those
        // sentences are taken out before anything else happens, so they are
        // never read, never context for a question, and never make the
        // conversation next to them look like the ad it borders (measured on
        // MSSP 633: with them left in as context, 47 s of talk before a break
        // was called an ad).
        let allSentences = Self.sentences(from: segments)
        func isInserted(_ s: Sentence) -> Bool {
            let middle = (s.start + s.end) / 2
            return inserted.contains { $0.contains(middle) }
        }
        let sentences = inserted.isEmpty ? allSentences : allSentences.filter { !isInserted($0) }
        guard !sentences.isEmpty else { return ([], []) }
        var log: [String] = ["sentences: \(sentences.count)"]
        let noteSponsors = AdDetector.sponsorsFromNotes(showNotes)
        let names = (knownSponsors + noteSponsors).map(AdDetector.normalise).filter { $0.count >= 3 }
        let readable = sentences
        if !inserted.isEmpty {
            log.append("inserted at download: \(inserted.map { "\(Self.clock($0.lowerBound))–\(Self.clock($0.upperBound))" }), "
                       + "\(allSentences.count - sentences.count) sentences not read")
        }

        var hits: [ClosedRange<Double>] = []
        let votes: [[SentenceLabel: Int]]
        if ownReader {
            // Pass 25: PodSkipper's own reader labels every sentence, with
            // about a minute of the conversation either side, in seconds.
            // Nothing is asked of Apple's model, so nothing iOS limits: the
            // same process whether the phone is locked or not.
            JobHeartbeat.shared.setPhase("Reading every sentence in context")
            guard let rawProbabilities = Self.readSentences(readable) else {
                throw AdDetectorError.readerDidNotOpen(SentenceTagger.lastProblem)
            }
            // The reader's weights stay fixed, but listener feedback is applied
            // as a lightweight per-show online adaptation layer. This makes
            // thumbs-up/down useful immediately without retraining a model on
            // the phone or blocking background processing.
            let ownExcerpts = Set(corrections.map(\.excerpt))
            let feedback = FeedbackMemory(corrections: corrections
                                          + globalCorrections.filter { !ownExcerpts.contains($0.excerpt) })
            let probabilities = falseAlarms.damp(Self.applyFeedback(rawProbabilities, to: readable, memory: feedback),
                                                 texts: readable.map(\.text))
            tag = probabilities
            readerShow = zip(readable, probabilities).map { ReaderShowSpan(start: $0.start, end: $0.end, show: $1.first ?? 0) }
            votes = Self.readerVotes(probabilities, boost: Self.tuning.tagBoost)
            log.append("own reader: \(readable.count) sentences")
            JobHeartbeat.shared.beat()
            progress?(0.65)
        } else {
        tag = nil
        // 0. PodSkipper's own reader, every sentence, in well under a second
        // and without Apple's model (pass 23). Where it's sure, the model
        // isn't asked where to look; everywhere, it votes.
        let fast: [[Double]]? = Self.tuning.useFast ? FastReader.shared?.probabilities(readable) : nil
        log.append(fast == nil ? "fast reader: off" : "fast reader: \(readable.count) sentences")

        // 1. Where to look.
        JobHeartbeat.shared.setPhase("Reading the whole episode for anything that sounds like selling")
        if let fast, let threshold = Self.tuning.fastScreen {
            hits = Self.fastHits(readable, fast: fast, threshold: threshold, names: names, log: &log)
            progress?(0.35)
        } else {
            hits = await screen(readable, names: names, episodeTitle: episodeTitle, log: &log) {
                progress?(0.35 * $0)
            }
        }
        // Audio that plays again is produced; what sits beside it is often
        // the rest of the break (the first of two Mountain Dew reads on Your
        // Mom's House), so it is read closely too.
        hits += produced.map { $0.start...$0.end }
        // Outside evidence (SponsorBlock, for a show with a YouTube upload):
        // somewhere to look, never a cut by itself.
        if !hints.isEmpty {
            log.append("hints: \(hints.map { "\(Self.clock($0.lowerBound))–\(Self.clock($0.upperBound))" })")
            hits += hints
        }
        let ranges = Self.subtract(Self.lookRanges(hits: hits, sentences: sentences), inserted)
        let covered = ranges.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
        log.append("reading \(ranges.count) stretches, \(Int(covered)) s of \(Int(sentences.last!.end)) s")
        for range in ranges { log.append("read \(Self.clock(range.lowerBound))–\(Self.clock(range.upperBound))") }

        // 2. What each sentence is.
        JobHeartbeat.shared.setPhase("Labelling each sentence in \(ranges.count) stretch\(ranges.count == 1 ? "" : "es") (\(Int(covered / 60)) min)")
        votes = await label(sentences, ranges: ranges, names: names, showTitle: showTitle,
                            fast: fast, log: &log) {
            progress?(0.35 + 0.3 * $0)
        }
        }
        Self.lastVotes = votes

        // 3. The sequence, as spans.
        var findings = Self.assemble(sentences, votes: votes, corrections: corrections,
                                     globalCorrections: globalCorrections,
                                     minimumConfidence: minimumConfidence, log: &log)

        findings = Self.bridge(findings, sentences: sentences, votes: votes, log: &log)

        // 4. Is each span what it says it is, read as a whole in context?
        JobHeartbeat.shared.setPhase("Checking \(findings.count) find\(findings.count == 1 ? "" : "s") in context")
        var verified: [SegmentFinding] = []
        for (n, finding) in findings.enumerated() {
            if let kept = await verify(finding, sentences: sentences, log: &log) { verified.append(kept) }
            progress?(0.65 + 0.05 * Double(n + 1) / Double(max(1, findings.count)))
        }
        findings = await joinParts(verified, sentences: sentences, log: &log)
        if tag != nil { findings = Self.handOffToOffer(findings, sentences: sentences, log: &log) }

        // Screening said a window was promotional and the sentence labels
        // produced nothing there: the labels are close to a coin toss on
        // chatty stretches (tour dates read between jokes), and the question
        // about a whole section is not. So the window becomes a span, the
        // section question says what kind it is, and the edges are walked.
        for (h, hit) in hits.enumerated() where !findings.contains(where: { $0.start < hit.upperBound && $0.end > hit.lowerBound }) {
            progress?(0.70 + 0.05 * Double(h + 1) / Double(max(1, hits.count)))
            guard let first = sentences.firstIndex(where: { $0.end > hit.lowerBound }),
                  let last = sentences.lastIndex(where: { $0.start < hit.upperBound }), first < last else { continue }
            let probe = SegmentFinding(kind: .ad, start: sentences[first].start, end: sentences[last].end,
                                       sponsor: "", confidence: 50, startConfidence: 30, endConfidence: 30,
                                       firstSentence: first, lastSentence: last)
            // The window's own words must sell something. The section
            // question sees the read next door as context and said "ad" for
            // the chat right after a Babbel read on 2 Bears (41 s cut).
            let sells = Self.strongCues + ["sponsor", "in stores", "near you", "download", "sign up", "free trial",
                                           "visit", "go to", "head to", "offer", "code"]
            let selling = (first...last).filter { i in
                let lower = sentences[i].text.lowercased()
                return sells.contains { lower.contains($0) }
            }
            guard let firstSelling = selling.first else { continue }
            // …and not only in the first seconds right after a read already
            // found: that is the read's own last line inside the window.
            let readJustBefore = findings.contains { $0.kind == .ad && $0.end <= probe.start + 1 && probe.start - $0.end <= 10 }
            if readJustBefore, sentences[selling.last ?? firstSelling].start < probe.start + 10 { continue }
            if let kind = await classify(probe, sentences: sentences, log: &log), kind == .ad {
                var found = probe
                found.kind = kind
                found.sponsor = kind == .ad ? Self.sponsorName(in: sentences[first...last].map(\.text).joined(separator: " ")) : ""
                log.append("from screening: \(kind.rawValue) \(Self.clock(found.start))–\(Self.clock(found.end))")
                findings.append(found)
            }
        }
        findings.sort { $0.start < $1.start }
        progress?(0.75)

        // 5. Each edge, sentence by sentence.
        for n in findings.indices where findings[n].labelFirst == nil { findings[n].labelFirst = findings[n].firstSentence }
        JobHeartbeat.shared.setPhase("Finding where each of \(findings.count) starts and ends")
        for (n, finding) in findings.enumerated() {
            findings[n] = await refine(finding, sentences: sentences, others: findings, log: &log)
            progress?(0.75 + 0.17 * Double(n + 1) / Double(max(1, findings.count)))
        }
        findings = Self.completeShortReads(findings, sentences: sentences,
                                           sureShow: tag.map { $0.map { $0[0] >= Self.sureShow } }, log: &log)
        // A paid read under ten seconds is a brand named in passing; a plug
        // under four is a phrase.
        findings = findings.filter { f in
            let floor: Double = f.kind == .ad ? 10 : 2.5
            if f.end - f.start < floor { log.append("\(Self.clock(f.start)) \(f.kind.rawValue) dropped after edges: too short"); return false }
            return true
        }

        // 6. What the words themselves say about the edges.
        findings = Self.mergeReads(findings, sentences: sentences, log: &log)
        let grown = Self.grow(findings, sentences: sentences, votes: votes, log: &log)
        for n in grown.indices where grown[n].start != findings[n].start || grown[n].end != findings[n].end {
            // Moved: the walk continues from the new edge, and may only add.
            let again = await refine(grown[n], sentences: sentences, others: grown, log: &log)
            var out = grown[n]
            if again.firstSentence < out.firstSentence { out.firstSentence = again.firstSentence; out.start = again.start }
            else if out.kind == .ad, again.firstSentence > out.firstSentence, again.firstSentence <= out.lastSentence {
                // …except to start at the product itself. The second walk
                // put 2 Bears' DraftKings read at "The football season is
                // heating up… with DraftKings", and the 21 s of Thai-food
                // talk before it — not one line naming what the read sells,
                // none opening a read — stayed cut (pass 19).
                let brand = Self.brandWords(out, sentences: sentences, rare: Self.rareWords(sentences))
                let givenUp = out.firstSentence..<again.firstSentence
                if Self.mentions(sentences[again.firstSentence], brand) || Self.opensAnAd(sentences[again.firstSentence].text),
                   !givenUp.contains(where: { Self.mentions(sentences[$0], brand) || Self.opensAnAd(sentences[$0].text) }) {
                    log.append("\(Self.clock(out.start)) ad starts at its product, \(Self.clock(again.start))")
                    out.firstSentence = again.firstSentence
                    out.start = again.start
                }
            }
            if again.lastSentence > out.lastSentence { out.lastSentence = again.lastSentence; out.end = again.end }
            findings[n] = out
        }
        progress?(0.95)
        JobHeartbeat.shared.setPhase("Final checks: breaks, plugs, credits, repeated audio")
        findings = Self.settle(findings, sentences: sentences, tag: tag, log: &log)
        findings = Self.startAtProduct(findings, sentences: sentences, log: &log)
        findings = Self.joinPlugs(findings, sentences: sentences, tag: tag, log: &log)
        findings = await fillBreaks(findings, sentences: sentences, log: &log)
        findings = await sponsorEcho(findings, sentences: sentences, log: &log)
        progress?(0.97)
        findings = Self.plugs(findings, sentences: sentences, sureShow: tag.map { $0.map { $0[0] >= Self.sureShow } },
                              tag: tag, log: &log)
        findings = Self.credits(findings, sentences: sentences, tag: tag, log: &log)
        if !produced.isEmpty {
            findings = await withProduced(findings, produced: produced.filter { p in
                !inserted.contains { $0.lowerBound <= p.start + 1 && $0.upperBound >= p.end - 1 }
            }, sentences: sentences, log: &log)
        }
        findings = Self.afterTheClosing(findings, sentences: sentences, log: &log)
        if !inserted.isEmpty {
            findings = Self.withInserted(findings, inserted: inserted, sentences: sentences, all: allSentences, log: &log)
        }
        if Self.tuning.endsWhereItSells {
            findings = Self.endWhereItSells(findings, sentences: sentences, tag: tag, log: &log)
        }
        findings = Self.bridgeQuiet(findings, all: allSentences, log: &log)
        if let tag, let floor = Self.tuning.showFloor {
            findings = Self.showAtTheEdges(findings, sentences: sentences, tag: tag, floor: floor,
                                           run: Self.tuning.showRunSeconds, log: &log)
        }
        if let tag, let floor = Self.tuning.leadFloor {
            findings = Self.readerStartsTheBreak(findings, sentences: sentences, tag: tag, floor: floor, log: &log)
        }
        if let tag, let floor = Self.tuning.tailFloor {
            findings = Self.readerEndsTheBreak(findings, sentences: sentences, tag: tag, floor: floor, log: &log)
        }
        if let tag, Self.tuning.namedIntro {
            findings = Self.introByName(findings, sentences: sentences, tag: tag, showTitle: showTitle, log: &log)
        }
        if let tag, let tau = Self.tuning.spanDecoder {
            findings = Self.spanDecoded(findings, sentences: sentences, tag: tag, tau: tau, log: &log)
        }
        findings = Self.plausible(findings, log: &log)
        findings = Self.vetoFalseAlarms(findings, sentences: sentences, falseAlarms: falseAlarms, inserted: inserted,
                                        log: &log)
        // Pass 64: back-to-back breaks of different kinds, each its own cut
        // (last, once every edge is where it will stay).
        if Self.tuning.splitsKinds {
            findings = findings.flatMap { Self.kindsApart($0, sentences: sentences, tag: tag, log: &log) }
        }
        if Self.tuning.cutsSpokenCredits {
            findings = Self.creditsAtTheEnd(findings, sentences: sentences, tag: tag, log: &log)
        }
        // How each ad was delivered (pass 25), for the keep-host-read and
        // keep-funny-read switches: the own reader, not Apple's model.
        if tag != nil {
            for n in findings.indices where findings[n].kind == .ad {
                findings[n].style = readerStyle(findings[n], all: allSentences)
            }
        }
        // Why each one is here, in plain English, for the review screen.
        let facts = SegmentEvidence.facts(sentences, knownSponsors: names,
                                               notesSponsors: noteSponsors.map(AdDetector.normalise),
                                               duration: sentences.last?.end ?? 0)
        for n in findings.indices {
            let range = findings[n].firstSentence...findings[n].lastSentence
            var found = range.reduce(into: Set<SegmentEvidence>()) { $0.formUnion(facts[$1]) }
            if findings[n].confidence >= 90, !findings[n].insertedAtDownload {
                found.insert(tag != nil ? .readerSure : .bothReadingsAgree)
            }
            if findings[n].repeatedAudio { found.insert(.repeatedAudio) }
            if findings[n].insertedAtDownload { found = [.insertedAtDownload] }
            findings[n].evidence = found.map(\.rawValue).sorted()
            if findings[n].detail.isEmpty {
                let text = sentences[range].map(\.text).joined(separator: " ")
                findings[n].detail = CutDetail.classify(kind: findings[n].kind, text: text)?.rawValue ?? ""
            }
        }
        for finding in findings {
            log.append("final \(finding.kind.rawValue) \(Self.clock(finding.start))–\(Self.clock(finding.end)) conf \(finding.confidence) edges \(finding.startConfidence)/\(finding.endConfidence)")
        }
        progress?(1)
        return (findings, log)
    }

    // MARK: 1. Screening

    /// The window question the old detector asked, now used only to decide
    /// where to look. It was good at that — on both reference episodes it
    /// found every break — and bad only at what it was also used for: edges
    /// and kinds. Nothing it says becomes a cut by itself.
    func screen(_ sentences: [Sentence], names: [String], episodeTitle: String,
                log: inout [String], progress: ((Double) -> Void)? = nil) async -> [ClosedRange<Double>] {
        // Which windows are worth a question.
        //
        // Asking about every window covers everything and costs four hundred
        // seconds an episode, which is not a thing to do on a phone. Measured
        // on Matt and Shane 633, widening this filter also moved answers
        // downstream and lost two cuts the narrow filter gets right, so it
        // stays as it was: the words, the show's sponsors, the first two
        // minutes and the last three.
        let windows = Self.windows(sentences)
        let starting = windows.indices.filter { i in
            let lower = windows[i].text.lowercased()
            let plain = AdDetector.normalise(lower)
            return Self.cues.contains(where: { lower.contains($0) })
                || names.contains(where: { plain.contains($0) })
                || windows[i].start < 120 || windows[i].end > (sentences.last?.end ?? 0) - 180
        }
        log.append("windows: \(windows.count), asked about: \(starting.count)")
        var hits: [ClosedRange<Double>] = []
        let prompts = starting.map { i -> String in
            let w = windows[i]
            let before = i > 0 ? windows[i - 1].text.split(separator: " ").suffix(50).joined(separator: " ") : ""
            let after = i + 1 < windows.count ? windows[i + 1].text.split(separator: " ").prefix(50).joined(separator: " ") : ""
            return "CONTEXT BEFORE:\n\(before.isEmpty ? "(start of episode)" : before)\n\nPASSAGE:\n\(w.text)\n\nCONTEXT AFTER:\n\(after.isEmpty ? "(end of episode)" : after)"
        }
        let replies = await AdDetector.askAll(prompts, instructions: AdDetector.windowInstructions,
                                              label: "window", maxTokens: 60, width: Self.tuning.parallel,
                                              log: &log, progress: progress)
        for (n, i) in starting.enumerated() {
            guard let reply = replies[n] else { continue }
            let w = windows[i]
            let kind = AdDetector.fields(reply)["kind"] ?? "content"
            if !kind.hasPrefix("content") { hits.append(w.start...w.end) }
        }
        log.append("windows that looked promotional: \(hits.count)")
        for hit in hits { log.append("hit \(Self.clock(hit.lowerBound))–\(Self.clock(hit.upperBound))") }
        return hits
    }

    /// Where to look, from the fast reader instead of a model question per
    /// window (pass 23): the same 45-second windows, each a hit when one of
    /// its sentences is at least `threshold` likely to be promotion — or
    /// names one of the show's sponsors.
    ///
    /// The window question cost 60–120 model questions an episode, and a
    /// locked phone on battery gets almost none answered. Measured on the
    /// lab's fixtures, leave-one-show-out: see DETECTION-AUDIT §17.
    static func fastHits(_ sentences: [Sentence], fast: [[Double]], threshold: Double, names: [String],
                         log: inout [String]) -> [ClosedRange<Double>] {
        guard let last = sentences.last else { return [] }
        var hits: [ClosedRange<Double>] = []
        var cursor = 0.0
        while cursor < last.end {
            let inside = sentences.indices.filter { sentences[$0].start < cursor + 45 && sentences[$0].end > cursor }
            if let first = inside.first, let end = inside.last {
                let promo = inside.map { 1 - fast[$0][0] }.max() ?? 0
                let text = AdDetector.normalise(inside.map { sentences[$0].text }.joined(separator: " "))
                if promo >= threshold || names.contains(where: { text.contains($0) }) {
                    hits.append(sentences[first].start...sentences[end].end)
                }
            }
            cursor += 35
        }
        log.append("fast reader hits: \(hits.count) windows at ≥\(threshold)")
        for hit in hits { log.append("hit \(clock(hit.lowerBound))–\(clock(hit.upperBound))") }
        return hits
    }

    /// 45-second windows of sentences, 10 seconds overlapping.
    static func windows(_ sentences: [Sentence], length: Double = 45, overlap: Double = 10) -> [Sentence] {
        guard let last = sentences.last else { return [] }
        var out: [Sentence] = []
        var cursor = 0.0
        while cursor < last.end {
            let inside = sentences.filter { $0.start < cursor + length && $0.end > cursor }
            if let first = inside.first, let end = inside.last {
                out.append(Sentence(text: inside.map(\.text).joined(separator: " "), start: first.start, end: end.end))
            }
            cursor += length - overlap
        }
        return out
    }

    /// Screening hits widened by 40 s, so the sentences either side of a
    /// break are read too, plus the opening and closing minutes.
    static func lookRanges(hits: [ClosedRange<Double>], sentences: [Sentence]) -> [ClosedRange<Double>] {
        guard let last = sentences.last else { return [] }
        let pad = tuning.hitPad, cuePad = tuning.cuePad
        var ranges = hits.map { max(0, $0.lowerBound - pad)...min(last.end, $0.upperBound + pad) }
        // Lines with an ad's or a plug's own words are read with their
        // neighbours even when the window question passed over them: a tour
        // date list read after a sponsor was missed that way.
        for sentence in sentences {
            let lower = sentence.text.lowercased()
            if strongCues.contains(where: { lower.contains($0) }) {
                ranges.append(max(0, sentence.start - cuePad)...min(last.end, sentence.end + cuePad))
            }
        }
        ranges.append(0...min(last.end, 120))
        ranges.append(max(0, last.end - 180)...last.end)
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<Double>] = []
        for range in sorted {
            if let tail = merged.last, range.lowerBound <= tail.upperBound + 5 {
                merged[merged.count - 1] = tail.lowerBound...max(tail.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// Words that are an ad's or a plug's own: a web address, a code, a
    /// ticket. Reasons to read the lines around them, never to cut.
    static let strongCues = [".com", "dot com", " slash ", "promo code", "use code", "offer code",
                             "brought to you by", "sponsored by", "support for this", "patreon",
                             "tickets", "on tour", "tour dates", "merch", "terms apply", "percent off", "% off"]

    // MARK: 2. Sentence labels

    func label(_ sentences: [Sentence], ranges: [ClosedRange<Double>], names: [String],
               showTitle: String, fast: [[Double]]? = nil, log: inout [String],
               progress: ((Double) -> Void)? = nil) async -> [[SentenceLabel: Int]] {
        var instructions = Self.labelInstructions
        let known = names.prefix(12)
        if !known.isEmpty {
            instructions += "\nThis show's sponsors have included: \(known.joined(separator: ", ")). Naming one in conversation is still C."
        }
        var batches = Self.batches(sentences, ranges: ranges, size: Self.tuning.labelSize, step: Self.tuning.labelStep)
        log.append("sentence batches: \(batches.count)")
        var votes = [[SentenceLabel: Int]](repeating: [:], count: sentences.count)
        if let fast {
            // Where it is sure all through a batch, the model isn't asked.
            if Self.tuning.skipSureBatches {
                let before = batches.count
                batches = batches.filter { batch in
                    !batch.indexes.allSatisfy { i in i < fast.count && (fast[i].max() ?? 0) >= 0.9 }
                }
                log.append("sentence batches the fast reader is sure of, not asked: \(before - batches.count)")
            }
        }
        let prompts = batches.map { Self.prompt($0, sentences: sentences, showTitle: showTitle) }
        let replies = await AdDetector.askAll(prompts, instructions: instructions, label: "batch",
                                              maxTokens: 120, width: Self.tuning.parallel, log: &log,
                                              progress: progress)
        var unanswered = IndexSet()
        for (n, batch) in batches.enumerated() {
            guard let reply = replies[n] else {
                unanswered.insert(integersIn: batch.indexes)
                continue
            }
            let labels = Self.parseLabels(reply, count: batch.indexes.count)
            if labels.count < batch.indexes.count / 2 {
                log.append("batch \(n) unreadable: \(reply.prefix(80))")
                continue
            }
            for (offset, label) in labels {
                votes[batch.indexes.lowerBound + offset][label, default: 0] += Self.modelVote
            }
        }
        // The fast reader votes where the model didn't (pass 23): on the
        // sentences of a question that went unanswered — read by nobody,
        // that used to mean "conversation" (2 Bears, 28 Sep: two whole
        // breaks lost in a background re-label) — and, once iOS has made
        // the job stop asking (locked, on battery), on every sentence the
        // model didn't label. Never beside the model's own labels: that was
        // measured to cost Matt and Shane 633 its self-promotion (the fast
        // reader calls a host's own plugs conversation), 9 → 68 s/h heard.
        // Nor, while the model is answering, outside the stretches it was
        // asked about: that cut 12 s/h of Bad Friends' cold open.
        if let fast {
            let weight = Double(Self.modelVote) * Self.tuning.fastVote
            let boost = Self.tuning.fastBoost
            let everywhere = JobHeartbeat.shared.skippedForLimit > 0
            var filled = 0
            for i in sentences.indices where i < fast.count && votes[i].isEmpty && (everywhere || unanswered.contains(i)) {
                let raw = fast[i].enumerated().map { $0.offset == 0 ? $0.element : $0.element * boost }
                let total = raw.reduce(0, +)
                for (k, label) in FastReader.labels.enumerated() {
                    let units = Int((weight * raw[k] / total).rounded())
                    if units > 0 { votes[i][label, default: 0] += units }
                }
                filled += 1
            }
            log.append("fast reader voted on \(filled) sentences the model didn't label")
        }
        return votes
    }

    // MARK: 2b. PodSkipper's own reader (pass 25)

    /// Every sentence's label probabilities from PodSkipper's readers — or,
    /// in the lab, from tagger.py's out-of-fold file, matched by start time.
    static func readSentences(_ sentences: [Sentence]) -> [[Double]]? {
        if let rows = labTagRows {
            var byStart: [Int: [Double]] = [:]
            for r in rows where r.count >= 8 { byStart[Int((r[0] * 100).rounded())] = Array(r[2..<8]) }
            return sentences.map { s -> [Double] in
                let key = Int((s.start * 100).rounded())
                return byStart[key] ?? byStart[key - 1] ?? byStart[key + 1] ?? [1, 0, 0, 0, 0, 0]
            }
        }
        return SentenceTagger.probabilities(sentences)
    }

    /// How an ad was delivered, where the words or the audio settle it
    /// without any model: stitched in by the ad server, a recording that
    /// plays in other episodes, or a produced spot's small print → produced.
    /// Otherwise nil: whether a host read is played for laughs is asked of
    /// Apple's model when iOS lets it answer (`ProcessingPipeline`), and an
    /// ad not yet known to be a bit is cut.
    private func readerStyle(_ f: SegmentFinding, all: [Sentence]) -> AdDetector.AdStyle? {
        if f.insertedAtDownload || f.repeatedAudio { return AdDetector.AdStyle(hostRead: false, comedyBit: false) }
        let lower = all.filter { $0.end > f.start + 0.3 && $0.start < f.end - 0.3 }
            .map(\.text).joined(separator: " ").lowercased()
        return AdDetector.soundsProduced(lower, seconds: f.end - f.start) ? AdDetector.AdStyle(hostRead: false, comedyBit: false) : nil
    }

    /// Pass 79: a whole cut whose only promo words are ones the listener said
    /// came up in passages that weren't ads, with nothing selling in it
    /// (`FalseAlarmGuard.veto`), is not made. Intros, outros and stretches the
    /// ad-free copy proved stitched in are never touched.
    static func vetoFalseAlarms(_ findings: [SegmentFinding], sentences: [Sentence], falseAlarms: FalseAlarmGuard,
                                inserted: [ClosedRange<Double>] = [], log: inout [String]) -> [SegmentFinding] {
        guard !falseAlarms.isEmpty else { return findings }
        return findings.filter { f in
            guard [.ad, .selfPromo, .crossPromo].contains(f.kind), !f.insertedAtDownload, !f.repeatedAudio,
                  !inserted.contains(where: { $0.lowerBound < f.end && $0.upperBound > f.start }) else { return true }
            let text = sentences.filter { $0.end > f.start && $0.start < f.end }.map(\.text).joined(separator: " ")
            guard let words = falseAlarms.veto(text, seconds: f.end - f.start) else { return true }
            log.append("\(clock(f.start)) \(f.kind.rawValue) dropped: only \(words), which you said weren't selling on this show")
            return false
        }
    }

    /// Apply listener feedback to the fixed reader without retraining it.
    /// Rejected passages become stronger content votes; confirmed passages become
    /// stronger promotion votes. The effect is deliberately bounded so one bad
    /// thumb cannot overwhelm the general classifier.
    static func applyFeedback(_ probabilities: [[Double]], to sentences: [Sentence],
                              memory: FeedbackMemory) -> [[Double]] {
        guard !memory.isEmpty else { return probabilities }
        return probabilities.enumerated().map { index, p in
            guard index < sentences.count else { return p }
            switch memory.match(sentences[index].text) {
            case .none:
                return p
            case .rejected:
                guard p.count >= 2 else { return p }
                var out = p
                out[0] *= 2.75
                for k in 1..<out.count { out[k] *= 0.45 }
                let total = max(1e-9, out.reduce(0, +))
                return out.map { $0 / total }
            case .confirmed:
                guard p.count >= 2 else { return p }
                var out = p
                out[0] *= 0.45
                for k in 1..<out.count { out[k] *= 2.25 }
                let total = max(1e-9, out.reduce(0, +))
                return out.map { $0 / total }
            }
        }
    }

    /// The reader's probabilities as votes, in the same units the smoothing
    /// reads the model's labels in (it uses each label's share).
    static func readerVotes(_ probabilities: [[Double]], boost: Double) -> [[SentenceLabel: Int]] {
        probabilities.map { p in
            let raw = p.enumerated().map { $0.offset == 0 ? $0.element : $0.element * boost }
            let total = max(1e-9, raw.reduce(0, +))
            var v: [SentenceLabel: Int] = [:]
            for (k, label) in SentenceTagger.labels.enumerated() {
                let units = Int((1000 * raw[k] / total).rounded())
                if units > 0 { v[label] = units }
            }
            if v.isEmpty { v[.content] = 1 }
            return v
        }
    }

    /// The reader's view of sentences `first…last` taken together: the mean
    /// of each label's probability.
    private func readerMeans(_ first: Int, _ last: Int) -> [Double] {
        guard let tag, first <= last, first >= 0, last < tag.count else { return [1, 0, 0, 0, 0, 0] }
        var m = [Double](repeating: 0, count: SentenceTagger.labels.count)
        for i in first...last { for k in m.indices { m[k] += tag[i][k] } }
        return m.map { $0 / Double(last - first + 1) }
    }

    static func labelIndex(_ kind: SegmentKind) -> Int {
        switch kind {
        case .ad: return 1
        case .selfPromo: return 2
        case .crossPromo: return 3
        case .intro: return 4
        case .outro: return 5
        }
    }

    /// `verify`, by the reader: a span it gives little promotion taken whole
    /// goes; one it reads as a different kind of promotion takes that kind
    /// unless its sentences were near-unanimous.
    private func readerVerify(_ finding: SegmentFinding, sentences: [Sentence], strict: Bool, log: inout [String]) -> SegmentFinding? {
        let m = readerMeans(finding.firstSentence, finding.lastSentence)
        let own = Self.labelIndex(finding.kind)
        let tagLine = "reader \(Self.clock(finding.start))–\(Self.clock(finding.end)) \(finding.kind.rawValue) " +
            m.map { String(format: "%.2f", $0) }.joined(separator: "/")
        if strict {
            // Joining two pieces: the stretch between them decides.
            return m[own] >= Self.tuning.joinFloor ? finding : nil
        }
        if 1 - m[0] < Self.tuning.keepFloor {
            log.append(tagLine + " — dropped: reads as the show")
            return nil
        }
        // A plug in the middle of an episode must ask for something only a
        // plug asks for — an address, Patreon, "get tickets", "go see him" —
        // or read out dates (pass 24's rule, for the reader too). His phone:
        // Joey Diaz's story about fans leaving cash in books ("paid thirty
        // to come see me… more than the ticket"), TPW #685 1:34:29, was cut
        // as a plug; the reader learnt that cut from the old detector's
        // results. Where plugs go — the first five minutes, the last ten —
        // any request will do.
        if finding.kind == .selfPromo, let duration = sentences.last?.end,
           finding.start > 300, finding.end < duration - 600 {
            let lines = sentences[finding.firstSentence...finding.lastSentence].map { $0.text.lowercased() }
            let text = lines.joined(separator: " ")
            let strong = Self.strongPlugCalls.contains { text.contains($0) }
            let dates = lines.filter { Self.saysDate($0) }.count
            if !strong, dates < 2 {
                log.append(tagLine + " — dropped: mid-episode, asks for nothing only a plug asks for")
                return nil
            }
        }
        var out = finding
        if let best = (1..<m.count).max(by: { m[$0] < m[$1] }), best != own, m[best] > m[own] + 0.15,
           finding.confidence < 90, let kind = SentenceTagger.labels[best].kind {
            out.kind = kind
            if kind != .ad { out.sponsor = "" }
            log.append(tagLine + " — kept as \(kind.rawValue)")
        }
        return out
    }

    /// `classify`, by the reader: the kind of promotion the stretch reads as,
    /// or nil when it reads as the show.
    private func readerClassify(_ finding: SegmentFinding, log: inout [String]) -> SegmentKind? {
        let m = readerMeans(finding.firstSentence, finding.lastSentence)
        guard 1 - m[0] >= 0.5, let best = (1..<m.count).max(by: { m[$0] < m[$1] }) else { return nil }
        return SentenceTagger.labels[best].kind
    }

    // MARK: 3. Spans

    /// Smoothing, spans, confidence and what the listener has already said.
    /// Fast and deterministic given the votes.
    static func assemble(_ sentences: [Sentence],
                         votes: [[SentenceLabel: Int]],
                         corrections: [DetectionCorrection] = [],
                         globalCorrections: [DetectionCorrection] = [],
                         minimumConfidence: Int = 60,
                         log: inout [String]) -> [SegmentFinding] {
        let path = smooth(votes, sentences: sentences)
        var findings: [SegmentFinding] = []
        var i = 0
        while i < path.count {
            guard let kind = path[i].kind else { i += 1; continue }
            var j = i
            while j + 1 < path.count, path[j + 1] == path[i] { j += 1 }
            findings += spans(from: i, to: j, label: path[i], kind: kind,
                              sentences: sentences, votes: votes, path: path)
            i = j + 1
        }

        // What the listener has already said about passages like these.
        let own = Set(corrections.map(\.excerpt))
        let memory = FeedbackMemory(corrections: corrections + globalCorrections.filter { !own.contains($0.excerpt) })
        if !memory.isEmpty {
            findings = findings.filter { finding in
                let text = sentences[finding.firstSentence...finding.lastSentence].map(\.text).joined(separator: " ")
                if case .rejected(let similarity) = memory.match(text) {
                    log.append("\(clock(finding.start)) dropped: like one the listener rejected (\(similarity))")
                    return false
                }
                return true
            }
        }
        // Shorter than the thing it claims to be can be. A paid read under ten
        // seconds is a brand named in passing; a plug under four is a phrase.
        findings = findings.filter { f in
            let length = f.end - f.start
            // Pieces are kept down to a second here: a 5 s "brought to you
            // by…" opener, or a lone "Go to mattmcusker.com" inside a list of
            // tour dates, is how the rest of the read or plug gets found and
            // joined. The real floor is applied after joining.
            let floor: Double = 0.8
            if length < floor { log.append("\(clock(f.start)) \(f.kind.rawValue) dropped: \(Int(length)) s is too short"); return false }
            if f.confidence < max(20, minimumConfidence - 40) { log.append("\(clock(f.start)) dropped: confidence \(f.confidence)"); return false }
            return true
        }
        for finding in findings {
            log.append("span \(finding.kind.rawValue) \(clock(finding.start))–\(clock(finding.end)) conf \(finding.confidence) edges \(finding.startConfidence)/\(finding.endConfidence)")
        }
        return findings
    }

    /// Two spans of the same kind with one short line between them are one
    /// span: "Guys, we've been wearing Vuori… Jim errands… And the Stratotech
    /// T?" is one read with a line the labeller called conversation.
    static func bridge(_ findings: [SegmentFinding], sentences: [Sentence],
                       votes: [[SentenceLabel: Int]], log: inout [String]) -> [SegmentFinding] {
        // Neighbouring pieces a few seconds apart are one thing to judge when
        // they are the same kind, or when one of them is a fragment: the
        // labels break a chatty tour-date list into one- and two-second
        // pieces of three different kinds, and a fragment shown alone reads
        // as conversation. Two substantial spans of different kinds — a
        // sponsor read and then the hosts' own plug — stay apart, and so do
        // two ads when the second opens as a new one.
        var out: [SegmentFinding] = []
        for f in findings.sorted(by: { $0.start < $1.start }) {
            guard var previous = out.last, f.start - previous.end <= 8,
                  !opensAnAd(sentences[f.firstSentence].text) else { out.append(f); continue }
            let fragment = min(previous.end - previous.start, f.end - f.start) < 6
            // …but a stray line next to a full read is not part of the read:
            // "Watch new episodes on Spotify" before a post-roll ad is its
            // own plug.
            let substantialAd = (previous.kind == .ad && previous.end - previous.start >= 15)
                || (f.kind == .ad && f.end - f.start >= 15)
            guard previous.kind == f.kind || (fragment && !substantialAd) else { out.append(f); continue }
            if previous.kind == .ad, f.kind == .ad, !sameSponsor(previous, f, sentences: sentences) { out.append(f); continue }
            // The kind of whichever part is longer, until the section
            // question says otherwise. (Majority by seconds across the whole
            // group was tried in pass 17: it lost Ultra on LoS 952 and cut
            // "Let's do the Patreon" on MSSP 633. Reverted.)
            if f.end - f.start > previous.end - previous.start { previous.kind = f.kind }
            previous.end = f.end
            previous.lastSentence = f.lastSentence
            previous.endConfidence = f.endConfidence
            previous.confidence = (previous.confidence + f.confidence) / 2
            if previous.sponsor.isEmpty { previous.sponsor = f.sponsor }
            out[out.count - 1] = previous
            log.append("grouped \(clock(previous.start))–\(clock(f.end)) as \(previous.kind.rawValue)")
        }
        return out
    }

    /// What an opening says about itself.
    static let identCues = ["you are listening to", "you're listening to", "welcome to", "this is the",
                            "network", "coming up on", "from the", "presents"]

    /// Pass 46: a read the Reader found only part of — under the ten
    /// seconds a paid read needs — takes the lines either side that are
    /// still it: the hand-off before ("This message comes from IXL") and the
    /// lines naming its product or giving its address after, two at most
    /// each way, never a line the Reader is sure is the show. Public radio's
    /// fifteen-second spots ("Reaching Out"'s IXL) were found as 7 s and
    /// dropped, then cut inside the plug beside them. A line taken from the
    /// cut next door leaves it.
    static func completeShortReads(_ findings: [SegmentFinding], sentences: [Sentence], sureShow: [Bool]?,
                                   log: inout [String]) -> [SegmentFinding] {
        var out = findings.sorted { $0.start < $1.start }
        let rare = rareWords(sentences)
        func free(_ i: Int) -> Bool { !(sureShow.map { $0.indices.contains(i) && $0[i] } ?? false) }
        // Pass 81: walked by hand — a completed read swallows the plugs inside it (`removeAll` below), which
        // shortened `out` under a `for n in out.indices` loop: index out of range (eval v2 found it, a W2b reading
        // at show bias +3 on a clean benchmark episode; on the phone, a crashed detection).
        var n = -1
        while n + 1 < out.count {
            n += 1
            guard out[n].kind == .ad, out[n].end - out[n].start < 10 else { continue }
            let brand = brandWords(out[n], sentences: sentences, rare: rare)
            var first = out[n].firstSentence, last = out[n].lastSentence
            for _ in 0..<2 {
                let i = first - 1
                guard i >= 0, free(i), opensAnAd(sentences[i].text) || mentions(sentences[i], brand),
                      !out.contains(where: { $0.kind == .ad && $0.firstSentence <= i && i <= $0.lastSentence }) else { break }
                first = i
            }
            for _ in 0..<2 {
                let i = last + 1
                let lower = i < sentences.count ? sentences[i].text.lowercased() : ""
                guard i < sentences.count, free(i), mentions(sentences[i], brand) || strongCues.contains(where: { lower.contains($0) }),
                      !opensAnAd(sentences[i].text),
                      !out.contains(where: { $0.kind == .ad && $0.firstSentence <= i && i <= $0.lastSentence }) else { break }
                last = i
            }
            guard first < out[n].firstSentence || last > out[n].lastSentence,
                  sentences[last].end - sentences[first].start >= 10 else { continue }
            log.append("\(clock(out[n].start)) short ad completed: \(clock(sentences[first].start))–\(clock(sentences[last].end))")
            out[n].firstSentence = first; out[n].start = sentences[first].start
            out[n].lastSentence = last; out[n].end = sentences[last].end
            for m in out.indices where m != n && out[m].kind != .ad {
                if out[m].lastSentence >= first && out[m].firstSentence < first {
                    out[m].lastSentence = first - 1; out[m].end = sentences[first - 1].end
                }
                if out[m].firstSentence <= last && out[m].lastSentence > last {
                    out[m].firstSentence = last + 1; out[m].start = sentences[last + 1].start
                }
            }
            out.removeAll { $0.kind != .ad && $0.firstSentence >= first && $0.lastSentence <= last }
            n = out.firstIndex { $0.kind == .ad && $0.firstSentence == first && $0.lastSentence == last } ?? min(n, out.count - 1)
        }
        return out
    }

    static func opensAnAd(_ text: String) -> Bool {
        let lower = text.lowercased()
        return ["brought to you by", "sponsored by", "support for this", "this episode is", "today's episode is",
                "this message is", "this message comes from", "this podcast is", "take a quick moment and", "for supporting the show",
                "our awesome sponsors", "one of our sponsors", "talk to you for a second about",
                "want to talk to you about", "want to tell you about", "let's talk about"].contains { lower.contains($0) }
    }

    static func sameSponsor(_ a: SegmentFinding, _ b: SegmentFinding, sentences: [Sentence]) -> Bool {
        let x = AdDetector.normalise(a.sponsor).replacingOccurrences(of: " ", with: "")
        let y = AdDetector.normalise(b.sponsor).replacingOccurrences(of: " ", with: "")
        if !x.isEmpty, !y.isEmpty {
            // Recognizer spellings wander ("Vyori", "vori"): letter pairs in common.
            func pairs(_ t: String) -> Set<String> {
                let c = Array(t)
                return Set((0..<max(0, c.count - 1)).map { String(c[$0...$0 + 1]) })
            }
            let p = pairs(x), q = pairs(y)
            guard !p.isEmpty, !q.isEmpty else { return x == y }
            return Double(p.intersection(q).count) / Double(min(p.count, q.count)) >= 0.5
        }
        // No name on one of them: compare the words each repeats. A read says
        // its product again and again — "Twisted Tea… Twisted Tea" — and a
        // plug straight after it repeats something else ("SiriusXM", "Jeff
        // Lewis"). Nothing repeated on one side proves nothing either way.
        let ta = salient(sentences[a.firstSentence...a.lastSentence])
        let tb = salient(sentences[b.firstSentence...b.lastSentence])
        if ta.isEmpty || tb.isEmpty { return true }
        return !ta.isDisjoint(with: tb)
    }

    /// Whether `b` carries on the read `a` began: the same sponsor when both
    /// are named, otherwise `b` says something `a` is selling. A few bars of
    /// a theme song after a pre-roll ("Never forget…") say nothing about
    /// Progressive, and so are not part of it.
    static func continues(_ a: SegmentFinding, _ b: SegmentFinding, sentences: [Sentence]) -> Bool {
        if a.kind != .ad { return sameSponsor(a, b, sentences: sentences) }
        if !a.sponsor.isEmpty, !b.sponsor.isEmpty { return sameSponsor(a, b, sentences: sentences) }
        let rare = rareWords(sentences)
        let brand = brandWords(a, sentences: sentences, rare: rare)
        return sentences[b.firstSentence...b.lastSentence].contains { mentions($0, brand) }
    }

    private static let common: Set<String> = [
        "that", "this", "with", "have", "your", "they", "just", "like", "what", "yeah", "know", "from",
        "about", "there", "their", "when", "will", "been", "were", "them", "then", "more", "some",
        "really", "because", "going", "right", "think", "want", "make", "only", "also", "into", "here",
        "okay", "good", "great", "time", "people", "thing", "things", "gonna", "dude", "guys", "fucking"
    ]

    /// What every ad says, whatever it sells. Never evidence that two reads
    /// are one: "use the promo code" is in all of them.
    static let adWords: Set<String> = [
        "promo", "code", "purchase", "order", "orders", "free", "offer", "offers", "deal", "checkout",
        "website", "today", "save", "percent", "first", "entire", "subscribe", "visit", "sponsor",
        "sponsors", "shipping", "discount", "listeners", "terms", "apply", "slash", "month", "months",
        "subscription", "check", "right", "never", "best", "love", "game", "quick", "moment", "support",
        "supporting", "show", "podcast", "episode", "again", "once", "guys", "amazing", "great", "every"
    ]

    /// Words of four letters or more said at least twice in a stretch.
    static func salient(_ lines: ArraySlice<Sentence>) -> Set<String> {
        var counts: [String: Int] = [:]
        for line in lines {
            for word in AdDetector.normalise(line.text).split(separator: " ") where word.count >= 4 {
                let w = String(word)
                if !common.contains(w) { counts[w, default: 0] += 1 }
            }
        }
        return Set(counts.filter { $0.value >= 2 }.keys)
    }

    /// Two spans of one kind with some conversation-sounding lines between
    /// them, and no new sponsor starting: a host-read ad told as a story
    /// ("I had a surprise charge on the card…") labels as conversation in
    /// the middle. Joined if the whole stretch reads as one when shown whole.
    func joinParts(_ findings: [SegmentFinding], sentences: [Sentence], log: inout [String]) async -> [SegmentFinding] {
        var out: [SegmentFinding] = []
        for f in findings.sorted(by: { $0.start < $1.start }) {
            // The own reader (pass 25) calls a host's aside in the middle of
            // a read the show ("there's times I want something checked out…"
            // between ZocDoc's pitch and its offer, Chrissy Chaos) and the
            // banter between tour dates the show too. Within 30 s, the pieces
            // are one: an ad whose first part offers nothing and whose next
            // part does, or two pieces of the show's own plug.
            if self.tag != nil, let previous = out.last, previous.kind == f.kind, f.start - previous.end <= 30,
               !previous.insertedAtDownload, !f.insertedAtDownload {
                let text = { (x: SegmentFinding) in sentences[x.firstSentence...x.lastSentence].map(\.text).joined(separator: " ").lowercased() }
                let oneRead = f.kind == .ad && !Self.opensAnAd(sentences[f.firstSentence].text)
                    && !Self.makesOffer(text(previous)) && Self.makesOffer(text(f))
                // Pass 56 (his phone's Hard test, every build since Pass 54:
                // the guest's plug and the network promo two lines apart from
                // ordinary interview were joined, then renamed the credits —
                // 14 show lines cut): only when the reader reads what is
                // between them as mostly not the show.
                let gap = (previous.lastSentence + 1)..<f.firstSentence
                let gapShow = gap.isEmpty ? 0 : gap.reduce(0.0) { $0 + (self.tag?[$1][0] ?? 0) } / Double(gap.count)
                let onePlug = f.kind == .selfPromo && gapShow < (Self.tuning.plugGapShow ?? .infinity)
                if oneRead || onePlug {
                    var combined = previous
                    combined.end = f.end
                    combined.lastSentence = f.lastSentence
                    combined.endConfidence = f.endConfidence
                    combined.confidence = (previous.confidence + f.confidence) / 2
                    if combined.sponsor.isEmpty { combined.sponsor = f.sponsor }
                    out[out.count - 1] = combined
                    log.append("joined \(Self.clock(previous.start))–\(Self.clock(f.end)): one \(f.kind.rawValue) (\(oneRead ? "the pitch, then its offer" : "one run of plugs"))")
                    continue
                }
            }
            guard let previous = out.last, previous.kind == f.kind, f.kind != .intro, f.kind != .outro,
                  f.start - previous.end <= 50, !Self.opensAnAd(sentences[f.firstSentence].text),
                  Self.continues(previous, f, sentences: sentences) else { out.append(f); continue }
            var combined = previous
            combined.end = f.end
            combined.lastSentence = f.lastSentence
            combined.endConfidence = f.endConfidence
            combined.confidence = (previous.confidence + f.confidence) / 2
            if combined.sponsor.isEmpty { combined.sponsor = f.sponsor }
            let joins: Bool
            if self.tag != nil {
                // The own reader (pass 25): one read when the stretch between
                // the pieces still reads partly as promotion.
                let gapFirst = previous.lastSentence + 1, gapLast = f.firstSentence - 1
                let gapShow = gapFirst > gapLast ? 0 : readerMeans(gapFirst, gapLast)[0]
                joins = 1 - gapShow >= Self.tuning.joinFloor
                    // Pass 56: plugs, as above — not across talk read mostly as the show.
                    && (f.kind != .selfPromo || gapShow < (Self.tuning.plugGapShow ?? .infinity))
            } else {
                joins = await verify(combined, sentences: sentences, log: &log, strict: true) != nil
            }
            if joins {
                out[out.count - 1] = combined
                log.append("joined \(Self.clock(previous.start))–\(Self.clock(f.end)): one \(f.kind.rawValue) read as a whole")
            } else {
                out.append(f)
            }
        }
        return out
    }

    /// Pass 25 (own reader): a host read with a bit in the middle — Legion
    /// of Skanks' "let's take a quick moment and thank Ridge Wallet…", then a
    /// minute of a velociraptor routine, then "go to ridge.com" — comes out
    /// of the reader as pieces, and the middle is heard. A piece that opens a
    /// read and names what it sells but offers nothing yet, followed within
    /// two and a half minutes by a piece that makes the offer and names the
    /// same thing, is one read with everything between. A new read opening
    /// for something else, or a plug, ends the search.
    static func handOffToOffer(_ findings: [SegmentFinding], sentences: [Sentence], log: inout [String]) -> [SegmentFinding] {
        var out = findings.sorted { $0.start < $1.start }
        let rare = rareWords(sentences)
        func text(_ f: SegmentFinding) -> String {
            sentences[f.firstSentence...f.lastSentence].map(\.text).joined(separator: " ").lowercased()
        }
        var i = 0
        while i < out.count {
            let a = out[i]
            let opening = a.firstSentence...min(a.lastSentence, a.firstSentence + 2)
            guard a.kind == .ad, !a.insertedAtDownload, !a.repeatedAudio,
                  opening.contains(where: { opensAnAd(sentences[$0].text) }), !makesOffer(text(a)) else { i += 1; continue }
            let brand = brandWords(a, sentences: sentences, rare: rare)
            guard !brand.isEmpty else { i += 1; continue }
            var target: Int?
            var j = i + 1
            while j < out.count, out[j].start - a.end <= 150 {
                let b = out[j]
                guard b.kind == .ad, !b.insertedAtDownload else { break }
                let named = (b.firstSentence...b.lastSentence).contains { mentions(sentences[$0], brand) }
                if opensAnAd(sentences[b.firstSentence].text), !named { break }
                if named, makesOffer(text(b)) { target = j; break }
                j += 1
            }
            guard let t = target else { i += 1; continue }
            var merged = a
            merged.end = out[t].end
            merged.lastSentence = out[t].lastSentence
            merged.endConfidence = out[t].endConfidence
            merged.confidence = (a.confidence + out[t].confidence) / 2
            if merged.sponsor.isEmpty { merged.sponsor = out[t].sponsor }
            log.append("one read from its hand-off to its offer: \(clock(a.start))–\(clock(merged.end)) (\(t - i + 1) pieces)")
            out.replaceSubrange(i...t, with: [merged])
            i += 1
        }
        return out
    }

    static let verifyInstructions = """
    You are shown part of a podcast transcript with one section marked. Say what the marked section is, taken as a whole.

    Reply with one line like these examples:
    kind=advertisement
    kind=content

    kind is one of:
    advertisement: a paid read for a company's product, by a host or a produced commercial.
    selfPromotion: the show or its hosts promoting their own tour dates, merch, Patreon, specials or bonus episodes.
    crossPromotion: a plug for another podcast, a network or an app.
    closing: credits or theme after the hosts have said goodbye.
    opening: theme, network announcement or welcome before the conversation starts.
    content: the conversation itself, including jokes about a sponsor or a product mentioned in passing.
    """

    /// The marked-section question the old detector used as its second look,
    /// asked of each span. The sentence labels can drift into the
    /// conversation next to an ad — the labeller answers in blocks — and a
    /// span of conversation reads as conversation when it is shown whole.
    func verify(_ finding: SegmentFinding, sentences: [Sentence], log: inout [String],
                strict: Bool = false) async -> SegmentFinding? {
        if self.tag != nil { return readerVerify(finding, sentences: sentences, strict: strict, log: &log) }
        let before = sentences[max(0, finding.firstSentence - 8)..<finding.firstSentence].map(\.text).joined(separator: " ")
        let after = sentences[min(sentences.count, finding.lastSentence + 1)..<min(sentences.count, finding.lastSentence + 9)]
            .map(\.text).joined(separator: " ")
        var marked = sentences[finding.firstSentence...finding.lastSentence].map(\.text).joined(separator: " ")
        let words = marked.split(separator: " ")
        if words.count > 300 { marked = words.prefix(170).joined(separator: " ") + " … " + words.suffix(110).joined(separator: " ") }
        let prompt = "BEFORE:\n\(before.isEmpty ? "(start of episode)" : before)\n\nMARKED SECTION:\n\(marked)\n\nAFTER:\n\(after.isEmpty ? "(end of episode)" : after)"
        guard let reply = await AdDetector.ask(prompt, instructions: Self.verifyInstructions, log: &log,
                                               label: "verify \(Self.clock(finding.start))") else { return finding }
        let kind = AdDetector.fields(reply)["kind"] ?? ""
        let tag = "verify \(Self.clock(finding.start))–\(Self.clock(finding.end)) \(finding.kind.rawValue) → \(kind)"
        if strict {
            let wanted: String
            switch finding.kind {
            case .ad: wanted = "advertisement"
            case .selfPromo: wanted = "selfpromotion"
            case .crossPromo: wanted = "crosspromotion"
            case .intro: wanted = "opening"
            case .outro: wanted = "closing"
            }
            return kind.hasPrefix(wanted) ? finding : nil
        }
        if kind.hasPrefix("content") {
            // Unanimous labels on something long: a real read the question
            // misjudged is likelier than a long stretch of conversation every
            // sentence of which was called an ad.
            // Except the hosts' "own promotion" of nothing: Bad Friends acting
            // out an usher's welcome ("welcome to the Magic Johnson Theater…
            // please enjoy the film… exits are here") was unanimous and cut,
            // with not one request, plug topic or offer in it (pass 19).
            let lower = marked.lowercased()
            let promotesSomething = Self.plugCalls.contains { lower.contains($0) }
                || Self.plugTopics.contains { lower.contains($0) } || Self.offerCues.contains { lower.contains($0) }
            if finding.kind == .selfPromo, !promotesSomething {
                log.append(tag + " — dropped: promotes nothing"); return nil
            }
            if finding.confidence >= 90, finding.end - finding.start >= 20 {
                log.append(tag + " — kept: labels unanimous"); return finding
            }
            // A network ident at the top of the episode reads as conversation
            // when you only see the words — "You are listening to the Gas
            // Digital Network" is a sentence like any other — but it is the
            // opening, and the old detector found it. Keep it when it is at
            // the top and says so.
            if finding.start < 150, finding.kind == .intro || finding.kind == .crossPromo || finding.kind == .ad {
                let text = sentences[finding.firstSentence...finding.lastSentence]
                    .map(\.text).joined(separator: " ").lowercased()
                if Self.identCues.contains(where: { text.contains($0) }) {
                    var out = finding
                    out.kind = .intro
                    out.sponsor = ""
                    log.append(tag + " — kept as the opening: it names the show or network")
                    return out
                }
            }
            log.append(tag + " — dropped"); return nil
        }
        // A different kind of promotion: unless the sentence labels were
        // near-unanimous, the reading of the whole section wins. Measured on
        // MSSP 633: the labels called a stretch of Matt's tour dates an ad
        // (83%), the section question called it self-promotion, and keeping
        // the labels' kind let it be joined onto the BlueChew read.
        var out = finding
        let asked: SegmentKind? = kind.hasPrefix("advertisement") ? .ad
            : kind.hasPrefix("selfpromotion") ? .selfPromo
            : kind.hasPrefix("crosspromotion") ? .crossPromo
            : kind.hasPrefix("closing") ? .outro
            : kind.hasPrefix("opening") ? .intro : nil
        if let asked, asked != finding.kind, finding.confidence < 90 {
            out.kind = asked
            if asked != .ad { out.sponsor = "" }
            log.append(tag + " — kept as \(asked.rawValue)")
        } else {
            log.append(tag + " — kept")
        }
        return out
    }

    /// The section question, answered with a kind (nil for conversation).
    func classify(_ finding: SegmentFinding, sentences: [Sentence], log: inout [String]) async -> SegmentKind? {
        if self.tag != nil { return readerClassify(finding, log: &log) }
        let before = sentences[max(0, finding.firstSentence - 8)..<finding.firstSentence].map(\.text).joined(separator: " ")
        let after = sentences[min(sentences.count, finding.lastSentence + 1)..<min(sentences.count, finding.lastSentence + 9)]
            .map(\.text).joined(separator: " ")
        let marked = sentences[finding.firstSentence...finding.lastSentence].map(\.text).joined(separator: " ")
        let prompt = "BEFORE:\n\(before.isEmpty ? "(start of episode)" : before)\n\nMARKED SECTION:\n\(marked)\n\nAFTER:\n\(after.isEmpty ? "(end of episode)" : after)"
        guard let reply = await AdDetector.ask(prompt, instructions: Self.verifyInstructions, log: &log,
                                               label: "classify") else { return nil }
        let kind = AdDetector.fields(reply)["kind"] ?? ""
        if kind.hasPrefix("advertisement") { return .ad }
        if kind.hasPrefix("selfpromotion") { return .selfPromo }
        if kind.hasPrefix("crosspromotion") { return .crossPromo }
        if kind.hasPrefix("closing") { return .outro }
        if kind.hasPrefix("opening") { return .intro }
        return nil
    }

    // MARK: 4. Edges

    static let edgeInstructions = """
    You decide whether one sentence of a podcast belongs to a marked segment or to the show's own conversation around it.
    Reply with one word: inside or outside.
    Lead-ins and lead-outs like "here we go", "let's take a break", "and we're back" or the hosts' own jokes before a segment are outside. Anything that is still about the segment's product or offer is inside.
    """

    private static func describe(_ finding: SegmentFinding) -> String {
        switch finding.kind {
        case .ad: return finding.sponsor.isEmpty ? "an advertisement" : "an advertisement for \(AdDetector.scrub(finding.sponsor))"
        case .selfPromo: return "the show promoting its own tour dates, merch, Patreon or specials"
        case .crossPromo: return "a promotion for another show, network or app"
        case .intro: return "the opening before the conversation starts"
        case .outro: return "the closing after the hosts say goodbye"
        }
    }

    /// Moves each edge to where focused questions about single sentences put
    /// it. The batch labels get the shape right but can place a change several
    /// sentences early or late — they answer in blocks — which is exactly the
    /// error the listener hears.
    ///
    /// Each edge is walked: if the sentence at the edge is inside, outward
    /// while it stays inside; if it is outside, inward until it isn't. One
    /// stray answer doesn't end a walk: it needs two in a row.
    func refine(_ finding: SegmentFinding, sentences: [Sentence], others: [SegmentFinding],
                log: inout [String]) async -> SegmentFinding {
        // The own reader (pass 25) already judged every sentence at the edge
        // with the conversation either side; there is nothing to ask.
        if self.tag != nil { return finding }
        var out = finding
        let first = finding.firstSentence, last = finding.lastSentence
        let floor = (others.filter { $0.lastSentence < first }.map(\.lastSentence).max() ?? -1) + 1
        let ceiling = (others.filter { $0.firstSentence > last }.map(\.firstSentence).min() ?? sentences.count) - 1
        // Described by its middle, not its edges: an edge that has wandered
        // into the conversation would otherwise describe the conversation as
        // part of the segment, and every question would agree with it.
        let middle = (first + last) / 2
        let core = sentences[max(first, middle - 1)...min(last, middle + 1)].map(\.text).joined(separator: " ")
        var description = Self.describe(finding)
        // The offer — a web address, a code, the small print — is usually
        // where a read ends. Naming it lets "What's he doing back there?"
        // after "Visit the website for full terms" be heard as the show again.
        if let offer = sentences[first...last].last(where: { s in
            let lower = s.text.lowercased()
            return Self.strongCues.contains { lower.contains($0) } || lower.contains("terms") || lower.contains("apply")
        }) {
            description += ". Its offer or small print: \"\(offer.text.prefix(160))\""
        }
        var asked = 0, agreed = 0
        // Lines that name what an ad sells, or open one, are inside however
        // the question comes out: "Gentlemen, let's take a quick moment and
        // talk about GLD" was answered "outside" as a lead-in, and the walk
        // went on inward past the whole introduction of the product.
        // Only what the span repeats or its sponsor's name: a name said once
        // in a lead-in ("Make it, Ringo, make it") would otherwise anchor
        // the lead-in.
        let brand = finding.kind == .ad
            ? Self.brandWords(finding, sentences: sentences, rare: Self.rareWords(sentences), properNouns: false) : []
        func anchored(_ i: Int) -> Bool {
            guard finding.kind == .ad, i >= 0, i < sentences.count else { return false }
            return Self.opensAnAd(sentences[i].text) || Self.mentions(sentences[i], brand)
        }
        // A tour-date list runs to thirty short lines with asides between.
        let reach = finding.kind == .selfPromo ? 30 : 15

        let lessons = self.lessons
        var lessonNote = ""
        if !lessons.outside.isEmpty || !lessons.inside.isEmpty {
            lessonNote = "\nOn this show the listener has marked"
            if !lessons.outside.isEmpty { lessonNote += " these as outside: " + lessons.outside.suffix(3).map { "\"\($0)\"" }.joined(separator: ", ") + "." }
            if !lessons.inside.isEmpty { lessonNote += " These as inside: " + lessons.inside.suffix(3).map { "\"\($0)\"" }.joined(separator: ", ") + "." }
        }
        func inside(_ i: Int, log: inout [String]) async -> Bool? {
            guard i >= 0, i < sentences.count else { return nil }
            // The listener's own edges first: a line they have already
            // cut away, or pulled in, on this show is answered without asking.
            if Self.lessonMatch(sentences[i].text, lessons.outside) { asked += 1; return false }
            if Self.lessonMatch(sentences[i].text, lessons.inside) { asked += 1; return true }
            let before = sentences[max(0, i - 2)..<i].map(\.text).joined(separator: " ")
            let after = sentences[min(sentences.count, i + 1)..<min(sentences.count, i + 3)].map(\.text).joined(separator: " ")
            let prompt = """
            SEGMENT: \(description), for example: "\(core.prefix(260))".
            BEFORE: \(before.isEmpty ? "(start)" : before)
            SENTENCE: \(sentences[i].text)
            AFTER: \(after.isEmpty ? "(end)" : after)
            Is SENTENCE inside the segment or outside it?\(lessonNote)
            """
            guard let reply = await AdDetector.ask(prompt, instructions: Self.edgeInstructions,
                                                   log: &log, label: "edge", maxTokens: 6) else { return nil }
            asked += 1
            let word = reply.lowercased()
            if word.hasPrefix("inside") { return true }
            if word.hasPrefix("outside") { return false }
            return nil
        }

        /// Walks from `edge` in `outward` direction. Returns the index of the
        /// last sentence that is inside.
        func walk(from edge: Int, outward: Int, limitOut: Int, limitIn: Int, log: inout [String]) async -> Int {
            let answer: Bool? = anchored(edge) ? true : await inside(edge, log: &log)
            guard let here = answer else { return edge }
            if here {
                // Outward, a sentence joins only when the next one out is
                // inside too, or it is the last before a stop — so a single
                // "inside" for a line of conversation can't carry the edge.
                var lastInside = edge, i = edge + outward, pending: Int?
                while (outward < 0 ? i >= limitOut : i <= limitOut), abs(i - edge) <= reach {
                    guard let a = await inside(i, log: &log) else { break }
                    if a {
                        if let p = pending { lastInside = p; agreed += 1 }
                        pending = i
                    } else {
                        if pending != nil { pending = nil; break }
                        break
                    }
                    i += outward
                }
                if let p = pending, p == edge + outward { lastInside = p }
                return lastInside
            } else {
                var i = edge - outward, misses = 0
                while (outward < 0 ? i <= limitIn : i >= limitIn), abs(i - edge) <= 15 {
                    if anchored(i) { return i }
                    guard let a = await inside(i, log: &log) else { break }
                    if a {
                        // Confirm with the next one in, so one stray "inside"
                        // in the conversation doesn't set the edge.
                        if let next = await inside(i - outward, log: &log), next { agreed += 2; return i }
                        misses = 0
                    } else { agreed += 1; misses += 1 }
                    i -= outward
                }
                return edge
            }
        }

        // A clear edge — the labels either side agreed — is left where the
        // labels put it; only the unclear ones are walked, a question per
        // sentence. Most of the detector's cost was here.
        let walkBelow = Self.tuning.walkBelow
        if finding.kind != .intro, finding.startConfidence < walkBelow {
            let k = await walk(from: first, outward: -1, limitOut: floor, limitIn: last, log: &log)
            out.firstSentence = k
            out.start = sentences[k].start
        }
        if finding.kind != .outro, finding.endConfidence < walkBelow {
            let k = await walk(from: last, outward: 1, limitOut: ceiling, limitIn: out.firstSentence, log: &log)
            out.lastSentence = max(out.firstSentence, k)
            out.end = sentences[out.lastSentence].end
        }
        if asked > 0 {
            let agreement = min(100, Int(100 * Double(agreed) / Double(asked)))
            out.startConfidence = min(finding.startConfidence, max(agreement, 40))
            out.endConfidence = min(finding.endConfidence, max(agreement, 40))
        }
        if out.start != finding.start || out.end != finding.end {
            log.append("edges \(Self.clock(finding.start))–\(Self.clock(finding.end)) → \(Self.clock(out.start))–\(Self.clock(out.end)) after \(asked) questions")
        }
        return out
    }

    // MARK: 6. The words

    /// Words of the episode that are rare enough to identify something: said
    /// no more than ten times in the whole episode.
    static func rareWords(_ sentences: [Sentence]) -> Set<String> {
        var counts: [String: Int] = [:]
        for s in sentences {
            for w in AdDetector.normalise(s.text).split(separator: " ") where w.count >= 4 { counts[String(w), default: 0] += 1 }
        }
        return Set(counts.filter { $0.value <= 10 && !common.contains($0.key) && !adWords.contains($0.key) }.keys)
    }

    /// What a read is selling, in its own words: the words it repeats, the
    /// names it capitalises and the sponsor's name — minus anything the
    /// episode says everywhere.
    static func brandWords(_ f: SegmentFinding, sentences: [Sentence], rare: Set<String>,
                           properNouns: Bool = true) -> Set<String> {
        let lines = sentences[f.firstSentence...f.lastSentence]
        var words = salient(lines).intersection(rare)
        for line in lines where properNouns {
            let tokens = line.text.split(separator: " ")
            for t in tokens.dropFirst() {
                let raw = t.trimmingCharacters(in: .punctuationCharacters)
                guard raw.count >= 4, raw.first?.isUppercase == true, !raw.contains("'") else { continue }
                let w = AdDetector.normalise(raw)
                if rare.contains(w) { words.insert(w) }
            }
        }
        for w in AdDetector.normalise(f.sponsor).split(separator: " ") where w.count >= 3 { words.insert(String(w)) }
        return words
    }

    static func mentions(_ sentence: Sentence, _ words: Set<String>) -> Bool {
        let tokens = AdDetector.normalise(sentence.text).split(separator: " ")
        let domains = ["com", "net", "org", "co", "io", "tv", "app", "fm"]
        if tokens.contains(where: { w in
            words.contains { brand in
                if brand.count >= 5 { return w.contains(brand) }
                // A short name must be a word, not the start of an ordinary
                // word: Star must not extend an ad into "start the day".
                return w == brand || domains.contains { w == brand + $0 || w == brand + "dot" + $0 }
            }
        }) { return true }
        // A brand the recognizer writes as two words: "nocd.com" read out as
        // "no CD". Join complete adjacent tokens only. Removing every space
        // and searching substrings also matched Star inside "restart".
        for first in tokens.indices {
            var joined = String(tokens[first])
            for last in (first + 1)..<min(tokens.count, first + 4) {
                joined += tokens[last]
                if words.contains(joined) { return true }
            }
        }
        return false
    }

    /// The small print a read closes on.
    // "details" alone was here, and "and then give real details" in a story
    // about lying kept a minute of Conan as an ad (pass 17).
    static let smallPrint = ["terms", "apply", "responsibly", "21 plus", "must be 21", "offer details", "for details",
                             "more details", "restrictions",
                             "safety information", "not available", "eligible",
                             // Pass 81: the disclaimers a produced spot closes with (Basic's "Savings vary.
                             // Underwritten by Harbor Mutual Group." was left uncut by `endWhereItSells`).
                             "may vary", "underwritten by", "member fdic", "nmls", "equal housing",
                             "void where prohibited", "fees extra", "taxes and fees", "paid for by", "speeds may",
                             "not valid", "see store"]

    /// Two pieces of one read that the edge questions left a line or two
    /// apart — "Oh, mama, do I love twisted tea?… All right? None of this
    /// chemical stuff… The party pack comes with…" — are one read when
    /// neither names a different sponsor and they share words the episode
    /// rarely says.
    static func mergeReads(_ findings: [SegmentFinding], sentences: [Sentence], log: inout [String]) -> [SegmentFinding] {
        let rare = rareWords(sentences)
        func words(_ f: SegmentFinding) -> Set<String> {
            Set(sentences[f.firstSentence...f.lastSentence].flatMap { AdDetector.normalise($0.text).split(separator: " ").map(String.init) })
                .intersection(rare)
        }
        var out: [SegmentFinding] = []
        for f in findings.sorted(by: { $0.start < $1.start }) {
            guard var previous = out.last, previous.kind == f.kind, f.kind == .ad,
                  f.start - previous.end <= 120, !opensAnAd(sentences[f.firstSentence].text) else { out.append(f); continue }
            let named = !previous.sponsor.isEmpty && !f.sponsor.isEmpty
            let same: Bool
            if f.start - previous.end <= 6 {
                same = named ? sameSponsor(previous, f, sentences: sentences) : words(previous).intersection(words(f)).count >= 2
            } else {
                // Further apart: a host-read with a two-minute riff in the
                // middle ("…thank Ridge Wallet… they're giving away a
                // Lamborghini… a velociraptor… go to ridge.com"). One read
                // when the second part names what the first sells and, over
                // a minute apart, the riff between names it too.
                let brand = brandWords(previous, sentences: sentences, rare: rare)
                let between = (previous.lastSentence + 1)..<f.firstSentence
                same = (!named || sameSponsor(previous, f, sentences: sentences))
                    && sentences[f.firstSentence...f.lastSentence].contains { mentions($0, brand) }
                    && (f.start - previous.end <= 60 || between.contains { mentions(sentences[$0], brand) })
            }
            guard same else { out.append(f); continue }
            previous.end = f.end
            previous.lastSentence = f.lastSentence
            previous.endConfidence = f.endConfidence
            previous.confidence = (previous.confidence + f.confidence) / 2
            if previous.sponsor.isEmpty { previous.sponsor = f.sponsor }
            out[out.count - 1] = previous
            log.append("merged \(clock(previous.start))–\(clock(f.end)): one read")
        }
        return out
    }

    /// Openers that only ever start a paid read ("let's talk about" is
    /// conversation as often as not, so it isn't here).
    static let strongOpeners = ["brought to you by", "sponsored by", "support for this", "presented by",
                                "take a quick moment and", "take a quick moment to", "for supporting the show",
                                "for supporting today's show", "our awesome sponsors", "one of our sponsors",
                                "talk to you for a second about", "want to talk to you about"]

    static let pointsBack = ["that kind of", "do that", "for that", "that's why", "that's where", "like that",
                             "for this kind", "that's exactly"]
    static let setUps = ["sometimes", "you ever", "have you ever", "do you ever", "ever ", "picture this",
                         "imagine", "raise your hand"]
    static let thanks = ["thank you", "enjoy the show", "see you there", "please come", "come out"]

    private static let promoLead = ["come watch", "come see", "come out", "tickets", "tour", "stand up", "standup",
                                    "on sale", "live show", "january", "february", "march", "april", "may ",
                                    "june", "july", "august", "september", "october", "november", "december"]

    /// Edges the words decide, without asking:
    /// - an ad reaches back and on to lines that name what it sells, with at
    ///   most three lines between ("Twisted tea is made for that kind of
    ///   hang… number one on my list… destroy twisted teas… Oh, mama, do I
    ///   love twisted tea?"), and on to the small print it closes with;
    /// - a plug for the hosts' own dates reaches on to the web addresses read
    ///   after the asides, and back to "please come watch me do stand up".
    static func grow(_ findings: [SegmentFinding], sentences: [Sentence], votes: [[SentenceLabel: Int]],
                     log: inout [String]) -> [SegmentFinding] {
        let rare = rareWords(sentences)
        var out = findings.sorted { $0.start < $1.start }
        for n in out.indices {
            var f = out[n]
            let floor = n > 0 ? out[n - 1].lastSentence + 1 : 0
            let ceiling = n + 1 < out.count ? out[n + 1].firstSentence - 1 : sentences.count - 1
            switch f.kind {
            case .ad, .crossPromo:
                let brand = brandWords(f, sentences: sentences, rare: rare)
                guard !brand.isEmpty else { break }
                var i = f.firstSentence - 1, gap = 0
                while i >= floor, gap <= 3, sentences[f.firstSentence].start - sentences[i].start <= 45 {
                    if mentions(sentences[i], brand) {
                        f.firstSentence = i; f.start = sentences[i].start; gap = 0
                    } else { gap += 1 }
                    i -= 1
                }
                // Then back over lines naming the sponsor itself, as long as
                // the last one named it within forty seconds: a
                // testimonial-style read ("because I have OCD… that's what I
                // love about NOCD…") names it every half minute, not every
                // line. Only the sponsor's own name: the read's other rare
                // words also turn up in the talk before it (a FanDuel read
                // grew a minute and a half into a chat about betting).
                let own = AdDetector.normalise(f.sponsor).replacingOccurrences(of: " ", with: "")
                if own.count >= 4 {
                    let startedAt = f.start
                    var j = f.firstSentence - 1
                    while j >= floor, sentences[f.firstSentence].start - sentences[j].start <= 40,
                          startedAt - sentences[j].start <= 150 {
                        if mentions(sentences[j], [own]) { f.firstSentence = j; f.start = sentences[j].start }
                        j -= 1
                    }
                }
                i = f.lastSentence + 1; gap = 0
                while i <= ceiling, gap <= 3, sentences[i].start - sentences[f.lastSentence].end <= 30 {
                    let lower = sentences[i].text.lowercased()
                    if mentions(sentences[i], brand) || smallPrint.contains(where: { lower.contains($0) })
                        || [".com", "promo", "use code", "use the code"].contains(where: { lower.contains($0) }) {
                        f.lastSentence = i; f.end = sentences[i].end; gap = 0
                    } else { gap += 1 }
                    i += 1
                }
                // A host read starts at its hand-off, not where the labels
                // first agree: "let's take a quick moment and thank Ridge
                // Wallet… (a minute about the sweepstakes and a velociraptor)…
                // go to ridge.com". The labels caught only the offer at the
                // end of each Legion of Skanks read, 40–80 s late (pass 17).
                // Back to a strong opener within ninety seconds that names
                // what this read sells.
                if f.kind == .ad {
                    var j = f.firstSentence - 1
                    while j >= floor, sentences[f.firstSentence].start - sentences[j].start <= 90 {
                        let lower = sentences[j].text.lowercased()
                        let opener = Self.strongOpeners.contains { lower.contains($0) }
                        let names = mentions(sentences[j], brand)
                            || (!f.sponsor.isEmpty && AdDetector.normalise(lower).replacingOccurrences(of: " ", with: "")
                                .contains(AdDetector.normalise(f.sponsor).replacingOccurrences(of: " ", with: "")))
                        // Naming it isn't needed close by: the recognizer spells
                        // brands its own way ("Takeolder.com" for Take Ultra).
                        if opener && (names || sentences[f.firstSentence].start - sentences[j].start <= 75) {
                            f.firstSentence = j; f.start = sentences[j].start
                            break
                        }
                        // Another read's opener first: this one began after it.
                        if opener { break }
                        j -= 1
                    }
                }
                // A read that opens by pointing back — "Twisted tea is made
                // for that kind of hang", "your customers do that to you too"
                // — began with the set-up it points at: the question or the
                // "sometimes…" a line or three before.
                let opening = sentences[f.firstSentence...min(f.lastSentence, f.firstSentence + 1)]
                    .map { $0.text.lowercased() }.joined(separator: " ")
                if Self.pointsBack.contains(where: { opening.contains($0) }) {
                    var j = f.firstSentence - 1, steps = 0
                    while j >= floor, steps < 3, sentences[f.firstSentence].start - sentences[j].start <= 12 {
                        let t = sentences[j].text.lowercased().trimmingCharacters(in: .whitespaces)
                        if t.hasSuffix("?") || Self.setUps.contains(where: { t.hasPrefix($0) }) {
                            f.firstSentence = j; f.start = sentences[j].start; break
                        }
                        j -= 1; steps += 1
                    }
                }
            case .selfPromo where f.end - f.start >= 10:
                // On, to each web address read within a minute that the
                // labels didn't call conversation.
                var i = f.lastSentence + 1
                while i <= ceiling, sentences[i].start - sentences[f.lastSentence].end <= 60 {
                    let lower = sentences[i].text.lowercased()
                    let v = i < votes.count ? votes[i] : [:]
                    let promo = (v[.advertisement] ?? 0) + (v[.selfPromotion] ?? 0) + (v[.networkPromotion] ?? 0)
                    if [".com", "dot com", "tickets"].contains(where: { lower.contains($0) }), promo >= (v[.content] ?? 0) {
                        f.lastSentence = i; f.end = sentences[i].end
                    }
                    i += 1
                }
                // And the thanks that close it: "Thank you, thank you… Enjoy
                // the show."
                i = f.lastSentence + 1
                while i <= ceiling, sentences[i].start - sentences[f.lastSentence].end <= 4 {
                    let lower = sentences[i].text.lowercased()
                    guard Self.thanks.contains(where: { lower.contains($0) }) else { break }
                    f.lastSentence = i; f.end = sentences[i].end
                    i += 1
                }
                i = f.firstSentence - 1
                var steps = 0
                while i >= floor, steps < 3, sentences[f.firstSentence].start - sentences[i].start <= 10 {
                    let lower = sentences[i].text.lowercased()
                    if promoLead.contains(where: { lower.contains($0) }) { f.firstSentence = i; f.start = sentences[i].start }
                    i -= 1; steps += 1
                }
            default: break
            }
            if f.start != out[n].start || f.end != out[n].end {
                log.append("grew \(f.kind.rawValue) \(clock(out[n].start))–\(clock(out[n].end)) → \(clock(f.start))–\(clock(f.end))")
            }
            out[n] = f
        }
        return out
    }

    /// Two reads with a stretch between them that offers something too — a
    /// third read the labels lost in the middle of a long break. Conan's
    /// 12:07–15:33 break came out as two pieces with a 24-second hole, and
    /// Legion of Skanks' three back-to-back host-reads had 80 seconds missing
    /// between the first and the second. One question per hole.
    func fillBreaks(_ findings: [SegmentFinding], sentences: [Sentence], log: inout [String]) async -> [SegmentFinding] {
        guard findings.count >= 2 else { return findings }
        var out = findings
        for (a, b) in zip(findings, findings.dropFirst()) {
            let gap = b.start - a.end
            // Both sides must be paid reads, and close together: a hole in
            // the middle of one break. Filling the gap between a read and the
            // hosts' own plug is how the tour dates became part of BlueChew.
            guard gap > 1, gap <= 45, a.kind == .ad, b.kind == .ad,
                  a.lastSentence + 1 < b.firstSentence else { continue }
            let range = (a.lastSentence + 1)...(b.firstSentence - 1)
            let text = sentences[range].map(\.text).joined(separator: " ").lowercased()
            let offers = Self.strongCues.contains { text.contains($0) }
                || Self.opensAnAd(text) || text.contains("promo code") || text.contains("use code")
            guard offers else { continue }
            let probe = SegmentFinding(kind: .ad, start: sentences[range.lowerBound].start,
                                       end: sentences[range.upperBound].end, sponsor: "", confidence: 50,
                                       startConfidence: 40, endConfidence: 40,
                                       firstSentence: range.lowerBound, lastSentence: range.upperBound)
            if let kind = await classify(probe, sentences: sentences, log: &log), kind == .ad {
                var found = probe
                found.kind = kind
                found.sponsor = kind == .ad ? Self.sponsorName(in: text) : ""
                log.append("filled the break \(Self.clock(found.start))–\(Self.clock(found.end)) as \(kind.rawValue)")
                out.append(found)
            } else {
                log.append("gap \(Self.clock(probe.start))–\(Self.clock(probe.end)): the show, left alone")
            }
        }
        return out.sorted { $0.start < $1.start }
    }

    /// Words that sell: an address, a code, an offer, the small print.
    static let offerCues: [String] = ["brought to you", "sponsored", "sponsor", "terms", "apply", "download", "visit", "subscribe",
                      "sign up", "free trial", "offer", "code", ".com", "dot com", " slash ", "responsibly",
                      "for supporting", "support for", "go to", "head to", "percent off", "% off",
                      // A shop-shelf product sells without a website or a
                      // code: "Look for Mountain Dew in stores near you" (Your
                      // Mom's House, 2 Bears) was dropped as offering nothing.
                      "in stores", "near you", "available at", "available now", "available wherever",
                      "look for", "pick up a", "pick one up", "order now", "shop now", "learn more"] + smallPrint

    /// A read starts where it starts selling (pass 21b). His 28 Sep results:
    /// ads that began 20–50 s early, the talk before a hand-off answered
    /// "inside" by the edge questions because the read was right after it
    /// (2 Bears' Hims read took 42 s of hip-hop talk; Stavvy's closing ads
    /// 35 s of gossip). If the first 12 s or more of an ad neither names what
    /// it sells, nor hands off to it, nor offers anything, the span starts at
    /// the first line that does. Inserted and repeated audio is exact already.
    static func startAtProduct(_ findings: [SegmentFinding], sentences: [Sentence],
                               log: inout [String]) -> [SegmentFinding] {
        let rare = rareWords(sentences)
        return findings.map { f in
            guard f.kind == .ad, !f.insertedAtDownload, !f.repeatedAudio, f.lastSentence > f.firstSentence else { return f }
            // What it sells, from the read's second half (the lines that are
            // surely the read), minus the words of the talk just before it:
            // taken over the whole span, a word of the conversation it had
            // swallowed ("battle") counted as the product.
            var body = f
            body.firstSentence = (f.firstSentence + f.lastSentence + 1) / 2
            let topic = Set(sentences.filter { $0.end <= f.start && $0.start >= f.start - 90 }
                .flatMap { AdDetector.normalise($0.text).split(separator: " ").map(String.init) })
            // …and said again inside the part the labels called the read:
            // a word only the swallowed talk repeats ("argument", "battle")
            // isn't the product.
            let labelled = sentences[(f.labelFirst ?? f.firstSentence)...f.lastSentence]
                .flatMap { AdDetector.normalise($0.text).split(separator: " ").map(String.init) }
            let brand = brandWords(f, sentences: sentences, rare: rare, properNouns: false)
                .union(brandWords(body, sentences: sentences, rare: rare, properNouns: false))
                .subtracting(topic)
                .filter { w in labelled.filter { $0.contains(w) }.count >= 2 }
                .union(AdDetector.normalise(f.sponsor).split(separator: " ").map(String.init).filter { $0.count >= 3 })
            func sells(_ i: Int) -> Bool {
                let lower = sentences[i].text.lowercased()
                // A trailer for another show sells a show.
                let trailer = ["check out", "check it out", "new show", "podcast", "listen to", "episodes", "series"]
                return opensAnAd(sentences[i].text) || mentions(sentences[i], brand) || offersSomething(lower)
                    || strongCues.contains { lower.contains($0) } || trailer.contains { lower.contains($0) }
            }
            // Only the lines the edge walk added before where the labels put
            // it; never later than that.
            guard let label = f.labelFirst, label > f.firstSentence, label <= f.lastSentence else { return f }
            let added = f.firstSentence..<label
            if let seller = added.first(where: sells) {
                log.append("\(clock(f.start)) ad keeps its lead-in: \"\(sentences[seller].text.prefix(60))\" sells (brand: \(brand.sorted().prefix(8).joined(separator: ",")))")
                return f
            }
            guard sentences[label].start - f.start >= 8 else { return f }
            let j = label
            // Keep a spoken lead-in of up to two short lines ("Let me tell you
            // something, people.") right before the product.
            var k = j
            while k > f.firstSentence, j - k < 2, sentences[k - 1].text.split(separator: " ").count <= 7,
                  sentences[j].start - sentences[k - 1].start <= 6 { k -= 1 }
            var out = f
            out.firstSentence = k
            out.start = sentences[k].start
            log.append("\(clock(f.start)) ad starts where it sells, \(clock(out.start))")
            return out
        }
    }

    /// Whether a span's own words sell something (pass 21b). The old test
    /// was any of `offerCues` anywhere in the text, and "go to", "apply",
    /// "terms", "code", "visit" turn up in any conversation: "you go to his
    /// mom…" kept 35 s of Stavvy's gossip as an ad, "you gotta go to jail"
    /// 49 s of Chrissy Chaos. Now the weak words count only in the shape
    /// an ad uses them.
    static let promoCues = ["premiere", "stream the", "streaming on", "now streaming", "in theaters", "tune in",
                            "new season", "season finale", "wherever you get your podcasts", "wherever you listen",
                            "available on", "only on", "side effects may"]
    /// Pass 56 (held-out readers on his labelled episodes, today's detector:
    /// 15.7 s of show cut an hour, ~40 % of it sentences the reader itself
    /// gave under 10 % of being anything but the show). The edge walks,
    /// lead-ins and joins carried cuts past where the reader put the break —
    /// 2 Bears' Manscapes/Shopify read ran 22 s into the talk after it, a
    /// pharma pre-roll 28 s into the interview, a Whiskey Ginger guest plug
    /// swallowed 35 s of conversation between two halves. So, last of all:
    /// leading and trailing sentences the reader is sure are the show (and
    /// that sell nothing — no ad opener, offer, address or code) come off a
    /// cut, and a run of such sentences inside one at least `run` long
    /// splits it. Exact edges (inserted at download, repeated audio) stay.
    static func showAtTheEdges(_ findings: [SegmentFinding], sentences: [Sentence], tag: [[Double]],
                               floor: Double, run: Double, log: inout [String]) -> [SegmentFinding] {
        guard tag.count == sentences.count else { return findings }
        func show(_ i: Int) -> Bool {
            guard tag.indices.contains(i), 1 - tag[i][0] < floor else { return false }
            let lower = sentences[i].text.lowercased()
            return !opensAnAd(sentences[i].text) && !offersSomething(lower) && !strongCues.contains { lower.contains($0) }
        }
        var out: [SegmentFinding] = []
        for f in findings {
            guard !f.insertedAtDownload, !f.repeatedAudio, f.firstSentence <= f.lastSentence,
                  sentences.indices.contains(f.lastSentence) else { out.append(f); continue }
            var first = f.firstSentence, last = f.lastSentence
            while first <= last, show(first) { first += 1 }
            while last >= first, show(last) { last -= 1 }
            guard first <= last else {
                log.append("\(clock(f.start)) \(f.kind.rawValue) dropped: the reader reads all of it as the show")
                continue
            }
            // Runs inside, long enough to split at.
            var pieces: [(Int, Int)] = []
            var start = first, i = first
            while i <= last {
                if show(i) {
                    var j = i
                    while j + 1 <= last, show(j + 1) { j += 1 }
                    if sentences[j].end - sentences[i].start >= run {
                        pieces.append((start, i - 1)); start = j + 1
                    }
                    i = j + 1
                } else { i += 1 }
            }
            pieces.append((start, last))
            if pieces.count > 1 || first != f.firstSentence || last != f.lastSentence {
                log.append("\(clock(f.start)) \(f.kind.rawValue) left the reader's show sentences uncut: "
                    + pieces.map { "\(clock(sentences[$0.0].start))–\(clock(sentences[$0.1].end))" }.joined(separator: ", "))
            }
            for (a, b) in pieces where a <= b {
                var piece = f
                if a != f.firstSentence { piece.firstSentence = a; piece.start = sentences[a].start }
                if b != f.lastSentence { piece.lastSentence = b; piece.end = sentences[b].end }
                out.append(piece)
            }
        }
        return out
    }

    /// Pass 81 (`Tuning.leadFloor`): a cut's leading sentences the Reader gives under `floor` of being promotion,
    /// that sell nothing, come off — only at the start, never past the first sentence the Reader or the words call
    /// promotion. A cut the Reader reads as the show all through is left as it is (what put it there — inserted or
    /// repeated audio, a produced spot — isn't the Reader's to undo here). Exact edges stay.
    static func readerStartsTheBreak(_ findings: [SegmentFinding], sentences: [Sentence], tag: [[Double]],
                                     floor: Double, log: inout [String]) -> [SegmentFinding] {
        guard tag.count == sentences.count else { return findings }
        return findings.map { f in
            guard [.ad, .crossPromo, .selfPromo].contains(f.kind), !f.insertedAtDownload, !f.repeatedAudio,
                  f.firstSentence < f.lastSentence, sentences.indices.contains(f.lastSentence) else { return f }
            func showLead(_ i: Int) -> Bool {
                guard 1 - tag[i][0] < floor else { return false }
                let lower = sentences[i].text.lowercased()
                return !opensAnAd(sentences[i].text) && !offersSomething(lower) && !strongCues.contains { lower.contains($0) }
            }
            var first = f.firstSentence
            while first < f.lastSentence, showLead(first) { first += 1 }
            guard first > f.firstSentence, first < f.lastSentence || !showLead(first) else { return f }
            var out = f
            out.firstSentence = first
            out.start = sentences[first].start
            log.append("\(clock(f.start)) \(f.kind.rawValue) starts where the Reader hears the break, \(clock(out.start))")
            return out
        }
    }

    /// Pass 82 (`Tuning.tailFloor`): the mirror of `readerStartsTheBreak` — a cut's last sentences the Reader gives under
    /// `floor` of being promotion, and that sell, plug or hand back nothing, come off, never past the last sentence the
    /// Reader or the words call promotion. Inserted and repeated audio keep their exact edges.
    static func readerEndsTheBreak(_ findings: [SegmentFinding], sentences: [Sentence], tag: [[Double]],
                                   floor: Double, log: inout [String]) -> [SegmentFinding] {
        guard tag.count == sentences.count else { return findings }
        return findings.map { f in
            guard [.ad, .crossPromo, .selfPromo].contains(f.kind), !f.insertedAtDownload, !f.repeatedAudio,
                  f.firstSentence < f.lastSentence, sentences.indices.contains(f.lastSentence) else { return f }
            func showTail(_ i: Int) -> Bool {
                guard 1 - tag[i][0] < floor else { return false }
                let lower = sentences[i].text.lowercased()
                return !opensAnAd(sentences[i].text) && !offersSomething(lower) && !strongCues.contains { lower.contains($0) }
                    && !soundsLikePlug(lower)
            }
            var last = f.lastSentence
            while last > f.firstSentence, showTail(last) { last -= 1 }
            guard last < f.lastSentence, last > f.firstSentence || !showTail(last) else { return f }
            var out = f
            out.lastSentence = last
            out.end = sentences[last].end
            log.append("\(clock(f.start)) \(f.kind.rawValue) ends where the Reader hears the show again, \(clock(out.end)) (was \(clock(f.end)))")
            return out
        }
    }

    /// Pass 81 (`Tuning.namedIntro`): the opening, by its own words and the show's name. A line in the first two
    /// minutes that names the show in an opener ("this is", "welcome to", "you're listening to", a network's "from
    /// …, this is"), outside every other cut, and that the Reader gives at least 0.2 of being the opening, starts an
    /// intro; it runs on over the lines right after it the Reader gives at least 0.25 (at most six, 45 s).
    static func introByName(_ findings: [SegmentFinding], sentences: [Sentence], tag: [[Double]], showTitle: String,
                            log: inout [String]) -> [SegmentFinding] {
        let name = AdDetector.normalise(showTitle).replacingOccurrences(of: " ", with: "")
        guard name.count >= 4, tag.count == sentences.count,
              !findings.contains(where: { $0.kind == .intro && $0.start < 150 }) else { return findings }
        func inside(_ i: Int) -> Bool { findings.contains { $0.firstSentence <= i && i <= $0.lastSentence } }
        func opener(_ text: String) -> Bool {
            let lower = text.lowercased()
            let words = ["welcome to", "welcome back to", "you're listening to", "you are listening to", "this is"]
            return words.contains { lower.contains($0) }
                || lower.range(of: #"\bfrom [^.?!]{2,40}, (this is|it's)\b"#, options: .regularExpression) != nil
        }
        guard let i = sentences.indices.first(where: { i in
            sentences[i].start < 120 && !inside(i) && tag[i].count > 4 && tag[i][4] >= 0.2 && opener(sentences[i].text)
                && AdDetector.normalise(sentences[i].text).replacingOccurrences(of: " ", with: "").contains(name)
        }) else { return findings }
        var last = i
        while last + 1 < sentences.count, last + 1 - i < 6, !inside(last + 1), tag[last + 1][4] >= 0.25,
              sentences[last + 1].end - sentences[i].start <= 45 { last += 1 }
        let intro = SegmentFinding(kind: .intro, start: sentences[i].start, end: sentences[last].end, sponsor: "",
                                   confidence: 70, startConfidence: 60, endConfidence: 60,
                                   firstSentence: i, lastSentence: last)
        log.append("\(clock(intro.start)) intro by its words and the show's name, to \(clock(intro.end))")
        return (findings + [intro]).sorted { $0.start < $1.start }
    }

    static func offersSomething(_ lower: String) -> Bool {
        let plain = ["brought to you", "sponsored by", "our sponsor", "sponsor of", "free trial", "sign up",
                     ".com", "dot com", " slash ", "responsibly", "for supporting", "support for", "percent off",
                     "% off", "in stores", "near you", "available at", "available now", "available wherever",
                     "look for", "pick up a", "pick one up", "order now", "shop now", "learn more", "promo code",
                     "use code", "offer code", "discount code", "code at checkout", "terms apply", "terms and conditions",
                     "restrictions apply", "offer valid", "limited time", "first month", "free shipping",
                     "21 plus", "must be 21", "offer details", "for details", "more details", "restrictions",
                     "safety information", "not available", "eligible",
                     // Pass 81: an app's call to action (Hard v6's inserted spot was dropped as offering nothing).
                     "app store", "google play", "play store"] + promoCues
        if plain.contains(where: { lower.contains($0) }) { return true }
        let shapes = [#"\b(go|head|hop) (on )?(over )?to [a-z0-9]+ ?((dot|\.) ?(com|net|org|co|io|tv|app|fm|ly|me)\b|slash)"#,
                      #"\bvisit [a-z0-9]+ ?(dot|\.) ?(com|net|org|co|io|tv|app|fm|ly|me)\b"#,
                      #"\bdownload (the|it|our|[a-z]+ app)"#, #"\bsubscribe (to|now|today)"#,
                      #"\b(special|exclusive|limited|this) offer\b"#, #"\bcode [a-z]{3,}"#]
        return shapes.contains { lower.range(of: $0, options: .regularExpression) != nil }
    }

    /// The call to action itself — an address, a code, a download, the small
    /// print — not the hand-off ("brought to you by", "thanks for
    /// supporting the show"), which `offersSomething` also counts (pass 25).
    static func makesOffer(_ lower: String) -> Bool {
        var plain = lower
        for handOff in ["brought to you", "sponsored by", "our sponsor", "sponsor of", "for supporting", "support for"] {
            plain = plain.replacingOccurrences(of: handOff, with: " ")
        }
        return offersSomething(plain)
    }

    /// Last: spans swallowed by a grown neighbour go, overlaps are split, and
    /// a short "ad" that never offers anything — no address, code, download
    /// or small print, and no ad beside it — was a joke about a product.
    static func settle(_ findings: [SegmentFinding], sentences: [Sentence], tag: [[Double]]? = nil,
                       log: inout [String]) -> [SegmentFinding] {
        var out: [SegmentFinding] = []
        for f in findings.sorted(by: { $0.start < $1.start }) {
            if var previous = out.last, f.firstSentence <= previous.lastSentence {
                if f.lastSentence <= previous.lastSentence { log.append("\(clock(f.start)) \(f.kind.rawValue) inside a grown span"); continue }
                previous.lastSentence = f.firstSentence - 1
                previous.end = sentences[previous.lastSentence].end
                out[out.count - 1] = previous
            }
            out.append(f)
        }
        // A line or three of "Do it. Make it, Ringo, make it." between a
        // plug and the ad after it belong to the plug.
        for n in out.indices.dropLast() where [.crossPromo, .selfPromo, .outro].contains(out[n].kind) && out[n + 1].kind == .ad {
            let between = (out[n].lastSentence + 1)..<out[n + 1].firstSentence
            guard !between.isEmpty, between.count <= 3, out[n + 1].start - out[n].end <= 10,
                  between.allSatisfy({ sentences[$0].text.split(separator: " ").count <= 6 }) else { continue }
            out[n].lastSentence = between.upperBound - 1
            out[n].end = sentences[out[n].lastSentence].end
            log.append("\(clock(out[n].start)) \(out[n].kind.rawValue) takes the lines before the next ad")
        }
        return out.enumerated().filter { n, f in
            // Any length: a minute of the hosts joking about how they'll die
            // is not an advertisement, however sure the labels were.
            guard f.kind == .ad else { return true }
            let text = sentences[f.firstSentence...f.lastSentence].map(\.text).joined(separator: " ").lowercased()
            // Pass 63: a short one that says it isn't an ad, with the line
            // leading into it ("you know what this show needs? a sponsor").
            if tuning.keepsJokeAds, !f.insertedAtDownload, !f.repeatedAudio, f.end - f.start < tuning.jokeAdLongest,
               ![".com", "dot com", " slash ", "brought to you", "sponsored by", "supported by"].contains(where: { text.contains($0) }) {
                let lead = f.firstSentence > 0 ? sentences[f.firstSentence - 1].text.lowercased() : ""
                if Self.saysItIsNotAnAd(text) || Self.saysItIsNotAnAd(lead) {
                    log.append("\(clock(f.start)) ad dropped: it says it isn't one (a bit)")
                    return false
                }
            }
            if Self.offersSomething(text) { return true }
            // A produced spot opening the episode, read as a whole and
            // called an ad: the pre-roll. A TV promo sells with no address
            // or code ("Scrubs premieres Wednesday on ABC", pass 21b: missed
            // on Chrissy Chaos and 2 Bears as "offers nothing").
            if f.start < 10, f.confidence >= 70 { return true }
            // A sponsor named three times in twenty seconds or more is being
            // sold, offer or not: 2 Bears introducing "our partners in
            // business, Mountain Dew" and the spot they made for them.
            if f.end - f.start >= 20 {
                let original = sentences[f.firstSentence...f.lastSentence].map(\.text).joined(separator: " ")
                var names = original.matches(of: CompiledPattern.of(#"[A-Z][a-z]+ [A-Z][a-z]+"#)).map { String(original[$0.range]) }
                if !f.sponsor.isEmpty { names.append(f.sponsor) }
                let joined = AdDetector.normalise(text).replacingOccurrences(of: " ", with: "")
                let named = Set(names).contains { name in
                    let key = AdDetector.normalise(name).replacingOccurrences(of: " ", with: "")
                    return key.count >= 5 && joined.components(separatedBy: key).count - 1 >= 3
                }
                // …and says something a sponsor slot says (pass 21b: four
                // mentions of the Cheesecake Factory in Legion of Skanks'
                // chat about a restaurant kept 74 s as an ad).
                let pitch = ["partner", "sponsor", "brought", "thank", "presented", "check out", "try it", "try the",
                             "grab a", "get yourself", "available", "flavor", "limited"]
                if named, pitch.contains(where: { text.contains($0) }) { return true }
            }
            // Beside another read it can be that read's tail — but only a
            // short one: 23 s of gym-flooring talk after Legion of Skanks'
            // mid-roll was kept this way.
            // A longer one only if it names what its neighbour sells (the body
            // of 2 Bears' Factor read, whose web address came after it).
            let neighbours = [n > 0 ? out[n - 1] : nil, n + 1 < out.count ? out[n + 1] : nil].compactMap { $0 }
                .filter { $0.kind == .ad && (abs($0.start - f.end) <= 5 || abs(f.start - $0.end) <= 5) }
            if !neighbours.isEmpty {
                if f.end - f.start <= 15 { return true }
                let joined = AdDetector.normalise(text).replacingOccurrences(of: " ", with: "")
                let shares = neighbours.contains { g in
                    let name = AdDetector.normalise(g.sponsor).replacingOccurrences(of: " ", with: "")
                    // "factormeals" named as "Factor": the name's first word will do.
                    let head = AdDetector.normalise(g.sponsor).split(separator: " ").first.map(String.init) ?? ""
                    return (name.count >= 4 && joined.contains(name)) || (head.count >= 4 && joined.contains(head))
                        || (name.count >= 6 && joined.contains(String(name.prefix(6))))
                }
                if shares { return true }
            }
            // The middle of a long read broken up by jokes (pass 21b: CumTown's
            // Cushy Dreams and Ridge reads, where each piece of ad copy sits
            // a minute of riffing away from the next): kept when a read
            // within five minutes that does offer something is selling the
            // same thing, in its words.
            let partners = out.filter { g in
                g.kind == .ad && g.start != f.start && abs(g.start - f.start) <= 300
                    && Self.offersSomething(sentences[g.firstSentence...g.lastSentence].map(\.text).joined(separator: " ").lowercased())
            }
            let fText = AdDetector.normalise(text).replacingOccurrences(of: " ", with: "")
            if partners.contains(where: { g in
                // By the sponsor's own name, not by shared words: shared words
                // kept a minute of 2 Bears' chat beside the Factor read.
                let name = AdDetector.normalise(g.sponsor).replacingOccurrences(of: " ", with: "")
                let head = AdDetector.normalise(g.sponsor).split(separator: " ").first.map(String.init) ?? ""
                return (name.count >= 5 && fText.contains(name)) || (head.count >= 5 && fText.contains(head))
                    || (name.count >= 7 && fText.contains(String(name.prefix(6))))
            }) {
                log.append("\(clock(f.start)) ad kept: part of the read at \(clock(partners[0].start))")
                return true
            }
            if let sure = tuning.readerSureAd, let tag, tag.count == sentences.count {
                let span = f.firstSentence...f.lastSentence
                let promo = span.reduce(0.0) { $0 + 1 - tag[$1][0] } / Double(span.count)
                if promo >= sure {
                    log.append("\(clock(f.start)) ad kept: the Reader is sure (\(Int(promo * 100)) %), no offer words")
                    return true
                }
                if let core = tuning.sureCore {
                    var runStart: Int?, longest = 0.0
                    for i in span {
                        if 1 - tag[i][0] >= sure {
                            let first = runStart ?? i
                            runStart = first
                            longest = max(longest, sentences[i].end - sentences[first].start)
                        } else {
                            runStart = nil
                        }
                    }
                    if longest >= core {
                        log.append("\(clock(f.start)) ad kept: the Reader is sure of \(Int(longest)) s of it, no offer words")
                        return true
                    }
                }
            }
            log.append("\(clock(f.start)) ad dropped: offers nothing")
            return false
        }.map(\.1)
    }

    /// One run of a label, split where one ad ends and another begins.
    private static func spans(from first: Int, to last: Int, label: SentenceLabel, kind: SegmentKind,
                              sentences: [Sentence], votes: [[SentenceLabel: Int]],
                              path: [SentenceLabel]) -> [SegmentFinding] {
        // Back-to-back ads are separate cuts: the listener can keep one and not
        // the other, and each is its own thing to review.
        var cuts: [Int] = [first]
        if label == .advertisement {
            // A new read opens on its own line or on the one after a greeting
            // ("What's up, Skanks? I want to talk to you for a second about
            // Brunt…"). Legion of Skanks reads three sponsors back to back,
            // and they came out as one cut (D2).
            for index in stride(from: first + 1, through: last, by: 1) {
                let here = sentences[index].text
                let next = index + 1 <= last ? sentences[index + 1].text : ""
                let opens = opensAnAd(here) || (here.split(separator: " ").count <= 4 && opensAnAd(next))
                if opens, index - cuts.last! >= 3 {
                    cuts.append(index)
                }
            }
        }
        cuts.append(last + 1)
        var out: [SegmentFinding] = []
        for (a, b) in zip(cuts, cuts.dropFirst()) {
            let range = a...(b - 1)
            var agree = 0, total = 0
            for index in range {
                let v = votes[index]
                agree += v[label] ?? 0
                total += v.values.reduce(0, +)
            }
            let confidence = total > 0 ? Int(100 * Double(agree) / Double(total)) : 0
            func edge(inside: Int, outside: Int?) -> Int {
                let v = votes[inside]
                let t = v.values.reduce(0, +)
                var c = t > 0 ? Double(v[label] ?? 0) / Double(t) : 0
                if let outside {
                    let o = votes[outside]
                    let ot = o.values.reduce(0, +)
                    c *= ot > 0 ? Double(ot - (o[label] ?? 0)) / Double(ot) : 0.7
                }
                return Int(c * 100)
            }
            let name = sponsorName(in: sentences[range].map(\.text).joined(separator: " "))
            out.append(SegmentFinding(kind: kind,
                                      start: sentences[range.lowerBound].start,
                                      end: sentences[range.upperBound].end,
                                      sponsor: label == .advertisement ? name : "",
                                      confidence: confidence,
                                      startConfidence: edge(inside: range.lowerBound,
                                                            outside: range.lowerBound > 0 ? range.lowerBound - 1 : nil),
                                      endConfidence: edge(inside: range.upperBound,
                                                          outside: range.upperBound + 1 < sentences.count ? range.upperBound + 1 : nil),
                                      firstSentence: range.lowerBound, lastSentence: range.upperBound))
        }
        return out
    }

    /// A plugs segment — each host's dates and website in turn, the
    /// network subscription, the book — comes out of the labels in pieces,
    /// some called ads, with the asides between them left as conversation.
    /// Pieces of it less than half a minute apart, with web addresses or dates
    /// between them, are one self-promotion. A named sponsor's read is never
    /// part of it (MSSP 633: BlueChew then Matt's tour dates stay apart).
    static func joinPlugs(_ findings: [SegmentFinding], sentences: [Sentence], tag: [[Double]]? = nil,
                          log: inout [String]) -> [SegmentFinding] {
        let cues = [".com", "dot com", "tickets", "tour", "dates", "on the road", "subscribe", "website",
                    "special", "this weekend", "comedy club", "promo code", "come see", "book"]
        func plug(_ f: SegmentFinding) -> Bool {
            guard f.kind == .selfPromo || (f.kind == .ad && f.sponsor.isEmpty) else { return false }
            if f.kind == .ad, tuning.joinKeepsReads, let tag, tag.count == sentences.count {
                let span = f.firstSentence...f.lastSentence
                if span.reduce(0.0, { $0 + tag[$1][1] }) / Double(span.count) >= 0.5 { return false }
            }
            let text = sentences[f.firstSentence...f.lastSentence].map(\.text).joined(separator: " ").lowercased()
            return f.kind == .selfPromo || ["tickets", "tour", "dates", "on the road", "comedy club", "subscribe"]
                .contains { text.contains($0) }
        }
        var out: [SegmentFinding] = []
        for f in findings.sorted(by: { $0.start < $1.start }) {
            if var previous = out.last, plug(previous), plug(f), f.start - previous.end <= 100,
               previous.kind == .selfPromo || f.kind == .selfPromo,
               !f.insertedAtDownload, !previous.insertedAtDownload {
                let between = (previous.lastSentence + 1)..<f.firstSentence
                let text = between.map { sentences[$0].text.lowercased() }.joined(separator: " ")
                let hits = cues.filter { text.contains($0) }.count
                // Pass 63: never across talk the Reader reads as the show
                // (`Tuning.plugGapShow`), whatever words it holds.
                if let tag, tag.count == sentences.count, let floor = tuning.plugGapShow, !between.isEmpty,
                   between.reduce(0.0, { $0 + tag[$1][0] }) / Double(between.count) >= floor {
                    out.append(f)
                    continue
                }
                // Close together, one cue will do; up to a minute and a half
                // apart (a second host's dates after the first's), it takes
                // three: that much talk between two plugs is only more plugs
                // when it is full of dates and addresses.
                if between.isEmpty || (f.start - previous.end <= 30 && hits >= 1) || hits >= 3 {
                    previous.kind = .selfPromo
                    previous.sponsor = ""
                    previous.end = f.end
                    previous.lastSentence = f.lastSentence
                    previous.endConfidence = f.endConfidence
                    previous.confidence = (previous.confidence + f.confidence) / 2
                    out[out.count - 1] = previous
                    log.append("joined plugs \(clock(previous.start))–\(clock(f.end)) as one selfPromo")
                    continue
                }
            }
            out.append(f)
        }
        return out
    }

    /// Time ranges minus the inserted spans.
    static func subtract(_ ranges: [ClosedRange<Double>], _ cut: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        guard !cut.isEmpty else { return ranges }
        var out: [ClosedRange<Double>] = []
        for range in ranges {
            var pieces = [range]
            for c in cut {
                pieces = pieces.flatMap { p -> [ClosedRange<Double>] in
                    guard p.lowerBound < c.upperBound, p.upperBound > c.lowerBound else { return [p] }
                    var left: [ClosedRange<Double>] = []
                    if p.lowerBound < c.lowerBound - 1 { left.append(p.lowerBound...c.lowerBound) }
                    if c.upperBound + 1 < p.upperBound { left.append(c.upperBound...p.upperBound) }
                    return left
                }
            }
            out += pieces
        }
        return out
    }

    /// D3: closing credits that end on an offer ("three free months of
    /// SiriusXM") read as an ad. A span in the last five minutes whose words
    /// are credits — produced by, theme song by, engineering — is the outro,
    /// class credits, whatever the labels said; and a short plug or offer
    /// right after it goes with it. The outro switch skips it by default.
    static func credits(_ findings: [SegmentFinding], sentences: [Sentence], tag: [[Double]]? = nil,
                        log: inout [String]) -> [SegmentFinding] {
        guard let duration = sentences.last?.end else { return findings }
        var out = findings.sorted { $0.start < $1.start }
        if tuning.splitsAfterCredits {
            out = out.flatMap { openingApart($0, sentences: sentences, log: &log) }
            out = out.flatMap { creditsApart($0, sentences: sentences, duration: duration, tag: tag, log: &log) }
        }
        // The same at the other end: a network ident and theme at the top
        // ("You are listening to the Gas Digital Network", then the theme)
        // is the opening, not an ad, when it offers nothing.
        for n in out.indices where out[n].start < 150 && out[n].kind == .ad && !out[n].insertedAtDownload {
            let text = sentences[out[n].firstSentence...out[n].lastSentence].map(\.text).joined(separator: " ").lowercased()
            let ident = ["you are listening to", "you're listening to", "welcome to"].contains { text.contains($0) }
            let offers = [".com", "dot com", "code", "visit", "terms", "download", "sign up", "percent", "% off"]
                .contains { text.contains($0) }
            if ident && !offers {
                out[n].kind = .intro
                out[n].sponsor = ""
                log.append("\(clock(out[n].start)) ad → intro: a network ident, offering nothing")
            }
        }
        for n in out.indices where out[n].end > duration - 300 && out[n].kind != .intro && !out[n].insertedAtDownload {
            let text = sentences[out[n].firstSentence...out[n].lastSentence].map(\.text).joined(separator: " ")
            guard CutDetail.creditLines(text) >= 2 else { continue }
            if out[n].kind != .outro { log.append("\(clock(out[n].start)) \(out[n].kind.rawValue) → outro: it is the credits") }
            out[n].kind = .outro
            out[n].sponsor = ""
            out[n].detail = CutDetail.credits.rawValue
        }
        var merged: [SegmentFinding] = []
        for f in out {
            if !tuning.splitsAfterCredits, var previous = merged.last, previous.detail == CutDetail.credits.rawValue,
               !f.insertedAtDownload, f.start - previous.end <= 5, f.end - f.start <= 20 {
                previous.end = max(previous.end, f.end)
                previous.lastSentence = max(previous.lastSentence, f.lastSentence)
                merged[merged.count - 1] = previous
                log.append("\(clock(f.start)) \(f.kind.rawValue) goes with the credits before it")
                continue
            }
            merged.append(f)
        }
        return merged
    }

    /// The show's own things, said in a plug: never a sponsor's.
    static let ownPlugWords = ["patreon", "bonus episode", "bonus content", "our merch", "merch store", "support the show",
                               "supporting the show", "rate and review", "leave a review", "subscribe", "follow us",
                               "follow the show", "our tour", "ad-free", "ad free", "members", "membership"]

    /// `f` between two of its sentences, as a cut of its own.
    private static func piece(_ f: SegmentFinding, _ first: Int, _ last: Int, kind: SegmentKind,
                              sentences: [Sentence]) -> SegmentFinding {
        var p = f
        p.kind = kind
        p.firstSentence = first; p.lastSentence = last
        p.start = first == f.firstSentence ? f.start : sentences[first].start
        p.end = last == f.lastSentence ? f.end : sentences[last].end
        p.labelFirst = first
        if kind != .ad { p.sponsor = ""; p.style = nil }
        p.detail = ""
        return p
    }

    /// Pass 64: what one sentence of a cut is, by its own words — the show's
    /// own plug (Patreon, bonus episodes, tour, merch), another show's promo
    /// ("another … podcast", "wherever you listen"), or an ad (an offer, a
    /// web address, a code, a hand-off) — or nil when its words don't say.
    static func sentenceKind(_ text: String) -> SegmentKind? {
        let lower = text.lowercased()
        // A sponsor thanked ("Thanks to Freshbox for supporting the show") is the ad.
        if ["thanks to ", "thank you to ", "thanks again to "].contains(where: { lower.contains($0) }),
           lower.contains("for support") { return .ad }
        if ownPlugWords.contains(where: { lower.contains($0) }) { return .selfPromo }
        let podcastPromo = ["another", "podcast from", "wherever you listen", "wherever you get your podcasts",
                            "wherever you get podcasts", "new episodes every", "check out", "listen to ", "network"]
        if lower.contains("podcast") && podcastPromo.contains(where: { lower.contains($0) })
            || (lower.contains("search ") && lower.contains("wherever you"))
            || (lower.contains("wherever you get your podcasts") && !lower.contains("this podcast")) { return .crossPromo }
        if offersSomething(lower) || opensAnAd(text) { return .ad }
        return nil
    }

    /// What spoken credits say (the words of the labelled credits on his 60
    /// fold episodes that conversation there never used).
    static let spokenCredits = ["produced by", "edited by", "mixed by", "engineered by", "music by", "theme music",
                                "theme song", "executive producer", "senior producer", "associate producer",
                                "sound design", "fact-check", "fact check", "is a production of", "a production of",
                                "special thanks", "mixing by", "editing by", "executive produc", "executive editor",
                                "senior editor", "supervising producer", "technical director", "digital director",
                                "production help", "production coordinator", "production manager",
                                "additional production", "music help", "original music", "artwork by",
                                "logo was created by", "the rest of the team", "was produced", "produced and edited",
                                "delivered to public radio"]

    /// Pass 66: with four Readers the non-show share of a credits line is
    /// split over ad, promo and outro, and the show wins (the Basic sample's
    /// "produced by … edited by …" before the post-roll: outro 59 % with the
    /// pair, show 40–51 % with four). A sentence in the last tenth of the
    /// episode (or its last five minutes) that says it is a credit, that the Reader is not sure is the
    /// show (under 0.9) and that no cut covers, is an outro; sentences
    /// between two such, at most two, go with them. On his 60 fold episodes
    /// (held-out answers of the four) this cuts 15 s more of labelled credits
    /// and no sentence of the show (`build/p66/wf-outro/output.txt`).
    static func creditsAtTheEnd(_ findings: [SegmentFinding], sentences: [Sentence], tag: [[Double]]?,
                                log: inout [String]) -> [SegmentFinding] {
        guard let tag, tag.count == sentences.count, let duration = sentences.last?.end, duration > 0 else { return findings }
        func covered(_ i: Int) -> Bool {
            let mid = (sentences[i].start + sentences[i].end) / 2
            return findings.contains { mid >= $0.start && mid <= $0.end }
        }
        // The last tenth, or the last five minutes of a short episode.
        let zone = min(duration * 0.9, duration - 300)
        let credits = sentences.indices.filter { i in
            guard sentences[i].start >= zone, (tag[i].first ?? 1) < 0.9, !covered(i) else { return false }
            let lower = sentences[i].text.lowercased()
            return spokenCredits.contains { lower.contains($0) }
        }
        guard var first = credits.first else { return findings }
        var out = findings
        var last = first
        func close() {
            out.append(SegmentFinding(kind: .outro, start: sentences[first].start, end: sentences[last].end, sponsor: "",
                                      confidence: 60, startConfidence: 50, endConfidence: 50,
                                      firstSentence: first, lastSentence: last,
                                      evidence: ["spoken credits near the end of the episode"]))
            log.append("credits: sentences \(first)–\(last) are an outro by their words")
        }
        for i in credits.dropFirst() {
            if i - last <= 3, !((last + 1)..<i).contains(where: covered) { last = i } else { close(); first = i; last = i }
        }
        close()
        return out.sorted { $0.start < $1.start }
    }

    /// Pass 64 (his 13 Nov Hard results: Qwen3.5 4B Instruct on the CPU got
    /// all 17 breaks' kinds and edges, the Reader 15 and 32 of 34): the
    /// Reader made one cut of a shoe ad, another show's promo and a tax ad
    /// read back to back, and one of the show's Patreon plug and a website
    /// builder's ad — so the promo and the second ad followed the first
    /// kind's switch. Now a cut is split where its sentences' own words
    /// change kind: each side at least two sentences and 8 s, each with words
    /// of its own kind (a sentence that says nothing goes with the run before
    /// it), the ad side with its own offer. Recorded or stitched-in audio
    /// isn't split.
    static func kindsApart(_ f: SegmentFinding, sentences: [Sentence], tag: [[Double]]?,
                           log: inout [String]) -> [SegmentFinding] {
        guard [.ad, .selfPromo, .crossPromo].contains(f.kind), !f.insertedAtDownload, !f.repeatedAudio,
              f.firstSentence < f.lastSentence, f.lastSentence < sentences.count, f.end - f.start >= 16 else { return [f] }
        // The sentences inside the cut as it stands now (its edges may have
        // moved since its sentence numbers were set).
        let inside = (f.firstSentence...f.lastSentence).filter {
            let mid = (sentences[$0].start + sentences[$0].end) / 2
            return mid >= f.start && mid <= f.end
        }
        guard let lo = inside.first, let hi = inside.last, lo < hi else { return [f] }
        let range = lo...hi
        // Each sentence's own kind; one that says nothing takes the run before it.
        var kinds: [SegmentKind?] = range.map { sentenceKind(sentences[$0].text) }
        // A sentence the Reader thinks is an ad (`wordlessAdSure`) with no
        // words either way counts as ad inside a cut that is otherwise a plug
        // or a promo.
        if let tag, tag.count == sentences.count {
            for (n, i) in range.enumerated() where kinds[n] == nil && tag[i][1] >= tuning.wordlessAdSure { kinds[n] = .ad }
        }
        var runs: [(first: Int, last: Int, kind: SegmentKind)] = []
        for (n, i) in range.enumerated() {
            if let k = kinds[n] {
                if let last = runs.last, last.kind == k { runs[runs.count - 1].last = i }
                else { runs.append((i, i, k)) }
            } else if !runs.isEmpty {
                runs[runs.count - 1].last = i
            } else {
                runs.append((i, i, f.kind))
            }
        }
        // A run too short to stand alone joins the run before it (or after).
        var merged: [(first: Int, last: Int, kind: SegmentKind)] = []
        for run in runs {
            let long = run.last - run.first + 1 >= 2 && sentences[run.last].end - sentences[run.first].start >= 8
            if let last = merged.last, !long || last.kind == run.kind {
                merged[merged.count - 1].last = run.last
            } else {
                merged.append(run)
            }
        }
        if merged.count >= 2, let first = merged.first,
           first.last - first.first + 1 < 2 || sentences[first.last].end - sentences[first.first].start < 8 {
            merged[1].first = first.first
            merged.removeFirst()
        }
        guard merged.count >= 2 else { return [f] }
        // Each ad side must offer something itself; one carved out of a plug
        // or a promo must also be a sponsor's (a hand-off or a code) and
        // sound like an ad to the Reader — a host's "tickets at my site dot
        // com" in a plug round is the plug (his labelled episodes: 23 plug
        // rounds were split that way before this rule).
        for run in merged where run.kind == .ad {
            let text = sentences[run.first...run.last].map { $0.text.lowercased() }.joined(separator: " ")
            guard offersSomething(text) || opensAnAd(text) else { return [f] }
            if f.kind != .ad {
                let sponsor = opensAnAd(text) || text.contains("use code") || text.contains("promo code")
                    || text.contains("offer code") || text.contains("with code")
                let adLike: Bool = {
                    guard let tag, tag.count == sentences.count else { return false }
                    let n = Double(run.last - run.first + 1)
                    return (run.first...run.last).reduce(0.0) { $0 + tag[$1][1] } / n >= 0.8
                }()
                guard sponsor, adLike else { return [f] }
            }
        }
        log.append("\(clock(f.start)) \(f.kind.rawValue) holds breaks of different kinds back to back: "
                   + merged.map { "\($0.kind.rawValue) from \(clock(sentences[$0.first].start))" }.joined(separator: ", "))
        var bounded = f
        bounded.firstSentence = lo
        bounded.lastSentence = hi
        return merged.map { piece(bounded, $0.first, $0.last, kind: $0.kind, sentences: sentences) }
    }

    /// Pass 63 (his 10 Nov Hard test: "You're listening to Late Shift… A
    /// Wavelength Media podcast. Here we go." and the two spots after it
    /// came out as one ad): an ad cut at the top of an episode that opens on
    /// the show's ident, with the selling after it, is two things — the
    /// opening, then the ad. He skips them with separate switches.
    static func openingApart(_ f: SegmentFinding, sentences: [Sentence], log: inout [String]) -> [SegmentFinding] {
        guard f.kind == .ad, f.start < 30, !f.insertedAtDownload, !f.repeatedAudio,
              f.firstSentence < f.lastSentence, f.lastSentence < sentences.count else { return [f] }
        let lower = (f.firstSentence...f.lastSentence).map { sentences[$0].text.lowercased() }
        let ident = ["you are listening to", "you're listening to", "welcome to", "this is the ", "from the "]
        // The ident, in the first two lines, before anything is sold.
        guard let named = lower.prefix(2).firstIndex(where: { line in ident.contains { line.contains($0) } }),
              let firstSale = lower.firstIndex(where: { offersSomething($0) || opensAnAd($0) }), firstSale > named else { return [f] }
        // On over the short lines that go with it ("A Wavelength Media
        // podcast.", "Here we go."), to the pause before the spot.
        var last = named
        while last + 1 < firstSale, lower[last + 1].split(separator: " ").count <= 6 { last += 1 }
        guard last + 1 < lower.count else { return [f] }
        let split = f.firstSentence + last
        guard sentences[split].end - f.start >= 2.5, f.end - sentences[split + 1].start >= 10 else { return [f] }
        log.append("\(clock(f.start)) ad opens on the show's ident: the opening to \(clock(sentences[split].end)), then the ad")
        return [piece(f, f.firstSentence, split, kind: .intro, sentences: sentences),
                piece(f, split + 1, f.lastSentence, kind: .ad, sentences: sentences)]
    }

    /// Pass 63 (his 10 Nov Hard test: the credits, the Patreon plug after
    /// them and two recorded spots were one cut called the outro, so the
    /// plug and the ads followed the outro's switch): a cut in the last five
    /// minutes holding the credits is the credits up to their last line and
    /// the sign-off after it; what follows is cut at each pause and named by
    /// what it is — the show's own plug, or an ad.
    static func creditsApart(_ f: SegmentFinding, sentences: [Sentence], duration: Double, tag: [[Double]]?,
                             log: inout [String]) -> [SegmentFinding] {
        guard f.end > duration - 300, f.kind != .intro, !f.insertedAtDownload, !f.repeatedAudio,
              f.firstSentence < f.lastSentence, f.lastSentence < sentences.count else { return [f] }
        let range = f.firstSentence...f.lastSentence
        let credited = range.filter { CutDetail.creditLines(sentences[$0].text) >= 1 }
        guard credited.count >= 2 || CutDetail.creditLines(sentences[range].map(\.text).joined(separator: " ")) >= 2,
              let firstCredit = credited.first, var lastCredit = credited.last else { return [f] }
        // The sign-off after the last credit ("See you next week, everybody.").
        while lastCredit + 1 <= f.lastSentence {
            let lower = sentences[lastCredit + 1].text.lowercased()
            let goodbye = ["see you", "thanks for listening", "thank you for listening", "until next", "take care",
                           "goodbye", "bye"].contains { lower.contains($0) }
            guard goodbye, !offersSomething(lower) else { break }
            lastCredit += 1
        }
        var out: [SegmentFinding] = []
        func kind(_ first: Int, _ last: Int, fallback: SegmentKind) -> SegmentKind {
            let text = sentences[first...last].map(\.text).joined(separator: " ").lowercased()
            if ownPlugWords.contains(where: { text.contains($0) }) { return .selfPromo }
            if offersSomething(text) { return .ad }
            if let tag, tag.count == sentences.count {
                let n = Double(last - first + 1)
                let ad = (first...last).reduce(0.0) { $0 + tag[$1][1] } / n
                let own = (first...last).reduce(0.0) { $0 + tag[$1][2] } / n
                if ad >= 0.6 { return .ad }
                if own >= 0.6 { return .selfPromo }
            }
            return fallback
        }
        // Blocks either side of the credits, cut at pauses of 0.9 s or more.
        func blocks(_ first: Int, _ last: Int) -> [ClosedRange<Int>] {
            guard first <= last else { return [] }
            var list: [ClosedRange<Int>] = [], start = first
            for i in first...last where i > first && sentences[i].start - sentences[i - 1].end >= 0.9 {
                list.append(start...(i - 1)); start = i
            }
            list.append(start...last)
            return list
        }
        var pieces: [(range: ClosedRange<Int>, kind: SegmentKind)] = []
        // Before the credits: only a real stretch is its own thing.
        if firstCredit > f.firstSentence, sentences[firstCredit].start - f.start >= 8 {
            for b in blocks(f.firstSentence, firstCredit - 1) {
                pieces.append((b, kind(b.lowerBound, b.upperBound, fallback: f.kind == .outro ? .outro : f.kind)))
            }
            pieces.append((firstCredit...lastCredit, .outro))
        } else {
            pieces.append((f.firstSentence...lastCredit, .outro))
        }
        if lastCredit < f.lastSentence {
            for b in blocks(lastCredit + 1, f.lastSentence) {
                pieces.append((b, kind(b.lowerBound, b.upperBound, fallback: .outro)))
            }
        }
        // Neighbours of one kind are one cut; a sliver joins what is before it.
        var merged: [(range: ClosedRange<Int>, kind: SegmentKind)] = []
        for p in pieces {
            let seconds = sentences[p.range.upperBound].end - sentences[p.range.lowerBound].start
            if let previous = merged.last, previous.kind == p.kind || seconds < 2.5 {
                merged[merged.count - 1].range = previous.range.lowerBound...p.range.upperBound
            } else {
                merged.append(p)
            }
        }
        guard merged.count > 1 else {
            return [f]
        }
        for p in merged {
            var cut = piece(f, p.range.lowerBound, p.range.upperBound, kind: p.kind, sentences: sentences)
            if p.kind == .outro { cut.detail = CutDetail.credits.rawValue }
            if p.kind == .ad {
                cut.sponsor = sponsorName(in: sentences[p.range].map(\.text).joined(separator: " "))
            }
            out.append(cut)
        }
        log.append("\(clock(f.start))–\(clock(f.end)) holds the credits: \(out.map { "\($0.kind.rawValue) \(clock($0.start))" }.joined(separator: ", "))")
        return out
    }

    /// The comparison's spans become cuts with exact edges, and anything the
    /// model found that runs into one is trimmed to where it starts or ends.
    static func withInserted(_ findings: [SegmentFinding], inserted: [ClosedRange<Double>], sentences: [Sentence],
                             all: [Sentence], log: inout [String]) -> [SegmentFinding] {
        var out: [SegmentFinding] = []
        for f in findings {
            // What is left of it outside every inserted span: nothing, one
            // piece, or two when a span sits in its middle (a fingerprinted
            // Progressive spot inside a model-found break, then Hyundai).
            var pieces = [(f.start, f.end)]
            for span in inserted {
                pieces = pieces.flatMap { a, b -> [(Double, Double)] in
                    guard a < span.upperBound, b > span.lowerBound else { return [(a, b)] }
                    var left: [(Double, Double)] = []
                    if a < span.lowerBound { left.append((a, span.lowerBound)) }
                    if span.upperBound < b { left.append((span.upperBound, b)) }
                    return left
                }
            }
            for (a, b) in pieces {
                // A whole finding keeps the usual floor. What's left beside
                // an inserted break is usually the plug that led into it
                // ("Watch new episodes on Spotify. Do it."), which is short.
                let whole = a == f.start && b == f.end
                guard b - a >= (whole && f.kind == .ad ? 10 : 2.5) else {
                    log.append("\(clock(a)) \(f.kind.rawValue) piece dropped: beside an inserted span")
                    continue
                }
                // A longer piece of an "ad" that sells nothing itself was the
                // show running into the break: the model read the lines each
                // side of the hole as one read. Legion of Skanks singing
                // "Forever young" before a Progressive spot was cut (pass 19).
                if !whole, f.kind == .ad, b - a >= 8 {
                    let text = sentences.filter { $0.end > a + 0.05 && $0.start < b - 0.05 }
                        .map { $0.text.lowercased() }.joined(separator: " ")
                    let sells = offerCues.contains { text.contains($0) } || plugCalls.contains { text.contains($0) }
                        || strongOpeners.contains { text.contains($0) } || opensAnAd(text)
                    if !sells {
                        log.append("\(clock(a)) ad piece dropped: beside an inserted span, sells nothing")
                        continue
                    }
                }
                var piece = f
                piece.start = a; piece.end = b
                if let i = sentences.firstIndex(where: { $0.end > a + 0.05 }),
                   let j = sentences.lastIndex(where: { $0.start < b - 0.05 }), i <= j {
                    piece.firstSentence = i; piece.lastSentence = j
                }
                out.append(piece)
            }
        }
        for span in inserted {
            // Its own words are only in the full transcript; its place in the
            // one the model read is where it would have been.
            let text = all.filter { $0.end > span.lowerBound + 0.05 && $0.start < span.upperBound - 0.05 }
                .map(\.text).joined(separator: " ")
            let first = min(sentences.count - 1, sentences.firstIndex { $0.start >= span.lowerBound } ?? sentences.count - 1)
            let last = first
            var f = SegmentFinding(kind: .ad, start: span.lowerBound, end: span.upperBound,
                                   sponsor: sponsorName(in: text), confidence: 100,
                                   startConfidence: 100, endConfidence: 100,
                                   firstSentence: first, lastSentence: last)
            f.insertedAtDownload = true
            out.append(f)
        }
        return out.sorted { $0.start < $1.start }
    }

    // MARK: After the closing

    /// Once the show's closing has played — its end music, found as the same
    /// recording in another episode — what is left of the file is post-roll:
    /// Whiskey Ginger ends on its outro, then Liquid IV, a Peacock trailer
    /// and a Disney+ spot, and only the first repeats from week to week. When
    /// under two and a half minutes remain after a closing cut and something
    /// in them is already cut or sells something, the rest goes too.
    static func afterTheClosing(_ findings: [SegmentFinding], sentences: [Sentence],
                                log: inout [String]) -> [SegmentFinding] {
        // The last produced recording in the final four minutes — the outro,
        // or a post-roll that runs every week (whatever the model called it).
        guard let end = sentences.last?.end,
              let closing = findings.last(where: { $0.repeatedAudio && $0.end > end - 240 }),
              end - closing.end <= 150, end - closing.end > 3 else { return findings }
        let tail = sentences.indices.filter { sentences[$0].start >= closing.end - 0.5 }
        guard let first = tail.first, let last = tail.last else { return findings }
        let sells = strongCues + ["sponsor", "streaming", "in stores", "near you", "download", "offer", "code"]
        let cutAlready = findings.contains { $0.start >= closing.end - 1 }
        let selling = tail.contains { i in sells.contains { sentences[i].text.lowercased().contains($0) } }
        guard cutAlready || selling else { return findings }
        var out = findings.filter { $0.start < closing.end - 1 }
        let post = SegmentFinding(kind: .ad, start: closing.end, end: end, sponsor: "", confidence: 70,
                                  startConfidence: 90, endConfidence: 100, firstSentence: first, lastSentence: last)
        log.append("after the closing: \(clock(closing.end))–\(clock(end)) is post-roll")
        out.append(post)
        return out.sorted { $0.start < $1.start }
    }

    // MARK: Plugs

    /// Asking the listener to do something: buy, come, follow, go to.
    static let plugCalls = ["ticket", "come see", "come out and see", ".com", "dot com", "on sale", "subscribe",
                            "patreon", "merch", "promo code", "follow me", "follow us", "follow him", "follow her",
                            "link in bio", "pre-order", "preorder", "buy my", "pick up my", "check out my",
                            "check out our", "go check out", "hit me up", "go to my", "come watch", "tune in",
                            "like and subscribe", "comment and subscribe", "rate and review", "leave a review",
                            "go see the", "go see me", "comment down below", "comment below", "for tuning in",
                            "come over to",
                            // Pass 24: a host plugging the guest (his rule, 29 Sep: cut it like any other plug).
                            "go see him", "go see her", "get tickets", "get your tickets", "tickets at",
                            "promote some", "plug some", "do some plugs", "do the plugs", "pull his dates",
                            "pull her dates", "pull up his dates", "pull up her dates", "pull up the dates",
                            "where can people find", "where can they find", "where can we find", "go watch",
                            "watch the special", "watch his special", "watch her special", "watch my special"]
    /// Requests that only a plug makes. A cluster of weaker ones ("paid
    /// thirty bucks to come see me… more than the ticket") is a story, not a
    /// plug, unless it's where plugs go: the last ten minutes or the first
    /// three (pass 24: Joey Diaz on This Past Weekend, 1:34:29, cut on his
    /// phone for a story about fans leaving cash in books).
    static let strongPlugCalls: Set<String> = [
        ".com", "dot com", "on sale", "subscribe", "patreon", "merch", "promo code", "follow me", "follow us",
        "follow him", "follow her", "link in bio", "pre-order", "preorder", "go to my", "go check out",
        "check out my", "check out our", "like and subscribe", "comment and subscribe", "rate and review",
        "leave a review", "go see the", "go see me", "go see him", "go see her", "comment down below",
        "comment below", "get tickets", "get your tickets", "tickets at", "promote some", "plug some",
        "do some plugs", "do the plugs", "pull his dates", "pull her dates", "pull up his dates",
        "pull up her dates", "pull up the dates", "where can people find", "where can they find",
        "where can we find"]
    private static let months = ["january", "february", "march", "april", "june", "july", "august",
                                 "september", "october", "november", "december"]
    /// "September 30th", "November the 5th": a date read out. Two of them in
    /// one stretch is a list of dates — a plug wherever it comes.
    static func saysDate(_ lower: String) -> Bool {
        for month in months {
            var searchFrom = lower.startIndex
            while let range = lower.range(of: month, range: searchFrom..<lower.endIndex) {
                var rest = lower[range.upperBound...].drop { $0 == " " }
                if rest.hasPrefix("the ") { rest = rest.dropFirst(4).drop { $0 == " " } }
                if let c = rest.first, c.isNumber { return true }
                searchFrom = range.upperBound
            }
        }
        return false
    }
    /// "on the 7th", "the 30th": a day read out without its month, which
    /// only carries a plug on (the next of a guest's dates).
    static func saysDay(_ lower: String) -> Bool {
        var searchFrom = lower.startIndex
        while let range = lower.range(of: "the ", range: searchFrom..<lower.endIndex) {
            let rest = lower[range.upperBound...]
            let digits = rest.prefix { $0.isNumber }
            if !digits.isEmpty, digits.count <= 2 {
                let suffix = rest.dropFirst(digits.count).prefix(2)
                if ["st", "nd", "rd", "th"].contains(String(suffix)) { return true }
            }
            searchFrom = range.upperBound
        }
        return false
    }
    /// What a plug says before it asks: when, where, with whom. ("May" is
    /// left out: "it may be" is everywhere.)
    static let plugLead = ["january", "february", "march", "april", "june", "july", "august", "september",
                           "october", "november", "december", "tour", "stand up", "stand-up", "standup",
                           "opening for", "opening up for", "headlin", "tickets", "come see", "i'll be in",
                           "i'm going to be in", "i'll be at", "live at", "sold out", "residency"]
    /// What a plug is about.
    static let plugTopics = ["tour", "special", "live show", "residency", "comedy club", "headlin", "book",
                             "album", "new episode", "youtube", "instagram", "tiktok", "twitter", "website",
                             "on the road", "cameo", "bonus"]
    /// What the last thing plugged sounds like.
    static let plugTrail = plugLead + plugCalls + plugTopics
        + ["netflix", "hulu", "stay tuned", "announcement", "coming soon", "coming very soon", "out now", "streaming",
           // Pass 24: the end of a guest's dates ("…who cares about the
           // dates? We'll put them up"). Not "theater": Bad Friends'
           // "moving away from the movie theater" after a read.
           "dates", "put them up", "in the description"]

    /// Whether a line says anything a plug says: a request, what's plugged,
    /// when and where, or a date.
    static func soundsLikePlug(_ lower: String) -> Bool {
        plugCalls.contains { lower.contains($0) } || plugTopics.contains { lower.contains($0) }
            || plugLead.contains { lower.contains($0) } || saysDate(lower)
    }

    /// A plug starts where the plugging does (pass 24). The model's labels
    /// can start a plug at the goodbye before it: Whiskey Ginger's plug of
    /// Jeff Arcuri's special was cut from "I love that for you, babe" and the
    /// talk about video games, 17 s early on his phone and 34 s in the lab.
    /// Lines at the front of a self-promotion that say nothing a plug says
    /// are given back — 15 s to a minute of them, never from exact audio.
    static func trimTalkBeforePlug(_ f: SegmentFinding, sentences: [Sentence], tag: [[Double]]? = nil,
                                   log: inout [String]) -> SegmentFinding {
        guard f.kind == .selfPromo, !f.insertedAtDownload, !f.repeatedAudio,
              f.firstSentence < f.lastSentence, f.lastSentence < sentences.count else { return f }
        // Pass 82: never past a line the Reader calls promotion (`Tuning.plugTrimReads`).
        let reads = tuning.plugTrimReads ? tag.flatMap { $0.count == sentences.count ? $0 : nil } : nil
        let floor = tuning.leadFloor ?? 0.5
        func promotion(_ i: Int) -> Bool { reads.map { 1 - $0[i][0] >= floor } ?? false }
        var i = f.firstSentence
        while i <= f.lastSentence, sentences[i].start - sentences[f.firstSentence].start < 60,
              !soundsLikePlug(sentences[i].text.lowercased()), !promotion(i) { i += 1 }
        // Only a real stretch of talk: a few seconds of lead-in ("real
        // quick, guys") belong to the plug — trimming those let 3 s of
        // Adam Friedland's tour dates be heard in the lab.
        guard i > f.firstSentence, i <= f.lastSentence, soundsLikePlug(sentences[i].text.lowercased()) || promotion(i),
              sentences[i].start - f.start >= 15, f.end - sentences[i].start >= 5 else { return f }
        var out = f
        out.start = sentences[i].start
        out.firstSentence = i
        log.append("plug \(clock(f.start))–\(clock(f.end)) starts where it plugs, \(clock(out.start))")
        return out
    }

    /// The plugs segment — tour dates, a new special, the website, "come see
    /// me" — read as conversation to the model: it is the hosts talking, in
    /// their own words, between jokes. Legion of Skanks' two minutes of plugs
    /// and Your Mom's House's tour dates were heard in full (pass 18). Where
    /// lines asking the listener to do something cluster — at least two
    /// different requests, lines within 35 s of each other — that stretch is
    /// self-promotion, whatever the model said. Since pass 24 that includes
    /// a host plugging the guest (his rule, 29 Sep: cut it like any other
    /// plug), and a cluster of only weak requests counts only where plugs go.
    /// Pass 46: the Reader's share for "the show" at which a line is the
    /// show beyond doubt: a plug block never starts or ends on one.
    static let sureShow = 0.98

    static func plugs(_ findings: [SegmentFinding], sentences: [Sentence], sureShow: [Bool]? = nil,
                      tag: [[Double]]? = nil, log: inout [String]) -> [SegmentFinding] {
        struct Mark { var index: Int; var calls: Set<String>; var topics: Set<String>; var date: Bool }
        var marks: [Mark] = []
        // Sentences already inside a paid read don't count: every read has a
        // web address and a code, and chaining from one would carry a cut
        // into the talk after it.
        let reads = findings.filter { $0.kind == .ad }
        for (i, s) in sentences.enumerated() where !reads.contains(where: { $0.start <= s.start && $0.end >= s.end }) {
            let lower = s.text.lowercased()
            var calls = Set(plugCalls.filter { lower.contains($0) })
            let topics = Set(plugTopics.filter { lower.contains($0) })
            let date = saysDate(lower)
            if date { calls.insert("a date") }
            if !calls.isEmpty || !topics.isEmpty { marks.append(Mark(index: i, calls: calls, topics: topics, date: date)) }
        }
        let speechEnd = sentences.last?.end ?? 0
        var out = findings.map { trimTalkBeforePlug($0, sentences: sentences, tag: tag, log: &log) }
        var clusters: [[Mark]] = []
        for m in marks {
            if let last = clusters.last?.last, sentences[m.index].start - sentences[last.index].end <= 35 {
                clusters[clusters.count - 1].append(m)
            } else {
                clusters.append([m])
            }
        }
        for cluster in clusters {
            let calls = cluster.reduce(into: Set<String>()) { $0.formUnion($1.calls) }
            let topics = cluster.reduce(into: Set<String>()) { $0.formUnion($1.topics) }
            // Two different requests. One request and some tour talk was
            // looser, and cut a joke on Stavvy's World ("he's going to be
            // asking for tickets… tour with…") as a plug.
            guard calls.count >= 2,
                  var first = cluster.first?.index, var last = cluster.last?.index else { continue }
            // And at least one request only a plug makes — a web address,
            // "get tickets", "go see him", two dates read out — unless it's
            // in the last ten minutes or the first three, where plugs go.
            let strong = !calls.isDisjoint(with: strongPlugCalls) || cluster.filter(\.date).count >= 2
            let wherePlugsGo = sentences[first].start >= speechEnd - 600 || sentences[last].end <= 180
            guard strong || wherePlugsGo else {
                log.append("plugs \(clock(sentences[first].start))–\(clock(sentences[last].end)) not cut: only \(calls.sorted().joined(separator: ", ")), mid-episode")
                continue
            }
            // Back to what the plug is for: the date, the venue, who he's
            // opening for. The requests come at the end ("Go to
            // andrewsantino.com for those tickets"), and Whiskey Ginger's
            // twenty seconds about opening for Dave Chappelle on October 18th
            // were heard up to them (pass 19). Over lines saying when and
            // where, with at most two others between, within 25 s, never
            // into a cut already made.
            var j = first - 1, misses = 0
            while j >= 0, misses <= 2, sentences[first].start - sentences[j].start <= 25,
                  !out.contains(where: { $0.start <= sentences[j].start + 0.3 && $0.end >= sentences[j].end - 0.3 }) {
                let lower = sentences[j].text.lowercased()
                if plugLead.contains(where: { lower.contains($0) }) { first = j; misses = 0 } else { misses += 1 }
                j -= 1
            }
            // And on, the same way, to the last thing plugged: Legion of
            // Skanks' plugs ended "watch the Kevin Hart Roast, it's still on
            // Netflix… before I do Philly in December… an announcement…
            // stay tuned" and those 19 s were heard (pass 19). Lines already
            // cut are passed over, not counted.
            var k = last + 1
            misses = 0
            while k < sentences.count, misses <= 2, sentences[k].start - sentences[last].end <= 25 {
                if out.contains(where: { $0.start <= sentences[k].start + 0.3 && $0.end >= sentences[k].end - 0.3 }) { k += 1; continue }
                let lower = sentences[k].text.lowercased()
                if plugTrail.contains(where: { lower.contains($0) }) || saysDate(lower) || saysDay(lower) {
                    last = k; misses = 0
                } else {
                    misses += 1
                }
                k += 1
            }
            // Pass 46: not onto lines the Reader is sure are the show. "This
            // American Life"'s opening plug ran on 50 s into Ira introducing
            // the story ("this podcast… the series is called…"): plug words,
            // every line of it the show at 99.9 %.
            if let sureShow, sureShow.count == sentences.count {
                while first < last, sureShow[first] { first += 1 }
                while last > first, sureShow[last] { last -= 1 }
                if sureShow[first] { continue }
            }
            let start = sentences[first].start, end = sentences[last].end
            guard end - start >= 5 else { continue }
            // Already cut in full: nothing to add. Cut in part (Legion of
            // Skanks' plugs came out as three pieces with 85 s between them):
            // the whole stretch goes, merged with the pieces below.
            if out.contains(where: { $0.start <= start + 1 && $0.end >= end - 1 }) { continue }
            let f = SegmentFinding(kind: .selfPromo, start: start, end: end, sponsor: "", confidence: 65,
                                   startConfidence: 50, endConfidence: 50, firstSentence: first, lastSentence: last)
            log.append("plugs \(clock(start))–\(clock(end)): \(calls.sorted().joined(separator: ", ")) · \(topics.sorted().joined(separator: ", "))")
            out.append(f)
        }
        // Where it overlaps a smaller cut, the two are one stretch — but a
        // paid read inside a run of plugs stays an ad (pass 46: IXL's spot
        // inside "Reaching Out"'s opening plug was cut as part of the plug,
        // and ads and plugs are skipped separately). The plug goes on either
        // side of it.
        out.sort { $0.start < $1.start }
        var merged: [SegmentFinding] = []
        for f in out {
            guard var previous = merged.last, f.start < previous.end else { merged.append(f); continue }
            if (previous.kind == .ad) != (f.kind == .ad) {
                let ad = previous.kind == .ad ? previous : f, plug = previous.kind == .ad ? f : previous
                merged.removeLast()
                if plug.start < ad.start - 2.5, let before = sentences.lastIndex(where: { $0.end <= ad.start + 0.3 }),
                   before >= plug.firstSentence {
                    var head = plug; head.end = min(plug.end, ad.start); head.lastSentence = before
                    merged.append(head)
                }
                merged.append(ad)
                if plug.end > ad.end + 2.5, let after = sentences.firstIndex(where: { $0.start >= ad.end - 0.3 }),
                   after <= plug.lastSentence {
                    var tail = plug; tail.start = max(plug.start, ad.end); tail.firstSentence = after
                    merged.append(tail)
                }
                continue
            }
            if f.end > previous.end { previous.end = f.end; previous.lastSentence = f.lastSentence }
            merged[merged.count - 1] = previous
        }
        return merged
    }

    /// Stage 2 (research §5): audio that plays again is produced material —
    /// a theme, a bumper, a promo, a produced ad, a read recorded once and
    /// used in several episodes. Conversation never repeats. So:
    /// - a repeat that overlaps a cut already found widens it to the
    ///   recording's exact edges;
    /// - one found in another episode of the show is cut: what it is comes
    ///   from one question about its words, or, if it has none or the
    ///   answer is "conversation", from where it is (opening, closing, or
    ///   an ad in the middle) — except a short one in the middle the model
    ///   calls conversation, which may be a segment's jingle;
    /// - one only repeated within this episode is cut only if the model says
    ///   it is promotional (a clip teased at the start and played later is
    ///   the show).
    /// Pass 46: the most a repeat may add to a cut it doesn't mostly cover.
    static let widestWidening: Double = 150
    /// Pass 46: a repeat named by its place alone — an opening theme (the
    /// labelled intros: ≤ 35 s) or a closing (≤ 326 s, Your Mom's House's song).
    static let longestOpening: Double = 120
    static let longestClosing: Double = 360

    /// Pass 46: the longest one cut of each kind can plausibly be. His 59
    /// labelled episodes: a break of four spots 463 s, plugs read one after
    /// another 460 s, a closing song 326 s, intros ≤ 35 s, network promos
    /// ≤ 30 s. A cut beyond these is not one thing heard as one; whatever
    /// made it (a runaway repeat, a merge), the show is safer heard.
    // MARK: Pass 63: where a break really ends

    /// A line that hands the show back: "okay, we're back", "anyway, back to…".
    static func returnsToTheShow(_ lower: String) -> Bool {
        ["we're back", "we are back", "and we're back", "back to the show", "back to it", "welcome back",
         "let's get back", "get back into it", "back with", "where were we"].contains { lower.contains($0) }
    }

    /// What a plug's own lines say, beyond `soundsLikePlug`: where to watch,
    /// buy, follow or find it.
    static let plugWords = ["netflix", "hulu", "streaming", "out now", "dates", "merch", "shirt", "patreon",
                            "subscribe", "follow", "check out", "go watch", "go see", "go listen", "podcast",
                            "wherever you", "link", "sign up", "support the show", "buy ", "available"]

    /// Pass 63 (his 10 Nov report: cuts running on into the talk after a
    /// break; the held-out Reader on his labelled episodes: the ads it is
    /// surest of still carried 424 s of the show at their edges). The Reader
    /// reads each sentence with a minute of talk either side, so the lines
    /// straight after a read or a plug keep its label for a few sentences —
    /// "Go for it. Best thing about Tucson?" after an earplug read was an ad
    /// at 99 %. The words settle it: a paid read ends at its last line that
    /// sells (the address, the code, the sponsor's name, the small print, a
    /// line naming what the read sold), a plug at its last line that plugs
    /// (a date, tickets, where to watch or follow). Talk after that — two
    /// lines or more, four seconds or more — is given back, unless another
    /// cut follows at once (the lines between two spots belong to the break)
    /// or the episode ends there. Never applied to exact audio.
    static func endWhereItSells(_ findings: [SegmentFinding], sentences: [Sentence], tag: [[Double]]?,
                                log: inout [String]) -> [SegmentFinding] {
        guard let duration = sentences.last?.end else { return findings }
        let rare = rareWords(sentences)
        let sorted = findings.sorted { $0.start < $1.start }
        var out: [SegmentFinding] = []
        for (n, f) in sorted.enumerated() {
            guard f.kind == .ad || f.kind == .selfPromo, !f.insertedAtDownload, !f.repeatedAudio,
                  f.firstSentence < f.lastSentence, f.lastSentence < sentences.count,
                  // The break goes on: what is between two cuts is theirs.
                  !(n + 1 < sorted.count && sorted[n + 1].start - f.end <= 8),
                  f.end < duration - 20 else { out.append(f); continue }
            let range = f.firstSentence...f.lastSentence
            let lower = range.map { sentences[$0].text.lowercased() }
            func sells(_ i: Int) -> Bool {
                let text = lower[i - f.firstSentence]
                if f.kind == .ad {
                    return offersSomething(text) || opensAnAd(text) || smallPrint.contains { text.contains($0) }
                }
                return soundsLikePlug(text) || strongPlugCalls.contains { text.contains($0) }
                    || plugWords.contains { text.contains($0) }
            }
            guard var last = range.last(where: sells) else { out.append(f); continue }
            // On over lines still naming what was sold: the brand, or words
            // the part already confirmed repeats and the episode rarely says.
            var confirmed = f
            confirmed.lastSentence = last
            let brand = brandWords(confirmed, sentences: sentences, rare: rare)
            var misses = 0, k = last + 1
            while k <= f.lastSentence, misses < 1 {
                if mentions(sentences[k], brand) { last = k; misses = 0 } else { misses += 1 }
                k += 1
            }
            let tail = (last + 1)...max(last + 1, f.lastSentence)
            guard last < f.lastSentence, tail.count >= 2, f.end - sentences[last].end >= 4,
                  // A few lines carried past the break, not half a minute:
                  // that much is another spot, or more of the read (a spot
                  // for a car or a cold medicine names no address).
                  f.end - sentences[last].end <= tuning.longestTail,
                  // What is kept is still a read or a plug in its own right.
                  sentences[last].end - f.start >= (f.kind == .ad ? 10 : 2.5) else { out.append(f); continue }
            // Only where the Reader itself wavers on those last lines. A
            // brand spot with no address or code (a car maker's, a cold
            // medicine's) sells in every line without one of these words,
            // and the Reader is sure of it to the end: it stays whole.
            if let tag, tag.count == sentences.count {
                let own = labelIndex(f.kind)
                let sure = tail.map { tag[$0][own] }
                let mean = sure.reduce(0, +) / Double(sure.count)
                guard (sure.min() ?? 1) < tuning.tailWavers || mean < tuning.tailMean else { out.append(f); continue }
            }
            var trimmed = f
            trimmed.lastSentence = last
            trimmed.end = sentences[last].end
            log.append("\(clock(f.start)) \(f.kind.rawValue) ends where it last \(f.kind == .ad ? "sells" : "plugs"), \(clock(trimmed.end)) (was \(clock(f.end)))")
            out.append(trimmed)
        }
        return out
    }

    /// Pass 63 (his 10 Nov Hard test: every finder but two cut "Pete's Back
    /// Brace… use code OUCH for nothing off"): a short stretch that reads as
    /// an ad and says of itself that it isn't one — an offer of nothing, "not
    /// a sponsor", "they're not paying us", "this show needs a sponsor" — is
    /// the hosts' bit. Only where nothing ties it to a real read: no web
    /// address, no "brought to you by", under 45 seconds.
    static func saysItIsNotAnAd(_ lower: String) -> Bool {
        let plain = ["nothing off", "zero percent off", "no percent off", "not a sponsor", "not our sponsor",
                     "not sponsored", "isn't a sponsor", "aren't a sponsor", "not a real", "isn't a real",
                     "fake ad", "fake sponsor", "not paying us", "not paying me", "didn't pay us", "didn't pay me",
                     "nobody's paying", "no one's paying", "not getting paid", "isn't paying", "aren't paying",
                     "needs a sponsor", "need a sponsor", "if we had a sponsor", "wish we had a sponsor"]
        return plain.contains { lower.contains($0) }
    }

    static func longest(_ kind: SegmentKind) -> Double {
        switch kind {
        case .ad: return 720
        case .selfPromo: return 600
        case .crossPromo: return 300
        case .intro: return 300
        case .outro: return 480
        }
    }

    /// Pass 46: the last check on every cut found automatically — none longer
    /// than its kind can be (`longest`). Stitched-in stretches (the ad-free
    /// comparison) are exact and stay.
    static func plausible(_ findings: [SegmentFinding], log: inout [String]) -> [SegmentFinding] {
        findings.filter { f in
            guard !f.insertedAtDownload, f.end - f.start > longest(f.kind) else { return true }
            log.append("\(clock(f.start))–\(clock(f.end)) \(f.kind.rawValue) dropped: \(Int((f.end - f.start) / 60)) min is longer than one can be")
            return false
        }
    }

    func withProduced(_ findings: [SegmentFinding], produced: [AdPrints.Produced],
                      sentences: [Sentence], log: inout [String]) async -> [SegmentFinding] {
        guard let duration = sentences.last?.end else { return findings }
        var out = findings.sorted { $0.start < $1.start }
        var leftovers: [AdPrints.Produced] = []
        // A recording he said is not an ad (a negative in the library):
        // nothing found by fingerprint is cut over it.
        let negatives = produced.filter(\.negative)
        func vetoed(_ p: AdPrints.Produced) -> Bool {
            negatives.contains { n in min(n.end, p.end) - max(n.start, p.start) > 0.5 * (p.end - p.start) }
        }
        for p in produced where p.end - p.start >= 8 && !p.negative && !vetoed(p) {
            let length = p.end - p.start
            let first = sentences.firstIndex { $0.end > p.start + 0.3 }
            let last = sentences.lastIndex { $0.start < p.end - 0.3 }
            if let n = out.firstIndex(where: { f in
                let shared = min(f.end, p.end) - max(f.start, p.start)
                return shared > 0.5 * length || shared > 0.5 * (f.end - f.start)
            }) {
                // Pass 46: a repeat widens a cut it mostly covers only by
                // what one recording beside it can add — a theme the reader
                // heard part of. "Reaching Out"'s 97-s opening plug became
                // 31 minutes when the whole program repeated.
                let shared = min(out[n].end, p.end) - max(out[n].start, p.start)
                let adds = max(0, out[n].start - p.start) + max(0, p.end - out[n].end)
                if shared <= 0.5 * length, adds > Self.widestWidening {
                    log.append("repeat \(Self.clock(p.start))–\(Self.clock(p.end)) left: \(Int(adds)) s more than the \(out[n].kind.rawValue) beside it is not one recording")
                    continue
                }
                if p.start < out[n].start { out[n].start = p.start; if let first { out[n].firstSentence = min(out[n].firstSentence, first) } }
                if p.end > out[n].end { out[n].end = p.end; if let last { out[n].lastSentence = max(out[n].lastSentence, last) } }
                out[n].repeatedAudio = true
                log.append("repeat \(Self.clock(p.start))–\(Self.clock(p.end)) widens \(out[n].kind.rawValue)")
                continue
            }
            let opening = p.start < min(600, duration * 0.2)
            let closing = p.end > duration - 600
            var said: SegmentKind?
            // Music alone has no sentence inside it: the first sentence after
            // it comes later than the last one before it. Point at one
            // sentence, never at an inverted range (it crashed the lab on
            // The Adam Friedland Show's theme).
            var lo = min(first ?? last ?? 0, last ?? first ?? 0), hi = lo
            if let first, let last, first <= last { lo = first; hi = last }
            var anchor = SegmentFinding(kind: .ad, start: p.start, end: p.end, sponsor: "", confidence: 85,
                                        startConfidence: 100, endConfidence: 100,
                                        firstSentence: lo, lastSentence: hi)
            if let known = p.known.flatMap(SegmentKind.init(rawValue:)) {
                // Known from the library: what it was on the show it was
                // learned from. No question.
                said = known
            } else if let first, let last, first <= last {
                said = await classify(anchor, sentences: sentences, log: &log)
            }
            let kind: SegmentKind?
            if let said {
                kind = said
            } else if p.acrossEpisodes {
                // Pass 46: by its place only where the place says what it is
                // — a theme at the start, a closing at the end — and only as
                // long as one. In the middle, a repeat whose words read as
                // the show (or that has none: music between acts) is the
                // show; it used to be cut as an ad from 20 s, which is how
                // two acts of "Reaching Out" were. A repeat that runs on from
                // a recording already cut still joins it (`leftovers`).
                kind = opening && length <= Self.longestOpening ? .intro
                    : closing && length <= Self.longestClosing ? .outro : nil
            } else if p.start > duration - 300, length <= Self.longestClosing {
                // A song's chorus heard twice in the last five minutes is
                // the closing song (Your Mom's House ends on one).
                kind = .outro
            } else {
                kind = nil
            }
            guard let kind else {
                log.append("repeat \(Self.clock(p.start))–\(Self.clock(p.end)) left: reads as the show")
                if p.acrossEpisodes { leftovers.append(p) }
                continue
            }
            anchor.kind = kind
            anchor.repeatedAudio = true
            if kind == .ad, let first, let last, first <= last {
                anchor.sponsor = Self.sponsorName(in: sentences[first...last].map(\.text).joined(separator: " "))
            }
            // Pieces of other cuts it covers go; it has the exact edges.
            out.removeAll { $0.start >= p.start - 1 && $0.end <= p.end + 1 }
            log.append("repeat \(Self.clock(p.start))–\(Self.clock(p.end)) \(p.known != nil ? "known from the library" : p.acrossEpisodes ? "in another episode" : "twice here") → \(kind.rawValue)")
            out.append(anchor)
            out.sort { $0.start < $1.start }
        }
        // A piece of a recording from another episode, left because on its
        // own it read as the show, that runs straight on (≤5 s) from a cut
        // made from a recording is the same recording interrupted — the
        // hosts talking over their own theme. Your Mom's House's theme came
        // back as 18:52–19:03 and 19:06–19:39, and the first ten seconds
        // were heard (pass 19).
        for p in leftovers {
            guard let n = out.firstIndex(where: { f in
                f.repeatedAudio && ((0...5).contains(f.start - p.end) || (0...5).contains(p.start - f.end))
            }) else { continue }
            if p.start < out[n].start {
                out[n].start = p.start
                if let first = sentences.firstIndex(where: { $0.end > p.start + 0.3 }) { out[n].firstSentence = min(out[n].firstSentence, first) }
            } else {
                out[n].end = p.end
                if let last = sentences.lastIndex(where: { $0.start < p.end - 0.3 }) { out[n].lastSentence = max(out[n].lastSentence, last) }
            }
            log.append("repeat \(Self.clock(p.start))–\(Self.clock(p.end)) joins the recording beside it")
        }
        // A cut widened over a neighbour's ground takes it.
        var tidy: [SegmentFinding] = []
        for f in out {
            if var previous = tidy.last, f.start < previous.end {
                if f.end <= previous.end { continue }
                if f.repeatedAudio && !previous.repeatedAudio { previous.end = f.start; tidy[tidy.count - 1] = previous }
                else { var g = f; g.start = previous.end; tidy.append(g); continue }
                if previous.end - previous.start < 2 { tidy.removeLast() }
            }
            tidy.append(f)
        }
        return tidy
    }

    /// What a read is called, for finding it named again: the sponsor's
    /// name if one was found, and any two-word name the read says at least
    /// twice ("Mountain Dew"). Joined and lower-cased, as `mentions` matches.
    static func sponsorKeys(_ f: SegmentFinding, sentences: [Sentence]) -> Set<String> {
        var keys = Set<String>()
        let own = AdDetector.normalise(f.sponsor).replacingOccurrences(of: " ", with: "")
        if own.count >= 4 { keys.insert(own) }
        let text = sentences[f.firstSentence...f.lastSentence].map(\.text).joined(separator: " ")
        var counts: [String: Int] = [:]
        for match in text.matches(of: CompiledPattern.of(#"[A-Z][a-z]+ [A-Z][a-z]+"#)) {
            let key = AdDetector.normalise(String(text[match.range])).replacingOccurrences(of: " ", with: "")
            if key.count >= 6 { counts[key, default: 0] += 1 }
        }
        keys.formUnion(counts.filter { $0.value >= 2 }.keys)
        return keys
    }

    /// A read whose sponsor is named again soon after it ends. 2 Bears
    /// introduced "our partners in business, Mountain Dew", played the
    /// commercial they had made for them — a minute and a half of music and
    /// dialogue, recorded once, with no offer in it — then "enjoy the
    /// outdoors with Mountain Dew… and thank you, Mountain Dew". The edge
    /// walk stopped where the commercial began, and 114 s of it was heard.
    /// When the name comes back within two and a half minutes (further than
    /// `grow` reaches), one question about the whole stretch up to that line
    /// decides whether it was all the read (pass 19).
    func sponsorEcho(_ findings: [SegmentFinding], sentences: [Sentence], log: inout [String]) async -> [SegmentFinding] {
        var out = findings.sorted { $0.start < $1.start }
        for n in out.indices where out[n].kind == .ad {
            let f = out[n]
            let keys = Self.sponsorKeys(f, sentences: sentences)
            let ceiling = n + 1 < out.count ? out[n + 1].firstSentence - 1 : sentences.count - 1
            guard !keys.isEmpty, f.lastSentence + 1 <= ceiling else { continue }
            var echo: Int?
            for i in (f.lastSentence + 1)...ceiling {
                if sentences[i].start - f.end > 150 { break }
                if Self.mentions(sentences[i], keys) { echo = i }
            }
            guard let echo, sentences[echo].start - f.end > 30 else { continue }
            let probe = SegmentFinding(kind: .ad, start: sentences[f.lastSentence + 1].start, end: sentences[echo].end,
                                       sponsor: f.sponsor, confidence: 50, startConfidence: 40, endConfidence: 40,
                                       firstSentence: f.lastSentence + 1, lastSentence: echo)
            if let kind = await classify(probe, sentences: sentences, log: &log), kind == .ad {
                out[n].end = sentences[echo].end
                out[n].lastSentence = echo
                log.append("sponsor named again: \(Self.clock(f.start))–\(Self.clock(f.end)) → \(Self.clock(out[n].end))")
            } else {
                log.append("sponsor named again at \(Self.clock(sentences[echo].start)): the stretch before it is the show")
            }
        }
        return out
    }

    /// Two cuts with nothing said between them, a few seconds apart, are one
    /// stretch: the music or silence between a closing song and the spot
    /// after it (Your Mom's House), or between two spots in a break. The gap
    /// goes to the cut before it; nothing with words in it is ever taken.
    static func bridgeQuiet(_ findings: [SegmentFinding], all: [Sentence], log: inout [String]) -> [SegmentFinding] {
        var out = findings.sorted { $0.start < $1.start }
        for n in out.indices.dropLast() {
            let gapStart = out[n].end, gapEnd = out[n + 1].start
            // Under two seconds is the player's business (it plays straight on).
            guard gapEnd - gapStart >= 2, gapEnd - gapStart <= 15 else { continue }
            let spoken = all.contains { $0.end > gapStart + 0.3 && $0.start < gapEnd - 0.3 }
            // Two pieces of one closing song or one plug, a line apart, are
            // one stretch too (the song's chorus came back as two repeats
            // four seconds apart). Not two ads: those are `mergeReads`' call.
            let samePiece = out[n].kind == out[n + 1].kind && out[n].kind != .ad && gapEnd - gapStart <= 5
            guard !spoken || samePiece else { continue }
            log.append("quiet \(clock(gapStart))–\(clock(gapEnd)) joins \(out[n].kind.rawValue) to the next cut")
            out[n].end = gapEnd
        }
        return out
    }

    // MARK: Pass 83: the reads, decoded from the Reader

    /// Each sentence's promotion log-odds (paid read or another show's promo against everything else), weighted by its
    /// length in 5 s units: a 10 s line the Reader is sure of counts twice a 5 s one.
    static func promotionEvidence(_ sentences: [Sentence], tag: [[Double]], minSeconds: Double = 0.2) -> [Double] {
        zip(sentences, tag).map { s, p in
            let promo = p.count > 3 ? p[1] + p[3] : 0
            let odds = log(max(promo, 1e-9)) - log(max(1 - promo, 1e-9))
            return odds * max(s.end - s.start, minSeconds) / 5
        }
    }

    /// The best path through show (0) and promotion (1): maximises the evidence of the sentences called promotion
    /// minus `tau` for every break opened (the episode starts in the show; a break may run to the end). Returns the
    /// sentence ranges called promotion. Linear in the sentences.
    static func decodeBreaks(_ evidence: [Double], tau: Double) -> [ClosedRange<Int>] {
        let n = evidence.count
        guard n > 0 else { return [] }
        var show = 0.0, promo = evidence[0] - tau
        var from = [(UInt8, UInt8)](repeating: (0, 0), count: n)   // best previous state into (show, promo)
        for i in 1..<n {
            let intoShow: (Double, UInt8) = show >= promo ? (show, 0) : (promo, 1)
            let intoPromo: (Double, UInt8) = show - tau > promo ? (show - tau, 0) : (promo, 1)
            from[i] = (intoShow.1, intoPromo.1)
            show = intoShow.0
            promo = intoPromo.0 + evidence[i]
        }
        var state: UInt8 = show >= promo ? 0 : 1
        var states = [UInt8](repeating: 0, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) {
            states[i] = state
            if i > 0 { state = state == 0 ? from[i].0 : from[i].1 }
        }
        var out: [ClosedRange<Int>] = []
        var i = 0
        while i < n {
            guard states[i] == 1 else { i += 1; continue }
            var j = i
            while j + 1 < n, states[j + 1] == 1 { j += 1 }
            out.append(i...j)
            i = j + 1
        }
        return out
    }

    /// The sentences in runs with no wordless stretch longer than `quiet` seconds inside (`Tuning.quietGapSeconds`).
    static func spokenStretches(_ sentences: [Sentence], quiet: Double) -> [Range<Int>] {
        guard !sentences.isEmpty else { return [] }
        guard quiet > 0 else { return [0..<sentences.count] }
        var out: [Range<Int>] = []
        var start = 0, heard = sentences[0].end
        for i in sentences.indices.dropFirst() {
            if sentences[i].start - heard > quiet { out.append(start..<i); start = i }
            heard = max(heard, sentences[i].end)
        }
        out.append(start..<sentences.count)
        return out
    }

    /// `decodeBreaks`, each stretch by itself.
    static func decodeBreaks(_ evidence: [Double], tau: Double, stretches: [Range<Int>]) -> [ClosedRange<Int>] {
        stretches.flatMap { run in
            decodeBreaks(Array(evidence[run]), tau: tau).map { ($0.lowerBound + run.lowerBound)...($0.upperBound + run.lowerBound) }
        }
    }

    /// Pass 83 (`Tuning.spanDecoder`): the paid reads and other shows' promos are the decoded breaks. The ones the
    /// stages assembled go, except those stitched in at download or heard again (exact edges); every other kind keeps,
    /// and a decoded break gives way to it (the sentences under a kept cut are not decoded into a read too).
    /// Measured (eval v8, `build/p83/eval-v8.md`): cuts as many ads with much less of the show around them.
    static func spanDecoded(_ findings: [SegmentFinding], sentences: [Sentence], tag: [[Double]], tau: Double,
                            log: inout [String]) -> [SegmentFinding] {
        guard tag.count == sentences.count, !sentences.isEmpty else { return findings }
        let kept = findings.filter { ![.ad, .crossPromo].contains($0.kind) || $0.insertedAtDownload || $0.repeatedAudio }
        let dropped = findings.count - kept.count
        func underKept(_ i: Int) -> Bool {
            let middle = (sentences[i].start + sentences[i].end) / 2
            return kept.contains { $0.start <= middle && middle <= $0.end }
        }
        func promo(_ i: Int) -> Double { tag[i].count > 3 ? tag[i][1] + tag[i][3] : 0 }
        /// A break without its long unsure stretches (`Tuning.spanGapSeconds`); the pieces either side stay breaks.
        func splitAtGaps(_ piece: ClosedRange<Int>) -> [ClosedRange<Int>] {
            var out: [ClosedRange<Int>] = []
            var start = piece.lowerBound, i = piece.lowerBound
            while i <= piece.upperBound {
                guard promo(i) < tuning.spanGapBelow else { i += 1; continue }
                var j = i
                while j + 1 <= piece.upperBound, promo(j + 1) < tuning.spanGapBelow { j += 1 }
                if sentences[j].end - sentences[i].start >= tuning.spanGapSeconds {
                    if i > start { out.append(start...(i - 1)) }
                    start = j + 1
                }
                i = j + 1
            }
            if start <= piece.upperBound { out.append(start...piece.upperBound) }
            return out
        }
        var decoded: [SegmentFinding] = []
        let evidence = promotionEvidence(sentences, tag: tag, minSeconds: tuning.spanMinSeconds)
        for range in decodeBreaks(evidence, tau: tau, stretches: spokenStretches(sentences, quiet: tuning.quietGapSeconds)) {
            var pieces: [ClosedRange<Int>] = []
            var first: Int?
            for i in range {
                if underKept(i) {
                    if let f = first { pieces.append(f...(i - 1)); first = nil }
                } else if first == nil { first = i }
            }
            if let f = first { pieces.append(f...range.upperBound) }
            if tuning.spanGapSeconds > 0 { pieces = pieces.flatMap { splitAtGaps($0) } }
            for piece in pieces {
                let ad = piece.reduce(0.0) { $0 + tag[$1][1] }, other = piece.reduce(0.0) { $0 + (tag[$1].count > 3 ? tag[$1][3] : 0) }
                let mean = piece.reduce(0.0) { $0 + promo($1) } / Double(piece.count)
                let before = piece.lowerBound > 0 ? 1 - promo(piece.lowerBound - 1) : 1
                let after = piece.upperBound + 1 < sentences.count ? 1 - promo(piece.upperBound + 1) : 1
                let text = sentences[piece].map(\.text).joined(separator: " ")
                var f = SegmentFinding(kind: other > ad ? .crossPromo : .ad,
                                       start: sentences[piece.lowerBound].start, end: sentences[piece.upperBound].end,
                                       sponsor: other > ad ? "" : sponsorName(in: text),
                                       confidence: Int((100 * mean).rounded()),
                                       startConfidence: Int((100 * min(promo(piece.lowerBound), before)).rounded()),
                                       endConfidence: Int((100 * min(promo(piece.upperBound), after)).rounded()),
                                       firstSentence: piece.lowerBound, lastSentence: piece.upperBound)
                f.labelFirst = piece.lowerBound
                decoded.append(f)
            }
        }
        log.append("decoded breaks (τ \(tau)): \(decoded.count) in place of \(dropped) assembled; "
                   + decoded.map { "\($0.kind.rawValue) \(clock($0.start))–\(clock($0.end))" }.joined(separator: ", "))
        return (kept + decoded).sorted { $0.start < $1.start }
    }

    /// The sponsor, from the words an ad names itself with.
    static func sponsorName(in text: String) -> String {
        for pattern in [#"brought to you by ([A-Z][\w'&\-]*(?: [A-Z][\w'&\-]*){0,2})"#,
                        #"sponsored by ([A-Z][\w'&\-]*(?: [A-Z][\w'&\-]*){0,2})"#,
                        #"(?:go to|visit|at) ([a-z0-9\-]+)\s?(?:\.|dot )com"#] {
            if let match = text.firstMatch(of: CompiledPattern.of(pattern)), let name = match.output[1].substring {
                return String(name)
            }
        }
        return ""
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) / 2 else { return "—" }
        let s = Int(max(0, seconds))
        return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
}

// MARK: - In the app

extension AdDetector {
    /// The sentence detector, finished the way the app needs it: pulled in
    /// by the listener's padding, snapped to measured pauses, bookends taken
    /// to the ends of the file, and the sponsors it heard handed back for the
    /// show to remember.
    ///
    /// Back-to-back ads stay separate here — the old window detector fused
    /// anything of one kind within six seconds, which is how Tremfaya and
    /// Vuori became one cut.
    func detectSentences(segments: [TranscriptSegment],
                         silences: [ClosedRange<Double>] = [],
                         knownSponsors: [String] = [],
                         corrections: [DetectionCorrection] = [],
                         globalCorrections: [DetectionCorrection] = [],
                         showTitle: String = "",
                         episodeTitle: String = "",
                         showNotes: String = "",
                         audioDuration: Double = 0,
                         minimumConfidence: Int = 60,
                         padding: Double = 0.4,
                         hints: [ClosedRange<Double>] = [],
                         inserted: [ClosedRange<Double>] = [],
                         produced: [AdPrints.Produced] = [],
                         progress: (@Sendable (Double) -> Void)? = nil) async throws -> DetectionResult {
        guard !segments.isEmpty else { return DetectionResult() }
        let detector = SegmentDetector()
        let (findings, log) = try await detector.detect(
            segments: segments, knownSponsors: knownSponsors, corrections: corrections,
            globalCorrections: globalCorrections, showTitle: showTitle, episodeTitle: episodeTitle,
            showNotes: showNotes, minimumConfidence: minimumConfidence, hints: hints, inserted: inserted,
            produced: produced, progress: progress)
        let duration = audioDuration > 0 ? audioDuration : (segments.last?.end ?? 0)
        let detected = findings.map { f -> DetectedSegment in
            // Frame-exact already: no padding, no snapping.
            if f.insertedAtDownload || f.repeatedAudio {
                return DetectedSegment(start: f.start, end: f.end, kind: f.kind, sponsor: f.sponsor,
                                       confidence: f.confidence, startConfidence: f.startConfidence,
                                       endConfidence: f.endConfidence, evidence: f.evidence,
                                       insertedAtDownload: f.insertedAtDownload, detail: f.detail, style: f.style)
            }
            var s = DetectedSegment(start: f.start + padding, end: f.end - padding,
                                    kind: f.kind, sponsor: f.sponsor, confidence: f.confidence,
                                    startConfidence: f.startConfidence, endConfidence: f.endConfidence,
                                    evidence: f.evidence, detail: f.detail, style: f.style)
            // Within a little under a second. The window detector snapped
            // within 2.5 s because its edges were that rough; these come from
            // word times, and a 2.5 s snap could move a good edge into the
            // show's last words or the ad's first.
            s = Self.snap(s, to: silences, tolerance: 0.8)
            return s
        }
        let finished = Self.extendBookends(detected, duration: duration)
            .filter { $0.end > $0.start + 1 }
        let sponsors = findings.filter { $0.kind == .ad && !$0.sponsor.isEmpty }.map(\.sponsor)
        return DetectionResult(segments: finished, sponsors: Array(Set(sponsors)).sorted(), log: log,
                               readerShow: await detector.readerShow)
    }
}
