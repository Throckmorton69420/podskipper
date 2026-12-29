import Foundation
import Synchronization
import UIKit

/// Pass 93, B5: what the main thread was doing each time the screen didn't answer for a quarter of a second or more.
///
/// iOS's daily reports counted 16 to 51 such hangs a day on his iPhone, some over two seconds, and never said where. The main
/// run loop marks when each turn starts and ends (one atomic store each); while the app is in front and that thread is awake,
/// another looks four times a second (it rests while nothing happens: it was the only thing waking an idle app), and a turn that has lasted `threshold` has its place read once by `MainThreadSample`. Hangs at the
/// same place are counted together, for Diagnostics.
final class HangLog: @unchecked Sendable {
    static let shared = HangLog()
    static let threshold = 0.25
    static let limit = 80

    struct Place: Codable, Equatable, Sendable {
        /// `MainThreadSample.words`; the app's own frames need that build's symbols.
        var place: String
        var screen: String
        var build: String
        var count = 0
        var seconds = 0.0
        var longest = 0.0
        /// How many came while an episode was being worked on.
        var whileWorking = 0
        var last: Date
    }

    private let url: URL
    private let lock = NSLock()
    private var places: [Place]
    private var changed = false
    private var caught: (turn: UInt64, words: String)?
    /// When the main run loop's current turn began (uptime, nanoseconds); 0 while it waits.
    private let turn = Atomic<UInt64>(0)
    private var sampler: MainThreadSample?
    private var timer: DispatchSourceTimer?
    /// Pass 98: only turns seen by someone count. iOS can suspend the app part way through a turn, and his 28 Dec export
    /// had the whole time away as one freeze (13,000 s); a long turn in the background isn't one either.
    private let inFront = Atomic<Bool>(false)
    /// Whether the timer has stopped because the main thread was waiting; its next turn starts it again.
    private let resting = Atomic<Bool>(false)
    var isResting: Bool { resting.load(ordering: .sequentiallyConsistent) }
    /// Set by whoever does heavy work, so a hang can say it came with it.
    let working = Atomic<Bool>(false)

    init(url: URL = Diagnostics.folder.appending(path: "hangs.json")) {
        self.url = url
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        places = (try? Data(contentsOf: url)).flatMap { try? decoder.decode([Place].self, from: $0) } ?? []
    }

    var kept: [Place] { lock.withLock { places.sorted { $0.seconds > $1.seconds } } }

    @MainActor
    func start() {
        guard sampler == nil else { return }
        sampler = MainThreadSample()
        // First in a turn and last in it: drawing is done by observers of `beforeWaiting`, so it counts.
        let began = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, .min) { [weak self] _, _ in
            guard let self, inFront.load(ordering: .sequentiallyConsistent) else { return }
            turn.store(DispatchTime.now().uptimeNanoseconds, ordering: .sequentiallyConsistent)
            if resting.exchange(false, ordering: .sequentiallyConsistent) {
                if let timer { Self.lookSoon(timer) }
                if self === HangLog.shared { MainThreadWatch.shared.ask() }
            }
        }
        let ended = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max) { [weak self] _, _ in
            self?.turnEnded()
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), began, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), ended, .commonModes)
        let center = NotificationCenter.default
        inFront.store(UIApplication.shared.applicationState != .background, ordering: .sequentiallyConsistent)
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in self?.came(true) }
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.came(true)
            self?.look(true)
        }
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.came(false)
            self?.look(false)
            self?.save()
        }
        if UIApplication.shared.applicationState == .active { look(true) }
    }

    /// The app came to the front or left it: the turn this happens in is counted from here, or not at all.
    func came(_ front: Bool) {
        guard inFront.exchange(front, ordering: .sequentiallyConsistent) != front else { return }
        turn.store(front ? DispatchTime.now().uptimeNanoseconds : 0, ordering: .sequentiallyConsistent)
    }

    private func look(_ on: Bool) {
        timer?.cancel()
        timer = nil
        guard on else { resting.store(false, ordering: .sequentiallyConsistent); return }
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
        Self.lookSoon(timer)
        resting.store(false, ordering: .sequentiallyConsistent)
        timer.setEventHandler { [weak self, weak timer] in
            guard let self, let timer else { return }
            check()
            if turn.load(ordering: .sequentiallyConsistent) == 0 {
                resting.store(true, ordering: .sequentiallyConsistent)
                // A turn that began between those two lines didn't see the flag.
                guard turn.load(ordering: .sequentiallyConsistent) != 0, resting.exchange(false, ordering: .sequentiallyConsistent) else { return }
                if self === HangLog.shared { MainThreadWatch.shared.ask() }
            }
            Self.lookSoon(timer)
        }
        timer.resume()
        self.timer = timer
    }

    private static func lookSoon(_ timer: any DispatchSourceTimer) {
        timer.schedule(deadline: .now() + 0.25, leeway: .milliseconds(50))
    }

    private func check() {
        let began = turn.load(ordering: .relaxed), now = DispatchTime.now().uptimeNanoseconds
        guard began != 0, now > began, Double(now - began) / 1e9 >= Self.threshold,
              lock.withLock({ caught?.turn != began }), let frames = sampler?.read(),
              turn.load(ordering: .relaxed) == began else { return }   // The same turn still: the place belongs to it.
        let words = MainThreadSample.words(frames)
        lock.withLock { caught = (began, words) }
    }

    private func turnEnded() {
        let began = turn.exchange(0, ordering: .relaxed), now = DispatchTime.now().uptimeNanoseconds
        guard began != 0, now > began else { return }
        let seconds = Double(now - began) / 1e9
        guard seconds >= Self.threshold else { return }
        note(seconds, place: lock.withLock { caught?.turn == began ? caught?.words : nil } ?? "over before it was read",
             screen: MainThreadWatch.shared.currentScreen)
    }

    func note(_ seconds: Double, place: String, screen: String, build: String = BuildInfo.commit, at now: Date = .now) {
        let busy = working.load(ordering: .relaxed)
        lock.withLock {
            let i = places.firstIndex { $0.place == place && $0.screen == screen && $0.build == build } ?? {
                places.append(Place(place: place, screen: screen, build: build, last: now))
                return places.count - 1
            }()
            places[i].count += 1; places[i].seconds += seconds; places[i].longest = max(places[i].longest, seconds)
            places[i].whileWorking += busy ? 1 : 0; places[i].last = now
            if places.count > Self.limit {
                // The build in use matters most, then the longest in all.
                places = Array(places.sorted { ($0.build == build ? 1 : 0, $0.seconds) > ($1.build == build ? 1 : 0, $1.seconds) }.prefix(Self.limit))
            }
            changed = true
        }
    }

    /// Written when the app leaves the screen, not at each hang.
    func save() {
        guard let snapshot = lock.withLock({ () -> [Place]? in defer { changed = false }; return changed ? places : nil }),
              let data = try? JSONEncoder.iso.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    func clear() {
        lock.withLock { places = []; changed = true }
        save()
    }
}
