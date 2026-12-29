import XCTest
@testable import PodSkipper

/// Pass 93, D2 and B5: what one Diagnostics export says by itself.
final class Pass93DailyTotalsTests: XCTestCase {
    private func store() -> (DailyTotalsStore, URL) {
        let url = FileManager.default.temporaryDirectory.appending(path: "days-\(UUID().uuidString)/days.json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return (DailyTotalsStore(url: url), url)
    }

    /// The shape iOS 27 writes (his 14 Dec export), with made-up numbers.
    private let daily = Data("""
    {"applicationTimeMetrics":{"cumulativeForegroundTime":"600 sec","cumulativeBackgroundTime":"1200 sec","cumulativeBackgroundAudioTime":"300 sec"},
     "applicationExitMetrics":{"foregroundExitData":{"cumulativeNormalAppExitCount":1,"cumulativeMemoryResourceLimitExitCount":0},
                               "backgroundExitData":{"cumulativeMemoryPressureExitCount":3,"cumulativeCPUResourceLimitExitCount":2,"cumulativeBackgroundTaskAssertionTimeoutExitCount":1}},
     "applicationResponsivenessMetrics":{"histogrammedAppHangTime":{"histogramNumBuckets":2,"histogramValue":{
        "0":{"bucketCount":4,"bucketStart":"300 ms","bucketEnd":"400 ms"},"1":{"bucketCount":1,"bucketStart":"2000 ms","bucketEnd":"2200 ms"}}}},
     "animationMetrics":{"scrollHitchTimeRatio":"34 ms per s"},
     "cpuMetrics":{"cumulativeCPUTime":"744 sec"},
     "diskIOMetrics":{"cumulativeLogicalWrites":"544744 kB"},
     "memoryMetrics":{"peakMemoryUsage":"4850000 kB"},
     "networkTransferMetrics":{"cumulativeWifiDownload":"1000 kB","cumulativeWifiUpload":"500 kB"}}
    """.utf8)

    func testOneReportBecomesOneLineOfNumbers() throws {
        let t = try XCTUnwrap(DailyTotals(report: daily))
        XCTAssertEqual(t.foregroundMinutes, 10)
        XCTAssertEqual(t.backgroundMinutes, 20)
        XCTAssertEqual(t.exits["background memory pressure"], 3)
        XCTAssertEqual(t.exits["background CPU resource limit"], 2)
        XCTAssertEqual(t.exits["background task assertion timeout"], 1)
        XCTAssertNil(t.exits["foreground memory resource limit"], "a reason with no exits isn't listed")
        XCTAssertEqual(t.hangs, 5)
        XCTAssertEqual(t.hangSeconds, 3.2, accuracy: 0.001)
        XCTAssertEqual(t.longestHang, 2)
        XCTAssertEqual(try XCTUnwrap(t.scrollHitch), 34, accuracy: 0.001)
        XCTAssertEqual(t.writtenMB, 544.744, accuracy: 0.001)
        XCTAssertEqual(t.peakMemoryMB, 4850, accuracy: 0.001)
        XCTAssertEqual(t.wifiMB, 1.5, accuracy: 0.001)
        XCTAssertNil(DailyTotals(report: Data("not a report".utf8)))
    }

    /// iOS hands the same report over at every launch.
    func testTheSameReportCountsOnceAndIsKept() throws {
        let (store, url) = store()
        let day = Date(timeIntervalSince1970: 1_797_000_000)
        store.launched("aaaaaaa", at: day.addingTimeInterval(-90_000))
        for _ in 0..<3 { store.take(daily, name: "daily-1.json", ended: day) }
        store.take(Data(#"{"crashDiagnostics":[{}],"cpuExceptionDiagnostics":[{},{}]}"#.utf8), name: "diagnostic-1.json", ended: day)
        let days = DailyTotalsStore(url: url).days()
        XCTAssertEqual(days.count, 1)
        let ios = try XCTUnwrap(days[0]["ios"] as? [String: Any])
        XCTAssertEqual(ios["writtenMB"] as? Double, 544.7)
        XCTAssertEqual(ios["crashes"] as? Int, 1)
        XCTAssertEqual(ios["cpuReports"] as? Int, 2)
        XCTAssertEqual(days[0]["builds"] as? [String], ["aaaaaaa"])
    }

    func testADaySaysWhichWindowsOpenedAndWhyNothingWasDone() throws {
        let (store, _) = store()
        let day = Date(timeIntervalSince1970: 1_797_000_000)
        var worked = BackgroundWindow(kind: .processing, opened: day, startedApp: true, charging: true)
        worked.work.finished = 1; worked.ending = .finished
        var idle = BackgroundWindow(kind: .processing, opened: day, startedApp: false, charging: false)
        idle.reason = "Nothing waiting"; idle.ending = .finished
        let row = try XCTUnwrap(store.days(windows: [worked, idle]).first?["windows"] as? [String: Any])
        XCTAssertEqual(row["opened"] as? Int, 2)
        XCTAssertEqual(row["didWork"] as? Int, 1)
        XCTAssertEqual(row["episodesFinished"] as? Int, 1)
        XCTAssertEqual(row["whyNot"] as? [String: Int], ["Nothing waiting": 1])
    }

    func testRemovingOldReportsRemovesTheirNumbers() {
        let (store, _) = store()
        store.take(daily, name: "daily-1.json", ended: Date(timeIntervalSince1970: 1_796_000_000))
        store.take(daily, name: "daily-2.json", ended: Date(timeIntervalSince1970: 1_797_000_000))
        store.clear(before: Date(timeIntervalSince1970: 1_796_500_000))
        XCTAssertEqual(store.days().count, 1)
        store.clear(before: nil)
        XCTAssertTrue(store.days().isEmpty)
    }
}

final class Pass93HangLogTests: XCTestCase {
    private func log() -> (HangLog, URL) {
        let url = FileManager.default.temporaryDirectory.appending(path: "hangs-\(UUID().uuidString)/hangs.json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return (HangLog(url: url), url)
    }

    /// The watcher rests while nothing happens (Pass 93, B6), and has to be back in time to read where the next hang is.
    @MainActor
    func testAHangAfterAQuietTimeStillHasItsPlace() async throws {
        try XCTSkipUnless(UIApplication.shared.applicationState == .active, "needs the test app in front")
        let (log, _) = log()
        log.start()
        try await Task.sleep(for: .seconds(1.5))
        let before = log.kept.reduce(0) { $0 + $1.count }
        await withCheckedContinuation { done in
            RunLoop.main.perform { Thread.sleep(forTimeInterval: 0.9); done.resume() }
        }
        try await Task.sleep(for: .seconds(0.2))
        let hangs = log.kept
        XCTAssertGreaterThan(hangs.reduce(0) { $0 + $1.count }, before)
        XCTAssertTrue(hangs.contains { $0.seconds >= 0.8 && $0.place != "over before it was read" }, "\(hangs)")
    }

    /// Pass 98: his 28 Dec export had a freeze of 13,000 s, the time iOS had the app suspended.
    @MainActor
    func testTimeAwayIsNotAFreeze() async throws {
        try XCTSkipUnless(UIApplication.shared.applicationState == .active, "needs the test app in front")
        let (log, _) = log()
        log.start()
        try await Task.sleep(for: .seconds(0.5))
        func hold(_ seconds: Double, _ first: @escaping () -> Void = {}) async {
            await withCheckedContinuation { done in
                RunLoop.main.perform { first(); Thread.sleep(forTimeInterval: seconds); done.resume() }
            }
            try? await Task.sleep(for: .seconds(0.2))
        }
        func longest() -> Double { log.kept.map(\.longest).max() ?? 0 }
        await hold(1.2) { log.came(false) }
        await hold(1.2)
        XCTAssertLessThan(longest(), 1.1, "\(log.kept)")
        await hold(1.2) { log.came(true) }
        XCTAssertGreaterThan(longest(), 1.1)
    }

    func testHangsAtOnePlaceAreCountedTogetherAndKept() throws {
        let (log, url) = log()
        log.note(0.4, place: "SwiftData+1", screen: "Home", build: "a")
        log.working.store(true, ordering: .relaxed)
        log.note(1.1, place: "SwiftData+1", screen: "Home", build: "a")
        log.note(0.3, place: "SwiftData+1", screen: "Library", build: "a")
        log.save()
        let kept = HangLog(url: url).kept
        XCTAssertEqual(kept.count, 2)
        let first = try XCTUnwrap(kept.first)
        XCTAssertEqual(first.count, 2)
        XCTAssertEqual(first.seconds, 1.5, accuracy: 0.001)
        XCTAssertEqual(first.longest, 1.1, accuracy: 0.001)
        XCTAssertEqual(first.whileWorking, 1)
    }

    func testTheBuildInUseIsKeptWhenThereAreTooMany() {
        let (log, _) = log()
        for i in 0..<HangLog.limit { log.note(5, place: "old\(i)", screen: "Home", build: "old") }
        log.note(0.3, place: "new", screen: "Home", build: "new")
        XCTAssertEqual(log.kept.count, HangLog.limit)
        XCTAssertTrue(log.kept.contains { $0.place == "new" })
    }

    /// The real thing: the main thread held for longer than the threshold is caught, with a place.
    @MainActor
    func testAHeldMainThreadIsCaughtWithItsPlace() async throws {
        let (log, _) = log()
        log.start()
        try await Task.sleep(for: .milliseconds(300))
        Thread.sleep(forTimeInterval: 1.2)
        for _ in 0..<50 where log.kept.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        let caught = try XCTUnwrap(log.kept.max { $0.longest < $1.longest })
        XCTAssertGreaterThanOrEqual(caught.longest, 1.0)
        XCTAssertFalse(caught.place.isEmpty)
    }

    /// The same version of a record applied again is counted, a new version isn't, and a sync with nothing to do writes nothing.
    func testSyncCountsWhatItAppliesAgain() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        func outcome(_ digest: String) -> CloudRecords.Outcome {
            var o = CloudRecords.Outcome()
            o.applied[.found] = 1; o.records = [.init(kind: .found, id: "episode", digest: digest)]
            return o
        }
        let tally = SyncTally(url: url)
        tally.note(CloudRecords.Outcome())
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        tally.note(outcome("a")); tally.note(outcome("a")); tally.note(outcome("b"))
        let again = SyncTally(url: url)   // As after a relaunch.
        again.note(outcome("b"))
        let day = try XCTUnwrap(again.kept.values.first?["found"])
        XCTAssertEqual(day, .init(applied: 4, sent: 0, again: 2))
    }
}
