import SwiftData
import XCTest
@testable import PodSkipper

/// Pass 89 (his iPad, 14 Dec): a finished episode stayed on Home's Continue
/// Playing reading "0m left". Two causes: the time left took off every ad in
/// the episode, including the ones already played past; and an episode that
/// stopped in its closing ads or credits never counted as finished.
@MainActor
final class Pass89ContinuePlayingTests: XCTestCase {
    private var container: ModelContainer!

    override func tearDown() {
        container = nil
        super.tearDown()
    }

    private func episode(_ guid: String = "e", duration: Double = 3_600, position: Double,
                         ads: [(Double, Double)] = [], outro: Double = 0, lastPlayed: Double = 1_000) throws -> Episode {
        if container == nil {
            container = try ModelContainer(for: Podcast.self, Episode.self, AdSegment.self, Chapter.self, Bookmark.self,
                                           SmartFilter.self, ListeningSession.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        let show = Podcast(feedURL: "https://example.invalid/\(guid).xml", title: "Show \(guid)")
        show.skipOutroSeconds = outro
        container.mainContext.insert(show)
        let e = Episode(guid: guid, title: guid, episodeDescription: "", audioURL: "https://example.invalid/\(guid).mp3",
                        publishedAt: Date(timeIntervalSince1970: 0), duration: duration)
        e.podcast = show
        e.playbackPosition = position
        e.lastPlayedAt = Date(timeIntervalSince1970: lastPlayed)
        container.mainContext.insert(e)
        for (start, end) in ads {
            let ad = AdSegment(start: start, end: end, confidence: 95)
            ad.episode = e
            container.mainContext.insert(ad)
        }
        if !ads.isEmpty { e.processingState = .ready }
        try container.mainContext.save()
        return e
    }

    func testTimeLeftTakesOffOnlyTheAdsAhead() throws {
        // Ten minutes of ads early on, five near the end; 52 minutes in.
        let e = try episode(position: 3_120, ads: [(60, 660), (3_000, 3_300)])
        // Left: 480 s of audio, of which 180 s (3,120–3,300) is ad.
        XCTAssertEqual(e.remainingSeconds, 300, accuracy: 0.001)
    }

    func testAnAdTheHeadIsInsideCountsOnlyItsRest() throws {
        let e = try episode(position: 100, ads: [(60, 160)])
        XCTAssertEqual(e.remainingSeconds, 3_600 - 100 - 60, accuracy: 0.001)
    }

    func testStoppedInTheClosingAdsIsFinished() throws {
        // The closing ad runs 3,500–3,590; stopped at 3,510: 10 s of show left.
        let e = try episode(position: 3_510, ads: [(3_500, 3_590)])
        XCTAssertTrue(e.isEssentiallyFinished)
        XCTAssertTrue(HomeShelves.continuePlaying([e], removals: .init()).isEmpty)
    }

    func testStoppedInTheTrimmedOutroIsFinished() throws {
        let e = try episode(position: 3_450, outro: 120)
        XCTAssertTrue(e.isEssentiallyFinished)
    }

    func testRealListeningLeftStays() throws {
        let e = try episode(position: 3_000)
        XCTAssertFalse(e.isEssentiallyFinished)
        XCTAssertEqual(HomeShelves.continuePlaying([e], removals: .init()).map(\.guid), ["e"])
    }

    func testShortEpisodeUsesATenthNotAMinute() throws {
        // Three minutes long: 40 s left is not finished; 15 s is.
        XCTAssertFalse(try episode("a", duration: 180, position: 140).isEssentiallyFinished)
        XCTAssertTrue(try episode("b", duration: 180, position: 166).isEssentiallyFinished)
    }

    func testTheFilesOwnLengthBeatsTheFeeds() throws {
        // The feed says 80 minutes; the file the player opened runs 2 minutes
        // (ads stitched per download change it). Stopped 4 s from the file's
        // end: finished, nothing left, the bar at the end — not "1h 20m left".
        let e = try episode(duration: 4_800, position: 116)
        e.audioFileLength = 120
        XCTAssertEqual(e.playableLength, 120)
        XCTAssertTrue(e.isEssentiallyFinished)
        XCTAssertEqual(e.rowRemainingSeconds, 4, accuracy: 0.001)
        XCTAssertEqual(e.progressFraction, 116.0 / 120, accuracy: 0.0001)
        XCTAssertTrue(HomeShelves.continuePlaying([e], removals: .init()).isEmpty)
        // A file longer than the feed claims keeps real listening on the shelf.
        let longer = try episode("long", duration: 3_000, position: 3_000)
        longer.audioFileLength = 3_600
        XCTAssertFalse(longer.isEssentiallyFinished)
        XCTAssertEqual(longer.rowRemainingSeconds, 600, accuracy: 0.001)
    }

    func testNeverOpenedUsesTheFeedsLength() throws {
        let e = try episode(duration: 4_800, position: 116)
        XCTAssertEqual(e.playableLength, 4_800)
        XCTAssertFalse(e.isEssentiallyFinished)
    }

    func testUnknownLengthIsNeverFinished() throws {
        let e = try episode(duration: 0, position: 500)
        XCTAssertFalse(e.isEssentiallyFinished)
    }

    func testShelfStillFillsPastFinishedOnes() throws {
        var eps: [Episode] = []
        for i in 0..<14 {   // the two most recent are finished
            eps.append(try episode("e\(i)", position: i >= 12 ? 3_590 : 600, lastPlayed: Double(1_000 + i)))
        }
        let shown = HomeShelves.continuePlaying(eps, removals: .init()).map(\.guid)
        XCTAssertEqual(shown.count, 12)
        XCTAssertFalse(shown.contains("e13"))
        XCTAssertFalse(shown.contains("e12"))
        XCTAssertEqual(shown.first, "e11")
    }
}

/// Pass 89 (the Mac app): a show's hover Play, and the listener volume behind the Mac's slider and ⌘↑/⌘↓.
@MainActor
final class Pass89MacTests: XCTestCase {
    private var container: ModelContainer!

    override func tearDown() {
        container = nil
        super.tearDown()
    }

    private func show(_ episodes: [(guid: String, day: Double, played: Bool)]) throws -> Podcast {
        container = try ModelContainer(for: Podcast.self, Episode.self, AdSegment.self, Chapter.self, Bookmark.self,
                                       SmartFilter.self, ListeningSession.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let podcast = Podcast(feedURL: "https://example.invalid/show.xml", title: "Show")
        container.mainContext.insert(podcast)
        for item in episodes {
            let e = Episode(guid: item.guid, title: item.guid, episodeDescription: "",
                            audioURL: "https://example.invalid/\(item.guid).mp3",
                            publishedAt: Date(timeIntervalSince1970: item.day * 86_400), duration: 1_800)
            e.podcast = podcast
            e.isPlayed = item.played
            container.mainContext.insert(e)
        }
        try container.mainContext.save()
        return podcast
    }

    func testShowPlayStartsTheNewestUnplayedEpisode() throws {
        let podcast = try show([("old", 1, false), ("newest", 3, true), ("middle", 2, false)])
        XCTAssertEqual(podcast.episodeToPlay?.guid, "middle")
    }

    func testShowPlayWithEverythingPlayedStartsTheNewest() throws {
        let podcast = try show([("old", 1, true), ("newest", 3, true)])
        XCTAssertEqual(podcast.episodeToPlay?.guid, "newest")
    }

    func testShowWithNoEpisodesHasNothingToPlay() throws {
        XCTAssertNil(try show([]).episodeToPlay)
    }

    func testVolumeStaysBetweenSilentAndFullAndIsKept() {
        let player = PlayerEngine.shared
        let before = player.volume
        defer { player.volume = before }
        player.volume = 1.4
        XCTAssertEqual(player.volume, 1)
        player.volume = -0.3
        XCTAssertEqual(player.volume, 0)
        player.volume = 0.35
        XCTAssertEqual(player.volume, 0.35, accuracy: 1e-9)
        XCTAssertEqual(UserDefaults.standard.double(forKey: PlayerEngine.volumeKey), 0.35, accuracy: 1e-9)
    }
}

/// Pass 89: time left rounds a part minute up, so an unfinished episode never reads "0m left".
final class Pass89TimeLeftTests: XCTestCase {
    func testAPartMinuteLeftCountsAsAMinute() {
        XCTAssertEqual(formatMinutesLeft(59), "1m")
        XCTAssertEqual(formatMinutesLeft(1), "1m")
        XCTAssertEqual(formatMinutesLeft(60), "1m")
        XCTAssertEqual(formatMinutesLeft(61), "2m")
        XCTAssertEqual(formatMinutesLeft(3_599), "1h 0m")
        XCTAssertEqual(formatMinutesLeft(3_601), "1h 1m")
    }

    func testNothingLeftIsZero() {
        XCTAssertEqual(formatMinutesLeft(0), "0m")
        XCTAssertEqual(formatMinutesLeft(.nan), "—")
    }
}
