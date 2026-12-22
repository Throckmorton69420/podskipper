import AVFoundation
import XCTest
import SwiftData
@testable import PodSkipper

/// Pass 93, B5d: the video players are made when something needs them, with the volume set before that.
@MainActor
final class Pass93PlayersTests: XCTestCase {
    /// Kept for the whole run: a player reads its episode in tasks that end after the test does, and an episode whose library
    /// is gone ends the app (21 Dec: three crash reports from a test that had passed).
    private static var libraries: [ModelContainer] = []
    private func library() throws -> ModelContext {
        let container = try ModelContainer(for: Podcast.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        Self.libraries.append(container)
        return container.mainContext
    }

    /// The show being listened to is unfollowed: the player lets go of its episode instead of reading one that isn't there.
    func testUnfollowingTheShowBeingPlayedEmptiesThePlayer() async throws {
        let context = try library()
        let name = "p93-gone.wav", file = FileStore.episodesDirectory.appendingPathComponent(name)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480_000))
        buffer.frameLength = 480_000
        do { try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer) }
        FileIndex.insert(name)
        defer { FileIndex.remove(name); try? FileManager.default.removeItem(at: file); PlaybackState.clear() }
        do {
            let show = Podcast(feedURL: "https://p93.invalid/gone", title: "Gone")
            let episode = Episode(guid: "p93-gone", title: "Gone", episodeDescription: "", audioURL: "", publishedAt: .now, duration: 10)
            context.insert(show); context.insert(episode)
            episode.podcast = show; episode.localFilename = name
            try context.save()
        }
        // Read again, as the app does: what hasn't been looked at yet is fetched when it is.
        let fresh = ModelContext(context.container)
        let episode = try XCTUnwrap(try fresh.fetch(FetchDescriptor<Episode>()).first)
        let player = PlayerEngine()
        player.load(episode, autoplay: false)
        for _ in 0..<100 where player.phase != .paused { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(player.phase, .paused)
        XCTAssertNotNil(PlaybackState.snapshot)

        fresh.delete(try XCTUnwrap(try fresh.fetch(FetchDescriptor<Podcast>()).first))
        try fresh.save()
        XCTAssertNil(player.currentEpisode)
        XCTAssertEqual(player.phase, .idle)
        XCTAssertNil(PlaybackState.snapshot)
        player.persistProgress(force: true)
        player.rebuildJumps()
        player.togglePlayPause()
        XCTAssertFalse(player.isPlaying)
    }

    /// An episode played from a show's preview or a Home card is never saved. That isn't "removed": it plays, and other saves leave it alone.
    func testAnEpisodeOfAShowYouDontFollowKeepsPlaying() async throws {
        let context = try library()
        let name = "p93-preview.wav", file = FileStore.episodesDirectory.appendingPathComponent(name)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480_000))
        buffer.frameLength = 480_000
        do { try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer) }
        FileIndex.insert(name)
        defer { FileIndex.remove(name); try? FileManager.default.removeItem(at: file); PlaybackState.clear() }
        let episode = Episode(guid: "p93-preview", title: "Preview", episodeDescription: "", audioURL: "", publishedAt: .now, duration: 10)
        episode.localFilename = name
        let player = PlayerEngine()
        player.load(episode, autoplay: false)
        for _ in 0..<100 where player.phase != .paused { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(player.phase, .paused)
        XCTAssertTrue(player.currentEpisode === episode)
        context.insert(Podcast(feedURL: "https://p93.invalid/other", title: "Other"))
        try context.save()
        XCTAssertTrue(player.currentEpisode === episode)
        XCTAssertFalse(episode.wasRemoved)
    }

    /// The search for an episode's video takes seconds; its show can be unfollowed meanwhile.
    func testAVideoSearchForARemovedEpisodeFindsNothing() async throws {
        let context = try library()
        let episode = Episode(guid: "p93-removed", title: "Removed", episodeDescription: "", audioURL: "", publishedAt: .now, duration: 10)
        context.insert(episode)
        try context.save()
        context.delete(episode)
        try context.save()
        let found = await VideoSourceResolver.resolve(episode)
        XCTAssertFalse(found)
    }

    func testAPlayerMadeLaterHasTheVolumeChosenEarlier() {
        let video = VideoEngine()
        video.setListenerVolume(0.4)
        video.stop()
        XCTAssertEqual(video.player.volume, 0.4, accuracy: 0.001)
        XCTAssertTrue(video.player === video.player)
        video.setListenerVolume(0.7)
        XCTAssertEqual(video.player.volume, 0.7, accuracy: 0.001)
    }

    func testNothingIsMadeForAStreamUntilOneLoads() {
        let stream = StreamEngine()
        stream.setListenerVolume(0.5)
        stream.stop()
        XCTAssertEqual(stream.stateDescription, "AVPlayer not made yet")
    }

    /// A widget opened its episode as the app started, and the last session's episode took its place while it was opening.
    func testTheLastEpisodeNeverReplacesOneBeingOpened() throws {
        let context = try library()
        let names = ["p93-asked", "p93-last"]
        let episodes = try names.map { name -> Episode in
            let episode = Episode(guid: name, title: name, episodeDescription: "", audioURL: "", publishedAt: .now, duration: 60)
            episode.localFilename = name + ".wav"
            context.insert(episode)
            // Empty: each load ends at "couldn't open", after what is tested here.
            try Data().write(to: FileStore.episodesDirectory.appendingPathComponent(name + ".wav"))
            FileIndex.insert(name + ".wav")
            return episode
        }
        try context.save()
        PlaybackState.save(guid: "p93-last", position: 20, rate: 1)
        defer {
            PlaybackState.clear()
            for name in names {
                FileIndex.remove(name + ".wav")
                try? FileManager.default.removeItem(at: FileStore.episodesDirectory.appendingPathComponent(name + ".wav"))
            }
        }

        let player = PlayerEngine()
        player.load(episodes[0], autoplay: false)
        let asked = player.loadRevision
        player.restoreLastSession(context: context)
        XCTAssertEqual(player.loadRevision, asked, "the last episode was loaded over the one asked for")

        let idle = PlayerEngine()
        let before = idle.loadRevision
        idle.restoreLastSession(context: context)
        XCTAssertNotEqual(idle.loadRevision, before, "nothing asked for: the last episode comes back")
    }

    func testThePictureIsMutedWheneverItIsMade() {
        let sync = VideoSync()
        sync.setActive(false)
        XCTAssertTrue(sync.player.isMuted)
        XCTAssertFalse(sync.player.automaticallyWaitsToMinimizeStalling)
    }
}
