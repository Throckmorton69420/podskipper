import AVFoundation
import Darwin
import Foundation
import UIKit

/// Pass 100: how busy PodSkipper and the whole device were, and with what, so a hot phone can be explained afterwards.
///
/// On 29 Dec 2026 his phone went to "serious" twice. The log had the times and nothing else: whether PodSkipper's work, the
/// car's screen, the mobile signal or another app did it could not be told. A reading is now taken with each change of heat,
/// at launch, as the app comes and goes, and every few minutes while it runs: the processor time PodSkipper used and the
/// whole device used since the reading before, bytes over the network, battery, free space, and what PodSkipper was doing.
/// A reading costs about a millisecond.
@MainActor
final class LoadLog {
    static let shared = LoadLog()

    struct Entry: Codable, Equatable, Sendable {
        var date: Date
        /// "heat", "launch", "every few minutes", "opened", "left".
        var why: String
        var heat: String
        /// Seconds since the reading before; nil for the first after a launch.
        var seconds: Double?
        /// Of one processor core, so 200 is two cores busy all the time.
        var appPercent: Double?
        /// Of all cores together, every app and iOS itself.
        var devicePercent: Double?
        /// The whole device's network, not only PodSkipper's.
        var receivedMB: Double?
        var sentMB: Double?
        var batteryPercent: Int?
        var charging: Bool
        var lowPower: Bool
        var freeGB: Double?
        var memoryMB: Int
        var doing: String
        /// The busiest of PodSkipper's threads, only when it was busy.
        var threads: String?

        /// For the end of a line in the log.
        var words: String {
            func p(_ v: Double) -> String { "\(Int(v.rounded())) %" }
            var parts = [doing]
            if let appPercent, let seconds {
                parts.append("PodSkipper used \(p(appPercent)) of a core" + (devicePercent.map { ", the whole \(Diagnostics.deviceName) \(p($0)) of all" } ?? "")
                             + " over \(ThermalPacing.clock(seconds))")
            }
            if let receivedMB, receivedMB + (sentMB ?? 0) >= 1 { parts.append("\(Int(receivedMB.rounded())) MB received, \(Int((sentMB ?? 0).rounded())) MB sent by the \(Diagnostics.deviceName)") }
            if let batteryPercent { parts.append("battery \(batteryPercent) %" + (charging ? ", charging" : "")) }
            if let freeGB { parts.append(String(format: "%.1f GB free", freeGB)) }
            if let threads { parts.append("busiest: " + threads) }
            return parts.joined(separator: "; ")
        }
    }

    /// Running totals; two of them make an entry.
    struct Totals: Equatable, Sendable {
        var at: Date
        var appSeconds: Double
        var busyTicks: UInt64, allTicks: UInt64
        /// By interface: each counter is 32 bits and starts again at 4 GB.
        var received: [String: UInt32], sent: [String: UInt32]
    }

    /// About three days of listening.
    static let limit = 900
    static let every: TimeInterval = 300, everyWhenHot: TimeInterval = 120
    private(set) var entries: [Entry] = []
    private let file: DiagnosticLogFile
    private var before: Totals?
    private var timer: Task<Void, Never>?

    init(url: URL = Diagnostics.folder.appending(path: "load.json")) {
        file = DiagnosticLogFile(url: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let whole = (try? file.read()).flatMap { try? decoder.decode([Entry].self, from: $0) } ?? []
        let newest = whole.first?.date ?? .distantPast
        // A tail left beside a whole log that already has its lines adds nothing.
        let tail = file.tail(Entry.self, decoder: decoder).filter { $0.date > newest }
        entries = Array((tail.reversed() + whole).prefix(Self.limit))
    }

    /// Once, at launch. Says how the last run was when it was last seen: a run iOS ends leaves no other trace.
    func start() {
        guard timer == nil else { return }
        if let last = entries.first {
            BackgroundLog.shared.note("The last reading before this launch, \(last.date.formatted(date: .abbreviated, time: .standard)) (\(last.why)): heat \(last.heat); \(last.words)")
        }
        timer = Task { [weak self] in
            await self?.take("launch")
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(ProcessingPipeline.isHot(ProcessInfo.processInfo.thermalState) ? Self.everyWhenHot : Self.every),
                                      tolerance: .seconds(20))
                guard !Task.isCancelled else { return }
                await self?.take("every few minutes")
            }
        }
    }

    @discardableResult
    func take(_ why: String, doing: String? = nil) async -> Entry {
        let doing = doing ?? Self.doing(), device = UIDevice.current, level = device.batteryLevel
        let charging = device.batteryState == .charging || device.batteryState == .full
        let heat = HeatLog.name(ProcessInfo.processInfo.thermalState), low = ProcessInfo.processInfo.isLowPowerModeEnabled
        let (now, free, memory, threads) = await Task.detached(priority: .utility) {
            (Self.totals(), ModelStorage.freeBytes(), CoreAIFootprint.megabytes(), Self.busiestThreads())
        }.value
        // Another reading may have finished while this one waited.
        let use = before.flatMap { now.at > $0.at ? Self.use(from: $0, to: now) : nil }
        if before.map({ now.at > $0.at }) ?? true { before = now }
        let entry = Entry(date: now.at, why: why, heat: heat, seconds: use?.seconds, appPercent: use?.app, devicePercent: use?.device,
                          receivedMB: use?.received, sentMB: use?.sent, batteryPercent: level >= 0 ? Int((level * 100).rounded()) : nil,
                          charging: charging, lowPower: low, freeGB: free.map { (Double($0) / 1e8).rounded() / 10 }, memoryMB: memory,
                          doing: doing, threads: (use?.app ?? 0) >= 30 ? threads : nil)
        add(entry)
        return entry
    }

    func add(_ entry: Entry) {
        entries.insert(entry, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
        let all = entries
        file.append({ try JSONEncoder.iso.encode(entry) }, whole: { try JSONEncoder.iso.encode(all) }) { _ in }
    }

    func clear(before cutoff: Date?) {
        if let cutoff { entries.removeAll { $0.date < cutoff } } else { entries.removeAll() }
        let all = entries
        file.enqueue({ try JSONEncoder.iso.encode(all) }) { _ in }
    }

    func flush() async { await file.flush() }

    // MARK: What PodSkipper is doing

    static func doing() -> String {
        let pipeline = ProcessingPipeline.shared, player = PlayerEngine.shared
        var parts: [String] = []
        if pipeline.isRunning {
            parts.append("finding ads (\(pipeline.currentOrigin == .user ? "asked for" : "automatic"), \(pipeline.stage.label) \(Int(pipeline.overallFraction * 100)) %)")
        } else if let work = PlaybackTrace.work(HeavyWorkCoordinator.shared.current?.owner) {
            parts.append(work)
        }
        if player.isPlaying {
            let route = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType.rawValue).joined(separator: ", ")
            parts.append("playing \(player.isStreaming ? "a stream" : "a download")" + (route.isEmpty ? "" : " to \(route)"))
        }
        if parts.isEmpty { parts.append("nothing running") }
        parts.append(UIApplication.shared.applicationState == .active ? "on screen" : "off screen")
        return parts.joined(separator: ", ")
    }

    // MARK: Measuring

    nonisolated static func use(from a: Totals, to b: Totals) -> (seconds: Double, app: Double, device: Double?, received: Double, sent: Double) {
        let seconds = max(0.001, b.at.timeIntervalSince(a.at))
        // An interface that appeared since counts from nothing.
        func megabytes(_ old: [String: UInt32], _ new: [String: UInt32]) -> Double {
            Double(new.reduce(UInt64(0)) { $0 + UInt64($1.value &- (old[$1.key] ?? 0)) }) / 1_000_000
        }
        let all = b.allTicks &- a.allTicks
        func r(_ v: Double) -> Double { (v * 10).rounded() / 10 }
        return (r(seconds), r(max(0, b.appSeconds - a.appSeconds) / seconds * 100),
                b.allTicks > a.allTicks ? r(Double(b.busyTicks &- a.busyTicks) / Double(all) * 100) : nil,
                r(megabytes(a.received, b.received)), r(megabytes(a.sent, b.sent)))
    }

    nonisolated static func totals(at now: Date = .now) -> Totals {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }

        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let read = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        let t = load.cpu_ticks   // user, system, idle, nice
        let busy = read == KERN_SUCCESS ? UInt64(t.0) + UInt64(t.1) + UInt64(t.3) : 0

        var received: [String: UInt32] = [:], sent: [String: UInt32] = [:]
        var first: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&first) == 0 {
            var next = first
            while let one = next?.pointee {
                next = one.ifa_next
                guard one.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = one.ifa_data else { continue }
                let name = String(cString: one.ifa_name)
                guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }   // Wi-Fi, and the mobile network
                let counters = data.assumingMemoryBound(to: if_data.self).pointee
                received[name] = counters.ifi_ibytes
                sent[name] = counters.ifi_obytes
            }
            freeifaddrs(first)
        }
        return Totals(at: now, appSeconds: seconds(usage.ru_utime) + seconds(usage.ru_stime),
                      busyTicks: busy, allTicks: read == KERN_SUCCESS ? busy + UInt64(t.2) : 0, received: received, sent: sent)
    }

    /// The three threads using the most processor right now: "AURemoteIO 12 %, unnamed 6 %".
    nonisolated static func busiestThreads() -> String? {
        var list: thread_act_array_t?
        var count = mach_msg_type_number_t()
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return nil }
        defer {
            for i in 0..<Int(count) { mach_port_deallocate(mach_task_self_, list[i]) }
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: list), vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
        }
        var use: [String: Double] = [:]
        for i in 0..<Int(count) {
            var info = thread_extended_info()
            var size = mach_msg_type_number_t(MemoryLayout<thread_extended_info>.size / MemoryLayout<natural_t>.size)
            let read = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { thread_info(list[i], thread_flavor_t(THREAD_EXTENDED_INFO), $0, &size) }
            }
            guard read == KERN_SUCCESS, info.pth_cpu_usage > 0 else { continue }
            let name = withUnsafeBytes(of: info.pth_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            use[name.isEmpty ? "unnamed" : name, default: 0] += Double(info.pth_cpu_usage) / Double(TH_USAGE_SCALE) * 100
        }
        let top = use.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(3)
        return top.isEmpty ? nil : top.map { "\($0.key) \(Int($0.value.rounded())) %" }.joined(separator: ", ")
    }
}
