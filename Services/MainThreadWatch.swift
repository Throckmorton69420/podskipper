import Foundation
import SwiftUI
import UIKit

/// Pass 55 (his 30 Oct phone, build 1c40b4f): iOS ended PodSkipper three
/// times with "scene-update watchdog … exhausted 10.00 seconds" — twice in
/// the foreground within 35 s of a relaunch, with the main thread laying out
/// SwiftUI text, once going to the background with it inside SQLite. MetricKit
/// says where the main thread was, not which screen was showing.
///
/// So a timer off the main thread asks the main thread to answer once a
/// second. When it hasn't for 3 s, what was showing is written down at once
/// (iOS may end the app before the main thread comes back); when it answers
/// again, the stall goes into the background log. A note left behind means
/// iOS ended the app during the stall, and the next launch says so.
///
/// Pass 56 (his 31 Oct phone, da0c477): every stall it logged — 65 s and
/// 621 s on Compare models, 1,433 s and 203 s on Library — began at an
/// audio interruption or a pause and ended when the app came back: iOS had
/// suspended PodSkipper, the timer couldn't run either, and the wall-clock
/// gap was counted as the screen not responding. So time is counted only
/// while the timer itself keeps running: a gap of more than `suspendedGap`
/// between its own ticks means the process was suspended, and the count
/// starts again. The app's state is noted with each stall.
///
/// Pass 93 (his 14 Dec iPad: 160 stalls of up to 31 minutes on Home, every
/// one with the app not in front): a launch in the background counted as in
/// front from the start — iOS says an app entered the background only when it
/// had been in front — so the rule above never applied and each suspension was
/// a stall. Only `didBecomeActive` now says the app is in front, and coming to
/// the front starts the count again.
///
/// It also stops asking once the app has been away for `awayTicks` (going to
/// the background can still stall, and iOS ends the app for that), so audio
/// playing with the screen off isn't woken once a second for nothing; and a
/// stall's line says where the main thread was (`MainThreadSample`).
final class MainThreadWatch: @unchecked Sendable {
    static let shared = MainThreadWatch(rests: { HangLog.shared.isResting })
    /// Whether the main thread is waiting with nothing to do: then it isn't asked, and the timer stops until its next turn
    /// (Pass 93, B6: the question itself was all that woke an idle app). Tests ask always.
    private let rests: @Sendable () -> Bool

    init(rests: @escaping @Sendable () -> Bool = { false }) { self.rests = rests }

    static let threshold: Double = 3
    /// The timer ticks once a second; a longer gap than this between its
    /// own ticks means iOS suspended the process.
    static let suspendedGap: Double = 2.5
    /// The same with the app in front, where a busy phone can hold the timer up for a while. His 29 Dec phone, charging
    /// overnight, had been told it was in front and counted 4 h 50 min asleep as a freeze: nothing in front is that long.
    static let asleepGap: Double = 30
    static let awayTicks = 15
    private static let key = "mainThread.stall"

    private let lock = NSLock()
    private var lastAnswer = Date.now
    private var lastTick = Date.now
    /// Seconds counted while the process ran; reset after a suspension.
    private var silentRunning: Double = 0
    private var stallStarted: Date?
    private var written = false
    private var timer: DispatchSourceTimer?
    private var ticksAway = 0
    private var sampler: MainThreadSample?
    /// Where the main thread was when this stall reached `threshold`.
    private var place = ""
    /// The screen last shown, set on the main thread by `watchName`.
    private var screen = "Library"

    var currentScreen: String {
        get { lock.withLock { screen } }
        set { lock.withLock { screen = newValue } }
    }

    func start() {
        guard !observing else { return }
        observing = true
        if Thread.isMainThread {
            sampler = MainThreadSample()
            MainActor.assumeIsolated { noteState(UIApplication.shared.applicationState == .active) }
        }
        ask()
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { [weak self] _ in
            self?.noteState(true)
            self?.ask()
        }
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in self?.noteState(false) }
    }
    private var observing = false
    /// Whether it is asking at the moment (tests).
    var isAsking: Bool { lock.withLock { timer != nil } }

    /// Starts the once-a-second question, if it has stopped. `HangLog` calls it when the main thread wakes from a rest.
    func ask() {
        lock.withLock {
        guard timer == nil else { return }
        // The time it had stopped for wasn't silence.
        lastTick = .now; lastAnswer = .now; silentRunning = 0
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
        }
    }

    /// `now` is given by tests.
    func tick(now: Date = .now) {
        // Looked at inside the lock: the main thread clears it before it calls `ask`, which waits for this.
        let resting = lock.withLock { () -> Bool in
            guard state == "active", rests() else { return false }
            timer?.cancel(); timer = nil
            silentRunning = 0; stallStarted = nil; written = false; lastAnswer = now; lastTick = now
            return true
        }
        guard !resting else { return }
        let (silent, screen) = lock.withLock { () -> (Double, String) in
            let gap = now.timeIntervalSince(lastTick)
            lastTick = now
            silentRunning = Self.counted(silent: silentRunning, gap: gap, active: state == "active")
            if silentRunning == 0 {
                // Suspended: not a stall. Wait for the next answer afresh.
                lastAnswer = now; stallStarted = nil; written = false
            }
            ticksAway = state == "active" ? 0 : ticksAway + 1
            if ticksAway > Self.awayTicks, silentRunning < Self.threshold {
                timer?.cancel()
                timer = nil
            }
            return (silentRunning, self.screen)
        }
        if silent >= Self.threshold {
            let first = lock.withLock { () -> Bool in
                if stallStarted == nil { stallStarted = lastAnswer }
                defer { written = true }
                return !written
            }
            if first, let frames = sampler?.read() {
                let words = MainThreadSample.words(frames)
                lock.withLock { place = words }
            }
            if first || Int(silent) % 2 == 0 {
                UserDefaults.standard.set(["screen": screen, "seconds": silent,
                                           "at": lock.withLock { stallStarted ?? now }.timeIntervalSince1970,
                                           "state": appState, "place": lock.withLock { place }],
                                          forKey: Self.key)
            }
        }
        DispatchQueue.main.async { [weak self] in self?.answered() }
    }

    private func answered() {
        let now = Date.now
        let stall: (Double, String, String)? = lock.withLock {
            defer { lastAnswer = now; stallStarted = nil; written = false; silentRunning = 0; place = "" }
            guard stallStarted != nil else { return nil }
            // What the timer counted while running, plus the last tick's
            // part second: never the time the process was suspended.
            return (silentRunning + min(1, now.timeIntervalSince(lastTick)), screen, place)
        }
        guard let (seconds, screen, place) = stall else { return }
        UserDefaults.standard.removeObject(forKey: Self.key)
        MainActor.assumeIsolated {
            let state = UIApplication.shared.applicationState == .active ? "" : ", app not in front"
            BackgroundLog.shared.note(String(format: "The screen stopped responding for %.0f s (%@%@)", seconds, screen, state)
                                      + (place.isEmpty ? "" : " at " + place))
        }
    }

    /// Seconds without an answer, counted only while the process ran. Off
    /// screen, a gap between ticks longer than `suspendedGap` was a
    /// suspension and starts the count again (0). In front, iOS doesn't
    /// suspend the app, so a late tick (the CPU busy) counts in full, up to `asleepGap`.
    static func counted(silent: Double, gap: Double, active: Bool) -> Double {
        gap > (active ? asleepGap : suspendedGap) ? 0 : silent + gap
    }

    /// Read off the main thread from the last value the main thread set.
    private var appState: String { lock.withLock { state } }
    private var state = "background"
    /// Seconds counted without an answer (tests).
    var silentSeconds: Double { lock.withLock { silentRunning } }

    /// Set on the main thread as the app comes and goes.
    func noteState(_ active: Bool, now: Date = .now) {
        lock.withLock {
            if active, state != "active" {
                // Back in front: the time away wasn't the screen's, even if this comes before the timer's next tick.
                lastTick = now
                lastAnswer = now
                silentRunning = 0
                stallStarted = nil
                written = false
            }
            state = active ? "active" : "background"
        }
    }

    /// A note from a launch that ended during a stall, said once.
    @MainActor
    static func noteEarlierStall(defaults: UserDefaults = .standard) {
        guard let note = defaults.dictionary(forKey: key) else { return }
        defaults.removeObject(forKey: key)
        let seconds = note["seconds"] as? Double ?? 0
        let screen = note["screen"] as? String ?? "?"
        let at = Date(timeIntervalSince1970: note["at"] as? Double ?? 0)
        let away = (note["state"] as? String).map { $0 == "active" ? "" : ", app not in front" } ?? ""
        BackgroundLog.shared.note(String(format: "Last time the screen had stopped responding for at least %.0f s (%@%@, from %@) when PodSkipper closed — \(Diagnostics.systemName) ends an app whose screen doesn't respond for 10 s",
                                         seconds, screen, away, at.formatted(date: .omitted, time: .standard))
                                  + ((note["place"] as? String).flatMap { $0.isEmpty ? nil : ", at " + $0 } ?? ""))
    }
}

extension View {
    /// Names the screen for `MainThreadWatch`.
    func watchName(_ name: String) -> some View {
        onAppear { MainThreadWatch.shared.currentScreen = name }
    }
}
