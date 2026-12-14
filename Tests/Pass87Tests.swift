import XCTest
@testable import PodSkipper

/// Pass 87: his 5–13 Dec phone traces (export 1797212589) — route, interruption
/// and format-change notices arriving in either order.
final class Pass87SystemAudioTests: XCTestCase {
    typealias P = SystemAudioPolicy

    /// Applies the player's reaction to one event, as PlayerEngine does.
    private func apply(_ phase: PlaybackPhase, _ event: P.Event) -> PlaybackPhase {
        switch P.decide(phase, event) {
        case .none: phase
        case .pause: .paused
        case .hold: .interrupted(resumeWhenPossible: true)
        case .restart: .playing
        }
    }

    private func run(_ start: PlaybackPhase, _ events: [P.Event]) -> PlaybackPhase {
        events.reduce(start) { apply($0, $1) }
    }

    /// AirPods out while playing, interruption notice first (12 Dec 23:19 order
    /// reversed): it must end paused, never restarted on the speaker.
    func testHeadphonesOutInterruptionFirstNeverRestartsOnTheSpeaker() {
        let end = run(.playing, [.interruptionBegan(willEnd: false),
                                 .outputLost(wasPrivate: true),
                                 .formatChanged(interruptionActive: false)])
        XCTAssertEqual(end, .paused)
    }

    func testHeadphonesOutRouteFirstPauses() {
        let end = run(.playing, [.outputLost(wasPrivate: true),
                                 .interruptionBegan(willEnd: false),
                                 .formatChanged(interruptionActive: false)])
        XCTAssertEqual(end, .paused)
    }

    /// Paused, then the car connects and goes (12 Dec 21:11 → 22:36): the
    /// phase stays a plain pause — not "interrupted" for good.
    func testPausedEpisodeStaysPausedAcrossRoutes() {
        let end = run(.paused, [.interruptionBegan(willEnd: false),
                                .formatChanged(interruptionActive: false),
                                .outputLost(wasPrivate: true),
                                .formatChanged(interruptionActive: false)])
        XCTAssertEqual(end, .paused)
    }

    /// A Bluetooth headset joining mid-episode (14 Dec 01:42): two format
    /// changes in a row both restart; nothing pauses.
    func testNewHeadsetFormatChangesRestart() {
        XCTAssertEqual(run(.playing, [.formatChanged(interruptionActive: false),
                                      .formatChanged(interruptionActive: false)]), .playing)
    }

    /// A call: held while it lasts (no restart from a format change during
    /// it), and a paused episode is never turned into one that resumes.
    func testCallHoldsAndFormatChangeWaitsForItsEnd() {
        let held = apply(.playing, .interruptionBegan(willEnd: true))
        XCTAssertEqual(held, .interrupted(resumeWhenPossible: true))
        XCTAssertEqual(P.decide(held, .formatChanged(interruptionActive: true)), .none)
        XCTAssertEqual(P.decide(held, .formatChanged(interruptionActive: false)), .restart)
        XCTAssertEqual(apply(.paused, .interruptionBegan(willEnd: true)), .paused)
    }

    /// The speaker going away (to Bluetooth) is never a pause.
    func testLosingTheSpeakerDoesNotPause() {
        XCTAssertEqual(P.decide(.playing, .outputLost(wasPrivate: false)), .none)
    }

    func testRetriesAreShortAndBounded() {
        XCTAssertEqual(P.resumeRetryDelays.count, 3)
        XCTAssertLessThanOrEqual(P.resumeRetryDelays.reduce(0, +), 5)
    }
}

/// Pass 87: the decoder's gap guard (`Tuning.spanGapSeconds`): a long unsure stretch inside a decoded break is the
/// show between two reads (Hard v6's Tucson questions, 35–67 % ad, bridged by τ 10).
final class Pass87GapGuardTests: XCTestCase {
    private func sentences(_ n: Int) -> [Sentence] {
        (0..<n).map { Sentence(text: "line \($0)", start: Double($0) * 3, end: Double($0) * 3 + 2.5) }
    }
    private let ad = [0.01, 0.99, 0, 0, 0, 0]
    private let unsure = [0.45, 0.55, 0, 0, 0, 0]

    private func decoded(gap: Double, unsureLines: Int) -> [ClosedRange<Int>] {
        let saved = SegmentDetector.tuning
        defer { SegmentDetector.tuning = saved }
        SegmentDetector.tuning.spanGapSeconds = gap
        let tag = Array(repeating: ad, count: 6) + Array(repeating: unsure, count: unsureLines) + Array(repeating: ad, count: 6)
        var log: [String] = []
        return SegmentDetector.spanDecoded([], sentences: sentences(tag.count), tag: tag, tau: 10, log: &log)
            .map { $0.firstSentence...$0.lastSentence }
    }

    func testOffByDefaultAndTheStretchIsBridged() {
        XCTAssertEqual(SegmentDetector.Tuning().spanGapSeconds, 0)
        XCTAssertEqual(decoded(gap: 0, unsureLines: 7), [0...18])
    }

    func testALongUnsureStretchSplitsTheBreak() {
        XCTAssertEqual(decoded(gap: 15, unsureLines: 7), [0...5, 13...18])     // 20.5 s of 55 %
    }

    func testAShortOneStaysInside() {
        XCTAssertEqual(decoded(gap: 15, unsureLines: 4), [0...15])             // 11.5 s: one break, 16 lines
    }
}
