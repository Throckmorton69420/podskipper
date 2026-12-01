import Foundation

// Plain Foundation types shared by the app and the detection lab
// (build/lab on the Mac), which compiles the detector outside the app so it
// can be run against real episodes. Nothing here may import SwiftUI or
// SwiftData.

/// What a detected stretch of audio actually is.
///
/// The app used to have one bucket, "ad", and a host spending four minutes on
/// their own tour dates went straight through it — which is the thing you
/// most want cut on a comedy show. Separating the kinds is what lets each one
/// have its own switch.
enum SegmentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    /// A paid third-party spot.
    case ad
    /// The show selling its own things: Patreon, merch, tour, bonus feed.
    case selfPromo
    /// A plug for somebody else's podcast.
    case crossPromo
    /// The opening of the episode itself.
    case intro
    /// The sign-off and credits.
    case outro

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ad:         return "Ads"
        case .selfPromo:  return "Plugs"
        case .crossPromo: return "Other Podcasts"
        case .intro:      return "Intros"
        case .outro:      return "Outros & Credits"
        }
    }

    /// Singular, for labelling one segment on the timeline.
    var label: String {
        switch self {
        case .ad:         return "Ad"
        case .selfPromo:  return "Plug"
        case .crossPromo: return "Other Podcast"
        case .intro:      return "Intro"
        case .outro:      return "Outro"
        }
    }

    var detail: String {
        switch self {
        case .ad:         return "Paid sponsor messages: produced spots, ones the ad server inserts, and ones a host reads."
        case .selfPromo:  return "The hosts' own tour dates, Patreon, bonus feeds and merch, and the guest's plugs for their own work."
        case .crossPromo: return "Trailers and plugs for a different podcast, and for the network or app the show is on."
        case .intro:      return "The produced opening: theme, announcer, network sting."
        case .outro:      return "The produced closing: sign-off, theme and credits."
        }
    }

    var symbol: String {
        switch self {
        case .ad:         return "megaphone"
        case .selfPromo:  return "heart.text.square"
        case .crossPromo: return "arrow.triangle.branch"
        case .intro:      return "text.line.first.and.arrowtriangle.forward"
        case .outro:      return "text.line.last.and.arrowtriangle.forward"
        }
    }

    /// The kinds that get their own switch in Settings, in the order they
    /// appear there. Intro and outro share one, because nobody wants to skip
    /// one and keep the other.
    static var switchable: [SegmentKind] { [.ad, .selfPromo, .crossPromo, .intro] }

    /// Maps whatever the model returned onto a case, tolerantly.
    init?(modelLabel: String) {
        switch modelLabel.lowercased().replacingOccurrences(of: " ", with: "") {
        case "advertisement", "ad", "advert":         self = .ad
        case "selfpromotion", "selfpromo":            self = .selfPromo
        case "crosspromotion", "crosspromo":          self = .crossPromo
        case "introduction", "intro":                 self = .intro
        case "outro", "outroorcredits", "credits":    self = .outro
        default:                                      return nil   // content
        }
    }
}

/// The finer class of a cut, within its kind (D17: his 22 Sep list). The
/// five kinds keep their switches; this is what What Was Skipped calls it.
/// Credits are an outro, so the outro switch skips them (decided from his
/// 14 and 22 Sep messages). Host-read vs inserted is not here: that is
/// `deliveryRaw` and `insertedAtDownload`.
enum CutDetail: String, Codable, CaseIterable, Sendable {
    case credits, trailer, patreon, merch, tour, bonus, network, otherShow
    /// Pass 31: the guest plugging their own work (it used to be filed as
    /// a plain plug, so "Promo" meant two different things).
    case guest
    /// Pass 56: a host's sponsor read played for laughs, said so by him in
    /// the cut editor (a model's own funny flag isn't stored here).
    case comedy

    var label: String {
        switch self {
        case .credits:   return "credits"
        case .trailer:   return "trailer"
        case .patreon:   return "Patreon or membership"
        case .merch:     return "merch"
        case .tour:      return "tour dates"
        case .bonus:     return "bonus or ad-free feed"
        case .network:   return "network or app"
        case .otherShow: return "another show"
        case .guest:     return "the guest's plug"
        case .comedy:    return "played for laughs"
        }
    }

    private static let creditWords = ["produced by", "executive produc", "theme song", "engineering", "mixed by",
                                      "mixing by", "talent book", "associate producer", "supervising producer",
                                      "music by", "edited by", "production support", "incidental music"]

    /// How many credit lines a passage holds.
    static func creditLines(_ text: String) -> Int {
        let lower = text.lowercased()
        return creditWords.filter { lower.contains($0) }.count
    }

    /// From the cut's own words: no model, same answer every time.
    static func classify(kind: SegmentKind, text: String) -> CutDetail? {
        let t = text.lowercased()
        func hits(_ words: [String]) -> Int { words.filter { t.contains($0) }.count }
        switch kind {
        case .outro:
            return creditLines(t) >= 2 ? .credits : nil
        case .intro:
            return nil
        case .ad:
            return hits(["trailer", "in theaters", "only in theaters", "in imax", "now streaming", "premieres",
                         "coming soon to", "season premiere"]) >= 1 ? .trailer : nil
        case .selfPromo:
            let scores: [(CutDetail, Int)] = [
                (.patreon, hits(["patreon", "membership", "members", "supporting cast", "supercast", "join the"])),
                (.merch, hits(["merch", "shirt", "hoodie", "store", "hat ", "poster"])),
                (.tour, hits(["tickets", "tour", "on sale", "live show", "comedy club", "this weekend", "come see",
                              "come out", "dates"])),
                (.bonus, hits(["bonus", "ad-free", "ad free", "uncensored", "friday night hang", "premium", "early access"])),
            ]
            let best = scores.max { $0.1 < $1.1 }!
            return best.1 > 0 ? best.0 : nil
        case .crossPromo:
            return hits(["network", "siriusxm", "sirius xm", "the app", "spotify", "youtube", "apple podcasts"]) > 0
                && hits(["podcast called", "new show", "check out the show", "my show"]) == 0 ? .network : .otherShow
        }
    }
}

/// Pass 79: what a cut the listener marked "Not an ad" actually was.
///
/// A right call has fifteen ways to say what it was (`CutChoice`); a wrong
/// one had none, so every detector learned the same thing from "the hosts
/// talked about a movie they saw" as from "the cut ran a minute into the
/// show". These are what the listener heard instead, in their words, and
/// each one teaches the detectors something different:
///
/// - talk about a brand, a film or show, or a tour is a passage that fired on
///   a word (`PromoCues.triggers`) and sold nothing: those words stop counting
///   on their own for this show (`FalseAlarmGuard`), and the Reader learns
///   the passage as a hard example of the show;
/// - a bit or a regular segment repeats: the passage itself is remembered;
/// - "mostly the show" means part of it WAS an ad: the passage is not kept as
///   an example of the show (that would teach the ad's own words are the
///   show), only its show part teaches the Reader, at a lower weight.
enum NotAdReason: String, Codable, CaseIterable, Identifiable, Sendable {
    case conversation
    case brandTalk
    case mediaTalk
    case eventTalk
    case comedyBit
    case regularSegment
    case announcement
    case mostlyShow

    var id: String { rawValue }

    /// The menu's words.
    var title: String {
        switch self {
        case .conversation:   return "Just the show"
        case .brandTalk:      return "Talking about a brand or product"
        case .mediaTalk:      return "Talking about a movie, show or podcast"
        case .eventTalk:      return "Talking about a tour, trip or event"
        case .comedyBit:      return "A joke or a bit"
        case .regularSegment: return "A regular part of the show"
        case .announcement:   return "A cause or announcement, nothing for sale"
        case .mostlyShow:     return "Mostly the show, only part was an ad"
        }
    }

    var symbol: String {
        switch self {
        case .conversation:   return "bubble.left.and.bubble.right"
        case .brandTalk:      return "tag"
        case .mediaTalk:      return "film"
        case .eventTalk:      return "ticket"
        case .comedyBit:      return "face.smiling"
        case .regularSegment: return "repeat"
        case .announcement:   return "megaphone"
        case .mostlyShow:     return "arrow.left.and.right"
        }
    }

    /// For a model's prompt: what the passage was, in a few plain words.
    var promptNote: String {
        switch self {
        case .conversation:   return "the hosts talking"
        case .brandTalk:      return "talk about a brand, not selling it"
        case .mediaTalk:      return "talk about a film, show or podcast, not a trailer or plug"
        case .eventTalk:      return "talk about a tour or event, not selling tickets"
        case .comedyBit:      return "a joke or bit, not a real ad"
        case .regularSegment: return "a regular segment of the show"
        case .announcement:   return "a cause or announcement, nothing for sale"
        case .mostlyShow:     return "mostly the show; only a short part was an ad"
        }
    }

    /// A word fired and nothing was sold: the passage's promo words don't
    /// count on their own for this show.
    var isMentionWithoutSelling: Bool { [.brandTalk, .mediaTalk, .eventTalk, .announcement].contains(self) }

    /// The whole passage is the show (everything but "mostly the show").
    var isWholePassage: Bool { self != .mostlyShow }

    /// How much one rejection with this reason counts against the promo words
    /// in it (`FalseAlarmGuard`). A rejection without a reason (from before
    /// Pass 79, or a quick reject in the player) counts half.
    static func cueWeight(_ reason: NotAdReason?) -> Double {
        guard let reason else { return 0.5 }
        if reason.isMentionWithoutSelling { return 1 }
        return reason == .mostlyShow ? 0 : 0.75
    }

    /// How much the Reader's on-device learning weighs the rejected passage's
    /// sentences, relative to an unexplained "Not an ad" (`OnDeviceReaderLearner`).
    static func learnerScale(_ reason: NotAdReason?) -> Float {
        switch reason {
        case nil, .conversation?:                            return 1
        case .comedyBit?, .regularSegment?:                  return 1.25
        case .brandTalk?, .mediaTalk?, .eventTalk?, .announcement?: return 1.5
        case .mostlyShow?:                                   return 0.4
        }
    }
}

/// Pass 79: the words that make a detector look twice, and the words only a
/// pitch has. A passage can say "sponsor", "tour" or "movie" in conversation;
/// it rarely gives a web address or a code without selling something.
enum PromoCues {
    /// Words that point at a promotion but say nothing on their own. Matched
    /// as whole words (a phrase as a phrase).
    static let soft: [String] = [
        "sponsor", "sponsors", "sponsorship", "advertiser", "advertisers", "tour", "touring", "tickets", "ticket",
        "patreon", "merch", "trailer", "movie", "film", "theaters", "theatres", "netflix", "hbo", "hulu",
        "podcast", "subscribe", "download", "app", "deal", "discount", "offer", "brand", "product", "products",
        "shop", "store", "special", "album", "book", "membership", "bonus", "premiere", "streaming", "giveaway",
        "free", "promo", "code", "link", "website", "support",
    ]

    /// Wording only a pitch has. Any of these near a passage means it may be
    /// selling, whatever the listener said about other passages.
    static let selling: [String] = [
        "dot com", "dot co", ".com", ".co/", ".net", ".org", ".io", ".fm", ".tv", "promo code", "use code",
        "use the code", "code at checkout", "brought to you by", "sponsored by", "supported by", "presented by",
        "percent off", "% off", "free trial", "sign up at", "go to ", "slash ", "visit ", "link in the",
        "tickets at", "on sale now", "limited time", "first month", "terms apply", "available now on",
        "available wherever", "download it", "download the app", "check them out at", "head to ",
    ]

    private static func words(_ text: String) -> [Substring] {
        text.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "'") }
    }

    /// The soft cues in `text`, each once, in the lexicon's order.
    static func triggers(in text: String) -> [String] {
        let present = Set(words(text))
        return soft.filter { present.contains(Substring($0)) }
    }

    /// Whether `text` has wording only a pitch has.
    static func isSelling(_ text: String) -> Bool {
        let lower = text.lowercased()
        return selling.contains { lower.contains($0) }
    }
}

/// Pass 79: what "Not an ad" teaches beyond the passage itself.
///
/// `FeedbackMemory` stops a cut that reads like one the listener rejected —
/// the same words, next week. It can't stop the next *different* conversation
/// about a movie being cut for saying "trailer": the keyword false alarm,
/// which is most of what cuts real show content. This keeps, per show, the
/// promo words (`PromoCues.soft`) of every passage the listener rejected,
/// weighted by why (`NotAdReason.cueWeight`), and every detector reads it
/// the same way:
///
/// - a sentence whose only promo words are rejected ones, with no selling
///   wording within three sentences, has its promo probabilities damped
///   (bounded: never below 40 %) — the Reader;
/// - a cut of at most 150 s with no selling wording whose promo words are all
///   rejected ones (weight ≥ 1: one explained rejection, or two quick ones)
///   is not made — every detector, after its own reading;
/// - the words are named in the model prompts as not enough on their own.
///
/// A passage that sells (a web address, a code, "brought to you by") is
/// never touched: the listener said those words weren't selling *there*.
struct FalseAlarmGuard: Sendable, Equatable {
    /// Promo word → how much rejection stands behind it.
    let cues: [String: Double]

    static let vetoWeight = 1.0
    static let vetoMaxSeconds = 150.0
    static let floor = 0.4

    init(cues: [String: Double]) { self.cues = cues }

    /// From the show's corrections and, at half weight, every show's.
    init(corrections: [DetectionCorrection], global: [DetectionCorrection] = []) {
        var cues: [String: Double] = [:]
        var seen = Set<String>()
        func add(_ list: [DetectionCorrection], scale: Double) {
            // Each passage once: a rejection is filed with the show and with
            // every show, and callers may pass both lists joined.
            for c in list where c.kind == nil && c.boundary == nil && seen.insert(c.excerpt).inserted {
                let weight = NotAdReason.cueWeight(c.notAdReason) * scale
                guard weight > 0 else { continue }
                for word in c.triggers ?? PromoCues.triggers(in: c.excerpt) { cues[word, default: 0] += weight }
            }
        }
        let own = Set(corrections.map(\.excerpt))
        add(corrections, scale: 1)
        add(global.filter { !own.contains($0.excerpt) }, scale: 0.5)
        self.cues = cues
    }

    var isEmpty: Bool { cues.isEmpty }

    /// The rejected promo words in `text` and their combined weight; nil when
    /// it has a promo word nobody rejected, or none at all.
    func rejectedOnly(_ text: String) -> (words: [String], weight: Double)? {
        let found = PromoCues.triggers(in: text)
        guard !found.isEmpty, found.allSatisfy({ cues[$0] != nil }) else { return nil }
        return (found, found.reduce(0) { $0 + (cues[$1] ?? 0) })
    }

    /// Multiplier for a sentence's promo probabilities: 1 unless its only
    /// promo words are rejected ones and nothing near it sells.
    func damping(sentence: String, nearby: String) -> Double {
        guard !isEmpty, !PromoCues.isSelling(sentence), !PromoCues.isSelling(nearby),
              let hit = rejectedOnly(sentence) else { return 1 }
        return max(Self.floor, 1 - 0.3 * hit.weight)
    }

    /// Why a cut should not be made, or nil to leave it.
    func veto(_ cutText: String, seconds: Double) -> String? {
        guard !isEmpty, seconds <= Self.vetoMaxSeconds, !PromoCues.isSelling(cutText),
              let hit = rejectedOnly(cutText), hit.words.contains(where: { (cues[$0] ?? 0) >= Self.vetoWeight })
        else { return nil }
        return hit.words.prefix(3).joined(separator: ", ")
    }

    /// One line for a model's prompt, or "" when there is nothing to say.
    var promptRule: String {
        let strong = cues.filter { $0.value >= Self.vetoWeight }.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }
            .prefix(8).map(\.key)
        guard !strong.isEmpty else { return "" }
        return "On this show these words came up in passages that were NOT ads: \(strong.joined(separator: ", ")). "
            + "They are not enough on their own: only cut a passage with them if it also sells something "
            + "(a web address, a code, \"brought to you by\")."
    }

    /// Applies `damping` to the Reader's per-sentence probabilities (label 0 is
    /// the show; intro and outro, 4 and 5, are left alone).
    func damp(_ probabilities: [[Double]], texts: [String]) -> [[Double]] {
        guard !isEmpty, probabilities.count == texts.count else { return probabilities }
        return probabilities.indices.map { i in
            let p = probabilities[i]
            guard p.count >= 4 else { return p }
            let nearby = texts[max(0, i - 3)...min(texts.count - 1, i + 3)].joined(separator: " ")
            let factor = damping(sentence: texts[i], nearby: nearby)
            guard factor < 1 else { return p }
            var out = p
            for k in 1...3 { out[k] *= factor }
            let total = max(1e-9, out.reduce(0, +))
            return out.map { $0 / total }
        }
    }
}

/// One piece of listener feedback about one passage.
///
/// `kind` nil means "this was not a promotion at all" — the thumbs-down case.
/// A kind means "you were right, and this is what it was" — the thumbs-up
/// case, which is worth keeping because a confirmed example of this show's own
/// Patreon plug is the best possible description of this show's Patreon plug.
struct DetectionCorrection: Codable, Hashable, Sendable {
    var excerpt: String
    var kind: String?
    var addedAt: Date
    /// Set for an edge lesson from a dragged handle: "outsideStart",
    /// "insideStart", "outsideEnd" or "insideEnd". The excerpt is then the
    /// few words at that edge, not a whole passage, and it is never used as
    /// an example of what a promotion is.
    var boundary: String?
    /// Pass 79: for a "Not an ad", why (`NotAdReason` raw value; a value this
    /// build doesn't know is kept and read as no reason). Nil before Pass 79.
    var reason: String?
    /// Pass 79: the promo words the rejected passage held (`PromoCues.triggers`),
    /// so the lab and Diagnostics see what fired. Nil before Pass 79.
    var triggers: [String]?

    var notAdReason: NotAdReason? { reason.flatMap(NotAdReason.init(rawValue:)) }

    private enum CodingKeys: String, CodingKey { case excerpt, kind, addedAt, boundary, reason, triggers }

    /// Every field after `excerpt` read if present, so corrections saved by any
    /// earlier build (and the lab's fixtures) decode unchanged.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        excerpt = try c.decode(String.self, forKey: .excerpt)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? .distantPast
        boundary = try c.decodeIfPresent(String.self, forKey: .boundary)
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        triggers = try c.decodeIfPresent([String].self, forKey: .triggers)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(excerpt, forKey: .excerpt)
        try c.encodeIfPresent(kind, forKey: .kind)
        try c.encode(addedAt, forKey: .addedAt)
        try c.encodeIfPresent(boundary, forKey: .boundary)
        try c.encodeIfPresent(reason, forKey: .reason)
        try c.encodeIfPresent(triggers, forKey: .triggers)
    }

    /// Trimmed in one place rather than at every call site. Long enough to be
    /// recognisable, short enough that two dozen of them are still a small part
    /// of a prompt — and, because withdrawing a correction has to find the one
    /// that was stored, the same function has to produce the key both times.
    static func normalise(_ raw: String) -> String {
        let flat = raw
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // 400, not 160. The excerpt is also what the feedback memory embeds,
        // and the first thirty words of a sponsor read are often just the
        // host's lead-in.
        return String(flat.prefix(400))
    }

    init(excerpt: String, kind: SegmentKind?, addedAt: Date = .now, boundary: String? = nil,
         reason: NotAdReason? = nil) {
        self.excerpt = Self.normalise(excerpt)
        self.kind = kind?.rawValue
        self.addedAt = addedAt
        self.boundary = boundary
        // Only a rejection has a reason, and only a whole passage has triggers.
        if kind == nil, boundary == nil {
            self.reason = reason?.rawValue
            self.triggers = PromoCues.triggers(in: self.excerpt)
        }
    }

    var segmentKind: SegmentKind? { kind.flatMap(SegmentKind.init(rawValue:)) }
}

/// Corrections from every show, most recent last.
///
/// A show's own corrections go into its instructions. This copy is what lets a
/// thumbs-down on one show — "raising awareness is not a promotion" — stop
/// the same mistake on the next show, through the feedback memory.
enum GlobalCorrections {
    private static let key = "globalDetectionCorrections"

    static var all: [DetectionCorrection] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([DetectionCorrection].self, from: data)
        else { return [] }
        return decoded
    }

    static func record(_ correction: DetectionCorrection) {
        var list = all.filter { $0.excerpt != correction.excerpt }
        list.append(correction)
        if list.count > 60 { list.removeFirst(list.count - 60) }
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
    }

    static func forget(excerpt: String) {
        let key = DetectionCorrection.normalise(excerpt)
        let list = all.filter { $0.excerpt != key }
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: Self.key)
    }
}


/// Pass 31: one entry in the cut's type menu — the switch it belongs to
/// and, where there is one, what exactly it is. Reconciles the five
/// switches with the finer kinds the spec lists (paid/produced/host ads;
/// self, guest, tour, Patreon, merch and network plugs; trailers;
/// intros, outros and credits) without adding switches.
struct CutChoice: Identifiable, Hashable, Sendable {
    var kind: SegmentKind
    var detail: CutDetail?
    /// "host" or "produced" for an ad; nil leaves it as it was.
    var delivery: String?
    var title: String

    var id: String { kind.rawValue + "/" + (detail?.rawValue ?? "") + "/" + (delivery ?? "") }

    static func choices(for kind: SegmentKind) -> [CutChoice] {
        switch kind {
        case .ad:
            return [CutChoice(kind: .ad, detail: nil, delivery: "host", title: "Sponsor ad, read by a host"),
                    CutChoice(kind: .ad, detail: .comedy, delivery: "host", title: "Sponsor ad, a host's comedy bit"),
                    CutChoice(kind: .ad, detail: nil, delivery: "produced", title: "Sponsor ad, produced spot"),
                    CutChoice(kind: .ad, detail: .trailer, delivery: "produced", title: "Movie or TV trailer")]
        case .selfPromo:
            return [CutChoice(kind: .selfPromo, detail: .tour, title: "Their tour dates or tickets"),
                    CutChoice(kind: .selfPromo, detail: .patreon, title: "Their Patreon or membership"),
                    CutChoice(kind: .selfPromo, detail: .bonus, title: "Their bonus or ad-free feed"),
                    CutChoice(kind: .selfPromo, detail: .merch, title: "Their merch"),
                    CutChoice(kind: .selfPromo, detail: .guest, title: "The guest's plug"),
                    CutChoice(kind: .selfPromo, detail: nil, title: "Another plug of theirs (socials, rate and review)")]
        case .crossPromo:
            return [CutChoice(kind: .crossPromo, detail: .otherShow, title: "A different podcast's trailer or plug"),
                    CutChoice(kind: .crossPromo, detail: .network, title: "The network or app")]
        case .intro:
            return [CutChoice(kind: .intro, detail: nil, title: "Intro (theme or opening)")]
        case .outro:
            return [CutChoice(kind: .outro, detail: nil, title: "Outro (sign-off or theme)"),
                    CutChoice(kind: .outro, detail: .credits, title: "Credits")]
        }
    }

    init(kind: SegmentKind, detail: CutDetail?, delivery: String? = nil, title: String) {
        self.kind = kind; self.detail = detail; self.delivery = delivery; self.title = title
    }

    func matches(kind: SegmentKind, detailRaw: String, deliveryRaw: String) -> Bool {
        guard kind == self.kind, (detail?.rawValue ?? "") == detailRaw else { return false }
        if let delivery, kind == .ad, detail == nil { return delivery == deliveryRaw }
        return true
    }

    /// The menu's title for a cut as it stands.
    static func title(kind: SegmentKind, detailRaw: String, deliveryRaw: String) -> String {
        if let match = choices(for: kind).first(where: { $0.matches(kind: kind, detailRaw: detailRaw, deliveryRaw: deliveryRaw) }) {
            return match.title
        }
        return kind.label
    }
}
