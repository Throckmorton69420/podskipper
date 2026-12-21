import Foundation

/// Pass 93, D2: one line of numbers a day, so an export answers "is it better than last week, and on which build" by itself.
///
/// iOS's own reports carry these, but forty raw reports cover a few days on a busy phone, name every build "1", and take a
/// script to read. Each report is reduced here as it arrives and kept for `limit` reports (well over a year of days).
struct DailyTotals: Codable, Equatable, Sendable {
    var foregroundMinutes = 0.0, backgroundMinutes = 0.0, backgroundAudioMinutes = 0.0
    /// By the reason iOS gives, "background memory pressure": 3. Ordinary exits included.
    var exits: [String: Int] = [:]
    var crashes = 0, cpuReports = 0, writeReports = 0, hangReports = 0
    /// Times the screen didn't answer for a quarter of a second or more, how long in all, and the longest.
    var hangs = 0, hangSeconds = 0.0, longestHang = 0.0
    /// Milliseconds late per second of scrolling.
    var scrollHitch: Double?
    var cpuSeconds = 0.0, writtenMB = 0.0, peakMemoryMB = 0.0, wifiMB = 0.0, cellularMB = 0.0
    var launches = 0, slowestLaunch = 0.0

    /// The numbers in one report as iOS wrote it; nil when it can't be read.
    init?(report data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func section(_ key: String) -> [String: Any] { root[key] as? [String: Any] ?? [:] }
        func amount(_ value: Any?) -> Double { Self.amount(value as? String) ?? (value as? NSNumber)?.doubleValue ?? 0 }
        /// (count, start of the bucket in seconds)
        func buckets(_ value: Any?) -> [(Int, Double)] {
            ((value as? [String: Any])?["histogramValue"] as? [String: Any] ?? [:]).values.compactMap {
                guard let bucket = $0 as? [String: Any], let count = (bucket["bucketCount"] as? NSNumber)?.intValue else { return nil }
                return (count, amount(bucket["bucketStart"]))
            }
        }
        let time = section("applicationTimeMetrics")
        foregroundMinutes = amount(time["cumulativeForegroundTime"]) / 60
        backgroundMinutes = amount(time["cumulativeBackgroundTime"]) / 60
        backgroundAudioMinutes = amount(time["cumulativeBackgroundAudioTime"]) / 60
        for (side, name) in [("foregroundExitData", "foreground"), ("backgroundExitData", "background")] {
            for (key, value) in section("applicationExitMetrics")[side] as? [String: Any] ?? [:] {
                let count = (value as? NSNumber)?.intValue ?? 0
                if count > 0 { exits[name + " " + Self.words(key), default: 0] += count }
            }
        }
        for (count, start) in buckets(section("applicationResponsivenessMetrics")["histogrammedAppHangTime"]) {
            hangs += count; hangSeconds += Double(count) * start; longestHang = max(longestHang, start)
        }
        for (count, start) in buckets(section("applicationLaunchMetrics")["histogrammedTimeToFirstDrawKey"]) {
            launches += count; slowestLaunch = max(slowestLaunch, start)
        }
        let animation = section("animationMetrics")
        if animation["scrollHitchTimeRatio"] != nil { scrollHitch = amount(animation["scrollHitchTimeRatio"]) * 1_000 }
        cpuSeconds = amount(section("cpuMetrics")["cumulativeCPUTime"])
        writtenMB = amount(section("diskIOMetrics")["cumulativeLogicalWrites"]) / 1e6
        peakMemoryMB = amount(section("memoryMetrics")["peakMemoryUsage"]) / 1e6
        let network = section("networkTransferMetrics")
        wifiMB = (amount(network["cumulativeWifiDownload"]) + amount(network["cumulativeWifiUpload"])) / 1e6
        cellularMB = (amount(network["cumulativeCellularDownload"]) + amount(network["cumulativeCellularUpload"])) / 1e6
        func count(_ key: String) -> Int { (root[key] as? [Any])?.count ?? 0 }
        crashes = count("crashDiagnostics"); cpuReports = count("cpuExceptionDiagnostics")
        writeReports = count("diskWriteExceptionDiagnostics"); hangReports = count("hangDiagnostics")
    }

    init() {}

    static func + (a: DailyTotals, b: DailyTotals) -> DailyTotals {
        var out = a
        out.foregroundMinutes += b.foregroundMinutes; out.backgroundMinutes += b.backgroundMinutes
        out.backgroundAudioMinutes += b.backgroundAudioMinutes
        out.exits.merge(b.exits, uniquingKeysWith: +)
        out.crashes += b.crashes; out.cpuReports += b.cpuReports; out.writeReports += b.writeReports; out.hangReports += b.hangReports
        out.hangs += b.hangs; out.hangSeconds += b.hangSeconds; out.longestHang = max(a.longestHang, b.longestHang)
        out.scrollHitch = [a.scrollHitch, b.scrollHitch].compactMap { $0 }.max()
        out.cpuSeconds += b.cpuSeconds; out.writtenMB += b.writtenMB; out.peakMemoryMB = max(a.peakMemoryMB, b.peakMemoryMB)
        out.wifiMB += b.wifiMB; out.cellularMB += b.cellularMB
        out.launches += b.launches; out.slowestLaunch = max(a.slowestLaunch, b.slowestLaunch)
        return out
    }

    /// "544744 kB" → 544_744_000 (bytes), "744 sec" → 744, "3 ms per s" → 0.003, "210 ms" → 0.21.
    static func amount(_ text: String?) -> Double? {
        guard let parts = text?.split(separator: " "), let first = parts.first, let number = Double(first), number.isFinite else { return nil }
        switch parts.dropFirst().first {
        case "kB": return number * 1e3
        case "MB": return number * 1e6
        case "GB": return number * 1e9
        case "ms": return number / 1e3
        default: return number
        }
    }

    /// "cumulativeCPUResourceLimitExitCount" → "CPU resource limit".
    static func words(_ key: String) -> String {
        var name = key
        for part in ["cumulative", "ExitCount"] { name = name.replacingOccurrences(of: part, with: "") }
        if name.hasSuffix("App") { name.removeLast(3) }
        if name.hasPrefix("Background") { name.removeFirst(10) } // the side is said already
        var out = "", previous: Character = " "
        for (i, c) in name.enumerated() {
            let next = name.dropFirst(i + 1).first
            if c.isUppercase, i > 0, previous.isLowercase || next?.isLowercase == true { out += " " }
            out.append(c)
            previous = c
        }
        return out.split(separator: " ").map { $0.allSatisfy(\.isUppercase) ? String($0) : $0.lowercased() }.joined(separator: " ")
    }
}

/// The reduced reports and the builds that ran, in one small file.
final class DailyTotalsStore: @unchecked Sendable {
    static let shared = DailyTotalsStore()
    static let limit = 800

    struct Entry: Codable, Sendable { var ended: Date; var totals: DailyTotals }
    struct Installed: Codable, Sendable, Equatable { var commit: String; var since: Date }
    private struct File: Codable { var reports: [String: Entry] = [:]; var builds: [Installed] = [] }

    private let url: URL
    private let lock = NSLock()
    private var file: File

    init(url: URL = Diagnostics.folder.appending(path: "days.json")) {
        self.url = url
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        file = (try? Data(contentsOf: url)).flatMap { try? decoder.decode(File.self, from: $0) } ?? File()
    }

    /// `name` is the report's own, so iOS handing it over again changes nothing.
    func take(_ data: Data, name: String, ended: Date) {
        lock.withLock {
            guard file.reports[name] == nil, let totals = DailyTotals(report: data) else { return }
            file.reports[name] = Entry(ended: ended, totals: totals)
            if file.reports.count > Self.limit {
                for old in file.reports.sorted(by: { $0.value.ended < $1.value.ended }).prefix(file.reports.count - Self.limit) { file.reports[old.key] = nil }
            }
            save()
        }
    }

    /// Called at launch: remembers when each build was first run.
    func launched(_ commit: String, at now: Date = .now) {
        lock.withLock {
            guard file.builds.last?.commit != commit else { return }
            file.builds.append(Installed(commit: commit, since: now))
            file.builds = Array(file.builds.suffix(200))
            save()
        }
    }

    func clear(before cutoff: Date?) {
        lock.withLock {
            file.reports = file.reports.filter { cutoff != nil && $0.value.ended >= cutoff! }
            save()
        }
    }

    /// The builds that ran at any time in the day before `ended`.
    private func builds(_ from: Date, _ to: Date) -> [String] {
        file.builds.enumerated().compactMap { i, b in
            let until = i + 1 < file.builds.count ? file.builds[i + 1].since : .distantFuture
            return b.since < to && until > from ? b.commit : nil
        }
    }

    /// Newest day first, each with the background windows that opened in it.
    func days(windows: [BackgroundWindow] = [], from: Date? = nil, to: Date? = nil, calendar: Calendar = .current) -> [[String: Any]] {
        let reports = lock.withLock { Array(file.reports.values) }
        var totals: [Date: DailyTotals] = [:], opened: [Date: [BackgroundWindow]] = [:]
        func wanted(_ d: Date) -> Bool { (from.map { d >= $0 } ?? true) && (to.map { d <= $0 } ?? true) }
        for r in reports where wanted(r.ended) {
            let day = calendar.startOfDay(for: r.ended)
            totals[day] = totals[day].map { $0 + r.totals } ?? r.totals
        }
        for w in windows where wanted(w.opened) { opened[calendar.startOfDay(for: w.opened), default: []].append(w) }
        let name = DateFormatter()
        name.calendar = calendar; name.timeZone = calendar.timeZone; name.locale = Locale(identifier: "en_US_POSIX"); name.dateFormat = "yyyy-MM-dd"
        return Set(totals.keys).union(opened.keys).sorted(by: >).map { day in
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            var row: [String: Any] = ["day": name.string(from: day), "builds": lock.withLock { builds(day, next) }]
            if let t = totals[day] {
                func r(_ x: Double, _ places: Double = 10) -> Double { (x * places).rounded() / places }
                row["ios"] = ["foregroundMinutes": r(t.foregroundMinutes), "backgroundMinutes": r(t.backgroundMinutes),
                              "backgroundAudioMinutes": r(t.backgroundAudioMinutes), "exits": t.exits, "crashes": t.crashes,
                              "cpuReports": t.cpuReports, "writeReports": t.writeReports, "hangReports": t.hangReports,
                              "hangs": t.hangs, "hangSeconds": r(t.hangSeconds), "longestHangSeconds": r(t.longestHang, 100),
                              "scrollHitchMsPerSecond": t.scrollHitch.map { r($0) as Any } ?? NSNull(), "cpuSeconds": r(t.cpuSeconds),
                              "writtenMB": r(t.writtenMB), "peakMemoryMB": r(t.peakMemoryMB), "wifiMB": r(t.wifiMB),
                              "cellularMB": r(t.cellularMB), "launches": t.launches, "slowestLaunchSeconds": r(t.slowestLaunch, 100)] as [String: Any]
            }
            if let w = opened[day] {
                let idle = w.filter { !$0.work.didHeavyWork && $0.kind == .processing }
                row["windows"] = ["opened": w.count, "startedApp": w.count { $0.startedApp }, "didWork": w.count { $0.work.didHeavyWork },
                                  "episodesFinished": w.reduce(0) { $0 + $1.work.finished }, "carriedOn": w.reduce(0) { $0 + $1.work.carriedOn },
                                  "relabelled": w.reduce(0) { $0 + $1.work.relabelled }, "endedByIOS": w.count { $0.ending == .expired },
                                  "closedDuring": w.count { $0.ending == .closed },
                                  "whyNot": Dictionary(grouping: idle, by: { $0.reason ?? "no reason recorded" }).mapValues(\.count)] as [String: Any]
            }
            return row
        }
    }

    private func save() {
        guard let data = try? JSONEncoder.iso.encode(file) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
