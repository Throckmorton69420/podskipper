import Foundation
import AVFoundation

/// What the audio system looked like at each moment that matters for "it
/// says it is playing but I hear nothing" (Pass 33, his 9 Oct report).
///
/// The app can't hear the headphones, so this never claims audio was or
/// wasn't audible. It records what can be known: what the player was asked
/// to do, what the engine and session report, the route, and why the route
/// or session last changed — enough to line up with the time he noticed the
/// silence. A snapshot is taken only at events (play, pause, interruptions,
/// route and engine-format changes, the silence watchdog), never per tick.
@MainActor
final class PlaybackTrace {
    static let shared = PlaybackTrace()

    struct Entry: Codable, Sendable {
        var date: Date
        var event: String
        /// The player's own phase: what it believes and was asked to do.
        var phase: String
        /// file (AVAudioEngine), stream (AVPlayer) or video.
        var engine: String
        /// The engine's own report: AVAudioEngine running and node playing,
        /// or AVPlayer's time-control status.
        var engineState: String
        var position: Double
        var category: String
        var mode: String
        var otherAudioPlaying: Bool
        var shouldSilenceSecondary: Bool
        var outputVolume: Float
        var route: String
        /// Pass 42: the phone's heat and the heavy work (a Find Ads or a
        /// model test) running at the moment, so a silence can be lined up
        /// with them. Absent in entries written before.
        var heat: String?
        var work: String?
    }

    private(set) var entries: [Entry] = []
    private let file: DiagnosticLogFile

    /// Pass 36: 1,000 (was 300, under a day of his playback).
    static let limit = 1_000

    init(url: URL = Diagnostics.folder.appending(path: "playback-trace.json")) {
        file = DiagnosticLogFile(url: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? file.read() { entries = (try? decoder.decode([Entry].self, from: data)) ?? [] }
        // The lines added since, unless a sudden end left them in both files.
        let newest = entries.first?.date ?? .distantPast
        let tail = file.tail(Entry.self, decoder: decoder).filter { line in
            line.date > newest || !entries.prefix(200).contains { $0.date == line.date && $0.event == line.event && $0.position == line.position }
        }
        entries = Array((tail.reversed() + entries).prefix(Self.limit))
    }

    func note(_ event: String, phase: String, engine: String, engineState: String, position: Double) {
        let session = AVAudioSession.sharedInstance()
        let route = session.currentRoute.outputs
            .map { "\($0.portName) [\($0.portType.rawValue)]" }
            .joined(separator: ", ")
        let entry = Entry(date: .now, event: event, phase: phase, engine: engine,
                             engineState: engineState, position: (position * 10).rounded() / 10,
                             category: session.category.rawValue, mode: session.mode.rawValue,
                             otherAudioPlaying: session.isOtherAudioPlaying,
                             shouldSilenceSecondary: session.secondaryAudioShouldBeSilencedHint,
                             outputVolume: session.outputVolume,
                             route: route.isEmpty ? "none" : route,
                             heat: HeatLog.name(ProcessInfo.processInfo.thermalState),
                             work: Self.work(HeavyWorkCoordinator.shared.current?.owner))
        entries.insert(entry, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
        // Pass 93: only the new line. The whole log, 481 KB on his phone, was written for every skipped ad.
        let all = entries
        file.append({ try JSONEncoder.iso.encode(entry) }, whole: { try JSONEncoder.iso.encode(all) }) { _ in }
    }

    /// Pass 35: removes entries older than `before` (all when nil).
    func clear(before: Date?) {
        if let before { entries.removeAll { $0.date < before } } else { entries.removeAll() }
        save()
    }

    /// Everything in the one file again, for showing or sharing it.
    func foldTail() async {
        if file.hasTail { save() }
        await file.flush()
    }

    private func save() {
        let all = entries
        file.enqueue({ try JSONEncoder.iso.encode(all) }) { _ in }
    }

    // MARK: Plain names for the system's codes

    /// The heavy-work slot's owner in words: "model test Bonsai-27B-mlx-1bit",
    /// "Find Ads".
    static func work(_ owner: String?) -> String? {
        guard let owner else { return nil }
        let parts = owner.split(separator: ":", maxSplits: 1).map(String.init)
        let detail = parts.count > 1 ? parts[1] : ""
        switch parts.first ?? "" {
        case "benchmark": return "model test " + (detail.split(separator: "/").last.map(String.init) ?? detail)
        case "episode": return "Find Ads"
        case "catchup", "maintenance", "styles": return "background reading"
        case "publish": return "publishing"
        default: return owner
        }
    }

    static func name(_ reason: AVAudioSession.RouteChangeReason) -> String {
        switch reason {
        case .unknown: "unknown"
        case .newDeviceAvailable: "new device"
        case .oldDeviceUnavailable: "device gone"
        case .categoryChange: "category change"
        case .override: "override"
        case .wakeFromSleep: "wake from sleep"
        case .noSuitableRouteForCategory: "no suitable route"
        case .routeConfigurationChange: "route configuration change"
        @unknown default: "reason \(reason.rawValue)"
        }
    }

    static func name(interruptionReason raw: UInt?) -> String {
        guard let raw else { return "none given" }
        switch AVAudioSession.InterruptionReason(rawValue: raw) {
        case .default?: return "another app or a call"
        case .builtInMicMuted?: return "built-in mic muted"
        case .routeDisconnected?: return "route disconnected"
        default: return "reason \(raw)"
        }
    }
}
