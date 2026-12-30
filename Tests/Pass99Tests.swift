import AVFoundation
import SwiftData
import XCTest
@testable import PodSkipper

/// Pass 99 (his 29 Dec export): in the car without a signal the player went on to an episode that wasn't downloaded and sat
/// silent. While it waited, Pause saved the last episode's place onto the new one, and Play started the last episode's sound.
@MainActor
final class Pass99OfflineTests: XCTestCase {
    private static var libraries: [ModelContainer] = []
    private var names: [String] = []
    private var context: ModelContext!

    override func setUp() async throws {
        let container = try ModelContainer(for: Podcast.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        Self.libraries.append(container)
        context = container.mainContext
        context.autosaveEnabled = false
    }

    override func tearDown() async throws {
        for name in names {
            FileIndex.remove(name)
            try? FileManager.default.removeItem(at: FileStore.episodesDirectory.appendingPathComponent(name))
        }
        PlaybackState.clear()
    }

    /// Ten seconds of silence among the downloads.
    private func sound(_ guid: String) throws -> String {
        let name = guid + ".wav", file = FileStore.episodesDirectory.appendingPathComponent(name)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480_000))
        buffer.frameLength = 480_000
        do { try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer) }
        FileIndex.insert(name)
        names.append(name)
        return name
    }

    private func episode(_ guid: String, onDevice: Bool) throws -> Episode {
        // Port 9 on this machine: refused at once, whatever the network is.
        let episode = Episode(guid: guid, title: guid, episodeDescription: "", audioURL: "http://127.0.0.1:9/\(guid).mp3", publishedAt: .now, duration: 60)
        context.insert(episode)
        if onDevice {
            episode.localFilename = try sound(guid)
        }
        try context.save()
        return episode
    }

    private func settle(_ player: PlayerEngine, until done: (PlaybackPhase) -> Bool) async throws {
        for _ in 0..<150 where !done(player.phase) { try await Task.sleep(for: .milliseconds(20)) }
    }

    func testPausingWhileTheNextOneWaitsKeepsItsPlaceToo() async throws {
        let first = try episode("p99-first", onDevice: true), second = try episode("p99-second", onDevice: false)
        let player = PlayerEngine()
        player.load(first, autoplay: false, startingAt: 7)
        try await settle(player) { $0 == .paused }
        XCTAssertEqual(player.currentTime, 7, accuracy: 0.1)
        player.load(second)
        player.pause()
        XCTAssertEqual(second.playbackPosition, 0, accuracy: 0.1, "the last episode's place was saved onto this one")
    }

    func testLeavingTheAppWhileTheNextOneWaitsKeepsItsPlace() async throws {
        let first = try episode("p99-first", onDevice: true), second = try episode("p99-second", onDevice: false)
        second.setPosition(31)
        let player = PlayerEngine()
        player.load(first, autoplay: false, startingAt: 7)
        try await settle(player) { $0 == .paused }
        player.load(second)
        player.handleAppWillResignActive()
        XCTAssertEqual(second.playbackPosition, 31, accuracy: 0.1)
        player.pause()
    }

    func testPlayWhileTheNextOneWaitsNeverStartsTheLastOne() async throws {
        let first = try episode("p99-first", onDevice: true), second = try episode("p99-second", onDevice: false)
        let player = PlayerEngine()
        player.load(first, autoplay: false)
        try await settle(player) { $0 == .paused }
        player.load(second)
        try await settle(player) { if case .failed = $0 { true } else { false } }
        player.play()
        XCTAssertNotEqual(player.phase, .playing, "nothing of this episode is here to play")
        player.pause()
    }

    func testPausedWhileOpeningStaysPaused() async throws {
        let first = try episode("p99-first", onDevice: true)
        let player = PlayerEngine()
        player.load(first)
        player.pause()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(player.phase, .paused)
        XCTAssertTrue(player.currentEpisode === first)
        player.pause()
    }
}

/// What needs the new player: no connection, given by the test.
@MainActor
extension Pass99OfflineTests {
    func testWithoutAConnectionItWaitsSaysSoAndStartsOnceThereIsOne() async throws {
        let episode = try self.episode("p99-later", onDevice: false)
        let player = PlayerEngine()
        var online = false
        player.offline = { !online }
        player.untilOnline = { while !online { try? await Task.sleep(for: .milliseconds(20)) } }
        player.load(episode)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(player.phase, .buffering)
        XCTAssertTrue(player.isWaitingForConnection)
        XCTAssertTrue(player.showsPause, "the button stops the wait")
        player.togglePlayPause()
        XCTAssertEqual(player.phase, .paused)
        XCTAssertFalse(player.isWaitingForConnection)
        player.togglePlayPause()
        XCTAssertEqual(player.phase, .buffering, "and starts it again")
        // The file arrives with the connection.
        let name = try sound("p99-later")
        episode.localFilename = name
        online = true
        try await settle(player) { $0 == .playing }
        XCTAssertEqual(player.phase, .playing)
        XCTAssertFalse(player.isWaitingForConnection)
        player.pause()
    }

    func testAPauseAfterAFailedStartStillLetsPlayTryAgain() async throws {
        let first = try episode("p99-first", onDevice: true), second = try episode("p99-second", onDevice: false)
        let player = PlayerEngine()
        player.load(first, autoplay: false)
        try await settle(player) { $0 == .paused }
        player.load(second)
        try await settle(player) { if case .failed = $0 { true } else { false } }
        player.pause()
        second.localFilename = try sound("p99-second")
        player.play()
        try await settle(player) { $0 == .playing }
        XCTAssertEqual(player.phase, .playing)
        XCTAssertTrue(player.currentEpisode === second)
        player.pause()
    }

    func testTheLastEpisodeBroughtBackAtLaunchIsNotWaiting() async throws {
        let episode = try self.episode("p99-later", onDevice: false)
        let player = PlayerEngine()
        player.offline = { true }
        player.untilOnline = { try? await Task.sleep(for: .seconds(1)) }
        player.load(episode, autoplay: false)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(player.isWaitingForConnection, "nobody pressed Play")
        XCTAssertFalse(player.showsPause)
        player.play()
        XCTAssertTrue(player.isWaitingForConnection)
        player.pause()
    }

    func testAMoveMadeWhileWaitingIsKept() async throws {
        let episode = try self.episode("p99-later", onDevice: false)
        let player = PlayerEngine()
        var online = false
        player.offline = { !online }
        player.untilOnline = { while !online { try? await Task.sleep(for: .milliseconds(20)) } }
        player.load(episode, autoplay: false, startingAt: 3)
        player.seek(to: 6)
        episode.localFilename = try sound("p99-later")
        online = true
        try await settle(player) { $0 == .paused }
        XCTAssertEqual(player.currentTime, 6, accuracy: 0.1)
    }

    func testAStreamThatCannotBeReadSaysSo() async throws {
        let stream = StreamEngine()
        try stream.load(fileURL: XCTUnwrap(URL(string: "http://127.0.0.1:9/p99.mp3")))
        XCTAssertFalse(stream.hasFailed)
        for _ in 0..<250 where !stream.hasFailed { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(stream.hasFailed)
        stream.stop()
        XCTAssertFalse(stream.hasFailed)
    }

    func testPausedWhileWaitingItOpensPaused() async throws {
        let episode = try self.episode("p99-later", onDevice: false)
        let player = PlayerEngine()
        var online = false
        player.offline = { !online }
        player.untilOnline = { while !online { try? await Task.sleep(for: .milliseconds(20)) } }
        player.load(episode, startingAt: 3)
        player.pause()
        let name = try sound("p99-later")
        episode.localFilename = name
        online = true
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertEqual(player.phase, .paused)
        XCTAssertEqual(player.currentTime, 3, accuracy: 0.1)
    }

    func testWithoutAConnectionTheNextOneOnThisDevicePlays() async throws {
        let first = try episode("p99-first", onDevice: true), away = try episode("p99-away", onDevice: false), here = try episode("p99-here", onDevice: true)
        let player = PlayerEngine()
        player.queueProvider = { _ in away }
        player.upcomingProvider = { _, _ in [away, here] }
        for (offline, expected) in [(true, here), (false, away)] {
            player.offline = { offline }
            player.load(first, autoplay: false)
            try await settle(player) { $0 == .paused }
            player.markPlayedAndAdvance()
            try await settle(player) { _ in player.currentEpisode === expected }
            XCTAssertTrue(player.currentEpisode === expected, offline ? "without a connection" : "with one, the order he chose")
            player.pause()
        }
        XCTAssertFalse(away.isPlayed)
    }

    func testNextWhileWaitingLeavesTheUnheardEpisodeAlone() async throws {
        let away = try episode("p99-away", onDevice: false), here = try episode("p99-here", onDevice: true)
        away.isInQueue = true
        let player = PlayerEngine()
        player.offline = { true }
        player.untilOnline = { try? await Task.sleep(for: .seconds(2)) }
        player.queueProvider = { _ in nil }
        player.upcomingProvider = { _, _ in [] }
        player.load(away)
        player.markPlayedAndAdvance()
        XCTAssertTrue(player.isWaitingForConnection, "nothing else to play: it goes on waiting")
        XCTAssertFalse(away.isPlayed, "none of it was heard")
        player.queueProvider = { _ in here }
        player.upcomingProvider = { _, _ in [here] }
        player.markPlayedAndAdvance()
        try await settle(player) { _ in player.currentEpisode === here }
        XCTAssertTrue(player.currentEpisode === here)
        XCTAssertFalse(away.isPlayed)
        XCTAssertTrue(away.isInQueue)
        player.pause()
    }

    func testTimeAsleepIsNeverAFreeze() {
        XCTAssertEqual(MainThreadWatch.counted(silent: 1, gap: 17_413, active: true), 0)
        XCTAssertEqual(MainThreadWatch.counted(silent: 3, gap: 12, active: true), 15)
    }
}
