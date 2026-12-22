import XCTest
@testable import PodSkipper

/// Pass 93, batch 7: two logs were rewritten whole for every line in them (481 KB for each skipped ad on his phone, about 60 MB
/// a day). A new line is added to a small file beside the log instead, at once, so a sudden end still loses nothing.
@MainActor
final class Pass93LogWriteTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = URL.temporaryDirectory.appending(path: "Pass93LogWriteTests." + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    /// Every rewrite makes a new file, so an unchanged number means it was left alone.
    private func number(_ url: URL) throws -> Int {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int)
    }
    private func bytes(_ url: URL) -> Int { (try? Data(contentsOf: url).count) ?? 0 }
    private var background: URL { folder.appending(path: "background.json") }
    private var trace: URL { folder.appending(path: "playback-trace.json") }

    private func fullBackground(_ count: Int = BackgroundLog.limit) throws {
        let start = Date(timeIntervalSince1970: 1_797_000_000)
        try JSONEncoder.iso.encode((0..<count).map { BackgroundLog.Event(date: start.addingTimeInterval(-Double($0)), text: "event \($0) with the length of an ordinary line in this log") })
            .write(to: background)
    }
    private func entry(_ i: Int) -> PlaybackTrace.Entry {
        .init(date: Date(timeIntervalSince1970: 1_797_000_000 - Double(i)), event: "play from \(i) s", phase: "playing", engine: "file",
              engineState: "engine running, node playing, output 48000 Hz, given to 46.3 s (5.5 s ahead), slowest read 4 ms", position: Double(i),
              category: "AVAudioSessionCategoryPlayback", mode: "AVAudioSessionModeSpokenAudio", otherAudioPlaying: false,
              shouldSilenceSecondary: false, outputVolume: 0.6, route: "Speaker [Speaker]")
    }

    func testABackgroundLineDoesNotRewriteTheLog() async throws {
        try fullBackground()
        let log = BackgroundLog(url: background), before = try number(background)
        for i in 0..<50 { log.note("line \(i)"); await log.flush() }
        XCTAssertEqual(try number(background), before, "The log was written again whole.")
        let again = BackgroundLog(url: background)
        XCTAssertEqual(again.events.count, BackgroundLog.limit)
        XCTAssertEqual(again.events.prefix(3).map(\.text), ["line 49", "line 48", "line 47"], "Each line is there after a sudden end.")
        XCTAssertEqual(again.events.map(\.id), log.events.map(\.id))
    }

    func testASkipDoesNotRewriteThePlaybackLog() async throws {
        try JSONEncoder.iso.encode((0..<PlaybackTrace.limit).map(entry)).write(to: trace)
        let log = PlaybackTrace(url: trace), before = try number(trace)
        for i in 0..<3 {
            log.note("play from \(i) s", phase: "playing", engine: "file", engineState: "engine running", position: Double(i))
            try await Task.sleep(for: .milliseconds(1_300))
        }
        XCTAssertEqual(try number(trace), before, "The log was written again whole.")
        let again = PlaybackTrace(url: trace)
        XCTAssertEqual(again.entries.count, PlaybackTrace.limit)
        XCTAssertEqual(again.entries.prefix(3).map(\.event), ["play from 2 s", "play from 1 s", "play from 0 s"])
    }

    private var backgroundTail: URL { folder.appending(path: "background.tail.jsonl") }

    func testALineCutShortCostsOnlyItself() async throws {
        try fullBackground(3)
        let log = BackgroundLog(url: background)
        log.note("whole"); await log.flush()
        let handle = try FileHandle(forWritingTo: backgroundTail)
        try handle.seekToEnd(); try handle.write(contentsOf: Data(#"{"date":"2026-12-2"#.utf8)); try handle.close()
        let next = BackgroundLog(url: background)
        XCTAssertEqual(next.events.first?.text, "whole")
        next.note("after"); await next.flush()
        XCTAssertEqual(BackgroundLog(url: background).events.prefix(2).map(\.text), ["after", "whole"])
    }

    func testALineInBothFilesIsReadOnce() async throws {
        try fullBackground(3)
        let log = BackgroundLog(url: background)
        log.note("twice"); await log.flush()
        let tail = try Data(contentsOf: backgroundTail)
        await log.foldTail()
        XCTAssertFalse(FileManager.default.fileExists(atPath: backgroundTail.path))
        try tail.write(to: backgroundTail)   // ended after the whole log was written, before the tail was removed
        XCTAssertEqual(BackgroundLog(url: background).events.map(\.text).filter { $0 == "twice" }.count, 1)
    }

    func testClearingTakesTheAddedLinesToo() async throws {
        try fullBackground(3)
        let log = BackgroundLog(url: background, now: { Date(timeIntervalSince1970: 1_797_100_000) })
        log.note("new"); await log.flush()
        let some = await log.prune(before: Date(timeIntervalSince1970: 1_797_050_000))
        XCTAssertEqual(some.removedEntries, 3)
        XCTAssertEqual(BackgroundLog(url: background).events.map(\.text), ["new"])
        log.note("newer"); await log.flush()
        _ = await log.prune(before: nil)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
        XCTAssertTrue(BackgroundLog(url: background).events.isEmpty)
    }

    func testALongTailGoesIntoTheLog() async throws {
        try fullBackground(3)
        let log = BackgroundLog(url: background), before = try number(background)
        for i in 0..<700 { log.note("line \(i) " + String(repeating: "x", count: 60)) }
        await log.flush()
        XCTAssertNotEqual(try number(background), before)
        XCTAssertLessThan(Int64(bytes(backgroundTail)), DiagnosticLogFile.tailLimit + 1_000)
        XCTAssertEqual(BackgroundLog(url: background).events.map(\.id), log.events.map(\.id))
    }

    func testClearingThePlaybackLogTakesTheAddedLinesToo() async throws {
        try JSONEncoder.iso.encode((0..<3).map(entry)).write(to: trace)
        let log = PlaybackTrace(url: trace)
        log.note("play", phase: "playing", engine: "file", engineState: "engine running", position: 0)
        log.clear(before: nil); await log.foldTail()
        XCTAssertTrue(PlaybackTrace(url: trace).entries.isEmpty)
    }
}
