import Foundation

// MARK: - The ad-free copy (pass 17, decision 2)
//
// Many hosts stitch ads into the file at download time and also keep the
// episode as uploaded, without them. Simplecast serves its stored file when the
// stitcher's own address is asked for without the analytics prefixes and the
// query; Megaphone shows are mirrored on Spreaker as uploaded. Stitching never
// re-encodes: outside the ads the two files hold the same MP3 frames, byte for
// byte. So comparing a few small pieces of the ad-free copy with the file on
// the phone finds every inserted ad to the frame (26 ms), host reads included,
// with no language model at all.
//
// The original probe was measured from Shashank's home connection (23 Sep 2026, see
// claude/DETECTION-AUDIT.md §13): 90–125 range requests, 0.55–0.76 MB, 6–8 s,
// and every inserted break on Stavvy's World, Conan and Matt and Shane found
// within 0.05 s of a full comparison. These are historical measurements;
// the stricter current policy needs separate real-episode measurements.
//
// 29 Dec 2026 (Pass 98), 14 shows of his library: the clean copy alone gave exact cuts on 6, 0.4 to 0.8 MB each; with
// other answers of the same address (`AdSlots.swift`) 12, 1.3 to 2.6 MB. Against whole files, 206 minutes of added
// audio in 51 pairs: 97.7% found, nothing beyond it (`build/p98/slotcheck.py`; most of the rest is the same ad in both).
//
// Only the comparison is new here. What the ads are is not decided by it:
// the cuts it finds are handed to the detector, which leaves them alone and
// reads only the rest of the episode.

/// One stretch of the downloaded file that the ad-free copy doesn't have.
struct InsertedSpan: Codable, Hashable, Sendable {
    var start: Double
    var end: Double
}

enum AdFreeCopy {

    /// Version 2 confirms bracketed interior differences only. Legacy terminal
    /// length estimates must not be restored as certain advertisements.
    static let comparisonPolicyVersion = 2

    /// Pass 98: the reference came from the episode's own address and is as long as the feed says the episode is, so what
    /// the download has before and after it was added by the host too. Only then may a confirmed span touch an end.
    static let originalPolicyVersion = 3

    /// What a comparison found, and what it cost. Logged for Diagnostics.
    struct Outcome: Codable, Sendable {
        var date = Date()
        var show = ""
        var episode = ""
        var host = ""
        var source = ""          // "original", "simplecast", "swapped ads", "spreaker", or "" when none
        var requests = 0
        var bytes = 0
        var seconds = 0.0
        var inserted: [InsertedSpan] = []
        var note = ""            // plain English: why nothing, or what went wrong
        var policyVersion: Int? = comparisonPolicyVersion
        var terminalCandidates: [InsertedSpan]? = nil // differences, not classified advertisements
        var insertedSeconds: Double { inserted.reduce(0) { $0 + $1.end - $1.start } }
        /// Interior inserts and pre/post-roll differences together. For keeping
        /// a clean video in step only; a shorter program edit can also differ
        /// at the ends, so these are never cut from the audio.
        var alignmentSpans: [InsertedSpan] {
            (inserted + (terminalCandidates ?? [])).sorted { $0.start < $1.start }
        }
        /// Worth keeping for the video: something was found, the reference was
        /// the same length, or there is no ad-free copy to ask. A network or
        /// range failure is not kept, so the next play measures again.
        var isDefinitiveForVideo: Bool {
            !alignmentSpans.isEmpty || source.isEmpty || note.hasPrefix("the reference is not shorter")
        }
    }

    // MARK: Frames

    /// Every MPEG-1 Layer III frame of a file: where it starts, how long it
    /// is, and a hash of its audio.
    struct Frames: Sendable {
        var offsets: [Int] = []
        var lengths: [Int] = []
        var hashes: [UInt64] = []
        var frameSeconds = 1152.0 / 44100
        var leadingMetadataFrames = 0
        var consistentSampleRate = true
        var count: Int { offsets.count }
    }

    private static let bitrates = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
    private static let sampleRates = [44100, 48000, 32000]

    /// Frames from `start`, skipping an ID3 tag at the very beginning.
    static func frames(in bytes: UnsafeRawBufferPointer, skipID3: Bool = true) -> Frames {
        var out = Frames()
        let n = bytes.count
        var i = 0
        if skipID3, n > 10, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 {
            i = 10 + (Int(bytes[6]) << 21 | Int(bytes[7]) << 14 | Int(bytes[8]) << 7 | Int(bytes[9]))
        }
        out.offsets.reserveCapacity(n / 400)
        out.lengths.reserveCapacity(n / 400)
        out.hashes.reserveCapacity(n / 400)
        while i + 4 <= n {
            if out.count & 1023 == 0, Task.isCancelled { return Frames() }
            let h1 = bytes[i + 1], h2 = bytes[i + 2]
            let bitrate = Int(h2 >> 4) & 15, rate = Int(h2 >> 2) & 3
            if bytes[i] == 0xFF, h1 & 0xE0 == 0xE0, (h1 >> 3) & 3 == 3, (h1 >> 1) & 3 == 1,
               bitrate > 0, bitrate < 15, rate < 3 {
                let sampleRate = sampleRates[rate]
                let length = 144 * bitrates[bitrate] * 1000 / sampleRate + Int((h2 >> 1) & 1)
                guard length > 4, i + length <= n else { break }
                if out.count == 0 {
                    let sideInfo = (bytes[i + 3] >> 6 == 3 ? 17 : 32) + (h1 & 1 == 0 ? 2 : 0)
                    let marker = i + 4 + sideInfo
                    let xing = marker + 4 <= i + length
                        && (Array(bytes[marker..<(marker + 4)]) == [0x58, 0x69, 0x6E, 0x67]
                            || Array(bytes[marker..<(marker + 4)]) == [0x49, 0x6E, 0x66, 0x6F])
                    let vbri = length > 40 && Array(bytes[(i + 36)..<(i + 40)]) == [0x56, 0x42, 0x52, 0x49]
                    if xing || vbri { out.leadingMetadataFrames = 1 }
                }
                // FNV-1a over the frame's audio (not its header).
                var hash: UInt64 = 0xcbf29ce484222325
                for k in (i + 4)..<(i + length) {
                    hash = (hash ^ UInt64(bytes[k])) &* 0x100000001b3
                }
                if !out.offsets.isEmpty, out.frameSeconds != 1152.0 / Double(sampleRate) { out.consistentSampleRate = false }
                out.offsets.append(i)
                out.lengths.append(length)
                out.hashes.append(hash)
                out.frameSeconds = 1152.0 / Double(sampleRate)
                i += length
            } else {
                i += 1
            }
        }
        return out
    }

    // MARK: Where the ad-free copy is

    /// Simplecast: the stitcher's own path, analytics prefixes and query
    /// removed. Following the full enclosure asks the ad server for a stitch.
    static func simplecastReference(enclosure: String) -> URL? {
        guard let range = enclosure.range(of: #"stitcher\.simplecastaudio\.com/[^?]+"#, options: .regularExpression)
        else { return nil }
        return URL(string: "https://" + enclosure[range])
    }

    /// One place to compare with.
    struct Reference: Sendable {
        var source: String
        var url: URL
        /// Asked for without a client name. Hosts add ads only for podcast apps they know: 29 Dec, 13 shows of his library
        /// whose downloads carry added ads, Simplecast, NPR, Omny and Art19 answered with the file as uploaded (`build/p98/twocopy.py`).
        var anonymous = false
        /// The host's own file for this episode, never another edit of it.
        var sameEpisodeFile = false
    }

    static func plainTitle(_ s: String) -> String {
        s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }

    /// Megaphone and Simplecast shows that also publish on Spreaker: the
    /// mirror's copy of the same episode (found by title). The mirror's feed
    /// address is looked up once per show through Apple's podcast search and
    /// remembered.
    static func spreakerReference(showTitle: String, episodeTitle: String, session: URLSession) async -> URL? {
        // "2": pass 18 widened the name match, so earlier "no mirror"
        // answers are asked again once.
        guard !Task.isCancelled else { return nil }
        let key = "spreakerMirror2." + plainTitle(showTitle)
        var feed = UserDefaults.standard.string(forKey: key)
        if feed == nil {
            var parts = URLComponents(string: "https://itunes.apple.com/search")!
            parts.queryItems = [.init(name: "media", value: "podcast"), .init(name: "term", value: showTitle),
                                .init(name: "limit", value: "10")]
            guard let url = parts.url, let (data, _) = try? await session.data(from: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]] else { return nil }
            // Same name, or one name containing the other ("Your Mom's House"
            // vs "Your Mom's House with Christina P. and Tom Segura").
            let wanted = plainTitle(showTitle)
            let found = results.first {
                let name = plainTitle($0["collectionName"] as? String ?? "")
                return ($0["feedUrl"] as? String)?.contains("spreaker.com") == true
                    && !name.isEmpty && (name == wanted || name.hasPrefix(wanted) || wanted.hasPrefix(name))
            }?["feedUrl"] as? String
            // Remembered either way ("" = this show has no mirror), so the
            // search runs once per show, not once per episode.
            UserDefaults.standard.set(found ?? "", forKey: key)
            feed = found ?? ""
        }
        guard !Task.isCancelled, let feed, !feed.isEmpty, let url = URL(string: feed),
              let (data, _) = try? await session.data(from: url) else { return nil }
        let items = Enclosures.parse(data)
        let wanted = plainTitle(episodeTitle)
        return items.first { plainTitle($0.title) == wanted }.flatMap { URL(string: $0.enclosure) }
    }

    /// The host's own copies of one episode, best first.
    static func references(enclosure: String, feedURL: String, showTitle: String, episodeTitle: String,
                           session: URLSession) async -> [Reference] {
        guard !Task.isCancelled else { return [] }
        var out: [Reference] = []
        if let url = URL(string: enclosure), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            out.append(Reference(source: "original", url: url, anonymous: true, sameEpisodeFile: true))
        }
        if let url = simplecastReference(enclosure: enclosure) {
            out.append(Reference(source: "simplecast", url: url, sameEpisodeFile: true))
        }
        return out
    }

    /// The mirror is looked up only when the host's own copies settled nothing: it costs a directory search.
    static func mirror(enclosure: String, showTitle: String, episodeTitle: String, session: URLSession) async -> Reference? {
        // Spreaker mirrors exist for shows hosted anywhere (his library: MSSP
        // on Audioboom, Bad Friends on Anchor, Theo Von on Omny — all served
        // by Megaphone). The search is remembered per show, so asking costs
        // one directory lookup per show, ever.
        guard !enclosure.contains("spreaker.com"),
              let url = await spreakerReference(showTitle: showTitle, episodeTitle: episodeTitle, session: session) else { return nil }
        return Reference(source: "spreaker", url: url)
    }

    /// Titles and enclosure addresses of a feed's items; nothing else.
    final class Enclosures: NSObject, XMLParserDelegate {
        var items: [(title: String, enclosure: String)] = []
        private var inItem = false, text = "", title = "", enclosure = ""
        static func parse(_ data: Data) -> [(title: String, enclosure: String)] {
            let d = Enclosures()
            let p = XMLParser(data: data)
            p.delegate = d
            if p.parse() || !d.items.isEmpty { return d.items }
            return loose(String(decoding: data, as: UTF8.self))
        }

        /// Some Spreaker feeds are not well-formed XML; read their items by
        /// pattern instead (the lab found this on a mirror of Your Mom's House).
        static func loose(_ text: String) -> [(title: String, enclosure: String)] {
            let item = CompiledPattern.of(#"<item>(.*?)</item>"#).dotMatchesNewlines()
            let title = CompiledPattern.of(#"<title>(?:<!\[CDATA\[)?(.*?)(?:\]\]>)?</title>"#).dotMatchesNewlines()
            let url = CompiledPattern.of(#"<enclosure[^>]*url="([^"]+)""#)
            return text.matches(of: item).compactMap { m in
                let body = String(text[m.range])
                guard let t = body.firstMatch(of: title), let e = body.firstMatch(of: url),
                      let tr = t.output[1].range, let er = e.output[1].range else { return nil }
                let decode = { (s: Substring) in
                    String(s).replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'")
                        .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
                }
                return (decode(body[tr]), decode(body[er]))
            }
        }
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "item" { inItem = true; title = ""; enclosure = "" }
            if name == "enclosure", inItem { enclosure = attributes["url"] ?? "" }
            text = ""
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "title", inItem, title.isEmpty { title = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            if name == "item" { inItem = false; if !enclosure.isEmpty { items.append((title, enclosure)) } }
        }
    }

    // MARK: The comparison, by small range requests

    enum ProbeError: Error, LocalizedError, Equatable {
        case notMP3, noSize, network
        case invalidRange, changedReference, insufficientMatch, differentEdit
        var errorDescription: String? {
            switch self {
            case .notMP3: "The comparison needs a complete MPEG-1 Layer III file."
            case .noSize: "The comparison copy did not report a valid file size."
            case .network: "The comparison copy could not be downloaded."
            case .invalidRange: "The host returned an invalid or incomplete byte range; no cuts were confirmed."
            case .changedReference: "The comparison copy changed during the check; no cuts were confirmed."
            case .insufficientMatch: "The comparison copy could not be matched throughout the episode; no cuts were confirmed."
            case .differentEdit: "The comparison copy has reordered or removed audio; no cuts were confirmed."
            }
        }
    }

    /// Validate cached evidence as well as newly computed evidence. Old
    /// results cannot establish which terminal differences were only estimates.
    static func trustedInserted(_ spans: [InsertedSpan], policyVersion: Int?, duration: Double) -> [InsertedSpan] {
        guard policyVersion == comparisonPolicyVersion || policyVersion == originalPolicyVersion,
              duration.isFinite, duration > 0 else { return [] }
        var ordered = spans.sorted { $0.start < $1.start }
        let endsConfirmed = policyVersion == originalPolicyVersion
        if endsConfirmed, let last = ordered.last, last.end > duration, last.end < duration + 1 {
            // Counted in frames, the file is a few hundredths longer than the player says.
            ordered[ordered.count - 1].end = duration
        }
        var end = 0.0
        for span in ordered {
            guard span.start.isFinite, span.end.isFinite, endsConfirmed ? span.start >= 0 : span.start > 0,
                  endsConfirmed ? span.end <= duration : span.end < duration, span.end > span.start, span.start >= end else { return [] }
            end = span.end
        }
        guard implausible(ordered, duration: duration) == nil else { return [] }
        return ordered
    }

    /// The download is one unbroken line of MP3 frames.
    static func isWhole(_ local: Frames, bytes: Int) -> Bool {
        bytes >= 0 && local.count > 1000 && local.consistentSampleRate
            && (0...1).contains(local.leadingMetadataFrames) && local.offsets.count == local.hashes.count
            && local.lengths.count == local.count && local.frameSeconds.isFinite && local.frameSeconds > 0
            && zip(local.offsets, local.lengths).allSatisfy { $0 >= 0 && $1 > 4 && $0 <= bytes - $1 }
            && zip(zip(local.offsets, local.lengths), local.offsets.dropFirst()).allSatisfy { $0.0 + $0.1 == $1 }
    }

    /// Small pieces of one file on a host. Every answer must be the piece asked for, of a file that hasn't changed since the first.
    final class RangeSource: @unchecked Sendable {
        private let session: URLSession
        /// The name sent as the client; "" sends none, nil the system's own.
        private let client: String?
        private let lock = NSLock()
        private var target: URL
        private var size: Int?
        private var entity: String?
        private var asked = 0, received = 0
        var requests: Int { lock.withLock { asked } }
        var fetched: Int { lock.withLock { received } }

        init(url: URL, client: String?, session: URLSession) {
            (target, self.client, self.session) = (url, client, session)
        }

        /// The bytes `lower` through `upper`, and the whole file's size.
        func get(_ lower: Int, _ upper: Int) async throws -> (Data, Int) {
            var request = URLRequest(url: lock.withLock { target }, timeoutInterval: 60)
            request.setValue("bytes=\(lower)-\(upper)", forHTTPHeaderField: "Range")
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            if let client { request.setValue(client, forHTTPHeaderField: "User-Agent") }
            var lastError: Error = ProbeError.network
            for attempt in 0..<3 {
                try Task.checkCancellation()
                lock.withLock { asked += 1 }
                do {
                    let (data, response) = try await session.data(for: request)
                    lock.withLock { received += data.count }
                    try Task.checkCancellation()
                    guard let http = response as? HTTPURLResponse, http.statusCode == 206,
                          http.value(forHTTPHeaderField: "Content-Encoding").map({ $0.lowercased() == "identity" }) ?? true,
                          let range = http.value(forHTTPHeaderField: "Content-Range"),
                          let match = range.firstMatch(of: try Regex(#"^bytes (\d+)-(\d+)/(\d+)$"#)),
                          let start = match.output[1].substring.flatMap({ Int($0) }),
                          let end = match.output[2].substring.flatMap({ Int($0) }),
                          let whole = match.output[3].substring.flatMap({ Int($0) }),
                          start == lower, end == upper, whole > end,
                          data.count == upper - lower + 1 else { throw ProbeError.invalidRange }
                    // Not Last-Modified: Simplecast stamps the time each of its servers put the file together (29 Dec), and
                    // audio that did change can't match in order.
                    let tag = http.value(forHTTPHeaderField: "ETag")
                    let same = lock.withLock {
                        guard size == nil || size == whole, tag == nil || entity == nil || tag == entity else { return false }
                        size = whole
                        entity = entity ?? tag
                        if let final = response.url { target = final }
                        return true
                    }
                    guard same else { throw ProbeError.changedReference }
                    return (data, whole)
                } catch {
                    if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                        throw CancellationError()
                    }
                    // Protocol errors are deterministic. Retry only a transient transport failure.
                    guard let transport = error as? URLError,
                          [.timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet].contains(transport.code),
                          attempt < 2 else { throw error }
                    lastError = error
                }
            }
            throw lastError
        }
    }

    /// Where the audio begins, from a file's first ten bytes.
    static func audioStart(_ head: Data) throws -> Int {
        let h = [UInt8](head)
        guard h.count >= 10, h[0] == 0x49, h[1] == 0x44, h[2] == 0x33 else { return 0 }
        guard h[6...9].allSatisfy({ $0 < 128 }) else { throw ProbeError.notMP3 }
        let tag = 10 + (Int(h[6]) << 21 | Int(h[7]) << 14 | Int(h[8]) << 7 | Int(h[9]))
        return h[3] == 4 && h[5] & 0x10 != 0 ? tag + 10 : tag // ID3v2.4 footer
    }

    /// Every run of three frames that the download holds once, and those it holds more than once (silence, a jingle).
    /// The three hashes and lengths are verified after lookup; a collision cannot become alignment evidence.
    struct FrameIndex: Sendable {
        var runs: [UInt64: Int] = [:]
        var repeated = Set<UInt64>()

        init(_ local: Frames) throws {
            runs.reserveCapacity(local.count)
            for i in 0..<max(0, local.count - 2) {
                if i & 1023 == 0 { try Task.checkCancellation() }
                let key = Self.key(local, i)
                if runs[key] != nil { repeated.insert(key) } else { runs[key] = i }
            }
            for key in repeated { runs[key] = nil }
        }

        static func key(_ f: Frames, _ i: Int) -> UInt64 { f.hashes[i] &* 31 &+ f.hashes[i + 1] &* 17 &+ f.hashes[i + 2] }
    }

    /// Match every sampled part in order before deriving any cuts. Increasing
    /// offsets establish an interior insertion only when clean audio brackets
    /// both ends. The beginning/end of a shorter program edit is indistinguishable
    /// from a pre/post-roll by frames alone, so terminal differences stay unclassified.
    ///
    /// The host's own file for the episode (`sameEpisodeFile`) can't be another edit. When it is also as long as the feed
    /// says (`statedDuration`), the ends are confirmed too.
    static func probe(local: Frames, localBytes: Int, reference: URL, anonymous: Bool = false, sameEpisodeFile: Bool = false,
                      statedDuration: Double = 0, session: URLSession, outcome: inout Outcome) async throws -> [InsertedSpan] {
        try Task.checkCancellation()
        outcome.policyVersion = comparisonPolicyVersion
        outcome.terminalCandidates = nil
        outcome.note = ""
        guard isWhole(local, bytes: localBytes) else { throw ProbeError.notMP3 }
        let source = RangeSource(url: reference, client: anonymous ? "" : nil, session: session)
        defer { outcome.requests += source.requests; outcome.bytes += source.fetched }
        func get(_ lower: Int, _ upper: Int) async throws -> (Data, Int) { try await source.get(lower, upper) }

        let (head, size) = try await get(0, 9)
        guard size > 0 else { throw ProbeError.noSize }
        guard size < localBytes - 16_000 else {
            outcome.note = "the reference is not shorter; no inserted cuts were confirmed"
            return []
        }
        var refAudio = try audioStart(head)
        let window = 6144
        guard refAudio >= 0, size - refAudio >= window * 2 else { throw ProbeError.insufficientMatch }

        let index = try FrameIndex(local)

        // Hosts may rewrite the Xing/Info/VBRI counts for a stitched file.
        // That single metadata frame is not program audio or an advertisement.
        let (initialAudio, _) = try await get(refAudio, refAudio + window - 1)
        let initialFrames = initialAudio.withUnsafeBytes { frames(in: $0, skipID3: false) }
        if initialFrames.leadingMetadataFrames == 1, let length = initialFrames.lengths.first { refAudio += length }
        guard size - refAudio >= window * 2 else { throw ProbeError.insufficientMatch }

        struct Hit { var delta: Int; var localFrame: Int; var refByte: Int }
        var cache: [Int: [Hit]] = [:]
        var observed: [Int: Hit] = [:]
        /// Windows with frames the download holds more than once: silence, which hosts leave around a break.
        var quiet = Set<Int>()
        func matches(_ lower: Int) async throws -> [Hit] {
            if let cached = cache[lower] { return cached }
            let (chunk, _) = try await get(lower, lower + window - 1)
            let found: [Hit] = try chunk.withUnsafeBytes { raw in
                let f = frames(in: raw, skipID3: false)
                try Task.checkCancellation()
                guard f.count >= 3, f.consistentSampleRate, f.frameSeconds == local.frameSeconds else { return [] }
                var hits: [Hit] = []
                for k in 0..<(f.count - 2) {
                    let key = f.hashes[k] &* 31 &+ f.hashes[k + 1] &* 17 &+ f.hashes[k + 2]
                    if let i = index.runs[key], (0..<3).allSatisfy({ local.hashes[i + $0] == f.hashes[k + $0]
                        && local.lengths[i + $0] == f.lengths[k + $0] }) {
                        hits.append(Hit(delta: local.offsets[i] - (lower + f.offsets[k]), localFrame: i,
                                        refByte: lower + f.offsets[k]))
                    } else if index.repeated.contains(key) { quiet.insert(lower) }
                }
                return hits
            }
            cache[lower] = found
            for hit in found { observed[hit.refByte] = hit }
            return found
        }
        func delta(_ x0: Int) async throws -> Hit {
            let x = max(refAudio, min(x0, size - window))
            for attempt in 0..<24 {
                let lower = x + attempt * window
                guard lower + window <= size else { break }
                if let hit = try await matches(lower).first { return hit }
                if attempt >= 3, !quiet.contains(lower) { break }
            }
            throw ProbeError.insufficientMatch
        }
        /// The insertion between two matches, placed by comparing every frame of the reference between them: those that go
        /// on from `a`, then those that lead up to `b`. Hosts rewrite a frame or two at the join itself. Nil when more than
        /// that is left over.
        func insertion(_ a: Hit, _ b: Hit) async throws -> InsertedSpan? {
            let (chunk, _) = try await get(a.refByte, b.refByte + local.lengths[b.localFrame] - 1)
            let f = chunk.withUnsafeBytes { frames(in: $0, skipID3: false) }
            let n = f.count - 1
            guard n > 0, f.offsets[0] == 0, f.offsets[n] == b.refByte - a.refByte, f.hashes[n] == local.hashes[b.localFrame],
                  b.localFrame - a.localFrame > n else { return nil }
            func same(_ i: Int, _ k: Int) -> Bool { local.hashes[i] == f.hashes[k] && local.lengths[i] == f.lengths[k] }
            var ahead = 0, back = 0
            while ahead < n, same(a.localFrame + ahead, ahead) { ahead += 1 }
            while ahead + back < n, same(b.localFrame - 1 - back, n - 1 - back) { back += 1 }
            guard n - ahead - back <= 2 else { return nil }
            return InsertedSpan(start: Double(a.localFrame + ahead) * local.frameSeconds,
                                end: Double(b.localFrame - back) * local.frameSeconds)
        }
        func verifyOrder() throws {
            let ordered = observed.values.sorted { $0.refByte < $1.refByte }
            let baseline = local.offsets[local.leadingMetadataFrames] - refAudio
            var previous: Hit?
            for hit in ordered {
                guard hit.delta >= baseline else { throw ProbeError.differentEdit }
                if let previous {
                    guard hit.localFrame > previous.localFrame, hit.delta >= previous.delta else { throw ProbeError.differentEdit }
                }
                previous = hit
            }
        }

        // Endpoint matches must cover the actual first/last audio, rather than
        // guessing their positions from average bitrate or total file length.
        let firstHits = try await matches(refAudio)
        let lastLower = size - window
        let lastHits = try await matches(lastLower)
        let (firstChunk, _) = try await get(refAudio, refAudio + window - 1)
        let (lastChunk, _) = try await get(lastLower, size - 1)
        let firstFrames = firstChunk.withUnsafeBytes { frames(in: $0, skipID3: false) }
        let lastFrames = lastChunk.withUnsafeBytes { frames(in: $0, skipID3: false) }
        guard let first = firstHits.first, first.refByte == refAudio,
              let last = lastHits.last, lastFrames.count >= 3,
              last.refByte == lastLower + lastFrames.offsets[lastFrames.count - 3],
              firstFrames.count >= 3 else { throw ProbeError.insufficientMatch }
        try verifyOrder()

        let samplePositions = (0...64).map { refAudio + (size - window - refAudio) * $0 / 64 }
        for position in samplePositions { _ = try await delta(position) }
        try verifyOrder()
        var pending: [(Int, Int)] = zip(samplePositions, samplePositions.dropFirst()).map { ($0, $1) }
        var spans: [InsertedSpan] = []
        while let (a, b) = pending.popLast() {
            try Task.checkCancellation()
            let da = try await delta(a), db = try await delta(b)
            guard da.delta != db.delta else { continue }
            guard db.refByte > da.refByte, db.delta > da.delta else { throw ProbeError.differentEdit }
            if db.refByte - da.refByte <= window * 4 || b - a <= window, let span = try await insertion(da, db) {
                spans.append(span); continue
            }
            guard b - a > 2 else { throw ProbeError.insufficientMatch }
            let m = (a + b) / 2
            pending.append((a, m)); pending.append((m, b))
        }
        try verifyOrder()
        // Overlapping bisection leaves can refer to the same insertion.
        spans = Array(Set(spans)).sorted { $0.start < $1.start }
        let duration = Double(local.count) * local.frameSeconds
        let trusted = trustedInserted(spans, policyVersion: comparisonPolicyVersion, duration: duration)
        guard trusted.count == spans.count else { throw ProbeError.differentEdit }
        let preFrames = max(0, first.localFrame - local.leadingMetadataFrames)
        let postStart = last.localFrame + 3
        var terminal: [InsertedSpan] = []
        if preFrames > 40 { terminal.append(InsertedSpan(start: 0, end: Double(preFrames) * local.frameSeconds)) }
        if local.count - postStart > 40 {
            terminal.append(InsertedSpan(start: Double(postStart) * local.frameSeconds, end: duration))
        }
        let original = duration - (trusted + terminal).reduce(0) { $0 + $1.end - $1.start }
        if sameEpisodeFile, !terminal.isEmpty, statedDuration > 0, abs(original - statedDuration) <= statedTolerance {
            let all = (trusted + terminal).sorted { $0.start < $1.start }
            let confirmed = trustedInserted(all, policyVersion: originalPolicyVersion, duration: duration)
            if confirmed.count == all.count {
                outcome.policyVersion = originalPolicyVersion
                try Task.checkCancellation()
                return confirmed
            }
        }
        outcome.terminalCandidates = terminal.isEmpty ? nil : terminal
        if !terminal.isEmpty { outcome.note = "terminal audio differs; kept for classification because a shorter edit can match the same frames" }
        else if trusted.isEmpty { outcome.note = "no inserted cuts were confirmed" }
        try Task.checkCancellation()
        return trusted
    }

    /// Why these "inserted" stretches can't be ad breaks, or nil if they can.
    ///
    /// His 28 Sep results (a12b647): on Bad Friends "We Are Garbage" the
    /// Spreaker copy was about 27 minutes shorter than the download, and the
    /// leftover length was taken as a post-roll — 47:39 to the end, 27 min
    /// of the show, cut at confidence 100 with edges nothing may move. A
    /// shorter edit (a preview, a clip, a different cut) matches frame for
    /// frame up to where it stops, so the frames can't tell; the length can.
    /// Stitched-in breaks are seconds to a few minutes: any one over six
    /// minutes, or all of them over a quarter of the episode, means the
    /// reference is a different edit, and none of it is used.
    /// Feeds round to a second and some state it before the last edit: NPR's was 5 s off, the other five within one.
    static let statedTolerance = 6.0

    static func implausible(_ spans: [InsertedSpan], duration: Double) -> String? {
        guard duration.isFinite, duration > 0,
              spans.allSatisfy({ $0.start.isFinite && $0.end.isFinite && $0.start >= 0
                  && $0.end > $0.start && $0.end <= duration }) else {
            return "the comparison has invalid audio bounds"
        }
        let longest = spans.map { $0.end - $0.start }.max() ?? 0
        let total = spans.reduce(0) { $0 + ($1.end - $1.start) }
        if longest > 360 {
            return "it's a different edit (one stretch of \(Int(min(9_999, longest / 60))) min isn't in it — too long for an ad break)"
        }
        if duration > 0, total > max(600, duration * 0.25) {
            return "it's a different edit (\(Int(min(9_999, total / 60))) of \(Int(min(9_999, duration / 60))) min aren't in it)"
        }
        return nil
    }

    /// The whole job for one downloaded episode. Never throws: a failure is an
    /// outcome with a note, and the episode is simply processed without it.
    static func compare(fileURL: URL, enclosure: String, feedURL: String, showTitle: String,
                        episodeTitle: String, statedDuration: Double = 0) async -> Outcome {
        var outcome = Outcome()
        outcome.show = showTitle
        outcome.episode = episodeTitle
        outcome.host = URL(string: enclosure)?.host ?? ""
        let started = Date()
        func finished() -> Outcome { outcome.seconds = Date().timeIntervalSince(started); return outcome }
        guard fileURL.pathExtension.lowercased() == "mp3" || enclosure.lowercased().contains(".mp3") else {
            outcome.note = "not an MP3 file"; return finished()
        }
        guard !Task.isCancelled else { outcome.note = "comparison cancelled"; return finished() }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        var candidates = await references(enclosure: enclosure, feedURL: feedURL, showTitle: showTitle,
                                          episodeTitle: episodeTitle, session: session)
        guard !Task.isCancelled else { outcome.note = "comparison cancelled"; return finished() }
        guard let data = try? Data(contentsOf: fileURL, options: .alwaysMapped) else {
            outcome.note = "couldn't read the download"; return finished()
        }
        // Hashing every frame reads the whole file: never on the main thread.
        let hashing = Task.detached(priority: .utility) { data.withUnsafeBytes { frames(in: $0) } }
        let local = await withTaskCancellationHandler { await hashing.value } onCancel: { hashing.cancel() }
        guard !Task.isCancelled else { outcome.note = "comparison cancelled"; return finished() }
        // Differences at the ends from the host's own file, kept if nothing later says more.
        var kept: Outcome?
        var askedMirror = false, askedFills = false
        var failures: [String] = []
        while true {
            if candidates.isEmpty, !askedFills, let address = URL(string: enclosure) {
                // No clean copy, or one that leaves the ends open: other answers of the same address (`AdSlots`).
                askedFills = true
                do {
                    let found = try await otherFills(local: local, localBytes: data.count, index: FrameIndex(local), enclosure: address,
                                                     session: session, outcome: &outcome)
                    let all = joined(found.certain + (kept?.inserted ?? []))
                    let duration = Double(local.count) * local.frameSeconds
                    if !all.isEmpty, trustedInserted(all, policyVersion: originalPolicyVersion, duration: duration).count == all.count {
                        let ends = joined(found.open + (kept?.terminalCandidates ?? [])).filter { end in
                            !all.contains { min($0.end, end.end) > max($0.start, end.start) }
                        }
                        outcome.source = kept == nil ? "swapped ads" : "original, swapped ads"
                        outcome.inserted = all
                        outcome.policyVersion = originalPolicyVersion
                        outcome.terminalCandidates = ends.isEmpty ? nil : ends
                        outcome.note = ""
                        return finished()
                    }
                    if kept == nil, !found.open.isEmpty {
                        var open = outcome
                        (open.source, open.inserted, open.terminalCandidates) = ("swapped ads", [], found.open)
                        open.note = "only an end differs; kept for classification"
                        kept = open
                    }
                } catch {
                    if Task.isCancelled || error is CancellationError { outcome.note = "comparison cancelled"; return finished() }
                    failures.append("other answers: \(error.localizedDescription)")
                }
                if let kept, !kept.inserted.isEmpty { break }
            }
            if candidates.isEmpty, !askedMirror {
                askedMirror = true
                if let mirror = await mirror(enclosure: enclosure, showTitle: showTitle, episodeTitle: episodeTitle, session: session) {
                    candidates.append(mirror)
                }
                guard !Task.isCancelled else { outcome.note = "comparison cancelled"; return finished() }
            }
            guard !candidates.isEmpty else { break }
            let candidate = candidates.removeFirst()
            do {
                let spans = try await probe(local: local, localBytes: data.count, reference: candidate.url,
                                            anonymous: candidate.anonymous, sameEpisodeFile: candidate.sameEpisodeFile,
                                            statedDuration: statedDuration, session: session, outcome: &outcome)
                outcome.source = candidate.source
                if let why = implausible(spans, duration: Double(local.count) * local.frameSeconds) {
                    // Not an ad-free copy of this episode, whatever its name.
                    outcome.inserted = []
                    outcome.note = "\(candidate.source): not used — \(why)"
                    continue
                }
                outcome.inserted = spans
                if !spans.isEmpty, outcome.terminalCandidates == nil { return finished() }
                if outcome.terminalCandidates != nil, spans.count > kept?.inserted.count ?? -1 { kept = outcome }
            } catch {
                outcome.inserted = []
                outcome.terminalCandidates = nil
                if Task.isCancelled || error is CancellationError {
                    outcome.note = "comparison cancelled"; return finished()
                }
                outcome.source = candidate.source // asked, so a failure is measured again (`isDefinitiveForVideo`)
                failures.append("\(candidate.source): \(error.localizedDescription)")
                outcome.note = failures.joined(separator: " ")
            }
        }
        if let kept, kept.inserted.count > outcome.inserted.count || (outcome.inserted.isEmpty && outcome.terminalCandidates == nil) {
            let (requests, bytes) = (outcome.requests, outcome.bytes)
            outcome = kept
            outcome.requests = requests
            outcome.bytes = bytes
        }
        return finished()
    }
}
