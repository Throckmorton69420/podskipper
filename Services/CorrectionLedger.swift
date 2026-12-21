import Foundation
import SwiftData

/// One thing he settled, with what the detector had said about it.
struct CorrectionDelta: Codable, Sendable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    /// "lock", "notAnAd", "confirm", "add".
    var action: String
    /// The stretch as he left it (for "notAnAd", the stretch he rejected).
    var start: Double
    var end: Double
    var kind: String
    /// Every kind it holds (first is the main one).
    var contains: [String]
    /// The detector's original cuts in or across it.
    var predictions: [CutGrade.Piece]
    var grade: CutGrade
    /// Who found the episode's ads at the time ("Found by Gemma 4 E4B…").
    var finder: String
    /// Cuts of the detector's that this one took in.
    var absorbed: Int
    /// Which segment it was, by the detector's original edges.
    var key: String
    /// Pass 79: for "notAnAd", what it was instead (`NotAdReason` raw value).
    var reason: String?
    /// Pass 79: for "notAnAd", the promo words in the rejected stretch.
    var triggers: [String]?

    init(id: UUID = UUID(), date: Date, action: String, start: Double, end: Double, kind: String, contains: [String],
         predictions: [CutGrade.Piece], grade: CutGrade, finder: String, absorbed: Int, key: String,
         reason: String? = nil, triggers: [String]? = nil) {
        self.id = id; self.date = date; self.action = action; self.start = start; self.end = end; self.kind = kind
        self.contains = contains; self.predictions = predictions; self.grade = grade; self.finder = finder
        self.absorbed = absorbed; self.key = key; self.reason = reason; self.triggers = triggers
    }

    private enum CodingKeys: String, CodingKey {
        case id, date, action, start, end, kind, contains, predictions, grade, finder, absorbed, key, reason, triggers
    }

    /// Pass 79: the fields a pre-Pass-79 log never had are read if present;
    /// everything it did have decodes exactly as before.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        date = try c.decode(Date.self, forKey: .date)
        action = try c.decode(String.self, forKey: .action)
        start = try c.decode(Double.self, forKey: .start)
        end = try c.decode(Double.self, forKey: .end)
        kind = try c.decode(String.self, forKey: .kind)
        contains = try c.decodeIfPresent([String].self, forKey: .contains) ?? []
        predictions = try c.decodeIfPresent([CutGrade.Piece].self, forKey: .predictions) ?? []
        grade = try c.decode(CutGrade.self, forKey: .grade)
        finder = try c.decodeIfPresent(String.self, forKey: .finder) ?? ""
        absorbed = try c.decodeIfPresent(Int.self, forKey: .absorbed) ?? 0
        key = try c.decode(String.self, forKey: .key)
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        triggers = try c.decodeIfPresent([String].self, forKey: .triggers)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(date, forKey: .date); try c.encode(action, forKey: .action)
        try c.encode(start, forKey: .start); try c.encode(end, forKey: .end); try c.encode(kind, forKey: .kind)
        try c.encode(contains, forKey: .contains); try c.encode(predictions, forKey: .predictions)
        try c.encode(grade, forKey: .grade); try c.encode(finder, forKey: .finder)
        try c.encode(absorbed, forKey: .absorbed); try c.encode(key, forKey: .key)
        try c.encodeIfPresent(reason, forKey: .reason); try c.encodeIfPresent(triggers, forKey: .triggers)
    }

    var notAdReason: NotAdReason? { reason.flatMap(NotAdReason.init(rawValue:)) }
}

/// Pass 31 (his 6 Oct message): his edits as graded feedback, and locking a
/// cut over the detector's fragments merges them.
///
/// - Lock a cut that covers other, unlocked cuts (≥ 80 % of each inside
///   it): those cuts go from What Was Skipped, and what they said (edges,
///   kind, sponsor, confidence, evidence) is kept on the locked cut.
/// - Each settled stretch is graded against the detector's original cuts
///   (`CutGrade`) and kept on the episode, so the results export shows the
///   original answer, his answer and the grade side by side.
/// - The gaps he bridged become a lesson for the show (`BreakBridge`): next
///   time, cuts that close together on this show are joined.
/// - Grades add up per finder (`FinderGrades`), so the model that does best
///   on his own corrections can be told apart from the one that does best
///   on the two test samples.
enum CorrectionLedger {
    static let perEpisodeLimit = 60
    /// Cuts this much inside a locked one are taken in by it.
    static let absorbShare = 0.8

    static func deltas(for episode: Episode) -> [CorrectionDelta] {
        guard let data = episode.correctionLogData else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([CorrectionDelta].self, from: data)) ?? []
    }

    static func pieces(_ segment: AdSegment) -> [CutGrade.Piece] {
        var out: [CutGrade.Piece] = []
        if !segment.isAdded {
            out.append(CutGrade.Piece(start: segment.originalStart, end: segment.originalEnd,
                                      kind: segment.originalKind.rawValue, detail: segment.detailRaw,
                                      sponsor: segment.sponsor, confidence: segment.confidence,
                                      delivery: segment.deliveryRaw, evidence: String(segment.evidenceText.prefix(300))))
        }
        if let data = segment.mergedFromData, let merged = try? JSONDecoder().decode([CutGrade.Piece].self, from: data) {
            out += merged
        }
        return out
    }

    /// Pass 56: a cut that took in others is no longer one funny read; a
    /// model's flag for its first part goes (his own "comedy bit" stays).
    static func dropModelComedyFlag(_ segment: AdSegment) {
        if segment.detailRaw != CutDetail.comedy.rawValue { segment.isComedyBit = false }
    }

    static func key(_ segment: AdSegment) -> String {
        String(format: "%.2f-%.2f", segment.originalStart, segment.originalEnd)
    }

    static func kinds(_ segment: AdSegment) -> [String] {
        var all = [segment.kind.rawValue]
        for k in segment.containsRaw.split(separator: ",").map(String.init) where !all.contains(k) { all.append(k) }
        return all
    }

    /// He locked `segment`. Takes in the unlocked cuts it covers, grades it,
    /// files the bridged gaps for the show. Returns how many it took in.
    @discardableResult
    static func locked(_ segment: AdSegment, in episode: Episode, context: ModelContext) -> Int {
        let others = episode.adSegments.filter {
            $0 !== segment && !$0.isLocked && overlapShare($0, segment.start, segment.end) >= absorbShare
        }
        var merged: [CutGrade.Piece] = []   // the absorbed cuts' own predictions
        var containsKinds = kinds(segment)
        for other in others {
            merged += pieces(other)
            for k in [other.originalKind.rawValue, other.kind.rawValue] where !containsKinds.contains(k) {
                containsKinds.append(k)
            }
            if segment.sponsor.isEmpty, !other.sponsor.isEmpty { segment.sponsor = other.sponsor }
        }
        if !merged.isEmpty {
            var existing: [CutGrade.Piece] = []
            if let data = segment.mergedFromData { existing = (try? JSONDecoder().decode([CutGrade.Piece].self, from: data)) ?? [] }
            segment.mergedFromData = KeptData.encode(existing + merged, else: segment.mergedFromData, what: "What a joined cut was made from")
            for other in others { context.delete(other) }
            dropModelComedyFlag(segment)
        }
        segment.containsRaw = containsKinds.dropFirst().joined(separator: ",")
        let predictions = pieces(segment)
        fileBridges(segment, predictions: predictions, episode: episode)
        record(CorrectionDelta(date: .now, action: segment.isAdded && predictions.isEmpty ? "add" : "lock",
                               start: segment.start, end: segment.end, kind: segment.kind.rawValue,
                               contains: containsKinds, predictions: predictions,
                               grade: CutGrade.grade(start: segment.start, end: segment.end, kinds: containsKinds,
                                                     predictions: predictions),
                               finder: episode.finderNote, absorbed: others.count, key: key(segment)),
               on: episode)
        return others.count
    }

    // MARK: Pass 32 — an edge dragged into the next cut

    /// What an edge drag does to the cuts it runs into (his 7 Oct report:
    /// dragging the end of one cut part way into the next left the two
    /// overlapping, and only a near-total overlap took the second in).
    ///
    /// - A cut it covers, or would leave shorter than `minimum`, is taken in
    ///   (its predictions kept on this one, as on a lock).
    /// - A cut it runs part way into is trimmed to meet it, keeping its own
    ///   kind, sponsor and original edges — the two simply abut.
    /// - A locked cut is a wall: the edge stops at it.
    /// - A cut that holds this whole one inside it is left as it is.
    enum NeighborAction: Equatable {
        case absorb(Int)
        case trimStart(Int, to: Double)
        case trimEnd(Int, to: Double)
    }

    struct OverlapPlan: Equatable {
        var edited: ClosedRange<Double>
        var actions: [NeighborAction]
    }

    static func overlapPlan(edited proposed: ClosedRange<Double>, neighbors: [ClosedRange<Double>], locked: [Bool],
                            minimum: Double = 2) -> OverlapPlan {
        var lower = proposed.lowerBound, upper = proposed.upperBound
        let mid = (proposed.lowerBound + proposed.upperBound) / 2
        for (i, n) in neighbors.enumerated() where locked.indices.contains(i) && locked[i] {
            guard n.upperBound > lower, n.lowerBound < upper else { continue }
            if (n.lowerBound + n.upperBound) / 2 < mid { lower = max(lower, n.upperBound) } else { upper = min(upper, n.lowerBound) }
        }
        if upper - lower < 0.5 { upper = lower + 0.5 }
        var actions: [NeighborAction] = []
        for (i, n) in neighbors.enumerated() where !(locked.indices.contains(i) && locked[i]) {
            guard n.upperBound > lower, n.lowerBound < upper else { continue }
            let startsInside = n.lowerBound >= lower, endsInside = n.upperBound <= upper
            if startsInside && endsInside {
                actions.append(.absorb(i))
            } else if startsInside {
                actions.append(n.upperBound - upper < minimum ? .absorb(i) : .trimStart(i, to: upper))
            } else if endsInside {
                actions.append(lower - n.lowerBound < minimum ? .absorb(i) : .trimEnd(i, to: lower))
            }
        }
        return OverlapPlan(edited: lower...upper, actions: actions)
    }

    /// Applies `overlapPlan` after an edge drag on `segment`; returns a
    /// short note of what happened to its neighbours ("" for nothing).
    @discardableResult
    static func settleOverlaps(_ segment: AdSegment, in episode: Episode, context: ModelContext) -> String {
        let neighbors = episode.adSegments.filter { $0 !== segment && $0.userVerdict != .notAnAd }
        let plan = overlapPlan(edited: segment.start...segment.end,
                               neighbors: neighbors.map { $0.start...$0.end },
                               locked: neighbors.map(\.isLocked))
        segment.start = plan.edited.lowerBound
        segment.end = plan.edited.upperBound
        var trimmed = 0, absorbed: [AdSegment] = []
        for action in plan.actions {
            switch action {
            case .trimStart(let i, let to):
                let n = neighbors[i], old = n.start...n.end
                n.start = to
                episode.recordEdit(n, from: old)
                edited(n, in: episode)
                trimmed += 1
            case .trimEnd(let i, let to):
                let n = neighbors[i], old = n.start...n.end
                n.end = to
                episode.recordEdit(n, from: old)
                edited(n, in: episode)
                trimmed += 1
            case .absorb(let i):
                absorbed.append(neighbors[i])
            }
        }
        if !absorbed.isEmpty {
            var merged: [CutGrade.Piece] = []
            var containsKinds = kinds(segment)
            for other in absorbed {
                merged += pieces(other)
                for k in [other.originalKind.rawValue, other.kind.rawValue] where !containsKinds.contains(k) { containsKinds.append(k) }
                if segment.sponsor.isEmpty, !other.sponsor.isEmpty { segment.sponsor = other.sponsor }
                forget(key: key(other), on: episode)
                context.delete(other)
            }
            var existing: [CutGrade.Piece] = []
            if let data = segment.mergedFromData { existing = (try? JSONDecoder().decode([CutGrade.Piece].self, from: data)) ?? [] }
            segment.mergedFromData = KeptData.encode(existing + merged, else: segment.mergedFromData, what: "What a joined cut was made from")
            segment.containsRaw = containsKinds.dropFirst().joined(separator: ",")
            dropModelComedyFlag(segment)
        }
        var notes: [String] = []
        if trimmed > 0 { notes.append("trimmed \(trimmed) cut\(trimmed == 1 ? "" : "s") next to it to meet it") }
        if !absorbed.isEmpty { notes.append("took in \(absorbed.count) cut\(absorbed.count == 1 ? "" : "s") it now covers") }
        return notes.joined(separator: " · ")
    }

    /// He moved an edge or changed the type without locking: graded as it
    /// stands now (the next change or the lock replaces it).
    static func edited(_ segment: AdSegment, in episode: Episode) {
        let predictions = pieces(segment)
        let kinds = kinds(segment)
        record(CorrectionDelta(date: .now, action: segment.isAdded ? "add" : "edit",
                               start: segment.start, end: segment.end, kind: segment.kind.rawValue,
                               contains: kinds, predictions: predictions,
                               grade: CutGrade.grade(start: segment.start, end: segment.end, kinds: kinds,
                                                     predictions: predictions),
                               finder: episode.finderNote, absorbed: 0, key: key(segment)),
               on: episode)
    }

    /// A thumbs up or down on a cut as the detector left it.
    static func verdict(_ verdict: UserVerdict, on segment: AdSegment, in episode: Episode) {
        guard !segment.isAdded else { return }
        let predictions = pieces(segment)
        switch verdict {
        case .notAnAd:
            // Everything it said here was wrong.
            let words = episode.words(in: segment.originalStart...segment.originalEnd)
            record(CorrectionDelta(date: .now, action: "notAnAd", start: segment.originalStart, end: segment.originalEnd,
                                   kind: "show", contains: [], predictions: predictions,
                                   grade: CutGrade(recall: 0, precision: 0, labelAgreement: 0,
                                                   fragments: predictions.count, score: 0),
                                   finder: episode.finderNote, absorbed: 0, key: key(segment),
                                   reason: segment.notAdReason?.rawValue,
                                   triggers: words.isEmpty ? nil : PromoCues.triggers(in: words)), on: episode)
        case .confirmed:
            let kinds = kinds(segment)
            record(CorrectionDelta(date: .now, action: "confirm", start: segment.start, end: segment.end,
                                   kind: segment.kind.rawValue, contains: kinds, predictions: predictions,
                                   grade: CutGrade.grade(start: segment.start, end: segment.end, kinds: kinds,
                                                         predictions: predictions),
                                   finder: episode.finderNote, absorbed: 0, key: key(segment)), on: episode)
        case .unreviewed:
            forget(key: key(segment), on: episode)
        }
    }

    /// The episode's grade: each settled stretch's score, weighted by its
    /// length. Nil until he has settled something.
    static func episodeGrade(_ episode: Episode) -> (score: Int, letter: String, count: Int)? {
        let all = deltas(for: episode)
        guard !all.isEmpty else { return nil }
        var weight = 0.0, sum = 0.0
        for d in all {
            let w = max(5, d.end - d.start)
            weight += w; sum += w * Double(d.grade.score)
        }
        let score = Int((sum / max(1, weight)).rounded())
        return (score, CutGrade.letter(score), all.count)
    }

    // MARK: Private

    private static func record(_ delta: CorrectionDelta, on episode: Episode) {
        var all = deltas(for: episode).filter { $0.key != delta.key }
        all.append(delta)
        if all.count > perEpisodeLimit { all.removeFirst(all.count - perEpisodeLimit) }
        episode.correctionLogData = KeptData.encode(all, else: episode.correctionLogData, what: "A correction", encoder: .iso)
        FinderGrades.note(episode: episode)
        teachReader(episode, all)
    }

    private static func forget(key: String, on episode: Episode) {
        let all = deltas(for: episode).filter { $0.key != key }
        episode.correctionLogData = all.isEmpty ? nil : KeptData.encode(all, else: episode.correctionLogData, what: "A correction", encoder: .iso)
        FinderGrades.note(episode: episode)
        teachReader(episode, all)
    }

    /// Pass 38: what he settled teaches PodSkipper's reader on this iPhone
    /// (`OnDeviceReaderLearner`), after a pause so a run of edits is learned once.
    private static func teachReader(_ episode: Episode, _ deltas: [CorrectionDelta]) {
        guard episode.hasTranscript else { return }
        let request = OnDeviceReaderLearner.GoldRequest(
            episode: episode.guid, show: episode.podcast?.title ?? "",
            transcriptOnDisk: episode.transcriptOnDisk,
            inlineTranscript: episode.transcriptOnDisk ? nil : episode.transcriptData, deltas: deltas,
            current: OnDeviceReaderLearner.CurrentCut.of(episode))
        Task { await OnDeviceReaderLearner.shared.noteCorrections(request) }
    }

    /// The gaps between the detector's pieces inside a locked plug or ad
    /// stretch: he says they were not the show. The largest becomes a
    /// lesson for the show.
    private static func fileBridges(_ segment: AdSegment, predictions: [CutGrade.Piece], episode: Episode) {
        guard [.ad, .selfPromo, .crossPromo].contains(segment.kind), let show = episode.podcast else { return }
        let inside = predictions.filter { $0.end > segment.start && $0.start < segment.end }
            .map { (max($0.start, segment.start), min($0.end, segment.end)) }
            .sorted { $0.0 < $1.0 }
        guard inside.count > 1 else { return }
        var widest: (gap: Double, from: Double, to: Double)?
        var reach = inside[0].1
        for piece in inside.dropFirst() {
            let gap = piece.0 - reach
            if gap > SkipJoin.maxGap, gap > (widest?.gap ?? 0) { widest = (gap, reach, piece.0) }
            reach = max(reach, piece.1)
        }
        guard let widest, widest.gap <= BreakBridge.learnedLimit else { return }
        let words = episode.words(in: widest.from...widest.to)
        show.recordCorrection(DetectionCorrection(excerpt: words.isEmpty ? "(no words)" : words, kind: segment.kind,
                                                  boundary: BreakBridge.lessonTag(widest.gap)))
    }

    private static func overlapShare(_ s: AdSegment, _ start: Double, _ end: Double) -> Double {
        let length = s.end - s.start
        guard length > 0 else { return 0 }
        return max(0, min(s.end, end) - max(s.start, start)) / length
    }
}

/// Pass 31: how each finder (reader, Apple Intelligence, each MLX or Core AI
/// model) has done on the episodes he corrected, kept on the phone. His
/// real episodes, not the two test samples.
enum FinderGrades {
    private static let key = "finderGrades.v1"

    /// finder → [episode guid → score]
    static var all: [String: [String: Int]] {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Int]]) ?? [:]
    }

    static func note(episode: Episode) {
        var table = all
        let finder = finderName(episode.finderNote)
        for name in table.keys { table[name]?[episode.guid] = nil }
        if let grade = CorrectionLedger.episodeGrade(episode) {
            table[finder, default: [:]][episode.guid] = grade.score
        }
        UserDefaults.standard.set(table.filter { !$0.value.isEmpty }, forKey: key)
    }

    /// "Gemma 4 E4B" from "Found by Gemma 4 E4B, reading …"; the reader
    /// and Apple Intelligence by name.
    static func finderName(_ note: String) -> String {
        if note.contains("reader") { return "PodSkipper's reader" }
        if note.contains("Apple Intelligence") { return "Apple Intelligence" }
        var name = note.replacingOccurrences(of: "Found by ", with: "")
        if let cut = name.range(of: ",") ?? name.range(of: "'s fast check") { name = String(name[..<cut.lowerBound]) }
        return name.isEmpty ? "unknown" : name
    }

    /// Average score and how many episodes, for one finder.
    static func summary(for finder: String) -> (score: Int, episodes: Int)? {
        guard let scores = all[finder], !scores.isEmpty else { return nil }
        let total = scores.values.reduce(0, +)
        return (Int((Double(total) / Double(scores.count)).rounded()), scores.count)
    }
}
