import Foundation

// MARK: - Where a host swaps ads (Pass 98)
//
// Many hosts have no copy without ads: ask twice and both answers carry some. But they rarely carry the same ones. The
// programme's frames are identical in every answer, so whatever the download holds between two stretches of shared
// frames, and another answer lacks or replaces, was put there for that one download. Measured 29 Dec 2026 on full copies
// (`build/p98/refill.py`): on 8 shows without a clean copy, 85 to 100% of the frames matched in order and what
// differed was whole ad breaks.

extension AdFreeCopy {

    /// A stretch of the download that another answer from the same host lacks, or fills with something else.
    struct Slot: Equatable, Sendable {
        var span: InsertedSpan
        /// How long the other answer's own fill is, in seconds.
        var there: Double
        /// At the very beginning or end, where only one side touches the programme.
        var atAnEnd = false

        /// Between two parts of the programme, or filled differently: added for one download. An end that the other answer
        /// merely lacks may be the programme's own.
        var isCertain: Bool { !atAnEnd || there > 3 }
    }

    /// The names other answers are asked for with. Neither is a podcast app.
    static let otherClients = ["", "FileCheck/1.0"]

    /// What other answers of the same address say was added to this download. `certain` can be cut; `open` are ends that only
    /// one side shows.
    static func otherFills(local: Frames, localBytes: Int, index: FrameIndex, enclosure: URL, clients: [String] = otherClients,
                           session: URLSession, outcome: inout Outcome) async throws -> (certain: [InsertedSpan], open: [InsertedSpan]) {
        guard isWhole(local, bytes: localBytes) else { throw ProbeError.notMP3 }
        var all: [Slot] = [], failure: Error?, answered = false
        for client in clients {
            let source = RangeSource(url: enclosure, client: client, session: session)
            do {
                all += try await SlotSearch.slots(local: local, localBytes: localBytes, index: index, source: source)
                answered = true
            } catch {
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
                failure = error
            }
            outcome.requests += source.requests
            outcome.bytes += source.fetched
        }
        if !answered, let failure { throw failure }
        let certain = joined(all.filter(\.isCertain).map(\.span))
        let open = joined(all.filter { !$0.isCertain }.map(\.span)).filter { end in
            !certain.contains { min($0.end, end.end) - max($0.start, end.start) > 0.9 * (end.end - end.start) }
        }
        return (certain, open)
    }

    /// In order, with stretches that touch or overlap made one.
    static func joined(_ spans: [InsertedSpan]) -> [InsertedSpan] {
        var out: [InsertedSpan] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let last = out.last, span.start <= last.end + 0.1 { out[out.count - 1].end = max(last.end, span.end) } else { out.append(span) }
        }
        return out
    }
}

/// One comparison of the download with another answer, by small pieces.
private struct SlotSearch: Sendable {
    typealias Frames = AdFreeCopy.Frames
    let local: Frames
    let index: AdFreeCopy.FrameIndex
    let source: AdFreeCopy.RangeSource
    var size = 0
    var audio = 0
    var window = 4096

    /// One frame of the other answer that is also frame `frame` of the download.
    struct Hit: Sendable {
        var frame: Int
        var byte: Int
        var delta: Int
    }
    enum Look: Sendable { case shared([Hit]), quiet, absent }
    struct Sample: Sendable { var byte: Int; var look: Look }
    /// Where shared frames stop: the first frame that is no longer shared (or, looking back, the first that is).
    struct Edge: Sendable { var frame: Int; var byte: Int }

    static func slots(local: Frames, localBytes: Int, index: AdFreeCopy.FrameIndex,
                      source: AdFreeCopy.RangeSource) async throws -> [AdFreeCopy.Slot] {
        var search = SlotSearch(local: local, index: index, source: source)
        let (head, size) = try await source.get(0, 9)
        search.size = size
        search.audio = try AdFreeCopy.audioStart(head)
        // Seven or eight frames: enough for a run of three wherever the piece begins.
        search.window = min(10_240, max(2_048, (localBytes - local.offsets[0]) / local.count * 8))
        guard size - search.audio > search.window * 40 else { throw AdFreeCopy.ProbeError.insufficientMatch }
        let (first, _) = try await source.get(search.audio, search.audio + search.window - 1)
        let opening = first.withUnsafeBytes { AdFreeCopy.frames(in: $0, skipID3: false) }
        if opening.leadingMetadataFrames == 1, let length = opening.lengths.first { search.audio += length }
        return try await search.run(localBytes: localBytes)
    }

    private func run(localBytes: Int) async throws -> [AdFreeCopy.Slot] {
        let lead = local.leadingMetadataFrames, seconds = local.frameSeconds
        let baseline = local.offsets[lead] - audio, last = size - window
        let count = min(240, max(40, Int(Double(local.count) * seconds / 20)))
        let bytes = (0...count).map { audio + (last - audio) * $0 / count }
        // The same answer again (a host that adds nothing, or had nothing else to add): a dozen pieces settle it.
        let stride = max(1, count / 12)
        let coarse = bytes.enumerated().filter { $0.offset % stride == 0 || $0.offset == count }.map(\.element)
        var samples = try await look(at: coarse)
        if size == localBytes, samples.allSatisfy({ if case .shared(let hits) = $0.look { hits.first?.delta == baseline } else { false } }) {
            return []
        }
        samples += try await look(at: bytes.filter { !coarse.contains($0) })
        samples.sort { $0.byte < $1.byte }

        // The longest line of matches that runs forward in both files is the programme.
        let kept = inOrder(samples)
        let known = samples.filter { if case .quiet = $0.look { false } else { true } }.count
        guard kept.count >= 20, Double(kept.count) >= 0.6 * Double(known) else { throw AdFreeCopy.ProbeError.insufficientMatch }
        /// Samples between two kept ones that hold something the download doesn't.
        func missing(_ lower: Int, _ upper: Int) -> [Int] {
            guard upper - lower > 1 else { return [] }
            return ((lower + 1)..<upper).filter { if case .quiet = samples[$0].look { false } else { true } }.map { samples[$0].byte }
        }
        func length(_ from: Int, _ to: Int) -> Double { Double(max(0, to - from)) / Double(max(1, localBytes / local.count)) * seconds }

        var out: [AdFreeCopy.Slot] = []
        func add(_ from: Int, _ to: Int, there: Double, atAnEnd: Bool = false) {
            guard Double(to - from) * seconds > 1 else { return }
            out.append(.init(span: .init(start: Double(from) * seconds, end: Double(to) * seconds), there: there, atAnEnd: atAnEnd))
        }
        if let (n, hit) = kept.first, n > 0 || hit.delta != baseline {
            let edge = try await begin(of: hit, after: missing(-1, n).last ?? audio)
            if edge.frame > lead { add(0, edge.frame, there: length(audio, edge.byte), atAnEnd: true) }
        }
        for ((n, a), (m, b)) in zip(kept, kept.dropFirst()) {
            let absent = missing(n, m)
            guard a.delta != b.delta || !absent.isEmpty else { continue }
            async let ahead = end(of: a, before: absent.first ?? b.byte)
            async let back = begin(of: b, after: absent.last ?? a.byte)
            let (from, to) = try await (ahead, back)
            add(from.frame, to.frame, there: length(from.byte, to.byte))
        }
        if let (n, hit) = kept.last {
            let edge = try await end(of: hit, before: missing(n, samples.count).first ?? size)
            add(edge.frame, local.count, there: length(edge.byte, size), atAnEnd: true)
        }
        return out
    }

    // MARK: Pieces

    private func look(at bytes: [Int]) async throws -> [Sample] {
        try await withThrowingTaskGroup(of: Sample.self) { group in
            var next = bytes.makeIterator(), out: [Sample] = []
            for _ in 0..<6 { if let byte = next.next() { group.addTask { try await Sample(byte: byte, look: look(byte)) } } }
            while let sample = try await group.next() {
                out.append(sample)
                if let byte = next.next() { group.addTask { try await Sample(byte: byte, look: look(byte)) } }
            }
            return out
        }
    }

    private func look(_ byte: Int) async throws -> Look {
        let (piece, _) = try await source.get(byte, min(size, byte + window) - 1)
        let f = piece.withUnsafeBytes { AdFreeCopy.frames(in: $0, skipID3: false) }
        guard f.count >= 3 else { return .absent }
        var hits: [Hit] = [], quiet = false
        for k in 0..<(f.count - 2) {
            let key = AdFreeCopy.FrameIndex.key(f, k)
            if let i = index.runs[key], (0..<3).allSatisfy({ same(i + $0, f, k + $0) }) {
                hits.append(Hit(frame: i, byte: byte + f.offsets[k], delta: local.offsets[i] - byte - f.offsets[k]))
            } else if index.repeated.contains(key) { quiet = true }
        }
        return !hits.isEmpty ? .shared(hits) : quiet ? .quiet : .absent
    }

    private func same(_ i: Int, _ f: Frames, _ k: Int) -> Bool {
        local.hashes.indices.contains(i) && local.hashes[i] == f.hashes[k] && local.lengths[i] == f.lengths[k]
    }

    private func inOrder(_ samples: [Sample]) -> [(Int, Hit)] {
        let hits = samples.enumerated().compactMap { n, sample -> (Int, Hit)? in
            if case .shared(let found) = sample.look, let hit = found.first { (n, hit) } else { nil }
        }
        var tails: [Int] = [], before = [Int](repeating: -1, count: hits.count)
        for n in hits.indices {
            let k = tails.firstIndex { hits[$0].1.frame >= hits[n].1.frame } ?? tails.count
            if k > 0 { before[n] = tails[k - 1] }
            if k == tails.count { tails.append(n) } else { tails[k] = n }
        }
        var out: [(Int, Hit)] = [], n = tails.last ?? -1
        while n >= 0 { out.append(hits[n]); n = before[n] }
        return out.reversed()
    }

    // MARK: Edges

    /// The frame after the last one shared with the download, going on from `hit`; somewhere before `limit`.
    private func end(of hit: Hit, before limit: Int) async throws -> Edge {
        var hit = hit, limit = limit
        while limit - hit.byte > window * 2 {
            let middle = (hit.byte + limit) / 2
            if case .shared(let hits) = try await look(middle), let further = hits.last(where: { $0.delta == hit.delta }), further.byte > hit.byte {
                hit = further
            } else { limit = middle }
        }
        var edge = Edge(frame: hit.frame, byte: hit.byte)
        // Frame by frame from there: silence, which `look` can't place, included.
        for _ in 0..<12 {
            guard edge.byte + 4 < size else { break }
            let (piece, _) = try await source.get(edge.byte, min(size, edge.byte + window * 4) - 1)
            let f = piece.withUnsafeBytes { AdFreeCopy.frames(in: $0, skipID3: false) }
            var k = 0
            while k < f.count, k > 0 || f.offsets[0] == 0, same(edge.frame + k, f, k) { k += 1 }
            guard k > 0 else { break }
            edge = Edge(frame: edge.frame + k, byte: edge.byte + f.offsets[k - 1] + f.lengths[k - 1])
            if k < f.count { break }
        }
        return edge
    }

    /// The first frame of the shared stretch that leads up to `hit`; somewhere after `limit`.
    private func begin(of hit: Hit, after limit: Int) async throws -> Edge {
        var hit = hit, limit = limit
        while hit.byte - limit > window * 2 {
            let middle = (hit.byte + limit) / 2
            if case .shared(let hits) = try await look(middle), let earlier = hits.first(where: { $0.delta == hit.delta }), earlier.byte < hit.byte {
                hit = earlier
            } else { limit = middle }
        }
        var edge = Edge(frame: hit.frame, byte: hit.byte)
        for _ in 0..<12 {
            guard edge.byte > audio else { break }
            let lower = max(audio, edge.byte - window * 4)
            let (piece, _) = try await source.get(lower, edge.byte - 1)
            let f = piece.withUnsafeBytes { AdFreeCopy.frames(in: $0, skipID3: false) }
            guard let last = f.offsets.last, lower + last + f.lengths[f.count - 1] == edge.byte else { break }
            var k = 0
            while k < f.count, same(edge.frame - 1 - k, f, f.count - 1 - k) { k += 1 }
            guard k > 0 else { break }
            edge = Edge(frame: edge.frame - k, byte: lower + f.offsets[f.count - k])
            // A piece that begins mid-frame can misread its first frame or two; the next piece reads them again.
            if f.count - k > 2 || lower == audio { break }
        }
        return edge
    }
}
