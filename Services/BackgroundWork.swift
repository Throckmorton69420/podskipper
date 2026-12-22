import Foundation
import BackgroundTasks
import UIKit
import os

#if targetEnvironment(macCatalyst)
/// Pass 89: what BackgroundWork uses of a continued-processing task, for the Mac, where there is none
/// (`BGContinuedProcessingTask` is unavailable on Mac Catalyst). Nothing ever creates one there.
final class ContinuedTask {
    let progress = Progress()
    var expirationHandler: (() -> Void)?
    func updateTitle(_ title: String, subtitle: String) {}
    func setTaskCompleted(success: Bool) {}
}
#else
typealias ContinuedTask = BGContinuedProcessingTask
#endif

/// Keeps a job you started running after you leave the app.
///
/// iOS gives a backgrounded app about thirty seconds. Finding ads in an hour
/// of audio takes minutes, and publishing uploads tens of megabytes, so until
/// now leaving the app mid-job froze it until you came back. The earlier
/// suggestion of holding some unrelated permission — location, say — to stay
/// awake is the thing the system is built to catch: it costs battery all day,
/// and a background mode an app does not really use is exactly what gets an
/// app's background time taken away.
///
/// iOS 26 added the supported way: `BGContinuedProcessingTask`, for work the
/// user started in the foreground. The app asks to continue, the system shows
/// its own progress UI on the Lock Screen and in the Dynamic Island, and the
/// app keeps running while it reports progress. The system can still end it
/// under pressure — it ends the tasks reporting the least progress first,
/// which is why progress is updated every second from the real job.
///
/// The app requests GPU resources when the signed build has Apple's Background
/// GPU Access entitlement. If the entitlement is absent, the request falls back
/// to CPU/network resources rather than pretending the sideload can bypass iOS.
@MainActor
final class BackgroundWork {

    static let shared = BackgroundWork()

    /// The prefix every continued-processing request is named with.
    ///
    /// Apple requires these identifiers to start with the app's bundle ID and
    /// be declared in Info.plist as a wildcard (`<bundle>.continue.*`), each
    /// request carrying its own unique suffix. Until pass 18 the app asked
    /// with the fixed name `com.yourname.podskipper.continue`, which is not
    /// that form: the request was refused, the thirty-second fallback was all
    /// there was, and processing stopped soon after the screen locked. The
    /// prefix is read from Info.plist itself, so it stays right if the app is
    /// re-signed under another bundle ID.
    static var prefix: String { BackgroundIDs.base + ".continue" }

    struct Snapshot: Equatable {
        var title: String
        var subtitle: String
        var fraction: Double
        /// For a line of jobs: jobs finished plus the share of the ones
        /// under way (0...jobs), so one task can span the whole line with a
        /// number that only goes up. Nil for a single job (`fraction`).
        var completed: Double? = nil
        var jobs: Int = 1
    }

    /// Units per job on the task's progress. Fine enough that one answer
    /// from the model moves the number.
    private static let unitsPerJob: Int64 = 100_000
    /// The highest progress reported to iOS for this task. His 24 Sep
    /// diagnostics: every early end came after the bar had gone backwards
    /// (98 % → 20 % when measuring gave way to finding ads, or 100 % → 0 %
    /// between two jobs sharing one task) or had stopped moving. iOS ends
    /// the task that reports the least progress first, and a falling bar
    /// reads as none. So what iOS is told never falls, and never reaches the
    /// end until the last job is done.
    private var reportedUnits: Int64 = 0
    /// The last measured amount of completed work.
    private var realUnits: Int64 = 0
    private var realRaiseAt: Date?

    /// Asked once a second while work is outstanding. Returns nil when there is
    /// nothing left, which ends the task. Set by the app.
    var status: (@MainActor () -> Snapshot?)?
    /// Whether more work is lined up behind a pause (a queue between jobs).
    var moreToCome: (@MainActor () -> Bool)?

    private var task: ContinuedTask?
    private var submitted = false
    private var submissionToken = UUID()
    private var pendingIdentifier: String?
    private var monitor: Task<Void, Never>?
    private var registered = false
    private var fallback: UIBackgroundTaskIdentifier = .invalid
    private var adoptedAt: Date?

    private init() {}

    /// Kept for the call at launch. Continued-processing identifiers are
    /// registered one at a time, just before each is submitted (Apple's
    /// pattern for them), so there is nothing to do here.
    func register() {
        registered = true
    }

    /// Why the last request was refused, for Diagnostics.
    private(set) var lastRefusal: String?

    /// Called whenever a job starts. Cheap to call repeatedly.
    ///
    /// The request has to be made while the app is on screen — iOS refuses
    /// one from the background — so a job that starts there (the next in a
    /// queue) relies on the task already running, which stays alive while
    /// any work is left (see `startMonitor`).
    func workStarted() {
        startMonitor()
        #if targetEnvironment(macCatalyst)
        // Pass 89: the Mac has no continued-processing task (BackgroundTasks marks it unavailable there) and needs
        // none — an open app keeps running, in the background too.
        return
        #else
        guard !submitted, task == nil, let snapshot = status?(),
              UIApplication.shared.applicationState != .background else { return }
        guard BackgroundIDs.declared.contains(Self.prefix + ".*") else {
            lastRefusal = "\(Self.prefix).* isn't declared for this copy's bundle ID"
            BackgroundLog.shared.note("iOS can't let the job carry on: \(lastRefusal ?? "")")
            beginFallback()
            return
        }
        let identifier = Self.prefix + "." + UUID().uuidString.prefix(8)
        let accepted = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let continued = task as? BGContinuedProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in BackgroundWork.shared.adopt(continued) }
        }
        guard accepted else {
            lastRefusal = "identifier \(identifier) not declared"
            BackgroundLog.shared.note("iOS refused to let the job carry on: \(lastRefusal ?? "")")
            beginFallback()
            return
        }
        func request(gpu: Bool) -> BGContinuedProcessingTaskRequest {
            let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: snapshot.title,
                                                           subtitle: snapshot.subtitle)
            // Queue rather than fail: if the system cannot start it this
            // instant it starts it as soon as it can, and the short fallback
            // covers the gap.
            request.strategy = .queue
            if gpu { request.requiredResources = .gpu }
            return request
        }
        // The graphics chip in the background needs an entitlement a
        // sideloaded build may not carry, so ask with it where the phone
        // supports it and without it if that is refused.
        let wantsGPU = SignedEntitlements.backgroundGPU
            && BGTaskScheduler.supportedResources.contains(.gpu)
        // Mark submission pending before yielding, so repeated starts cannot
        // enqueue duplicate requests. iOS 27 reports asynchronous refusals too.
        let token = UUID()
        submissionToken = token
        pendingIdentifier = identifier
        submitted = true
        Task { [weak self] in
            guard let self else { return }
            do {
                do { try await Self.submit(request(gpu: wantsGPU)) }
                catch {
                    guard wantsGPU, self.submissionToken == token else { throw error }
                    try await Self.submit(request(gpu: false))
                }
                guard self.submissionToken == token else {
                    BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
                    return
                }
                self.lastRefusal = nil
                BackgroundLog.shared.note("iOS accepted the continued-processing request")
            } catch {
                guard self.submissionToken == token else { return }
                self.pendingIdentifier = nil
                self.submitted = false
                self.lastRefusal = Self.describe(error)
                BackgroundLog.shared.note("iOS refused to let the job carry on: \(self.lastRefusal ?? "")")
                self.beginFallback()
            }
        }
        #endif
    }

    /// SDK submission can call its completion after an arbitrary delay. This
    /// nonisolated helper performs the request away from the main actor.
    nonisolated static func submit(_ request: BGTaskRequest) async throws {
        try await BGTaskScheduler.shared.submitTaskRequest(request)
    }

    private func adopt(_ task: ContinuedTask) {
        self.task = task
        pendingIdentifier = nil
        adoptedAt = .now
        BackgroundLog.shared.note("iOS started the carry-on task")
        reportedUnits = 0
        realUnits = 0
        realRaiseAt = nil
        task.progress.totalUnitCount = Self.unitsPerJob
        task.expirationHandler = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.noteInterrupted()
                self.finish(success: false)
            }
        }
        startMonitor()
    }

    /// Who wants the app kept running: a job he started, running or lined
    /// up, or his publish queue.
    static var hisWorkOutstanding: Bool {
        let pipeline = ProcessingPipeline.shared
        return (pipeline.isRunning && pipeline.currentOrigin == .user) || !pipeline.waitingQueue.isEmpty
            || PublishQueue.shared.snapshot != nil
    }

    private func startMonitor() {
        guard monitor == nil else { return }
        beginFallback()
        monitor = Task { @MainActor [weak self] in
            var idleTicks = 0
            while !Task.isCancelled {
                guard let self else { return }
                let battery = UIDevice.current.batteryState
                AdDetector.onPower = battery == .charging || battery == .full
                KeepAwake.shared.update(wanted: Self.hisWorkOutstanding)
                if let snapshot = self.status?() {
                    idleTicks = 0
                    if let task = self.task { self.report(snapshot, to: task) }
                    self.markAway(snapshot)
                } else {
                    // Grace between one job and the next in a queue: the next
                    // one may be downloading or waiting a moment for the phone
                    // to cool. Once this task ends no new one can be asked for
                    // until the app is on screen again, so it is generous.
                    idleTicks += 1
                    if idleTicks >= (self.moreToCome?() == true ? 90 : 15) {
                        self.finish(success: true)
                        return
                    }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var lastTitle = ""

    /// When iOS was last told of more progress, for the log line written if
    /// it ends the task: next time the file says how long the bar had stood.
    private var lastRaiseAt: Date?

    private func report(_ snapshot: Snapshot, to task: ContinuedTask) {
        let jobs = Int64(max(1, snapshot.jobs))
        let total = jobs * Self.unitsPerJob
        if task.progress.totalUnitCount < total { task.progress.totalUnitCount = total }
        let units = Self.measuredUnits(snapshot, total: task.progress.totalUnitCount)
        if units > realUnits { realUnits = units; realRaiseAt = .now }
        // Waiting is not completed work. Repeating an unchanged snapshot
        // must never move the card forward, even when iOS may end the task.
        let next = max(reportedUnits, units)
        if next > reportedUnits {
            lastRaiseAt = .now
            reportedUnits = next
            task.progress.completedUnitCount = next
        }
        let title = snapshot.title + "\u{1F}" + snapshot.subtitle
        if title != lastTitle {
            lastTitle = title
            task.updateTitle(snapshot.title, subtitle: snapshot.subtitle)
        }
    }

    static func measuredUnits(_ snapshot: Snapshot, total: Int64) -> Int64 {
        let done = snapshot.completed ?? min(1, max(0, snapshot.fraction))
        guard done.isFinite, total > 0 else { return 0 }
        return Int64(min(Double(total - 1), max(0, done) * Double(unitsPerJob)))
    }

    // MARK: Closed by iOS while away (pass 21b)
    //
    // His 28 Sep file: three times the log just stops while he's away and
    // the next line is the app starting again ("Resuming your job") — no
    // "iOS ended the task", no crash report. That is iOS closing the whole
    // app, most often for memory. Every ten seconds away, where the job is
    // and how much memory is left is written down; if the app starts again
    // with that still there, it wasn't a clean exit, and the log says so.

    static let awayKey = "jobAwayMarker"
    private var lastMark = Date.distantPast
    /// The least memory iOS said was left while away, sampled every 10 s
    /// (pass 22): written into the "Finished in the background" line so a
    /// locked run that succeeds also says how close it came.
    private var lowestFreeMB: Int?

    /// Reads and resets the away low-water mark, for the log line.
    func takeLowestFreeMB() -> Int? {
        defer { lowestFreeMB = nil }
        return lowestFreeMB
    }

    private func markAway(_ snapshot: Snapshot) {
        guard UIApplication.shared.applicationState == .background else {
            if lastMark != .distantPast { UserDefaults.standard.removeObject(forKey: Self.awayKey); lastMark = .distantPast }
            return
        }
        guard Date().timeIntervalSince(lastMark) >= 10 else { return }
        lastMark = .now
        let freeMB = Int(os_proc_available_memory() / 1_048_576)
        lowestFreeMB = min(lowestFreeMB ?? freeMB, freeMB)
        UserDefaults.standard.set(["title": snapshot.title, "step": snapshot.subtitle,
                                   "at": Date().timeIntervalSince1970, "freeMB": freeMB,
                                   "heat": Diagnostics.thermalName], forKey: Self.awayKey)
    }

    /// At launch: was the app closed while a job ran away from it?
    static func reportUncleanExit() {
        guard let mark = UserDefaults.standard.dictionary(forKey: awayKey) else { return }
        UserDefaults.standard.removeObject(forKey: awayKey)
        let at = Date(timeIntervalSince1970: mark["at"] as? Double ?? 0)
        BackgroundLog.shared.note("PodSkipper was closed while you were away — by \(Diagnostics.systemName) (usually for memory) unless you swiped it away (last seen \(at.formatted(date: .omitted, time: .standard)): "
                                  + "\(mark["title"] as? String ?? "") at \(mark["step"] as? String ?? "")"
                                  + " · memory left \(mark["freeMB"] as? Int ?? -1) MB · heat \(mark["heat"] as? String ?? "?")")
    }

    /// The system stopped the job. It shows its own "failed" notice for that,
    /// which the app can't attach anything to, so remember which episode it
    /// was — opening the app next goes straight to it — and post a
    /// notification of our own that does know.
    private func noteInterrupted() {
        let pipeline = ProcessingPipeline.shared
        PublishQueue.shared.interrupt()
        let ran = adoptedAt.map { Int(Date().timeIntervalSince($0)) }
        BackgroundLog.shared.note("iOS ended the carry-on task early (iOS, or Stop on the Lock Screen)"
                                  + (ran.map { " after \($0) s" } ?? "")
                                  + (pipeline.isRunning ? " at \(pipeline.stage.label) \(Int(pipeline.overallFraction * 100))%" : "")
                                  + " · model waits so far: \(JobHeartbeat.shared.peekRateLimited)"
                                  + (lastRaiseAt.map { " · bar last rose \(Int(Date().timeIntervalSince($0))) s before" } ?? "")
                                  + (realRaiseAt.map { " · real progress last \(Int(Date().timeIntervalSince($0))) s before" } ?? "")
                                  + " · \(UIApplication.shared.applicationState == .active ? "on screen" : "away")"
                                  + " · heat \(Diagnostics.thermalName)")
        // What the system's own card says once it's ended: paused, not failed.
        if let task, let episode = pipeline.currentEpisode, pipeline.isRunning {
            task.updateTitle("Paused: \(episode.title)", subtitle: "Opens where it stopped")
        }
        pipeline.saveCheckpointNow()
        // A continued-processing expiration can withdraw CPU/GPU resources.
        // Stop the worker, preserving its record as a system interruption.
        pipeline.cancelCurrentJob()
        ProcessingActivityController.shared.notePaused()
        guard pipeline.isRunning, let guid = pipeline.currentEpisodeGUID,
              let episode = pipeline.currentEpisode else { return }
        AppRouter.shared.noteInterrupted(guid)
        Task {
            await NotificationService.notifyJobProblem(
                episode, title: "Paused by \(Diagnostics.systemName)",
                body: "Everything so far is kept. It carries on by itself when you open PodSkipper.")
        }
    }

    /// Whether the signed app carries `key` (see `SignedEntitlements`).
    private static func entitlement(_ key: String) -> Bool {
        SignedEntitlements.granted.contains(key)
    }

    /// iOS's reasons in words he can act on.
    /// Pass 53 (his 28 Oct export): `.unavailable` came with Background App
    /// Refresh on and Low Power Mode off — in the same second iOS accepted
    /// the job's continued-processing request — so the reason is said only
    /// when the settings show it.
    static func describe(_ error: Error, refreshOn: Bool? = nil, lowPower: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled) -> String {
        if let error = error as? BGTaskScheduler.Error {
            switch error.code {
            case .unavailable:
                #if targetEnvironment(simulator)
                return "the Simulator never schedules background work"
                #else
                if refreshOn == false { return "Background App Refresh is off for PodSkipper (Settings → General → Background App Refresh)" }
                if lowPower { return "Low Power Mode is on" }
                return "iOS declined it for now; Background App Refresh is on and Low Power Mode is off, so this isn't a setting (iOS gives no reason)"
                #endif
            case .notPermitted:
                return "not permitted — the name it asks with isn't declared for this app (bundle \(Bundle.main.bundleIdentifier ?? "?"))"
            case .tooManyPendingTaskRequests:
                return "too many requests waiting"
            case .immediateRunIneligible:
                return "can't start right now"
            default:
                return error.localizedDescription
            }
        }
        return error.localizedDescription
    }

    /// `describe` with the Background App Refresh setting read on the main thread.
    /// Whether the system lets a carry-on task use the graphics chip. The Mac has no carry-on task; an open app
    /// keeps the graphics chip like any other.
    static var backgroundGPUSupported: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        BGTaskScheduler.supportedResources.contains(.gpu)
        #endif
    }

    static func explain(_ error: Error) async -> String {
        let on = await MainActor.run { UIApplication.shared.backgroundRefreshStatus == .available }
        return describe(error, refreshOn: on)
    }

    /// For Diagnostics: the facts that decide whether iOS lets a job carry on.
    static var facts: [(String, String)] {
        let declared = (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? [])
        let bundle = Bundle.main.bundleIdentifier ?? "?"
        let refresh: String
        switch UIApplication.shared.backgroundRefreshStatus {
        case .available: refresh = "On"
        case .denied: refresh = "Off"
        case .restricted: refresh = "Restricted"
        @unknown default: refresh = "Unknown"
        }
        return [
            ("Bundle ID", bundle),
            ("Carry-on name", prefix + ".*"),
            ("Name matches app", prefix.hasPrefix(bundle + ".") ? "Yes" : "No — iOS may refuse"),
            ("Declared for this app", BackgroundIDs.isDeclaredForThisApp && declared.contains(prefix + ".*")
                ? "Yes" : "No — iOS will refuse \(prefix).*"),
            ("Background App Refresh", refresh),
            ("Graphics chip in background", Self.backgroundGPUSupported ? "Supported" : "No"),
            ("Background GPU entitlement", Self.entitlement(SignedEntitlements.backgroundGPUKey) ? "Present" : "Missing"),
            ("Background inference entitlement", Self.entitlement("com.apple.developer.background-tasks.continued-processing.inference") ? "Present" : "Missing"),
            ("Increased memory entitlement", Self.entitlement("com.apple.developer.kernel.increased-memory-limit") ? "Present" : "Missing"),
            ("Extended virtual addressing", Self.entitlement("com.apple.developer.kernel.extended-virtual-addressing") ? "Present" : "Missing"),
            // Pass 23: what finishes a job when iOS won't let Apple's model answer.
            ("Ad reader", SentenceTagger.isBundled ? "Ready (own reader; no Apple Intelligence needed)" : "Missing from this build"),
            // Pass 59 (his 7 Nov export said nothing about it): the CPU copy
            // that reads off screen — built in, downloaded, switched on.
            ("CPU copy (\(CPUReading.twin.name), reads off screen)", {
                guard CPUReading.engineIncluded else { return "Not in this build" }
                guard CPUReading.isDownloaded else { return "Not downloaded" }
                return CPUReading.isEnabled ? "Downloaded, on" : "Downloaded, switched off"
            }()),
            // Pass 62: which CPU model reads, whether it is the main finder,
            // and which CPU models are on this iPhone.
            ("CPU model chosen", CPUReading.selected.name + " · " + CPUReading.selected.identity
                + (CPUReading.isChosenFinder ? " · the chosen finder, on screen and off" : "")),
            ("CPU models downloaded", CPUReading.downloaded.isEmpty ? "None" : CPUReading.downloaded.map(\.name).joined(separator: ", ")),
            // Pass 27: the model's measured speed on this phone, and its limits.
            ("Model tests", ModelBench.shared.summary.isEmpty ? "Not run yet" : ModelBench.shared.summary),
            // Pass 35 (his question): what the old "Model largest part" was —
            // how much transcript the chosen MLX model reads at once.
            ("MLX reading part size (\(ModelStore.shared.selected.name))", {
                let spec = ModelStore.shared.selected
                guard let cap = Breadcrumb.cap(model: spec.id) else {
                    return "\(spec.windowTokens.formatted()) tokens of transcript per part (normal size)"
                }
                return "\(cap.formatted()) tokens per part, lowered from \(spec.windowTokens.formatted()) after iOS closed the app while this model was reading. Applies to this model only; the others read at their normal size."
            }()),
            ("Free memory now", ModelStore.gigabytes(Int64(os_proc_available_memory()))),
            ("Declared", declared.joined(separator: ", ")),
        ]
    }

    private func finish(success: Bool) {
        monitor?.cancel()
        monitor = nil
        UserDefaults.standard.removeObject(forKey: Self.awayKey)
        if let task, success {
            BackgroundLog.shared.note("Carry-on task done: nothing left to do")
            task.progress.completedUnitCount = task.progress.totalUnitCount
        }
        adoptedAt = nil
        lastRaiseAt = nil
        lastTitle = ""
        reportedUnits = 0
        realUnits = 0
        realRaiseAt = nil
        task?.setTaskCompleted(success: success)
        task = nil
        submissionToken = UUID()
        if let pendingIdentifier { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: pendingIdentifier) }
        pendingIdentifier = nil
        submitted = false
        endFallback()
    }

    private func beginFallback() {
        guard fallback == .invalid else { return }
        fallback = UIApplication.shared.beginBackgroundTask(withName: "PodSkipper.work") { [weak self] in
            // Ended here, synchronously (pass 22): not ending it within about
            // a second of this handler gets the whole app closed. Runs on
            // the main thread.
            MainActor.assumeIsolated {
                BackgroundLog.shared.note("iOS's 30-second grace ended"
                                          + (KeepAwake.shared.isRunning ? " (silent audio is keeping PodSkipper running)" : "")
                                          + " · heat \(Diagnostics.thermalName)")
                self?.endFallback()
            }
        }
    }

    private func endFallback() {
        guard fallback != .invalid else { return }
        AwayMemory.releaseIfAway()
        UIApplication.shared.endBackgroundTask(fallback)
        fallback = .invalid
    }
}

/// The names the app's background tasks go by, for whichever bundle ID the
/// running copy was signed with (pass 21).
///
/// iOS runs a task only if its name is declared in Info.plist *and* starts
/// with the running app's bundle ID. His PodSkipper is now signed as
/// `com.worksin.two` (27 Sep), the old copy as `com.yourname.podskipper`,
/// and both run the same IPA, so Info.plist declares both sets and this
/// picks the one that matches.
enum BackgroundIDs {
    static var declared: [String] {
        Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
    }

    /// The running copy's own bundle ID: the names must start with it. If
    /// it is one Info.plist doesn't declare, iOS refuses, and Diagnostics
    /// ("Declared for this app: No") says so with the exact name.
    static let base: String = Bundle.main.bundleIdentifier ?? "com.yourname.podskipper"

    static var process: String { base + ".process" }
    static var refresh: String { base + ".refresh" }
    static var isDeclaredForThisApp: Bool { declared.contains(process) }
}

/// What happened to jobs around leaving the app and the screen locking, for
/// Settings → Diagnostics (pass 19).
///
/// Processing still paused on his phone after pass 18 and nothing recorded
/// why: whether iOS accepted the request to carry on, when it started the
/// task, when it ended it, how often the model was made to wait. Each of
/// those is now one line here, kept across launches (last 150), shown on the
/// Diagnostics screen and included in the file he shares.
@MainActor
final class BackgroundLog {
    static let shared = BackgroundLog()

    struct Event: Codable, Identifiable, Sendable {
        var id = UUID()
        var date: Date
        var text: String
    }

    static let limit = 1_500
    private(set) var events: [Event] = []
    private(set) var storageError: String?
    private let file: DiagnosticLogFile
    private let now: () -> Date
    private var unreadable = false
    private var pruning = false
    private var cleanupWaiters: [CheckedContinuation<Void, Never>] = []
    private var writeID = UUID()

    init(url: URL = Diagnostics.folder.appending(path: "background.json"),
         operations: DiagnosticLogFile.Operations = .live, now: @escaping () -> Date = { .now }) {
        file = DiagnosticLogFile(url: url, operations: operations)
        self.now = now
        do {
            if let data = try file.read() {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
                let decoded = try decoder.decode([Event].self, from: data)
                guard Set(decoded.map(\.id)).count == decoded.count else { throw DiagnosticLogError.duplicateEntries }
                let known = Set(decoded.map(\.id))
                var added = Set<UUID>()
                let tail = file.tail(Event.self, decoder: decoder).filter { !known.contains($0.id) && added.insert($0.id).inserted }
                events = Array((tail.reversed() + decoded).prefix(Self.limit))
            }
        } catch { unreadable = true; storageError = "Could not read the background log: " + error.localizedDescription }
    }

    func note(_ text: String) {
        let event = Event(date: now(), text: text)
        events.insert(event, at: 0)
        // Pass 36: 1,500 (was 150 — about two days of his phone's events, so
        // a seven-day Diagnostics export covered two). Exports state what
        // each part really covers (`Diagnostics.Coverage`).
        if events.count > Self.limit { events.removeLast(events.count - Self.limit) }
        guard !pruning, !unreadable else { return }
        let snapshot = events, token = UUID()
        writeID = token
        file.append({ try JSONEncoder.iso.encode(event) }, whole: { try JSONEncoder.iso.encode(snapshot) }, completion: done(token))
    }

    /// Everything in the one file again, for showing or sharing it.
    func foldTail() async {
        if file.hasTail, !pruning, !unreadable { persist() }
        await file.flush()
    }

    func clear() {
        Task { _ = await prune(before: nil) }
    }

    func prune(before cutoff: Date?) async -> DiagnosticLogCleanupResult {
        while pruning { await withCheckedContinuation { cleanupWaiters.append($0) } }
        if unreadable && cutoff != nil {
            return DiagnosticLogCleanupResult(failures: [storageError ?? "The background log could not be read; clear all logs to remove it."])
        }
        pruning = true
        writeID = UUID()
        let removed = Set(events.filter { cutoff == nil || $0.date < cutoff! }.map(\.id))
        let retained = events.filter { !removed.contains($0.id) }
        let encode: (@Sendable () throws -> Data)?
        if retained.isEmpty { encode = nil }
        else { encode = { try JSONEncoder.iso.encode(retained) } }
        var result = await file.replace(encode)
        if result.failures.isEmpty {
            events.removeAll { removed.contains($0.id) }
            unreadable = false
            storageError = nil
            result.removedEntries = removed.count
        } else { storageError = result.failures.joined(separator: "; ") }
        pruning = false
        if !unreadable && (!events.isEmpty || !result.failures.isEmpty) { persist() }
        let waiting = cleanupWaiters; cleanupWaiters = []
        for waiter in waiting { waiter.resume() }
        await file.flush()
        return result
    }

    private func persist() {
        let snapshot = events, token = UUID()
        writeID = token
        file.enqueue({ try JSONEncoder.iso.encode(snapshot) }, completion: done(token))
    }

    private func done(_ token: UUID) -> @Sendable (String?) -> Void {
        { [weak self] error in
            Task { @MainActor in
                guard let self, self.writeID == token else { return }
                self.storageError = error
            }
        }
    }

    func flush() async { await file.flush() }
}
