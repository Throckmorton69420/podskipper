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
