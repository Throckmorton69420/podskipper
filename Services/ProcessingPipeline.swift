import Foundation
import Observation
import SwiftData
import BackgroundTasks
import UIKit

/// Downloads an episode, transcribes it, finds the ads, saves the ranges.
///
/// The design decision that matters here: this runs *ahead of playback*, not
/// during it. Apps that classify live always leak the first second or two of
/// every ad, because the model can't know a break started until it hears it.
/// Pre-processing overnight means playback is instant and the cuts are clean.
@MainActor
@Observable
final class ProcessingPipeline {
    /// Pass 64: the Reader's show probabilities for the episode being read.
    @ObservationIgnored private var readerShow: (guid: String, spans: [ReaderShowSpan]) = ("", [])
    private func readerShowSpans(_ episode: Episode) -> [ReaderShowSpan] {
        readerShow.guid == episode.guid ? readerShow.spans : []
    }

    /// One shared instance. Views and intents all talk to this one.
    static let shared = ProcessingPipeline()
    @ObservationIgnored private let jobs: ProcessingJobStore
    @ObservationIgnored private let resources: HeavyWorkCoordinator
    /// An injected worker lets queue/relaunch/cancellation tests use disposable
    /// episodes without downloading media or invoking a model.
    typealias Worker = @MainActor (Episode, UUID) async throws -> Void
    @ObservationIgnored private let worker: Worker?

    init(jobs: ProcessingJobStore? = nil, resources: HeavyWorkCoordinator? = nil,
         worker: Worker? = nil) {
        self.jobs = jobs ?? .shared; self.resources = resources ?? .shared; self.worker = worker
    }
    var jobStorageError: String? { jobs.storageError }
    func jobRecord(_ guid: String) -> ProcessingJob? { jobs.record(guid) }
    var failedJobs: [ProcessingJob] {
        jobs.all.filter { $0.status == .failed }.sorted { $0.updatedAt > $1.updatedAt }
    }
    func hasOutstandingJob(_ guid: String) -> Bool {
        guard let status = jobs.record(guid)?.status else { return false }
        return [.queued, .running, .interrupted, .paused].contains(status)
    }

    private func selectedEngine() -> ProcessingEngineSelection {
        let engine = settings?.adFinder ?? AdFinderChoice.apple.rawValue
        let modelID = engine == AdFinderChoice.coreAI.rawValue ? CoreAIModelLibrary.shared.selectedID
            : engine == AdFinderChoice.model.rawValue ? ModelStore.shared.selected.id : nil
        let name = engine == AdFinderChoice.coreAI.rawValue ? CoreAIModelLibrary.shared.selectedEntry?.name
            : engine == AdFinderChoice.model.rawValue ? ModelStore.shared.selected.name : nil
        let benchmarkID = engine == AdFinderChoice.coreAI.rawValue ? modelID.map(CoreAIQwen3.benchmarkID(for:)) : modelID
        // Pass 63: a CPU model as the chosen finder.
        if engine == AdFinderChoice.cpu.rawValue {
            let cpu = CPUReading.selected
            return ProcessingEngineSelection(engine: engine, modelID: cpu.id, modelName: cpu.name,
                                             enabled: ModelBench.shared.isEnabled(cpu.engineID))
        }
        return ProcessingEngineSelection(engine: engine, modelID: modelID, modelName: name,
                                         enabled: benchmarkID.map { ModelBench.shared.isEnabled($0) } ?? true)
    }

    static var backgroundTaskID: String { BackgroundIDs.process }

    var currentEpisodeTitle: String?
    /// Which episode is being worked on, so a row can draw its own progress
    /// instead of a floating banner telling you only that *something* is
    /// happening.
    var currentEpisodeGUID: String?
    /// The episode itself, for a notification written about it. Not drawn
    /// anywhere, so not observed.
    @ObservationIgnored private(set) var currentEpisode: Episode?
    /// When each step of the job running now started and ended, for the
    /// Activity screen's step list (pass 21b).
    struct StepRecord: Equatable { var started: Date?; var ended: Date? }
    private(set) var steps: [Stage: StepRecord] = [:]
    /// What the ad-free comparison said for the job running now.
    private(set) var adFreeNote: String?
    /// What the on-device model is doing in the job running now (task 05),
    /// for the Activity screen; nil while only the reader is at work.
    enum FinderPhase: Equatable {
        case reading(fast: Bool)
        case retrying(attempt: Int)
        case readerForNow(String)
    }
    private(set) var finderPhase: FinderPhase?
    private var finderRuntimeStatus: String?
    private var finderRuntimeID: UUID?
    /// Pass 43: the engine and model reading now ("Core AI · Qwen3 4B"), so
    /// Activity names it rather than "the on-device model".
    private(set) var finderModelLabel: String?
    /// Who found the ads in the job running now, once it's known.
    private(set) var finderNote: String?
    /// The last `detectAndSave`'s finder, for the timing log.
    @ObservationIgnored private var lastFinderRun: ModelFinder.Run?
    /// Pass 30: the model's own labels and cuts in the latest read, kept
    /// for the attempt log (`FinderAttemptLog`).
    @ObservationIgnored private var lastModelParts: [FinderAttempt.Part] = []
    @ObservationIgnored private var lastModelProposed: [DetectedSegment] = []
    @ObservationIgnored private var lastModelAnswer = ""
    /// Episodes read while locked (or not by the model at all) being read in
    /// full now the app is open (task 05): how many are left, and which.
    private(set) var modelCatchUpRemaining = 0
    private(set) var modelCatchUpTitle: String?
    @ObservationIgnored private var modelCatchUpTask: Task<Void, Never>?
    /// Which catch-up owns the state above: a stopped one winding down
    /// mustn't clear the next one's.
    @ObservationIgnored private var modelCatchUpToken = UUID()
    /// Episodes the catch-up already tried since launch. Pass 26 (his phone,
    /// 30 Sep): kept per task, it re-ran the same failing episodes after every
    /// job (Kam Patterson 4×). Now each is tried once per launch.
    @ObservationIgnored private var modelCatchUpTried = Set<String>()

    var stage: Stage = .idle {
        didSet {
            guard stage != oldValue else { return }
            if oldValue != .idle { steps[oldValue, default: StepRecord()].ended = .now }
            if stage != .idle, steps[stage]?.started == nil { steps[stage, default: StepRecord()].started = .now }
            stageStartedAt = .now
            noteProgress()
            if stage == .detecting { startPrepIfUseful() }
        }
    }
    var stageFraction: Double = 0 { didSet { if stageFraction != oldValue { noteProgress() } } }
    var isRunning = false

    /// True when this episode is the one currently being processed.
    func isProcessing(_ episode: Episode) -> Bool {
        isRunning && currentEpisodeGUID == episode.guid
    }

    // MARK: - Who started it, and whether it is moving (pass 19)

    /// Who asked for the job running now. His rule (23 Sep): a job he starts
    /// finishes, in the background if the screen locks; nothing heavy starts
    /// in the background on its own. It is also Apple's rule for continued
    /// processing, which is only for work a person started with a tap.
    enum Origin: String { case user, automatic }
    private(set) var currentOrigin: Origin?

    /// Set when a job has made no progress for `stallLimit` with the app
    /// open. The row, the banner and the status sheet then say so and offer
    /// Restart, which keeps the transcript and every answer so far.
    var stalledSince: Date?
    static let stallLimit: TimeInterval = 120

    /// Jobs he started that have not finished — paused by iOS, or cut off by
    /// the app being closed. Kept across launches; each one resumes from its
    /// transcript and saved answers as soon as the app is open.
    private(set) var unfinishedJobs: [String] {
        get { jobs.outstanding }
        set {
            for guid in jobs.outstanding where !newValue.contains(guid) { jobs.setOutstanding(guid, false) }
            for guid in newValue { jobs.setOutstanding(guid, true) }
        }
    }

    /// His line while it is paused (task 14): the job that was running, then
    /// the ones waiting behind it, in order. Kept across launches. Nothing in
    /// here counts as outstanding work, so continued processing ends and
    /// nothing starts until he resumes.
    private(set) var pausedLine: PausedLine {
        get { PausedLine(guids: jobs.paused) }
        set { jobs.replacePaused(newValue.guids) }
    }
    /// Pause was pressed and the step hasn't ended yet: the button says
    /// Pausing… rather than looking ignored.
    private(set) var pausing = false

    @ObservationIgnored private var currentJob: Task<Void, Never>?
    /// Which job owns the shared state. A job abandoned by Restart can still
    /// be winding down; it must not clear the state of the one that replaced it.
    @ObservationIgnored private var jobToken = UUID()
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var lastProgressAt = Date()
    @ObservationIgnored private var watchdogTickAt = Date()
    /// The answers being given for the episode being worked on, so they can
    /// be written to disk the moment the app leaves the screen.
    @ObservationIgnored private var activeCheckpoint: DetectionCheckpoint?

    private func noteProgress() {
        if isRunning, let guid = currentEpisodeGUID {
            jobs.progress(guid, id: jobToken, stage: stage.rawValue, fraction: stageFraction)
        }
        lastProgressAt = .now
        if stalledSince != nil { stalledSince = nil }
    }

    /// Keeps its place if it is already listed: the list is also his line's
    /// order, kept across launches (pass 21).
    private func setUnfinished(_ guid: String, _ on: Bool) { jobs.setOutstanding(guid, on) }

    private func saveLineOrder() { jobs.setWaitingOrder(waitingQueue) }

    /// A job of his that stopped part way and isn't running now.
    func isPaused(_ episode: Episode) -> Bool {
        guard let status = jobs.record(episode.guid)?.status else { return false }
        return [.paused, .interrupted].contains(status) && !isProcessing(episode)
    }

    /// Minutes without progress, for "No progress for 3 min".
    var stalledMinutes: Int? {
        guard let stalledSince else { return nil }
        return max(2, Int(Date().timeIntervalSince(stalledSince) / 60))
    }

    /// How many episodes are left in this batch, not counting the current one.
    var queueRemaining = 0

    private(set) var jobStartedAt: Date?
    /// `ThermalPacing.cooledSeconds()` when this job started: the job's own
    /// time waiting for the phone to cool is the difference (Pass 39).
    @ObservationIgnored private(set) var cooledAtJobStart: Double = 0

    /// Seconds this job has waited for the phone to cool so far.
    func cooledThisJob(now: Date = .now) -> Double {
        jobStartedAt == nil ? 0 : max(0, ThermalPacing.cooledSeconds(now: now) - cooledAtJobStart)
    }

    /// Speculative work for autoplay, held so it can be cancelled the moment
    /// someone asks for something real.
    private var backgroundJob: Task<Void, Never>?

    /// Expected seconds for each step of the job running now. Reported
    /// (23 Sep, more than once): the bar raced through transcription and then
    /// sat for most of the job on "Finding ads" — the weights were fixed and
    /// had transcription as the longest step. His phone's timing log says the
    /// opposite: per hour of audio, transcribing ≈ 75 s and finding ads
    /// ≈ 350 s. A step with nothing to do (the transcript or the download is
    /// already there) now weighs nothing.
    private(set) var stagePlan: [Stage: Double] = [:]
    private var stageStartedAt: Date?

    static func plan(for episode: Episode, rates: StepRates = .fallback) -> [Stage: Double] {
        let hours = max(0.1, episode.duration / 3600)
        return [
            .downloading: episode.isDownloaded ? 0 : rates.download * hours,
            .transcribing: episode.hasTranscript ? 0 : rates.transcribe * hours,
            .detecting: rates.detect * hours,
            .analyzing: 6 * hours,
            .saving: 2,
        ]
    }

    /// Pass 30 (his request: "more detailed and accurate time left for each
    /// step and overall"): seconds per audio hour for each step, from this
    /// phone's own timing log — finding ads per finder, since the reader
    /// takes seconds and an open model minutes.
    struct StepRates: Equatable {
        var download = 25.0
        var transcribe = 75.0
        var detect = 350.0
        static let fallback = StepRates()

        @MainActor static func measured(engine: String, modelName: String?) -> StepRates {
            let entries = TimingLog.shared.entries.filter { $0.audioSeconds > 600 }
            func median(_ values: [Double]) -> Double? {
                guard !values.isEmpty else { return nil }
                let sorted = values.sorted()
                return sorted[sorted.count / 2]
            }
            var rates = StepRates()
            if let t = median(entries.compactMap { e in e.transcribeSeconds.map { $0 / e.audioSeconds * 3600 } }) {
                rates.transcribe = t
            }
            let finder: String
            let fallback: Double
            switch engine {
            case AdFinderChoice.coreAI.rawValue: finder = "coreAI"; fallback = 600
            case AdFinderChoice.model.rawValue: finder = "model"; fallback = 900
            case AdFinderChoice.cpu.rawValue: finder = "model"; fallback = 1_500
            case AdFinderChoice.apple.rawValue: finder = "apple"; fallback = 450
            default: finder = "reader"; fallback = 20
            }
            let same = entries.filter { $0.finder?.finder == finder && (modelName == nil || $0.finder?.modelName == modelName) }
            rates.detect = median(same.suffix(8).map { $0.detectSeconds / $0.audioSeconds * 3600 }) ?? fallback
            return rates
        }
    }

    private func planned(_ stage: Stage) -> Double {
        stagePlan.isEmpty ? stage.weight * 600 : (stagePlan[stage] ?? 0)
    }

    /// Expected seconds for a step not yet started (pass 30).
    func plannedSeconds(_ stage: Stage) -> Double { planned(stage) }

    /// Seconds left in the step under way (pass 30): while an open model
    /// reads, from the parts it has done (each part takes about as long as
    /// the last ones did); otherwise from the step's own pace once it has
    /// moved, or as planned before that.
    func secondsLeftInStep(now: Date = .now) -> Double? {
        guard isRunning, stage != .idle else { return nil }
        let monitor = LocalJudgeMonitor.shared
        if stage == .detecting, monitor.isRunning, monitor.windowsTotal > 0 {
            let left = Double(monitor.windowsTotal - monitor.windowsDone)
            if monitor.windowsDone >= 1, let started = monitor.firstPartStartedAt,
               let lastEnded = monitor.lastPartEndedAt {
                let perPart = lastEnded.timeIntervalSince(started) / Double(monitor.windowsDone)
                // Pass 39: the clock stops while the phone cools — waiting
                // is not the part getting done.
                var intoThisPart = now.timeIntervalSince(lastEnded)
                if let wait = ThermalPacing.wait { intoThisPart = max(0, min(intoThisPart, wait.since.timeIntervalSince(lastEnded))) }
                return max(perPart * 0.1 * min(1, left), perPart * left - intoThisPart)
            }
            return planned(stage) * (1 - stageFraction)
        }
        var current = planned(stage) * (1 - stageFraction)
        if let started = stageStartedAt, stageFraction > 0.08 {
            let elapsed = now.timeIntervalSince(started)
            current = elapsed / stageFraction * (1 - stageFraction)
        }
        return max(0, current)
    }

    /// Weighted by the time each step is expected to take for this episode.
    var overallFraction: Double {
        guard stage != .idle else { return 0 }
        let total = Stage.ordered.reduce(0) { $0 + planned($1) }
        guard total > 0 else { return 0 }
        let done = Stage.ordered.prefix(while: { $0 != stage }).reduce(0) { $0 + planned($1) }
        return min(1, (done + planned(stage) * stageFraction) / total)
    }

    /// Time left: the rest of this step at the pace it is going (or as
    /// planned, early on), plus the steps still to come as planned.
    var etaSeconds: Double? {
        guard let current = secondsLeftInStep() else { return nil }
        let later = Stage.ordered.drop(while: { $0 != stage }).dropFirst().reduce(0) { $0 + planned($1) }
        let eta = current + later
        return eta > 1 ? eta : nil
    }

    var stageDescription: String? { stage == .idle ? nil : stage.label }

    enum Stage: String, Hashable {
        case idle, downloading, transcribing, detecting, analyzing, saving

        /// The order the job really runs them in. Measuring ran before
        /// finding ads but was listed after it, so the bar jumped to ~98 %
        /// while measuring and fell back to ~20 % when finding ads began —
        /// on the Lock Screen too, where iOS reads a falling bar as a stuck
        /// job (pass 20, his 24 Sep diagnostics).
        static let ordered: [Stage] = [.downloading, .transcribing, .analyzing, .detecting, .saving]

        var label: String {
            switch self {
            case .idle:         return ""
            case .downloading:  return "Downloading audio"
            case .transcribing: return "Transcribing on device"
            case .detecting:    return "Finding ads"
            case .analyzing:    return "Measuring silence and loudness"
            case .saving:       return "Saving results"
            }
        }

        /// Rough share of total wall time. Transcription dominates.
        var weight: Double {
            switch self {
            case .idle:         return 0
            case .downloading:  return 0.11
            case .transcribing: return 0.52
            case .detecting:    return 0.25
            case .analyzing:    return 0.08
            case .saving:       return 0.04
            }
        }

        var number: Int { (Stage.ordered.firstIndex(of: self) ?? 0) + 1 }
        static var count: Int { ordered.count }
    }

    private let transcriber = TranscriptionService()
    private let detector = AdDetector()
    private var modelContext: ModelContext?
    private var settings: AppSettings?

    /// Pass 93: gets the library ready when background work starts before the first screen has (`LaunchSetup`).
    /// Returns nil once it is, else why it isn't. Set by the app at launch.
    @ObservationIgnored var prepareLibrary: (@MainActor () async -> String?)?
    /// Where each background window is recorded; tests use their own.
    @ObservationIgnored var windowLog: BackgroundWindowLog = .shared
    /// What has been done since launch, and the episodes worked on in the open window.
    @ObservationIgnored private var tally = BackgroundWindow.Work()
    @ObservationIgnored private var touched = Set<String>()
    @ObservationIgnored private var openWindow: (id: UUID, before: BackgroundWindow.Work, charging: Bool)?

    /// Nil when there is a library to work on, else why not. Everything that can run before the first screen asks this.
    private func libraryProblem() async -> String? {
        if modelContext != nil { return nil }
        guard let prepareLibrary else { return "the library wasn’t set up" }
        if let problem = await prepareLibrary() { return problem }
        return modelContext == nil ? "the library wasn’t set up" : nil
    }

    /// Held for the length of a job so iOS doesn't suspend the app the moment
    /// it is backgrounded. Without this, minimising the app mid-transcription
    /// froze the progress bar until you came back — the work had simply been
    /// stopped, not slowed.
    private var backgroundAssertion: UIBackgroundTaskIdentifier = .invalid
    /// True while the app is in the background with a job running.
    ///
    /// Read by nothing that can act on it, and that is the honest state of
    /// affairs rather than an oversight: once iOS suspends the process there
    /// is no code running to bail out with. What it is good for is telling
    /// the truth afterwards — a job that stops while this is set stopped
    /// because the system stopped it, not because it failed.
    private(set) var wasBackgrounded = false

    func configure(context: ModelContext, settings: AppSettings) {
        let first = self.modelContext == nil
        self.modelContext = context
        self.settings = settings
        if removalObserver == nil {
            removalObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { [weak self] _ in
                if Thread.isMainThread { MainActor.assumeIsolated { self?.stopIfRemoved() } }
                else { Task { @MainActor in self?.stopIfRemoved() } }
            }
        }
        if worker == nil { BackgroundWork.reportUncleanExit() }
        // Pass 63: what the Reader should learn from is gathered and learned
        // soon after launch, not only when the library's upkeep finds the
        // phone idle (screenshot and test runs learn nothing).
        if first, !DemoData.isEnabled {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(12))
                self?.startReaderLearning()
            }
        }
    }

    @ObservationIgnored private var removalObserver: (any NSObjectProtocol)?

    /// Pass 93: the show was unfollowed while its episode was being worked on. The job used to run to its end, minutes of
    /// downloading and reading for an episode no longer in the library. Those still in line are dropped at their turn (`process`).
    private func stopIfRemoved() {
        guard isRunning, let episode = currentEpisode, episode.wasRemoved else { return }
        currentJob?.cancel()
    }

    /// Leaves nothing behind that would bring a removed episode's job back.
    private func forgetRemoved(_ guid: String) {
        setUnfinished(guid, false)
        dropPrep(guid)
        BackgroundLog.shared.note("Its show is no longer in your library, so its job was dropped")
    }

    // MARK: - Staying alive in the background

    private func beginAssertion() {
        guard backgroundAssertion == .invalid else { return }
        backgroundAssertion = UIApplication.shared.beginBackgroundTask(
            withName: "PodSkipper.processing"
        ) { [weak self] in
            // iOS is about to reclaim the time. Give it back before it is
            // taken, otherwise the app is killed rather than suspended —
            // here and now, not on a later turn of the main queue (pass 22):
            // iOS allows about a second after this handler, and a busy main
            // thread could miss it. The handler runs on the main thread.
            MainActor.assumeIsolated { self?.endAssertion() }
        }
    }

    private func endAssertion() {
        guard backgroundAssertion != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundAssertion)
        backgroundAssertion = .invalid
    }

    /// Called from the scene-phase observer in `RootView`.
    ///
    /// A background assertion buys around thirty seconds — nowhere near enough
    /// for an hour of transcription. So when the app goes away mid-job we also
    /// ask the scheduler to run the processing task as soon as it is willing,
    /// with no power requirement, so the work resumes on its own rather than
    /// waiting for you to reopen the app.
    func applicationDidEnterBackground() {
        AdDetector.inBackground = true
        CoreAIInFlight.setAway(true)
        // Written now, not every eighth answer: iOS may end the app while
        // it is away, and every answer on disk is one not asked again.
        activeCheckpoint?.save()
        jobs.flush()
        stopMaintenance()
        // Catching up is only while the app stays open.
        stopModelCatchUp()
        let percent = Int(overallFraction * 100)
        // Work the app gave itself (getting Up Next ready) does not carry on
        // in the background unless something is playing — the app is awake
        // for the audio then anyway, and the next episode needs it. Otherwise
        // it stops cleanly here, keeping its transcript and answers, and
        // starts again when he is back.
        if isRunning, currentOrigin == .automatic, !PlayerEngine.shared.isPlaying {
            BackgroundLog.shared.note("Left the app: automatic job stopped at \(stage.label) \(percent)% (resumes when you're back)")
            cancelCurrentJob()
            cancelBackgroundWork()
        }
        guard isRunning || !unfinishedJobs.isEmpty else { return }
        if isRunning {
            wasBackgrounded = true
            BackgroundLog.shared.note("Left the app with \(currentOrigin == .user ? "your" : "an automatic") job running: \(stage.label) \(percent)%")
            startPrepIfUseful()
        }
        // Before the 30-second grace runs out, not after (pass 22).
        KeepAwake.shared.update(wanted: BackgroundWork.hisWorkOutstanding)
        // A job he started: if iOS pauses it, the processing window picks it
        // up again as soon as the system is willing, plugged in or not.
        if currentOrigin == .user || !unfinishedJobs.isEmpty {
            Self.scheduleNext(soon: true)
        }
    }

    func applicationWillEnterForeground() {
        AdDetector.inBackground = false
        CoreAIInFlight.setAway(false)
        UserDefaults.standard.removeObject(forKey: BackgroundWork.awayKey)
        // Time away doesn't count towards "no progress" while the model was
        // what iOS held back; anything else stuck while away still counts.
        // Nor does time the app was suspended (the watchdog didn't tick).
        if stage == .detecting || Date().timeIntervalSince(watchdogTickAt) > 30 { lastProgressAt = .now }
        if wasBackgrounded {
            let limited = JobHeartbeat.shared.takeRateLimited()
            // Pass 23: how many answers the model actually gave while away,
            // so the next file says what iOS allows a locked phone.
            let away = JobHeartbeat.shared.takeAwayCounts()
            BackgroundLog.shared.note("Back in the app: " + (isRunning ? "\(stage.label) \(Int(overallFraction * 100))%" : "no job running")
                                      + (limited > 0 ? " · \(Diagnostics.systemName) made the model wait \(limited)×" : "")
                                      + (away.answered + away.refused > 0
                                         ? " · while away the model answered \(away.answered), refused \(away.refused)" : ""))
        }
        wasBackgrounded = false
        jobs.clearRetryDelays()
        // His job, still going: ask again to be allowed to carry on after
        // the next time he leaves (the last permission may have ended).
        if isRunning, currentOrigin == .user { BackgroundWork.shared.workStarted() }
        resumeUnfinished()
        catchUpModelReads()
    }

    // MARK: - Public entry points

    /// Process one episode end to end.
    ///
    /// One job at a time. Find Ads Again used to call straight in here and
    /// run beside a job already going — the one iOS had paused, or the one
    /// the processing window had started — so two jobs shared one progress
    /// bar, one model and one answer cache, and the second sat at 0 % on
    /// step 3 (his report, 23 Sep). Now a second call waits its turn.
    func process(_ episode: Episode, origin: Origin = .automatic) async {
        guard modelContext != nil, settings != nil else { return }
        // Pass 76: a show he excluded from ad skipping is only searched when
        // he asks (Find Ads, the line). Every automatic path ends here.
        guard origin == .user || !episode.isExcludedFromAdSkipping else { return }
        let guid = episode.guid
        let queued = waitingQueue.contains(guid)
        // Queue order is checked again after taking the shared resource: a
        // benchmark or cancelled worker may still own it while this job waits.
        let coordinator = resources
        let lease: HeavyWorkCoordinator.Lease
        while true {
            while isRunning || (queued ? headOfLine != guid : headOfLine != nil) {
                if Task.isCancelled || (queued && !waitingQueue.contains(guid)) { return }
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard !Task.isCancelled, !queued || waitingQueue.contains(guid) else { return }
            if let retryAfter = jobs.record(guid)?.retryAfter, retryAfter > .now {
                try? await Task.sleep(for: .milliseconds(300))
                continue
            }
            stopMaintenance()
            stopModelCatchUp()
            styleTask?.cancel()
            let acquired: HeavyWorkCoordinator.Lease
            do {
                acquired = try await coordinator.acquire(owner: "episode:" + guid,
                    priority: origin == .user ? .user : .preparation)
            } catch { return }
            if Task.isCancelled || (queued && !waitingQueue.contains(guid)) {
                coordinator.release(acquired)
                return
            }
            if isRunning || (queued ? headOfLine != guid : headOfLine != nil) {
                coordinator.release(acquired)
                continue
            }
            lease = acquired
            break
        }
        // The lease lasts until the real worker exits, including after the UI's
        // four-second Stop timeout. It cannot overlap the replacement worker.
        defer { coordinator.release(lease) }
        guard !episode.wasRemoved else { forgetRemoved(guid); return }
        // Claimed before anything is awaited, so a second caller woken in
        // the same moment sees the slot taken.
        guard let record = jobs.begin(guid, title: episode.title, origin: origin.rawValue,
                                      selection: selectedEngine()) else {
            BackgroundLog.shared.note(jobs.storageError ?? "This job is paused or stopped; resume or retry it explicitly.")
            return
        }
        let token = record.id
        jobToken = token
        stopMaintenance()
        stopModelCatchUp()
        isRunning = true
        currentOrigin = origin
        ReaderPacing.refresh()
        currentEpisodeTitle = episode.title
        currentEpisodeGUID = episode.guid
        currentEpisode = episode
        waitingQueue.removeAll { $0 == guid }
        currentCredit = origin == .user ? (prepCredit.removeValue(forKey: guid) ?? 0) : 0
        let chosen = record.selection ?? selectedEngine()
        stagePlan = Self.plan(for: episode, rates: .measured(engine: chosen.engine, modelName: chosen.modelName))
        steps = [:]
        adFreeNote = nil
        finderPhase = nil
        finderRuntimeStatus = nil
        finderNote = nil
        JobHeartbeat.shared.startJob()
        jobStartedAt = Date()
        cooledAtJobStart = ThermalPacing.cooledSeconds()
        lastProgressAt = .now
        stalledSince = nil
        if worker == nil { beginAssertion() }
        if origin == .user {
            markStopped(guid, false)
            setUnfinished(episode.guid, true)
            if worker == nil {
                BackgroundWork.shared.workStarted()
                ProcessingActivityController.shared.jobStarted()
            }
        }
        BackgroundLog.shared.note("Started (\(origin == .user ? "you" : "automatic")): \(episode.title)")
        if worker == nil { startWatchdog(token) }
        let job = Task { @MainActor [weak self] () -> Void in
            guard let self else { return }
            await self.run(episode, origin: origin, token: token)
        }
        currentJob = job
        await withTaskCancellationHandler {
            await job.value
        } onCancel: {
            job.cancel()
        }
    }

    /// Screenshot runs only: a job that has stopped moving, or one iOS
    /// paused, drawn without running anything (the demo library has no audio).
    func simulateForScreenshots(stalled episode: Episode) {
        guard DemoData.isEnabled else { return }
        isRunning = true
        currentOrigin = .user
        currentEpisodeTitle = episode.title
        currentEpisodeGUID = episode.guid
        currentEpisode = episode
        stagePlan = Self.plan(for: episode)
        stage = .transcribing
        stage = .analyzing
        stage = .detecting
        stageFraction = 0.02
        adFreeNote = "No ads added on download were found"
        JobHeartbeat.shared.startJob()
        JobHeartbeat.shared.setPhase("Checking 4 finds in context")
        jobStartedAt = Date().addingTimeInterval(-600)
        stalledSince = Date().addingTimeInterval(-180)
    }

    func simulateForScreenshots(line: [String], paused: String) {
        guard DemoData.isEnabled else { return }
        waitingQueue = line
        batchTotal = line.count + 1
        batchDone = 0
        // Queued jobs are also outstanding in the persisted job model.
        // Replacing that projection with only the paused sample removes them.
        jobs.setOutstanding(paused, true)
    }

    func simulateForScreenshots(paused episode: Episode) {
        guard DemoData.isEnabled else { return }
        unfinishedJobs = [episode.guid]
    }

    /// Writes the answers given so far to disk (iOS is about to pause the app).
    func saveCheckpointNow() {
        activeCheckpoint?.save()
        jobs.flush()
    }

    /// Stops the job running now at its next step. Its transcript and its
    /// answers so far are kept.
    func cancelCurrentJob() {
        activeCheckpoint?.save()
        currentJob?.cancel()
    }

    /// Restart, for a job that stopped moving: the old one is cancelled and,
    /// if it doesn't wind down within a few seconds (a call that never
    /// returns), abandoned — it can no longer touch the progress bar. The new
    /// one keeps the transcript and every answer already saved.
    func restart(_ episode: Episode) async {
        BackgroundLog.shared.note("Restarted by you at \(stage.label) \(Int(overallFraction * 100))%")
        CoreAICrashGuard.forget(episode: episode.guid)
        guard isProcessing(episode) else {
            await processNow(episode)
            return
        }
        let guid = episode.guid
        let oldToken = jobToken
        // While the old job winds down, its own task and the "resume
        // unfinished" pass it triggers must not start this episode again:
        // that second run was then abandoned as if it were the old one, and
        // a third started (Pass29Tests reproduced his phone's log).
        restarting.insert(guid)
        cancelCurrentJob()
        let deadline = Date().addingTimeInterval(6)
        while isRunning, jobToken == oldToken, Date() < deadline { try? await Task.sleep(for: .milliseconds(200)) }
        if isRunning, jobToken == oldToken { endJob(oldToken, abandoned: true) }
        // Pass 29 (his 5 Oct phone): Restart used to call `process` directly
        // while the old job's own task, and the "resume unfinished" pass,
        // could each start the same episode again. Two runs of one episode
        // left one of them waiting forever behind the other, the Activity bar
        // gone, the episode stuck on "Waiting" and Find Ads doing nothing.
        // Now the old task is cancelled and forgotten, and the restart goes
        // through the line like every other start, at the front.
        userTasks[guid]?.cancel()
        userTasks[guid] = nil
        userTaskTokens[guid] = nil
        var line = waitingQueue.filter { $0 != guid }
        line.insert(guid, at: 0)
        waitingQueue = line
        markStopped(guid, false)
        setUnfinished(guid, true)
        let task = scheduleUserJob(episode)
        restarting.remove(guid)
        await task.value
    }

    /// Episodes being restarted right now (see `restart`).
    @ObservationIgnored private var restarting = Set<String>()

    /// Picks up his jobs that stopped part way, one after another, when the
    /// app is open (or in the system's processing window).
    func resumeUnfinished(inBackground: Bool = false) {
        guard restarting.isEmpty, !isRunning, !pausedLine.isPaused, jobs.storageError == nil, (worker != nil || !DemoData.isEnabled), let context = modelContext,
              worker != nil || inBackground || UIApplication.shared.applicationState != .background else { return }
        // Restore the interrupted head ahead of jobs that were merely queued.
        // Appending it to the old waiting list would silently change the order.
        let pending = unfinishedJobs
        if waitingQueue != pending { waitingQueue = pending }
        if batchTotal == 0 { batchTotal = pending.count }
        for guid in pending where userTasks[guid] == nil {
            var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
            descriptor.fetchLimit = 1
            // Dropped only when the episode is gone, not when the library couldn't be read just now (Pass 93).
            let found: [Episode]
            do { found = try context.fetch(descriptor) } catch { continue }
            guard let episode = found.first else {
                setUnfinished(guid, false)
                continue
            }
            BackgroundLog.shared.note("Resuming your job: \(episode.title)")
            // Marked before the task starts, so a second call in the same
            // moment doesn't start it twice. All of them join the line at once, in the order he started them.
            if !waitingQueue.contains(guid) { enqueue(guid) }
            _ = scheduleUserJob(episode)
        }
    }

    /// Every fifteen seconds while a job runs: has anything moved? Only with
    /// the app on screen — in the background iOS sets the pace.
    private func startWatchdog(_ token: UUID) {
        watchdog?.cancel()
        watchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard let self, self.jobToken == token, self.isRunning else { return }
                self.watchdogTickAt = .now
                // Away from the app only the model's waits are iOS's doing;
                // a transcript or a download that stops moving is stuck
                // wherever he is (pass 20: one sat at 21 % for 8 min while
                // he went in and out of the app, and nothing noticed).
                let away = UIApplication.shared.applicationState != .active
                // A window of the on-device model can take minutes; it
                // reports per window, not per second.
                let modelReading = self.stage == .detecting && LocalJudgeMonitor.shared.isRunning
                if self.waitingForConnection || (away && self.stage == .detecting) || modelReading {
                    self.lastProgressAt = .now
                    continue
                }
                let last = max(self.lastProgressAt, JobHeartbeat.shared.last)
                if Date().timeIntervalSince(last) > Self.stallLimit, self.stalledSince == nil {
                    self.stalledSince = last
                    BackgroundLog.shared.note("No progress for 2 min at \(self.stage.label) \(Int(self.overallFraction * 100))% — offered Restart")
                }
            }
        }
    }

    /// Clears the shared state when a job ends — only if it is still this
    /// job's.
    private func endJob(_ token: UUID, abandoned: Bool = false) {
        guard jobToken == token else { return }
        if let guid = currentEpisodeGUID {
            jobs.finish(guid, id: token, status: .interrupted,
                        reason: abandoned ? "Waiting for the interrupted worker to finish stopping" : "Work was interrupted; completed stages are kept")
        }
        if abandoned { jobToken = UUID() }
        if currentOrigin == .user { batchDone = min(batchTotal, batchDone + 1) } else { Self.automaticEndedAt = .now }
        currentCredit = 0
        stopping = false
        pausing = false
        isRunning = false
        currentOrigin = nil
        currentEpisodeTitle = nil
        currentEpisodeGUID = nil
        currentEpisode = nil
        stage = .idle
        stageFraction = 0
        stalledSince = nil
        jobStartedAt = nil
        currentJob = nil
        watchdog?.cancel()
        watchdog = nil
        endAssertion()
        if worker != nil {
            Task { @MainActor [weak self] in self?.resumeUnfinished() }
            return
        }
        // A real job just finished; pick up anything that was waiting.
        // Not from inside the speculative loop itself, which carries on
        // with its own list.
        if backgroundJob == nil, !deferredSpeculative.isEmpty {
            let waiting = deferredSpeculative
            deferredSpeculative = []
            Task { @MainActor [weak self] in self?.enqueueBackground(waiting) }
        } else if backgroundJob == nil {
            // Finishing a job can change what "the next two" are ready
            // for; ask again rather than waiting for the next episode.
            Task { @MainActor in PrepareAhead.shared.refresh() }
        }
        // The next of his paused jobs, if any; then any episode read while
        // locked, now that nothing else is running (task 05).
        Task { @MainActor [weak self] in
            self?.resumeUnfinished()
            self?.catchUpModelReads()
        }
    }

    /// The job itself, run in its own task so it can be cancelled.
    private func run(_ episode: Episode, origin: Origin, token: UUID) async {
        guard let context = modelContext, let settings else { endJob(token); return }
        let guid = episode.guid
        touched.insert(guid)
        defer {
            endJob(token)
            if episode.wasRemoved { forgetRemoved(guid) }
        }
        if let worker {
            do {
                try await worker(episode, token)
                try Task.checkCancellation()
                if jobs.finish(guid, id: token, status: .completed) { tally.finished += 1 }
            } catch is CancellationError {
                jobs.finish(guid, id: token, status: .interrupted, reason: "Work was interrupted")
            } catch {
                if triesReaderAgain(error, episode, token: token, origin: origin) { return }
                jobs.finish(guid, id: token, status: .failed, reason: error.localizedDescription)
            }
            return
        }
        // These tasks overlap stages within this job, but the heavy-work lease
        // must outlive them even when a stage throws or Stop abandons the UI.
        var cleanup: [Task<Void, Never>] = []
        await runSteps(episode, origin: origin, token: token, context: context, settings: settings) {
            cleanup.append($0)
        }
        for task in cleanup { await task.value }
    }

    private func runSteps(_ episode: Episode, origin: Origin, token: UUID,
                          context: ModelContext, settings: AppSettings,
                          registerCleanup: (Task<Void, Never>) -> Void) async {
        do {
            // Being got ready ahead of its turn (pass 20): let that finish
            // rather than make the same transcript twice.
            await joinPrep(episode.guid)
            try Task.checkCancellation()

            // Find Ads Again on an episode whose audio has since been
            // removed: the transcript and everything measured from the audio
            // are stored, so only the ad finding runs again (his rule: a
            // finished transcript is never redone). Episodes fingerprinted
            // before pass 18 have no stored measurements and download.
            let hasAudio = episode.analysableFileURL != nil
            if !hasAudio, episode.producedSpansData != nil, let reusable = await Self.reusableTranscript(for: episode) {
                stage = .transcribing
                stageFraction = 1
                let seconds = try await detectAndSave(episode, segments: reusable, silences: episode.silenceRanges,
                                                      inserted: episode.insertedSpans, produced: episode.producedSpans,
                                                      context: context, settings: settings)
                finished(episode, origin: origin, audioSeconds: reusable.last?.end ?? episode.duration,
                         transcribe: nil, analyze: nil, detect: seconds, thermalAtStart: Diagnostics.thermalName,
                         adFree: nil, context: context)
                return
            }

            // 1. Download
            if episode.analysableFileURL == nil {
                episode.processingState = .downloading
                stage = .downloading
                stageFraction = 0
                let filename = try await download(episode)
                guard !episode.wasRemoved else {
                    try? FileManager.default.removeItem(at: FileStore.episodesDirectory.appendingPathComponent(filename))
                    throw CancellationError()
                }
                try Task.checkCancellation()
                if episode.isVideo {
                    // Video is streamed, never kept: the audio is pulled out
                    // and the video file is deleted in the same step.
                    let audio = try await VideoAudio.keepOnlyAudio(of: filename)
                    episode.localFilename = audio
                    episode.extractedAudioFilename = audio
                } else {
                    episode.localFilename = filename
                    FileIndex.insert(filename)
                }
                LibraryTotals.shared.invalidate()
                context.saveOrReport()
            }
            guard let mediaURL = episode.analysableFileURL else { return }

            // A video's audio track has to come out before anything can read
            // it. AVAudioFile cannot open an mp4, so without this step every
            // video episode would fail at the first line of transcription.
            // The export copies the existing track rather than re-encoding,
            // so it is quick, and it only ever happens once per episode.
            if episode.isVideo, episode.extractedAudioFilename.map(FileIndex.contains) != true,
               let filename = episode.localFilename {
                let audioName = MediaExtractor.audioFilename(for: filename)
                do {
                    episode.extractedAudioFilename =
                        try await MediaExtractor.extractAudio(from: mediaURL, named: audioName)
                    context.saveOrReport()
                } catch {
                    throw error
                }
            }
            guard let fileURL = episode.analysableFileURL else { return }

            // The ad-free comparison (pass 17) only needs the download, and
            // its first answer can take a while (Simplecast prepares the
            // stored file on first request), so it runs alongside
            // transcription and is waited for just before the ads are found.
            // Audio MP3s only: the original download, not an extracted track.
            // Everything below that needs no model may already have been done
            // while the previous job waited on the model (pass 20).
            // Pass 93: or by an earlier window that iOS cut short (`StageResults`).
            let kept = StageResults.load(episode.guid, audio: mediaURL)
            var ready = prepared.removeValue(forKey: episode.guid)
            if let kept, ready?.adFree == nil || ready?.produced == nil {
                ready = Prepared(inserted: kept.adFree?.inserted ?? [], produced: kept.produced ?? ready?.produced,
                                 adFree: kept.adFree ?? ready?.adFree)
            }
            let adFreeJob: Task<AdFreeCopy.Outcome, Never>? = settings.useAdFreeCopy && !episode.isVideo && ready?.adFree == nil
                ? Task { [enclosure = episode.audioURL, feed = episode.podcast?.feedURL ?? "",
                          show = episode.podcast?.title ?? "", title = episode.title, stated = episode.duration] in
                    await AdFreeCopy.compare(fileURL: mediaURL, enclosure: enclosure, feedURL: feed,
                                             showTitle: show, episodeTitle: title, statedDuration: stated)
                  }
                : nil
            defer { adFreeJob?.cancel() }
            if let adFreeJob { registerCleanup(Task { _ = await adFreeJob.value }) }

            // 4b. Audio that plays again (pass 18, research stage 2): this
            // episode's fingerprints against the show's last two episodes and
            // itself — themes, promos, produced ads, reads used twice — found
            // exactly with no model. About five seconds of one core an hour,
            // off the main thread, alongside transcription.
            let showKey = episode.podcast?.feedURL ?? episode.podcast?.title ?? ""
            let printJob: Task<[AdPrints.Produced], Never>? = ready?.produced != nil ? nil : Task.detached(priority: .utility) {
                [guid = episode.guid, fileURL] in
                let found = Self.repeatedAudio(fileURL: fileURL, showKey: showKey, guid: guid)
                if !Task.isCancelled { StageResults.keep(guid, audio: mediaURL) { $0.produced = found } }
                return found
            }
            defer { printJob?.cancel() }
            if let printJob { registerCleanup(Task { _ = await printJob.value }) }

            // Chapters live in the audio file, so this is the first moment
            // we can read them.
            await ChapterService.extract(for: episode, context: context)
            try Task.checkCancellation()

            // 2. Transcribe — unless this episode already has a transcript.
            //
            // Transcription is the expensive step by a wide margin: an hour of
            // audio is minutes of work, and every run used to redo it from
            // nothing. That is what made a job interrupted by iOS suspending
            // the app feel like it had achieved nothing, and what made
            // changing the sensitivity and pressing Find Ads again cost
            // another full pass over the file.
            //
            // The transcript is saved on the episode as soon as it exists. If
            // it is there and it reaches the end of the audio, reuse it: the
            // words do not change, only what we decide about them does.
            stage = .downloading
            stageFraction = 1

            episode.processingState = .transcribing
            stage = .transcribing
            stageFraction = 0

            // For Settings → Diagnostics: seconds per stage on this phone.
            let thermalAtStart = Diagnostics.thermalName
            var transcribeSeconds: Double?
            var analyzeSeconds: Double?

            let segments: [TranscriptSegment]
            var reusedTranscript = false
            if let reusable = await Self.reusableTranscript(for: episode) {
                segments = reusable
                reusedTranscript = true
                stageFraction = 1
            } else {
                let throttle = ProgressThrottle { [weak self] p in
                    guard let self, self.jobToken == token, self.isRunning else { return }
                    self.stageFraction = p
                }
                let timer = Diagnostics.Interval.begin("Transcribe")
                // Resumable (cloud task 03): an interrupted run keeps what it
                // transcribed and the next run carries on from there.
                let checkpointKey = episode.guid
                segments = try await transcriber.transcribe(fileURL: fileURL, checkpointKey: checkpointKey) { throttle.report($0) }
                transcribeSeconds = timer.end()
                // Joining and encoding a two-hour transcript is tens of
                // thousands of lines; done here it held the main thread for a
                // visible moment. Off it, then back to set the fields.
                let lines = segments.map { TimedLine(text: $0.text, start: $0.start, end: $0.end,
                                                      words: $0.words.isEmpty ? nil : $0.words) }
                let (text, data) = await Task.detached(priority: .utility) {
                    (lines.map(\.text).joined(separator: " "), try? JSONEncoder().encode(lines))
                }.value
                episode.transcriptText = text
                episode.storeTranscript(lines, encoded: data)   // drops the text again once the file is written
                context.saveOrReport()
            }

            try Task.checkCancellation()
            // 3. Detect ads
            stage = .transcribing
            stageFraction = 1
            // Speculative work steps aside here, between stages, when someone
            // presses Find Ads on something else. See `processNow`.
            try Task.checkCancellation()

            // 3. Measure silence and loudness, before detection rather than
            // after it. The detector snaps each cut to the nearest measured
            // pause, which is what stops a skip clipping the syllable either
            // side of it — so it needs these first.
            var silences: [ClosedRange<Double>] = []
            // Measured already on an earlier run of this same file: the
            // pauses don't change, so Find Ads Again doesn't read every
            // sample again.
            let stored = reusedTranscript ? episode.silenceRanges : []
            if !stored.isEmpty {
                silences = stored
            } else if settings.analyzeSilence {
                episode.processingState = .analyzing
                stage = .analyzing
                stageFraction = 0
                // Off the main thread. This reads every sample of the file and
                // used to run right here on the main actor, which is most of
                // why scrolling stuttered while ads were being found.
                let throttle = ProgressThrottle { [weak self] p in
                    guard let self, self.jobToken == token, self.isRunning else { return }
                    self.stageFraction = p
                }
                let timer = Diagnostics.Interval.begin("Analyze")
                let analysis = await Task.detached(priority: .utility) {
                    try? AudioAnalyzer.analyze(fileURL: fileURL, progress: { throttle.report($0) })
                }.value
                analyzeSeconds = timer.end()
                if let analysis {
                    silences = analysis.silences
                    episode.storeSilence(analysis.silences)
                    episode.normalizationGain = analysis.normalizationGain
                }
                try Task.checkCancellation()
                stageFraction = 1
            }

            // 4. The ad-free copy (pass 17, decision 2): where the host
            // stitched ads into this download, to the frame, with no model.
            // Audio MP3s only; the original download, not an extracted track.
            var inserted: [InsertedSpan] = []
            var adFree: AdFreeCopy.Outcome?
            if let adFreeJob {
                episode.processingState = .detecting
                stage = .detecting
                stageFraction = 0
                // Waited for at most two minutes from here. It asks a server
                // about a hundred small questions; on a bad connection that
                // could hold the job at 0 % indefinitely, and the ads are
                // still found without it (by the fingerprints and the model).
                let waitStarted = Date()
                // No measured work is available while the host prepares its
                // copy. Keep the bar still and show the real waiting reason.
                adFreeNote = "Checking the host's comparison copy"
                let outcome = await withTaskGroup(of: AdFreeCopy.Outcome?.self) { group in
                    group.addTask { await adFreeJob.value }
                    // Ends the comparison after two minutes, or at once if
                    // this job is cancelled (awaiting a task's value doesn't
                    // stop by itself).
                    group.addTask {
                        try? await Task.sleep(for: .seconds(120))
                        adFreeJob.cancel()
                        return nil
                    }
                    var result: AdFreeCopy.Outcome?
                    for await value in group {
                        if let value { result = value; group.cancelAll() }
                    }
                    return result ?? AdFreeCopy.Outcome()
                }
                if Date().timeIntervalSince(waitStarted) > 119, outcome.inserted.isEmpty {
                    BackgroundLog.shared.note("Ad-free comparison took over 2 min; carried on without it")
                }
                try Task.checkCancellation()
                StageResults.keep(episode.guid, audio: mediaURL) { $0.adFree = outcome }
                adFree = outcome
                inserted = episode.keepBreaks(outcome.inserted, policyVersion: outcome.policyVersion, file: mediaURL)
                stageFraction = Self.adFreeShare
                adFreeNote = inserted.isEmpty
                    ? "No ads added on download were found"
                    : "Found \(inserted.count) ad break\(inserted.count == 1 ? "" : "s") the host added on download"

                if outcome.isDefinitiveForVideo {
                    episode.videoAlignmentData = try? JSONEncoder().encode(outcome.alignmentSpans)
                }
            } else if let ready {
                adFree = ready.adFree
                inserted = episode.keepBreaks(ready.inserted, policyVersion: ready.adFree?.policyVersion, file: mediaURL)
                if let comparison = ready.adFree, comparison.isDefinitiveForVideo {
                    episode.videoAlignmentData = try? JSONEncoder().encode(comparison.alignmentSpans)
                }
            }
            let produced = (await printJob?.value) ?? ready?.produced ?? []
            episode.producedSpansData = try? JSONEncoder().encode(produced)

            // 5. Classify and save.
            try Task.checkCancellation()
            let detectSeconds = try await detectAndSave(episode, segments: segments, silences: silences,
                                                        inserted: inserted, produced: produced,
                                                        context: context, settings: settings)
            finished(episode, origin: origin, audioSeconds: segments.last?.end ?? episode.duration,
                     transcribe: transcribeSeconds, analyze: analyzeSeconds, detect: detectSeconds,
                     thermalAtStart: thermalAtStart, adFree: adFree, context: context)

        } catch let error where error is CancellationError || Task.isCancelled {
            guard jobToken == token, !episode.wasRemoved else { return }   // removed: `run` forgets it
            let stoppedAt = "\(stage.label) \(Int(stageFraction * 100))%"
            jobs.finish(episode.guid, id: token, status: .interrupted, reason: "Work was interrupted; completed stages are kept")
            // Stepped aside for a job someone asked for, or paused. Not a
            // failure: the transcript, if it got that far, is already saved,
            // and so are the answers; both are reused.
            episode.processingState = .notStarted
            context.saveOrReport()
            BackgroundLog.shared.note("Stopped part way at \(stoppedAt) (kept for next time): \(episode.title)")
        } catch {
            guard jobToken == token, !episode.wasRemoved else { return }
            // Away from the app, an error is iOS's doing more often than the
            // episode's (pass 21b: "avfaudio error 561277293" 25 s after he
            // locked the phone mid-transcription, and the job he'd started
            // was simply marked Failed). His job pauses instead: tried again
            // in 20 s, twice, then when he's back in the app.
            let away = wasBackgrounded || UIApplication.shared.applicationState != .active
            if triesReaderAgain(error, episode, token: token, origin: origin) {
                context.saveOrReport()
                return
            }
            if origin == .user, away {
                jobs.finish(episode.guid, id: token, status: .interrupted, reason: error.localizedDescription)
                let guid = episode.guid
                episode.processingState = .notStarted
                context.saveOrReport()
                let tries = awayRetries[guid, default: 0]
                if tries < 2 {
                    awayRetries[guid] = tries + 1
                    BackgroundLog.shared.note("Hit an error while you were away (\(error.localizedDescription)); trying again in 20 s: \(episode.title)")
                    if !waitingQueue.contains(guid) {
                        waitingQueue.insert(guid, at: 0)
                        batchTotal += 1
                    }
                    jobs.deferRetry(guid, until: .now.addingTimeInterval(20))
                } else {
                    jobs.deferRetry(guid, until: .distantFuture)
                    BackgroundLog.shared.note("Paused after repeated errors while you were away (\(error.localizedDescription)); carries on when you open PodSkipper: \(episode.title)")
                }
                return
            }
            jobs.finish(episode.guid, id: token, status: .failed, reason: error.localizedDescription)
            episode.processingState = .failed
            episode.processingError = error.localizedDescription
            CountsCache.invalidate(episode.podcast)
            context.saveOrReport()
            setUnfinished(episode.guid, false)
            BackgroundLog.shared.note("Failed: \(error.localizedDescription)")
            // Away from the app: say so, and make the tap land on this episode.
            if UIApplication.shared.applicationState != .active {
                let message = error.localizedDescription
                Task {
                    await NotificationService.notifyJobProblem(
                        episode, title: "Couldn't find the ads",
                        body: "\(message) Tap to see where it's up to and try again.")
                }
            }
        }
    }

    /// Pass 98: how long after the ad reader didn't open it is tried again.
    static var readerRetryDelay: TimeInterval = 60

    /// The ad reader didn't open: nothing to do with the episode, so it isn't marked Failed until two more tries have
    /// gone the same way. The transcript is kept. False for any other error, or once those tries are used up.
    private func triesReaderAgain(_ error: Error, _ episode: Episode, token: UUID, origin: Origin) -> Bool {
        guard case AdDetectorError.readerDidNotOpen(let why) = error else { return false }
        BackgroundLog.shared.note("The ad reader didn't open: \(why)")
        let guid = episode.guid, tries = awayRetries[guid, default: 0]
        guard tries < 2 else { return false }
        awayRetries[guid] = tries + 1
        jobs.finish(guid, id: token, status: .interrupted, reason: error.localizedDescription)
        episode.processingState = .notStarted
        let delay = Self.readerRetryDelay
        jobs.deferRetry(guid, until: .now.addingTimeInterval(delay))
        if origin == .user {
            if !waitingQueue.contains(guid) {
                waitingQueue.insert(guid, at: 0)
                batchTotal += 1
            }
        } else {
            Task { [weak episode] in
                try? await Task.sleep(for: .seconds(delay))
                if let episode, !episode.wasRemoved { enqueueBackground([episode]) }
            }
        }
        BackgroundLog.shared.note("Trying again in a minute: \(episode.title)")
        return true
    }

    /// Episodes an earlier version marked Failed for that reason (29 Dec): waiting again, not failed.
    func clearUnopenedReaderFailures(_ context: ModelContext) {
        let old: String? = "PodSkipper's ad reader didn't load. Reinstall the app."
        guard let failed = try? context.fetch(FetchDescriptor<Episode>(predicate: #Predicate { $0.processingError == old })), !failed.isEmpty else { return }
        for episode in failed {
            episode.processingState = .notStarted
            episode.processingError = nil
            jobs.permitRetry(episode.guid)
            CountsCache.invalidate(episode.podcast)
        }
        context.saveOrReport()
        BackgroundLog.shared.note("\(failed.count) episode\(failed.count == 1 ? "" : "s") the ad reader hadn't opened for: waiting again, not failed")
    }

    /// What follows a job that went through: its timing for Diagnostics,
    /// skipping in the episode playing now, publishing if the show does.
    private func finished(_ episode: Episode, origin: Origin, audioSeconds: Double,
                          transcribe: Double?, analyze: Double?, detect: Double,
                          thermalAtStart: String, adFree: AdFreeCopy.Outcome?, context: ModelContext) {
        guard jobs.finish(episode.guid, id: jobToken, status: .completed) else { return }
        tally.finished += 1
        setUnfinished(episode.guid, false)
        StageResults.remove(episode.guid)
        awayRetries[episode.guid] = nil
        if origin == .user { ProcessingActivityController.shared.noteFinished(episode) }
        Self.learnPrints(from: episode)
        // How each ad was delivered, if iOS lets Apple's model answer now
        // (pass 25: after the job, never inside it).
        classifyMissingStyles([episode])
        let foreground = UIApplication.shared.applicationState == .active
        let lowest = BackgroundWork.shared.takeLowestFreeMB()
        let unanswered = JobHeartbeat.shared.unansweredSummary
        let skipped = JobHeartbeat.shared.skippedForLimit
        BackgroundLog.shared.note("Finished \(foreground ? "on screen" : "in the background"): \(episode.title)"
                                  + (lowest.map { " · least memory left while away \($0) MB" } ?? "")
                                  + " · heat \(Diagnostics.thermalName)"
                                  + " · " + (lastFinderRun ?? ModelFinder.Run(finder: "reader")).logLine(totalSeconds: detect)
                                  + (unanswered.count > 0 ? " · \(unanswered.count) questions the model never answered (\(unanswered.reasons))" : ""))
        let battery = UIDevice.current.batteryState
        TimingLog.shared.record(ProcessingTiming(
            date: .now,
            show: episode.podcast?.title ?? "",
            episode: episode.title,
            audioSeconds: audioSeconds,
            transcribeSeconds: transcribe,
            analyzeSeconds: analyze,
            detectSeconds: detect,
            thermalAtStart: thermalAtStart,
            thermalAtEnd: Diagnostics.thermalName,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            onPower: battery == .charging || battery == .full,
            foreground: foreground,
            device: Diagnostics.deviceModel,
            build: BuildInfo.commit,
            adFree: adFree,
            detectorVersion: AdDetector.version,
            relabel: false,
            stitchedSeconds: episode.cleanDuration > 0 ? max(0, audioSeconds - episode.cleanDuration) : nil,
            cutSeconds: episode.adSegments.filter { $0.userVerdict != .notAnAd }.reduce(0) { $0 + $1.duration },
            skippedQuestions: skipped,
            finder: lastFinderRun))

        // Listening to it right now: start skipping straight away, rather
        // than on the next load.
        if PlayerEngine.shared.currentEpisode?.guid == episode.guid {
            PlayerEngine.shared.refreshSkipRanges()
        }
        // The show publishes itself: straight into its feed, not already
        // in it, only once there is a feed to put it in.
        if let show = episode.podcast, show.autoPublish, show.publishedFeedURL != nil,
           episode.publishedURL == nil, R2Credentials.isConfigured {
            PublishQueue.shared.configure(context: context, resume: false)
            PublishQueue.shared.enqueue([episode], automatically: true)
        }
        // Finished while he was away: say so, as Apple's own apps do for a
        // long job, and let the tap land on it.
        // (Not when the model couldn't run: that has its own notification.)
        if origin == .user, !foreground, !episode.modelPending {
            let body = "\(episode.title) is ready to play without them."
            Task {
                await NotificationService.notifyJobProblem(episode, title: "Ads found", body: body)
            }
        }
    }

    /// This episode's fingerprints against the show's last two episodes,
    /// itself, and the recordings known from every show (pass 19): a spot
    /// learned on one show is found by its sound on another. No model.
    nonisolated static func repeatedAudio(fileURL: URL, showKey: String, guid: String) -> [AdPrints.Produced] {
        guard let landmarks = try? AdPrints.landmarks(fileURL: fileURL) else { return [] }
        let previous = AdPrints.previous(show: showKey, excluding: guid)
        var found = AdPrints.produced(in: landmarks, previous: previous)
        found += AdPrints.Library.matches(in: landmarks, excludingSource: guid).map {
            AdPrints.Produced(start: $0.start, end: $0.end, acrossEpisodes: true,
                              known: $0.negative ? nil : $0.kind, negative: $0.negative,
                              evidenceProvenance: $0.provenance, evidencePolicyVersion: $0.evidencePolicyVersion)
        }
        AdPrints.remember(landmarks, show: showKey, guid: guid)
        return found.sorted { $0.start < $1.start }
    }

    /// Teaches the cross-show library (`AdPrints.Library`) the recordings in
    /// this episode that are certainly ads or promos: stitched in at download
    /// (found by the ad-free comparison), or produced repeats the model called
    /// an ad or a promotion. Off the main thread; the episode's fingerprints
    /// are the ones kept for the show's next episode.
    nonisolated static func learnPrints(from episode: Episode) {
        let show = episode.podcast?.feedURL ?? episode.podcast?.title ?? ""
        let guid = episode.guid
        let certain = episode.adSegments.compactMap { s -> (Double, Double, String, AdPrints.Library.Provenance)? in
            guard s.userVerdict != .notAnAd, s.canApplyAutomatically, [.ad, .crossPromo].contains(s.kind),
                  s.insertedAtDownload || s.evidenceText.contains(SegmentEvidence.repeatedAudio.rawValue) else { return nil }
            return (s.start, s.end, s.kind.rawValue, s.isReviewed ? .userCorrection : .currentAutomatic)
        }
        guard !certain.isEmpty else { return }
        Task.detached(priority: .background) {
            guard let landmarks = AdPrints.stored(show: show, guid: guid) else { return }
            for (start, end, kind, provenance) in certain {
                AdPrints.Library.add(landmarks.slice(start...end), show: show, source: guid, kind: kind,
                                    provenance: provenance, evidencePolicyVersion: AdPrints.Library.currentEvidencePolicyVersion)
            }
        }
    }

    /// His verdict on a cut, into the library: a confirmed ad is learned as
    /// one; "not an ad" is kept as a negative, so that recording is never cut
    /// by fingerprint again. Only while the episode's fingerprints are still
    /// kept (the show's last three episodes).
    nonisolated static func learnVerdict(_ verdict: UserVerdict, on segment: AdSegment, in episode: Episode) {
        guard verdict != .unreviewed, segment.end - segment.start >= 8 else { return }
        let show = episode.podcast?.feedURL ?? episode.podcast?.title ?? ""
        let guid = episode.guid, range = segment.start...segment.end
        let kind = segment.kind.rawValue, negative = verdict == .notAnAd
        Task.detached(priority: .background) {
            guard let landmarks = AdPrints.stored(show: show, guid: guid) else { return }
            AdPrints.Library.add(landmarks.slice(range), show: show, source: guid, kind: kind, negative: negative,
                                provenance: .userCorrection, evidencePolicyVersion: AdPrints.Library.currentEvidencePolicyVersion)
        }
    }

    /// Finding the ads in a transcript already in hand, and saving them.
    /// Shared by a full job and by a re-label (D22), which skips the
    /// download and the transcription. Returns the seconds it took.
    ///
    /// Anything the listener has had a say in — rejected, confirmed, edited,
    /// added or locked — is kept exactly as they left it, and a new finding
    /// over the same stretch is not made. Only cuts nobody has touched are
    /// replaced.
    private func detectAndSave(_ episode: Episode, segments: [TranscriptSegment],
                               silences: [ClosedRange<Double>], inserted: [InsertedSpan],
                               produced: [AdPrints.Produced] = [],
                               context: ModelContext, settings: AppSettings,
                               quiet: Bool = false, finder: FinderRequest = .chosen) async throws -> Double {
        // A quiet re-label shows nothing: no progress bar, no "Finding ads"
        // on the row. The episode stays ready throughout.
        // Carries on from the ad-free comparison's share rather than falling
        // back to 0 (pass 20: the bar never moves backwards).
        let base = !quiet && stage == .detecting ? min(Self.adFreeShare, stageFraction) : 0
        if !quiet {
            episode.processingState = .detecting
            stage = .detecting
            stageFraction = base
        }
        let evidenceDuration = episode.audioFileLength > 0 ? episode.audioFileLength : episode.duration
        let produced = AdPrints.detectionEvidence(produced, duration: evidenceDuration)
        let selection = (!quiet ? jobs.record(episode.guid)?.selection : nil) ?? selectedEngine()
        let known = episode.podcast?.knownSponsors ?? []
        // Every thumbs-up and thumbs-down the listener has given on this
        // show, handed to the model as worked examples.
        let corrections = episode.podcast?.corrections ?? []
        // Task 05: the reader always runs first; the on-device model after
        // it when it's the chosen finder. The bar is shared between them:
        // the reader's seconds, then the model's windows.
        let wantsModel = selection.enabled != false && (finder == .modelFull
            || (finder == .chosen && selection.engine == AdFinderChoice.model.rawValue))
        let wantsCoreAI = selection.enabled != false && finder == .chosen && selection.engine == AdFinderChoice.coreAI.rawValue
        // Pass 63: a CPU model chosen in Find Ads With reads on screen and off.
        let wantsCPU = selection.enabled != false && finder == .chosen && selection.engine == AdFinderChoice.cpu.rawValue
        // Pass 32: read the Core AI catalog first (see `ensureLoaded`).
        if wantsCoreAI { await CoreAIModelLibrary.shared.ensureLoaded() }
        let coreAIReady = CoreAIModelLibrary.shared.entry(for: selection.modelID ?? CoreAIModelLibrary.shared.selectedID).map {
            CoreAIModelLibrary.shared.isDownloaded($0)
        } ?? false
        let selectedMLX = selection.modelID.flatMap { id in LocalModelSpec.all.first { $0.id == id } }
        let mlxDisk = wantsModel && selectedMLX != nil
            ? await ModelStore.readDisk(for: selectedMLX!, manifest: nil) : nil
        try Task.checkCancellation()
        let mlxReady = mlxDisk?.manifest != nil && mlxDisk?.remainingBytes == 0
        let readerShare = (wantsModel && mlxReady) || (wantsCoreAI && coreAIReady) || (wantsCPU && CPUReading.isReady) ? 0.1 : 1.0
        let progressToken = jobToken
        lastFinderRun = nil
        lastModelParts = []
        lastModelProposed = []
        lastModelAnswer = ""
        let thermalAtStart = Diagnostics.thermalName
        let detectThrottle = ProgressThrottle { [weak self] p in
            if !quiet, let self, self.jobToken == progressToken, self.isRunning { self.stageFraction = max(self.stageFraction, base + (1 - base) * readerShare * p) }
        }
        // SponsorBlock's labels for this episode's YouTube upload, when
        // there is one: places to read closely, never cuts in themselves.
        var hints: [ClosedRange<Double>] = []
        if !quiet, let show = episode.podcast, !show.youtubeChannel.isEmpty {
            let videos = await YouTubeLink.recentVideos(channelID: show.youtubeChannel)
            if let video = YouTubeLink.match(episodeTitle: episode.title, episodeNumber: episode.episodeNumber,
                                             isBonus: episode.isBonus, showTitle: show.title,
                                             published: episode.publishedAt, in: videos) {
                episode.youtubeVideoID = video.id
                if episode.videoSourceRaw.isEmpty { episode.videoSourceRaw = VideoSourceResolver.Source.youtube.rawValue }
                let labels = await SponsorBlockHints.labels(videoID: video.id)
                hints = SponsorBlockHints.hints(labels, audioDuration: episode.duration, videoDuration: video.duration)
            }
        }
        // Answers already given for this episode, if an earlier run was
        // stopped part way (the screen locked, the phone got warm): reused
        // rather than asked again. See `DetectionCheckpoint`.
        //
        // Always this episode's own answers. It used to be skipped when
        // another job still held the shared cache — the job iOS had paused —
        // so the new one saved nothing, and the old one cleared the cache
        // from under it when it ended. Now each job installs its own, and
        // only the job that installed it takes it away.
        let checkpoint = DetectionCheckpoint(guid: episode.guid)
        let owner = UUID()
        AdDetector.replyCache = checkpoint.cache
        cacheOwner = owner
        if !quiet { activeCheckpoint = checkpoint }
        var done = false
        defer {
            if !done { checkpoint.save() }
            if cacheOwner == owner {
                AdDetector.replyCache = nil
                cacheOwner = nil
            }
            if activeCheckpoint === checkpoint { activeCheckpoint = nil }
        }
        // Pass 27: "Apple Intelligence" as the finder brings back the
        // detector that asks Apple's on-device model about each stretch (the
        // pre-pass-25 path). iOS limits that model in the background on
        // battery; when it isn't available at all, the reader runs instead.
        //
        // Pass 27b (his phone, 30 Sep): with Apple Intelligence it finished
        // on screen and locked on the charger, but unplugged and locked iOS
        // held its model back and the job sat at "Finding ads 23 %" until
        // iOS paused it. No entitlement lifts that for a sideload. So off
        // screen on battery the reader (the full process, proven locked on
        // battery) finds the ads now, and Apple Intelligence reads the
        // episode again when he next opens the app.
        let wantsApple = (finder == .chosen && selection.engine == AdFinderChoice.apple.rawValue)
            || finder == .appleFull
        let appleWhyNot = wantsApple ? AdDetector.availability() : nil
        let battery = UIDevice.current.batteryState
        let onPower = battery == .charging || battery == .full
        let appleLater = wantsApple && appleWhyNot == nil && finder != .appleFull
            && UIApplication.shared.applicationState != .active && !onPower
        let useApple = wantsApple && appleWhyNot == nil && !appleLater
        let previousTuning = SegmentDetector.tuning
        SegmentDetector.tuning.ownReader = !useApple
        defer { SegmentDetector.tuning = previousTuning }
        let detectTimer = Diagnostics.Interval.begin("Detect")
        let detection = try await detector.detectSentences(
            segments: segments,
            silences: silences,
            knownSponsors: known,
            corrections: corrections,
            globalCorrections: GlobalCorrections.all,
            showTitle: episode.podcast?.title ?? "",
            episodeTitle: episode.title,
            showNotes: episode.episodeDescription,
            audioDuration: episode.duration,
            minimumConfidence: settings.minimumConfidence,
            padding: settings.boundaryPadding,
            hints: hints,
            inserted: inserted.map { $0.start...$0.end },
            produced: produced
        ) { [detectThrottle] p in detectThrottle.report(p) }
        // A cancelled job's model calls come back empty; what it found is
        // not a result and must not replace the cuts already saved.
        try Task.checkCancellation()
        // Nor must a re-label the model didn't fully answer (pass 22). His
        // 28 Sep results: 2 Bears "What Percent Gay Are You?" re-labelled
        // at 11:36, in the background, lost both of its sponsor breaks
        // (Manscaped + DraftKings at 12:06, Hims + BetterHelp at 26:57 —
        // "This episode is sponsored by…", read in full), both of which the
        // lab finds on the same episode. A question the model doesn't answer
        // leaves its stretch read by nobody, which reads as "no ad". The
        // earlier cuts stay, and the episode is marked done so it isn't
        // asked about again in a loop; the log says what happened.
        // (Pass 25: the own reader asks Apple's model nothing, so a job can
        // no longer finish half-answered as a "quick check".)
        let unanswered = JobHeartbeat.shared.unansweredSummary
        if quiet, unanswered.count > 0, !episode.adSegments.isEmpty {
            BackgroundLog.shared.note("Re-labelling kept the earlier cuts: the model didn't answer \(unanswered.count) questions (\(unanswered.reasons)) — \(episode.title)")
            episode.detectorVersion = AdDetector.version
            context.saveOrReport()
            return detectTimer.end()
        }
        let readerAds = detection.segments
        // Pass 64: the Reader's show probability per sentence, for the
        // model cut check's conversation veto (this job's episode only).
        readerShow = (episode.guid, detection.readerShow)
        // Both answers are kept, whoever's cuts are saved.
        episode.readerSegmentsData = ModelFinder.encode(readerAds)
        var ads = readerAds
        var sponsors = detection.sponsors
        var run = ModelFinder.Run(finder: useApple ? "apple" : "reader")
        if let appleWhyNot {
            run.failure = "Apple Intelligence isn't available: \(appleWhyNot)"
            if !quiet { finderNote = "Using the reader — " + appleWhyNot }
        }

        if wantsModel || wantsCoreAI || wantsCPU {
            let read: (cuts: [DetectedSegment]?, run: ModelFinder.Run)
            if wantsCPU {
                read = try await readWithCPU(
                    episode, segments: segments, readerAds: readerAds, inserted: inserted,
                    produced: produced, hints: hints, silences: silences, settings: settings, quiet: quiet,
                    checkpoint: checkpoint
                ) { [weak self] p in
                    guard !quiet, let self, self.jobToken == progressToken, self.isRunning else { return }
                    self.stageFraction = max(self.stageFraction, base + (1 - base) * (readerShare + (1 - readerShare) * p))
                }
            } else if wantsCoreAI {
                read = try await readWithCoreAI(
                    episode, segments: segments, readerAds: readerAds, inserted: inserted,
                    produced: produced, hints: hints, silences: silences, settings: settings, quiet: quiet,
                    selection: selection, checkpoint: checkpoint
                ) { [weak self] p in
                    guard !quiet, let self, self.jobToken == progressToken, self.isRunning else { return }
                    self.stageFraction = max(self.stageFraction, base + (1 - base) * (readerShare + (1 - readerShare) * p))
                }
            } else {
                read = try await readWithModel(
                    episode, segments: segments, readerAds: readerAds,
                    inserted: inserted, produced: produced, hints: hints,
                    silences: silences, settings: settings,
                    forceFull: finder == .modelFull, quiet: quiet, selection: selection, checkpoint: checkpoint
                ) { [weak self] p in
                    guard !quiet, let self, self.jobToken == progressToken, self.isRunning else { return }
                    self.stageFraction = max(self.stageFraction, base + (1 - base) * (readerShare + (1 - readerShare) * p))
                }
            }
            try Task.checkCancellation()
            run = read.run
            // Pass 32 (his 7 Oct LoS and Bad Friends runs): when the chosen
            // engine fails — it crashed, couldn't load, or couldn't answer —
            // and this episode already has a result a model or Apple
            // Intelligence found, that result stays. The reader's answer from
            // this attempt is kept in the attempt log, not put over it.
            // Pass 43 (his 19 Oct phone): stays *for now*. Unless the model
            // can't be started at all (not downloaded, turned off), the
            // episode still owes it its read — when PodSkipper is open again,
            // or, after two closures, when he taps Find Ads Again — and
            // isn't called finished. Off screen it keeps the earlier result
            // too, rather than the reader's.
            if read.cuts == nil, finder == .chosen,
               let earlier = Self.lastGoodAttempt(for: episode.guid) {
                run.keptEarlier = earlier.method
                let failedName = selection.modelName ?? run.modelName ?? "The chosen model"
                let owed = Self.stillOwed(run)
                episode.modelPending = owed != .no
                episode.needsFullModelRead = false
                if owed == .automatically {
                    ModelFinder.owe(episode.guid)
                    if run.deferred == true {
                        // Leaving the app isn't one of the model's tries.
                        modelCatchUpTried.remove(episode.guid)
                        ModelFinder.setCatchUpTries(episode.guid, max(0, ModelFinder.catchUpTriesSoFar(episode.guid) - 1))
                    }
                } else {
                    ModelFinder.settle(episode.guid)
                }
                let when = earlier.date.formatted(date: .abbreviated, time: .shortened)
                switch owed {
                case .automatically:
                    episode.finderNote = "Kept the result from \(earlier.method) (\(when)) for now: \(failedName) " + (run.deferred == true
                        ? "reads it when PodSkipper is open on screen."
                        : "couldn't finish this time (\(run.failure ?? "no answer")); it tries again when PodSkipper is open.")
                case .waitsForYou:
                    episode.finderNote = "Kept the result from \(earlier.method) (\(when)) for now: \(run.failure ?? failedName + " is waiting for you")."
                case .no:
                    episode.finderNote = "Kept the result from \(earlier.method) (\(when)): \(failedName) couldn't run — \(run.failure ?? "no answer")."
                }
                if !quiet { finderNote = episode.finderNote }
                BackgroundLog.shared.note("Kept the earlier \(earlier.method) result" + (owed == .no ? "" : " for now")
                                          + ": \(failedName) couldn't run (\(run.failure ?? "no answer")) — \(episode.title)")
                lastFinderRun = run
                episode.processingState = .ready
                episode.processingError = nil
                episode.detectorVersion = AdDetector.version
                try context.save()
                done = true
                // Pass 43: answers the owed read can start from stay.
                if episode.modelPending { checkpoint.save() } else { checkpoint.discard() }
                let seconds = detectTimer.end()
                recordAttempt(episode, run: run, readerAds: readerAds, saved: [], seconds: seconds,
                              audioSeconds: segments.last?.end ?? episode.duration, thermalAtStart: thermalAtStart)
                return seconds
            }
            if let cuts = read.cuts {
                ads = cuts
                sponsors = Array(Set(sponsors + cuts.filter { $0.kind == .ad && !$0.sponsor.isEmpty }.map(\.sponsor))).sorted()
                episode.modelVersion = ModelFinder.version
                episode.needsFullModelRead = run.mode == ModelFinder.Mode.fast.rawValue
                episode.modelPending = false
                ModelFinder.settle(episode.guid)
                ModelFinder.setCatchUpTries(episode.guid, nil)
                if !quiet { finderNote = run.mode == ModelFinder.Mode.fast.rawValue
                    ? "On-device model: fast check while locked; a full read follows when you open PodSkipper"
                    : "On-device model: read in full" }
            } else if run.deferred == true, finder != .modelFull {
                // Off screen (pass 27): the reader's cuts now, the model's read
                // when he next opens the app. Not a failure, so no notification.
                episode.modelPending = true
                episode.needsFullModelRead = false
                // Pass 30: owed, and read again as a job when he's back.
                // Leaving the app isn't one of the model's tries.
                ModelFinder.owe(episode.guid)
                modelCatchUpTried.remove(episode.guid)
                ModelFinder.setCatchUpTries(episode.guid, max(0, ModelFinder.catchUpTriesSoFar(episode.guid) - 1))
                // Pass 30 (his 5 Oct question): the chosen model can't read
                // off screen; on the charger Apple Intelligence can, so it
                // finds the ads now instead of the reader alone. (Locked on
                // battery iOS holds Apple's model back — pass 27b — so the
                // reader's cuts stand there.)
                if finder == .chosen, UIApplication.shared.applicationState != .active, onPower,
                   AdDetector.availability() == nil {
                    if !quiet { finderNote = "Apple Intelligence for now; \(selection.modelName ?? "the chosen model") when you're back" }
                    BackgroundLog.shared.note("Off screen on the charger: Apple Intelligence finds the ads now; \(selection.modelName ?? "the chosen model") reads it when you're back — \(episode.title)")
                    SegmentDetector.tuning.ownReader = false
                    let apple = try await detector.detectSentences(
                        segments: segments, silences: silences, knownSponsors: known, corrections: corrections,
                        globalCorrections: GlobalCorrections.all, showTitle: episode.podcast?.title ?? "",
                        episodeTitle: episode.title, showNotes: episode.episodeDescription,
                        audioDuration: episode.duration, minimumConfidence: settings.minimumConfidence,
                        padding: settings.boundaryPadding, hints: hints,
                        inserted: inserted.map { $0.start...$0.end }, produced: produced
                    ) { [detectThrottle] p in detectThrottle.report(p) }
                    SegmentDetector.tuning.ownReader = true
                    try Task.checkCancellation()
                    ads = apple.segments
                    sponsors = apple.sponsors
                    run.finder = "apple"
                }
            } else if finder == .modelFull {
                // Catching up and it still couldn't run: the cuts it has
                // stay as they are, and it's tried again another time.
                lastFinderRun = run
                context.saveOrReport()
                return detectTimer.end()
            } else if run.waitsForYou == true {
                // Pass 43: owed, but only when he asks (see readWithCoreAI).
                episode.modelPending = true
                episode.needsFullModelRead = false
                ModelFinder.settle(episode.guid)
                BackgroundLog.shared.note("Using the reader's cuts for now: \(run.failure ?? "the chosen model is waiting for you") — \(episode.title)")
            } else if run.attempts > 0 {
                // Tried three times and failed: the reader's cuts for now,
                // re-checked when he opens the app. Pass 43: owed, so the
                // check happens (it was marked, and never asked for again).
                episode.modelPending = true
                episode.needsFullModelRead = false
                ModelFinder.owe(episode.guid)
                BackgroundLog.shared.note("Using the reader's cuts for now: the on-device model failed \(run.attempts)× (\(run.failure ?? "unknown")) — \(episode.title)")
                if UIApplication.shared.applicationState != .active {
                    Task { await NotificationService.notifyReaderForNow(episode) }
                }
            }
        } else if finder == .readerOnly, episode.modelVersion > 0, !episode.modelPending {
            // A new reader re-labelling in the background: the model's cuts
            // stay; only the reader's own answer is brought up to date.
            episode.detectorVersion = AdDetector.version
            try context.save()
            done = true
            checkpoint.discard()
            return detectTimer.end()
        }
        // Pass 62 (his request: the off-screen order explicit, and a model
        // read rather than the Reader alone): Apple Intelligence is held
        // back off screen on battery, so the chosen CPU model reads now,
        // from the Reader's cuts (which stay); Apple Intelligence still
        // reads it again when he's back (below).
        if appleLater, CPUReading.isAvailable,
           let cpu = try await readOffScreenOnCPU(episode, segments: segments, readerAds: readerAds, inserted: inserted,
                                                  produced: produced, hints: hints, silences: silences, settings: settings,
                                                  forceFull: false, quiet: quiet, checkpoint: checkpoint, progress: { _ in }),
           let cuts = cpu.cuts {
            try Task.checkCancellation()
            ads = cuts
            sponsors = Array(Set(sponsors + cuts.filter { $0.kind == .ad && !$0.sponsor.isEmpty }.map(\.sponsor))).sorted()
            run = cpu.run
            episode.modelVersion = ModelFinder.version
        }
        if !run.byModel {
            episode.modelVersion = 0
            // Pass 30: Core AI too. Only MLX was counted here, so a Core AI
            // read put off until he came back cleared its own "read it
            // later" mark at once (his #956, 5 Oct: modelPending false).
            if !(wantsModel || wantsCoreAI || wantsCPU) { episode.modelPending = false; episode.needsFullModelRead = false }
            if !quiet, wantsModel || wantsCoreAI || wantsCPU { finderNote = "Using the reader for now — " + Self.whyNotModel(run) }
        }
        episode.finderNote = Self.finderSummary(run)
        if selection.enabled == false {
            episode.finderNote = "Found by PodSkipper Reader because \(selection.modelName ?? "the selected model") is turned off."
            if !quiet { finderNote = episode.finderNote }
        }
        if appleLater {
            // Read again with Apple Intelligence on screen or on the charger.
            episode.modelPending = true
            let byCPU = run.byModel
            episode.finderNote = byCPU
                ? "Found by \(CPUReading.displayName) for now: Apple Intelligence reads it again when you next open PodSkipper"
                : "Found by the reader for now: Apple Intelligence reads it again when you next open PodSkipper"
            run.deferred = true
            BackgroundLog.shared.note("Locked on battery: \(byCPU ? CPUReading.displayName : "the reader") found the ads; Apple Intelligence reads it again when you next open the app — \(episode.title)")
            if !quiet { finderNote = "Reader now (locked on battery); Apple Intelligence later" }
        }
        lastFinderRun = run

        // What this show advertises carries forward.
        if let show = episode.podcast, !sponsors.isEmpty {
            var merged = Set(show.knownSponsors)
            merged.formUnion(sponsors)
            show.knownSponsors = Array(merged).sorted().suffix(40).map { $0 }
        }

        // Pass 31 (his "fragmentation" report): neighbouring cuts with a gap
        // that is itself not the show — no words, mostly plugs, or the kind
        // of gap he has joined on this show before — become one stretch.
        let bridged = BreakBridge.bridge(ads, lines: segments.map { TimedLine(text: $0.text, start: $0.start, end: $0.end) },
                                         learnedGap: BreakBridge.learnedGap(episode.podcast?.corrections ?? []))
        if !bridged.notes.isEmpty {
            ads = bridged.cuts
            let earlier = lastFinderRun?.checkNotes ?? []
            lastFinderRun?.checkNotes = earlier + bridged.notes
        }

        if !quiet { stage = .saving; stageFraction = 0.5 }
        let kept = episode.adSegments.filter { $0.isReviewed }
        for old in episode.adSegments where !old.isReviewed {
            context.delete(old)
        }
        for (index, ad) in ads.enumerated() {
            let overlapsRejected = kept.contains { $0.start < ad.end && $0.end > ad.start }
            guard !overlapsRejected else { continue }
            let segment = AdSegment(start: ad.start, end: ad.end,
                                    sponsor: ad.sponsor, confidence: ad.confidence,
                                    kind: ad.kind)
            segment.startConfidence = ad.startConfidence
            segment.endConfidence = ad.endConfidence
            segment.evidenceText = ad.evidence.joined(separator: " · ")
            segment.insertedAtDownload = ad.insertedAtDownload
            segment.detailRaw = ad.detail
            // How it was delivered, for the keep-host-read and keep-funny-read
            // switches: read by PodSkipper's own reader along with
            // everything else (pass 25), so it is there however the job ran.
            if ad.kind == .ad {
                if !quiet { stageFraction = 0.5 + 0.4 * Double(index) / Double(max(1, ads.count)) }
                if let style = ad.style {
                    segment.deliveryRaw = style.hostRead ? "host" : "produced"
                    segment.isComedyBit = style.comedyBit
                }
            }
            segment.episode = episode
            context.insert(segment)
        }

        episode.processingState = .ready
        episode.lastProcessedAt = .now
        episode.processingError = nil
        episode.detectorVersion = AdDetector.version
        CountsCache.invalidate(episode.podcast)
        LibraryTotals.shared.invalidate()
        try context.save()
        done = true
        if episode.modelPending { checkpoint.save() } else { checkpoint.discard() }
        let seconds = detectTimer.end()
        recordAttempt(episode, run: run, readerAds: readerAds, saved: ads, seconds: seconds,
                      audioSeconds: segments.last?.end ?? episode.duration, thermalAtStart: thermalAtStart)
        return seconds
    }

    /// Pass 32: the attempt whose result is on the episode now, if a model
    /// or Apple Intelligence found it. Attempts that themselves kept an
    /// earlier result are passed over; a reader result is not "good" in
    /// this sense (it is what a failed attempt would put there anyway).
    static func lastGoodAttempt(for guid: String) -> FinderAttempt? {
        lastGoodAttempt(in: FinderAttemptLog.shared.attempts(for: guid))
    }

    /// Newest first, as the log keeps them.
    nonisolated static func lastGoodAttempt(in attempts: [FinderAttempt]) -> FinderAttempt? {
        for attempt in attempts where attempt.run.keptEarlier == nil {
            return attempt.run.byModel || attempt.run.finder == "apple" ? attempt : nil
        }
        return nil
    }

    /// Pass 43: each other model's newest saved cuts on an episode, newest
    /// attempts first as the log keeps them; the reader's and attempts that
    /// kept an earlier result are no one's vote.
    /// Pass 46: what each model proposed itself, where its check kept it
    /// (`OnDeviceReaderLearner.independent`): its saved cuts carry the
    /// Reader's own stretches and edges, and two saves "agreeing" on those
    /// were the Reader agreeing with itself. Apple Intelligence's attempts
    /// log no proposals and so no longer vote.
    nonisolated static func otherTeachers(_ attempts: [FinderAttempt]) -> [OnDeviceReaderLearner.Teacher] {
        var seen = Set<String>()
        var out: [OnDeviceReaderLearner.Teacher] = []
        for attempt in attempts where attempt.run.keptEarlier == nil && (attempt.run.byModel || attempt.run.finder == "apple") {
            guard seen.insert(attempt.method).inserted else { continue }
            func cuts(_ stored: [ModelFinder.StoredCut]) -> [(start: Double, end: Double, kind: SegmentKind)] {
                stored.map { ($0.start, $0.end, SegmentKind(rawValue: $0.kind) ?? .ad) }
            }
            out.append(OnDeviceReaderLearner.Teacher(
                family: OnDeviceReaderLearner.family(of: attempt.method),
                cuts: OnDeviceReaderLearner.independent(proposed: cuts(attempt.proposedCuts), kept: cuts(attempt.savedCuts)),
                read: nil))
        }
        return out
    }

    /// Pass 46: every stretch any read of the episode called promotional —
    /// the Reader's and every saved cut — which is never taught as the show.
    nonisolated static func claimedStretches(_ attempts: [FinderAttempt]) -> [ClosedRange<Double>] {
        attempts.flatMap { $0.savedCuts + $0.readerCuts }.compactMap { $0.end > $0.start ? $0.start...$0.end : nil }
    }

    /// Pass 46: once for each learner policy and pair of readers, the listener's
    /// corrections and the models' logged reads are handed to the learner
    /// again (`OnDeviceReaderLearner.rebuild`): the 24 corrections were made
    /// before the learner existed and never taught it, and the model-read
    /// labels of the older policy are gone. Off the main thread apart from
    /// reading the episodes' correction logs; at most once per launch.
    @ObservationIgnored private var learnerRebuildStarted = false

    /// Pass 63: at launch, a few seconds after the library is open — not
    /// only inside `maintain()`, which waits for the phone to be idle and
    /// cool with nothing queued.
    func startReaderLearning() {
        guard let context = modelContext else { return }
        rebuildReaderLearningIfNeeded(context: context)
    }

    private func rebuildReaderLearningIfNeeded(context: ModelContext) {
        guard !learnerRebuildStarted else { return }
        learnerRebuildStarted = true
        Task { @MainActor in
            guard await OnDeviceReaderLearner.shared.needsRebuild() else {
                // Pass 63: nothing to gather again, but a training may be due
                // (a head an older trainer rolled back gets its one retry
                // here: this used to return, so it never ran).
                await OnDeviceReaderLearner.shared.trainIfDue()
                return
            }
            // Not "no corrections" when they can't be read: the reader would be taught without them.
            guard let corrected = try? context.fetch(FetchDescriptor<Episode>(predicate: #Predicate { $0.correctionLogData != nil })) else { return }
            let gold = corrected.compactMap { episode -> OnDeviceReaderLearner.GoldRequest? in
                let deltas = CorrectionLedger.deltas(for: episode)
                guard !deltas.isEmpty, episode.hasTranscript else { return nil }
                return OnDeviceReaderLearner.GoldRequest(
                    episode: episode.guid, show: episode.podcast?.title ?? "", title: episode.title,
                    transcriptOnDisk: episode.transcriptOnDisk,
                    inlineTranscript: episode.transcriptOnDisk ? nil : episode.transcriptData, deltas: deltas,
                    current: OnDeviceReaderLearner.CurrentCut.of(episode))
            }
            // Each episode two families read: the newest read's own finds,
            // the others' as `otherTeachers` gives them.
            var silver: [OnDeviceReaderLearner.SilverRequest] = []
            let byEpisode = Dictionary(grouping: FinderAttemptLog.shared.entries.filter { $0.run.byModel && $0.run.keptEarlier == nil },
                                       by: \.guid)
            for (guid, attempts) in byEpisode {
                let newestFirst = attempts.sorted { $0.date > $1.date }
                guard Set(newestFirst.map { OnDeviceReaderLearner.family(of: $0.method) }).count >= 2,
                      let newest = newestFirst.first else { continue }
                let episode = (try? context.fetch(FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })))?.first
                guard let data = TranscriptStore.read(guid) ?? episode?.transcriptData,
                      let lines = try? JSONDecoder().decode([TimedLine].self, from: data), !lines.isEmpty else { continue }
                func cuts(_ stored: [ModelFinder.StoredCut]) -> [(start: Double, end: Double, kind: SegmentKind)] {
                    stored.map { ($0.start, $0.end, SegmentKind(rawValue: $0.kind) ?? .ad) }
                }
                let name = newest.run.modelName ?? newest.method
                silver.append(OnDeviceReaderLearner.SilverRequest(
                    episode: guid, show: newest.show, title: newest.episode, lines: lines,
                    cuts: OnDeviceReaderLearner.independent(proposed: cuts(newest.proposedCuts), kept: cuts(newest.savedCuts)),
                    read: nil, modelScore: ModelBench.shared.score(named: name, coreAI: newest.run.finder == "coreAI"),
                    family: OnDeviceReaderLearner.family(of: name),
                    others: Self.otherTeachers(Array(newestFirst.dropFirst())),
                    inserted: episode?.insertedSpans.map { $0.start...$0.end } ?? [],
                    claimed: Self.claimedStretches(newestFirst)))
            }
            await OnDeviceReaderLearner.shared.rebuild(gold: gold, silver: silver)
        }
    }

    /// Pass 30: this attempt, with the reader's cuts, what the model asked
    /// for and what was saved, into the attempt log for the results export.
    private func recordAttempt(_ episode: Episode, run: ModelFinder.Run, readerAds: [DetectedSegment],
                               saved: [DetectedSegment], seconds: Double, audioSeconds: Double,
                               thermalAtStart: String) {
        func stored(_ cuts: [DetectedSegment]) -> [ModelFinder.StoredCut] {
            guard let data = ModelFinder.encode(cuts) else { return [] }
            return (try? JSONDecoder().decode([ModelFinder.StoredCut].self, from: data)) ?? []
        }
        let method: String
        switch run.finder {
        case "coreAI": method = "Core AI · " + (run.modelName ?? "model")
        case "model": method = "MLX · " + (run.modelName ?? "model")
        case "apple": method = "Apple Intelligence"
        default: method = "PodSkipper reader" + (run.failure.map { " (the chosen model wasn't used: \($0))" } ?? "")
            + (run.keptEarlier.map { " · the episode kept the earlier \($0) result" } ?? "")
        }
        FinderAttemptLog.shared.record(FinderAttempt(
            date: .now, guid: episode.guid, show: episode.podcast?.title ?? "", episode: episode.title,
            method: method, run: run, seconds: seconds, audioSeconds: audioSeconds,
            foreground: UIApplication.shared.applicationState == .active,
            thermalAtStart: thermalAtStart, thermalAtEnd: Diagnostics.thermalName, build: BuildInfo.commit,
            readerCuts: stored(readerAds), proposedCuts: run.byModel ? stored(lastModelProposed) : [],
            parts: run.byModel ? lastModelParts : [], savedCuts: stored(saved),
            answerSample: run.byModel ? lastModelAnswer : ""))
    }

    /// Pass 30: the cut check's verdict on a model read, onto the run and
    /// into the log; the model's labels kept for the attempt log.
    private func noteCheck(_ checked: ModelCutCheck.Outcome, parts: [JudgedPart], lines: [TimedLine],
                           run: inout ModelFinder.Run, episode: Episode, stats: JudgeStats,
                           engineID: String, read: [Range<Int>]?, readerCuts: [DetectedSegment]) {
        // Pass 38: a model that passes its test teaches the reader with the
        // cuts that survived the check (`OnDeviceReaderLearner`, silver).
        let readSeconds = read?.compactMap { range -> ClosedRange<Double>? in
            guard let first = range.first, let last = range.last,
                  lines.indices.contains(first), lines.indices.contains(last) else { return nil }
            return lines[first].start...lines[last].end
        }
        // Pass 43: with the other models' newest cuts on this episode, so it
        // learns only where two families agree. Pass 46: each model's own
        // finds (proposed and kept), not the Reader's additions; nothing
        // anyone marked is taught as the show.
        let earlier = FinderAttemptLog.shared.attempts(for: episode.guid)
        OnDeviceReaderLearner.shared.noteModelReadDetached(OnDeviceReaderLearner.SilverRequest(
            episode: episode.guid, show: episode.podcast?.title ?? "", title: episode.title, lines: lines,
            cuts: OnDeviceReaderLearner.independent(proposed: checked.proposed.map { ($0.start, $0.end, $0.kind) },
                                                    kept: checked.cuts.map { ($0.start, $0.end, $0.kind) }),
            read: readSeconds,
            modelScore: ModelBench.shared.score(engineID),
            family: OnDeviceReaderLearner.family(of: run.modelName ?? engineID),
            others: Self.otherTeachers(earlier),
            inserted: episode.insertedSpans.map { $0.start...$0.end },
            claimed: (checked.cuts + readerCuts).map { $0.start...$0.end } + Self.claimedStretches(earlier)))
        run.checkNotes = checked.notes.isEmpty ? nil : Array(checked.notes.prefix(30))
        run.droppedSeconds = checked.droppedSeconds
        run.promptTokens = stats.promptTokens
        run.generatedTokens = stats.generatedTokens
        run.writeTokensPerSecond = stats.writeTokensPerSecond
        run.loadSeconds = stats.loadSeconds
        run.partReads = stats.partReads.isEmpty ? nil : Array(stats.partReads.prefix(40))
        run.reusedPromptTokens = stats.reusedPromptTokens > 0 ? stats.reusedPromptTokens : nil
        run.cooledSeconds = stats.cooledSeconds > 0 ? stats.cooledSeconds : nil
        run.heatPolicy = stats.heatPolicy.isEmpty ? nil : stats.heatPolicy
        run.heatTimeline = stats.heatTimeline.isEmpty ? nil : stats.heatTimeline
        run.secondsByHeat = stats.secondsByHeat.isEmpty ? nil : stats.secondsByHeat
        run.wastedPromptTokens = stats.wastedPromptTokens > 0 ? stats.wastedPromptTokens : nil
        run.wastedGeneratedTokens = stats.wastedGeneratedTokens > 0 ? stats.wastedGeneratedTokens : nil
        run.classifiedTokensPerMinute = stats.classifiedTokensPerMinute()
        lastModelProposed = checked.proposed
        lastModelAnswer = stats.answerSample
        lastModelParts = parts.compactMap { part in
            guard lines.indices.contains(part.firstLine), lines.indices.contains(part.lastLine) else { return nil }
            return FinderAttempt.Part(firstLine: part.firstLine, lastLine: part.lastLine,
                                      start: lines[part.firstLine].start, end: lines[part.lastLine].end,
                                      label: part.label.rawValue, sponsor: part.sponsor,
                                      confidence: part.confidence, why: String(part.why.prefix(160)))
        }
        if checked.droppedSeconds >= 30 {
            BackgroundLog.shared.note("Cut check: kept \(Int(checked.droppedSeconds)) s of \(run.modelName ?? "the model")'s cuts out (nothing else backed them) — \(episode.title)"
                                      + (checked.notes.first.map { " · " + $0 } ?? ""))
        }
    }

    // MARK: - The on-device model finds the ads (task 05)

    /// Who finds the ads in one `detectAndSave`.
    enum FinderRequest {
        /// The listener's choice (Settings → Find ads with).
        case chosen
        /// Only the reader: a background re-label for a new reader.
        case readerOnly
        /// A full read by the model, whatever the setting: catching up on
        /// an episode read while locked.
        case modelFull
        /// Apple Intelligence reads an episode the reader did while the
        /// phone was locked on battery (pass 27b).
        case appleFull
    }

    /// The model's read of one episode: every line with the app open, the
    /// suspicious stretches (`ModelFinder.fastRanges`) with it in the
    /// background. Up to three tries, a short wait between them, whatever
    /// the error (not enough memory, an answer it couldn't read, needing
    /// the foreground). Nil cuts when it couldn't run.
    private func readWithModel(_ episode: Episode, segments: [TranscriptSegment], readerAds: [DetectedSegment],
                               inserted: [InsertedSpan], produced: [AdPrints.Produced],
                               hints: [ClosedRange<Double>], silences: [ClosedRange<Double>],
                               settings: AppSettings, forceFull: Bool, quiet: Bool, selection: ProcessingEngineSelection,
                               checkpoint: DetectionCheckpoint,
                               progress: @escaping @MainActor (Double) -> Void)
        async throws -> (cuts: [DetectedSegment]?, run: ModelFinder.Run) {
        let runtimeToken = jobToken
        let runtimeGUID = episode.guid
        let runtimeID = UUID()
        finderRuntimeID = runtimeID
        defer {
            if finderRuntimeID == runtimeID { finderRuntimeStatus = nil; finderRuntimeID = nil; finderModelLabel = nil }
        }
        var run = ModelFinder.Run(finder: "reader")
        guard let selectedModel = LocalModelSpec.all.first(where: { $0.id == selection.modelID }) else {
            run.failure = "the selected model is no longer in the library"
            if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
            return (nil, run)
        }
        run.modelName = selectedModel.name
        // Pass 62: the CPU model reads off screen (When Locked or in the
        // Background). Pass 63: never on screen in the MLX model's place —
        // that is its own choice in Find Ads With now (`readWithCPU`).
        if CPUReading.isAvailable,
           UIApplication.shared.applicationState != .active, !SignedEntitlements.backgroundGPU,
           let read = try await readOffScreenOnCPU(episode, segments: segments, readerAds: readerAds, inserted: inserted,
                                                   produced: produced, hints: hints, silences: silences, settings: settings,
                                                   forceFull: forceFull, quiet: quiet, checkpoint: checkpoint, progress: progress) {
            return read
        }
        if !quiet { finderModelLabel = "MLX · " + selectedModel.name }
        let disk = await ModelStore.readDisk(for: selectedModel, manifest: nil)
        try Task.checkCancellation()
        guard disk.manifest != nil, disk.remainingBytes == 0 else {
            run.failure = "isn't downloaded yet"
            if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
            return (nil, run)
        }
        let lines = segments.map { TimedLine(text: $0.text, start: $0.start, end: $0.end) }
        let duration = episode.duration > 0 ? episode.duration : (lines.last?.end ?? 0)
        let evidence = ModelFinder.evidence(inserted: inserted, produced: produced)
        let corrections = ModelFinder.correctionsBlock(episode.podcast?.corrections ?? [])
        let show = episode.podcast?.title ?? "", title = episode.title, notes = episode.plainDescription
        let throttle = ProgressThrottle(progress)
        let statusThrottle = StatusThrottle()
        let started = Date()
        // Pass 27: without Background GPU Access the model runs only with the
        // app on screen (no GPU in the background, and the CPU fallback
        // stalled and was killed on his phone). Off screen, the reader's cuts
        // stand and the episode is read by the model when he next opens
        // PodSkipper. Signed with it, the continued-processing task carries
        // the read on in the background (see LocalJudge).
        func mustWaitForScreen() -> Bool {
            UIApplication.shared.applicationState != .active && !SignedEntitlements.backgroundGPU
        }
        func deferred() -> (cuts: [DetectedSegment]?, run: ModelFinder.Run) {
            run.deferred = true
            run.failure = "needs PodSkipper open on screen; it reads this episode when you next open the app"
            run.seconds = Date().timeIntervalSince(started)
            if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
            return (nil, run)
        }

        // Pass 58: off screen, the CPU copy of Qwen3.5 4B reads instead of
        // leaving the episode for the screen (`readOffScreenOnCPU`).
        func offScreen() async throws -> (cuts: [DetectedSegment]?, run: ModelFinder.Run) {
            if let read = try await readOffScreenOnCPU(episode, segments: segments, readerAds: readerAds, inserted: inserted,
                                                       produced: produced, hints: hints, silences: silences, settings: settings,
                                                       forceFull: forceFull, quiet: quiet, checkpoint: checkpoint, progress: progress) {
                return read
            }
            return deferred()
        }

        for attempt in 1...ModelFinder.attempts {
            try Task.checkCancellation()
            if mustWaitForScreen() { return try await offScreen() }
            if attempt > 1 {
                if !quiet { finderPhase = .retrying(attempt: attempt) }
                try await Task.sleep(for: ModelFinder.retryWait)
                if mustWaitForScreen() { return try await offScreen() }
            }
            // Pass 31 (his 6 Oct report: whole-episode MLX reads were too
            // slow and too hot to finish — Gemma 4 E4B spent 12 min on one
            // LoS episode and never got to the end): the model reads the
            // stretches the reader, the audio and the selling lines flag,
            // not every line. `forceFull` (a catch-up asked for in full)
            // still reads everything.
            let only: [Range<Int>]? = forceFull ? nil
                : ModelFinder.focusRanges(lines: lines, readerCuts: readerAds, duration: duration,
                                          evidence: evidence, hints: hints)
            run.mode = (only == nil ? ModelFinder.Mode.full : ModelFinder.Mode.focused).rawValue
            run.attempts = attempt
            if attempt == 1, let only {
                BackgroundLog.shared.note("\(selectedModel.name) reads \(Int((ModelFinder.share(only, of: lines) * 100).rounded())) % of the transcript: the flagged stretches — \(episode.title)")
            }
            if !quiet { finderPhase = .reading(fast: false) }
            do {
                let report = try await LocalJudge.shared.judgeReport(
                    lines: lines, show: show, title: title, notes: notes, evidence: evidence,
                    only: only, corrections: corrections, model: selectedModel, progress: { throttle.report($0) },
                    status: { [weak self] message in
                        guard statusThrottle.admits(message) else { return }
                        Task { @MainActor in
                            guard !quiet, self?.finderRuntimeID == runtimeID, self?.currentEpisodeGUID == runtimeGUID, self?.jobToken == runtimeToken, self?.isRunning == true else { return }
                            self?.finderRuntimeStatus = message
                        }
                    }, checkpoint: checkpoint)
                if !report.failedLines.isEmpty {
                    throw LocalJudge.JudgeError.someWindowsFailed(found: report.parts, failedLines: report.failedLines)
                }
                run.finder = "model"
                run.modelName = selectedModel.name
                run.failure = nil
                run.windows = report.stats.windows
                run.tokensPerSecond = report.stats.readTokensPerSecond
                run.seconds = Date().timeIntervalSince(started)
                let checked = ModelFinder.checkedCuts(from: report.parts, lines: lines, readerCuts: readerAds,
                                                      inserted: inserted, evidence: evidence, silences: silences,
                                                      padding: settings.boundaryPadding, duration: duration,
                                                      corrections: episode.podcast?.corrections ?? [], globalCorrections: GlobalCorrections.all, readerShow: readerShowSpans(episode))
                noteCheck(checked, parts: report.parts, lines: lines, run: &run, episode: episode, stats: report.stats,
                          engineID: selectedModel.id, read: only, readerCuts: readerAds)
                return (checked.cuts, run)
            } catch {
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                if case LocalJudge.JudgeError.needsForeground = error {
                    BackgroundLog.shared.note("On-device model stopped: PodSkipper left the screen. \(CPUReading.isAvailable ? "Its CPU copy carries on" : "The reader's cuts stand for now") — \(episode.title)")
                    return try await offScreen()
                }
                if error is ThermalPacing.TooHot {
                    BackgroundLog.shared.note("On-device model stopped: \(Diagnostics.deviceName) stayed too hot for 5 min. The reader's cuts stand for now — \(episode.title)")
                    run.deferred = true
                    run.failure = error.localizedDescription
                    run.seconds = Date().timeIntervalSince(started)
                    if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
                    return (nil, run)
                }
                run.failure = error.localizedDescription
                BackgroundLog.shared.note("On-device model, try \(attempt) of \(ModelFinder.attempts): \(error.localizedDescription) — \(episode.title)")
            }
        }
        run.seconds = Date().timeIntervalSince(started)
        if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
        return (nil, run)
    }

    /// Pass 58: the episode read by the CPU copy of Qwen3.5 4B while
    /// PodSkipper isn't on screen — paced under iOS's background CPU limit,
    /// full speed in the overnight task on a charger (`CPUReading`). Nil when
    /// it isn't available or couldn't finish: the caller then keeps the
    /// Reader's cuts and leaves the model's read for the screen, as before.
    /// Pass 63: the read when a CPU model is the chosen finder (Find Ads With
    /// › CPU models): the same read as off screen, on screen too — at full
    /// speed with PodSkipper open, paced when it isn't (`CPUBudget`).
    private func readWithCPU(
        _ episode: Episode, segments: [TranscriptSegment], readerAds: [DetectedSegment],
        inserted: [InsertedSpan], produced: [AdPrints.Produced], hints: [ClosedRange<Double>],
        silences: [ClosedRange<Double>], settings: AppSettings, quiet: Bool,
        checkpoint: DetectionCheckpoint, progress: @escaping @MainActor (Double) -> Void
    ) async throws -> (cuts: [DetectedSegment]?, run: ModelFinder.Run) {
        var run = ModelFinder.Run(finder: "reader")
        run.modelName = CPUReading.displayName
        guard CPUReading.engineIncluded else {
            run.failure = "can't run in this build"
            if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
            return (nil, run)
        }
        guard CPUReading.isDownloaded else {
            run.failure = "isn't downloaded yet"
            if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
            return (nil, run)
        }
        if let read = try await readOffScreenOnCPU(episode, segments: segments, readerAds: readerAds, inserted: inserted,
                                                   produced: produced, hints: hints, silences: silences, settings: settings,
                                                   forceFull: false, quiet: quiet, checkpoint: checkpoint,
                                                   asChosenFinder: true, progress: progress) {
            return read
        }
        run.attempts = 1
        run.failure = "couldn't finish its read"
        if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
        return (nil, run)
    }

    private func readOffScreenOnCPU(
        _ episode: Episode, segments: [TranscriptSegment], readerAds: [DetectedSegment],
        inserted: [InsertedSpan], produced: [AdPrints.Produced], hints: [ClosedRange<Double>],
        silences: [ClosedRange<Double>], settings: AppSettings, forceFull: Bool, quiet: Bool,
        checkpoint: DetectionCheckpoint, asChosenFinder: Bool = false,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> (cuts: [DetectedSegment]?, run: ModelFinder.Run)? {
        // The background switch decides only whether it stands in for another
        // finder off screen; as the chosen finder it always reads.
        guard asChosenFinder ? CPUReading.isReady : CPUReading.isAvailable else { return nil }
        guard CPUBudget.heavyModelsAllowed else {
            BackgroundLog.shared.note("\(CPUReading.displayName) waits: an episode is playing while PodSkipper isn't on screen — \(episode.title)")
            return nil
        }
        var run = ModelFinder.Run(finder: "reader")
        let started = Date()
        let lines = segments.map { TimedLine(text: $0.text, start: $0.start, end: $0.end) }
        guard !lines.isEmpty else { return nil }
        let duration = episode.duration > 0 ? episode.duration : (lines.last?.end ?? 0)
        let evidence = ModelFinder.evidence(inserted: inserted, produced: produced)
        let corrections = ModelFinder.correctionsBlock(episode.podcast?.corrections ?? [])
        let show = episode.podcast?.title ?? "", title = episode.title, notes = episode.plainDescription
        let throttle = ProgressThrottle(progress)
        let statusThrottle = StatusThrottle()
        let runtimeToken = jobToken
        let runtimeGUID = episode.guid
        let runtimeID = UUID()
        finderRuntimeID = runtimeID
        defer {
            if finderRuntimeID == runtimeID { finderRuntimeStatus = nil; finderRuntimeID = nil; finderModelLabel = nil }
        }
        let only: [Range<Int>]? = forceFull ? nil
            : ModelFinder.focusRanges(lines: lines, readerCuts: readerAds, duration: duration,
                                      evidence: evidence, hints: hints)
        run.mode = (only == nil ? ModelFinder.Mode.full : ModelFinder.Mode.focused).rawValue
        run.modelName = CPUReading.displayName
        if !quiet {
            finderModelLabel = "CPU · " + CPUReading.displayName
            finderPhase = .reading(fast: false)
        }
        let where_ = UIApplication.shared.applicationState == .active ? "with PodSkipper on screen" : "while PodSkipper isn't on screen"
        BackgroundLog.shared.note("\(CPUReading.displayName) reads \(Int((ModelFinder.share(only ?? [0..<lines.count], of: lines) * 100).rounded())) % of the transcript on the CPU \(where_) — \(episode.title)")
        do {
            let report = try await CPUJudge.shared.judgeReport(
                lines: lines, show: show, title: title, notes: notes, evidence: evidence,
                only: only, corrections: corrections,
                budget: {
                    await MainActor.run {
                        // Full speed on screen or overnight on a charger —
                        // paced again whenever the iPhone runs hot.
                        let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
                        guard CPUBudget.heavyModelsAllowed else { return CPUBudget(mode: .yield) }
                        return CPUBudget(mode: !hot && (UIApplication.shared.applicationState == .active || OvernightWindow.allowsFullSpeed)
                                         ? .full : .paced)
                    }
                },
                progress: { throttle.report($0) },
                status: { [weak self] message in
                    guard statusThrottle.admits(message) else { return }
                    Task { @MainActor in
                        guard !quiet, self?.finderRuntimeID == runtimeID, self?.currentEpisodeGUID == runtimeGUID, self?.jobToken == runtimeToken, self?.isRunning == true else { return }
                        self?.finderRuntimeStatus = message
                    }
                }, checkpoint: checkpoint)
            guard report.failedLines.isEmpty else {
                BackgroundLog.shared.note("\(CPUReading.displayName) couldn't read \(report.failedLines.count) part(s): \(report.stats.failureDetails ?? "") — \(episode.title)")
                return nil
            }
            run.finder = "model"
            run.failure = nil
            run.windows = report.stats.windows
            run.tokensPerSecond = report.stats.readTokensPerSecond
            run.seconds = Date().timeIntervalSince(started)
            let checked = ModelFinder.checkedCuts(from: report.parts, lines: lines, readerCuts: readerAds,
                                                  inserted: inserted, evidence: evidence, silences: silences,
                                                  padding: settings.boundaryPadding, duration: duration,
                                                  corrections: episode.podcast?.corrections ?? [], globalCorrections: GlobalCorrections.all, readerShow: readerShowSpans(episode))
            noteCheck(checked, parts: report.parts, lines: lines, run: &run, episode: episode, stats: report.stats,
                      engineID: CPUReading.selected.engineID, read: only, readerCuts: readerAds)
            BackgroundLog.shared.note(String(format: "%@ finished its read on the CPU: %d parts, read %.0f tokens/s, rested %.0f s — %@",
                                             CPUReading.displayName, report.stats.windows, report.stats.readTokensPerSecond,
                                             report.stats.cooledSeconds, episode.title))
            return (checked.cuts, run)
        } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            BackgroundLog.shared.note("\(CPUReading.displayName) stopped: \(error.localizedDescription) — \(episode.title)")
            return nil
        }
    }

    /// Core AI version of the contextual model read. CoreAIKit handles
    /// the selected model's download/cache and the Apple Core AI runtime.
    private func readWithCoreAI(
        _ episode: Episode, segments: [TranscriptSegment], readerAds: [DetectedSegment],
        inserted: [InsertedSpan], produced: [AdPrints.Produced], hints: [ClosedRange<Double>],
        silences: [ClosedRange<Double>], settings: AppSettings, quiet: Bool,
        selection: ProcessingEngineSelection, checkpoint: DetectionCheckpoint,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> (cuts: [DetectedSegment]?, run: ModelFinder.Run) {
        var run = ModelFinder.Run(finder: "reader")
        let started = Date()
        await CoreAIModelLibrary.shared.ensureLoaded()
        let selectedID = selection.modelID ?? CoreAIModelLibrary.shared.selectedID
        let selectedModel = CoreAIModelLibrary.shared.entry(for: selectedID)
        run.modelName = selectedModel?.name ?? selection.modelName
        guard let selectedModel else {
            // Pass 32: say which, rather than "isn't downloaded" for a
            // catalog that couldn't be read.
            run.failure = CoreAIModelLibrary.shared.error.map { "the Core AI catalog couldn't be read (\($0))" }
                ?? "\(selection.modelName ?? selectedID) isn't in the Core AI catalog"
            if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
            return (nil, run)
        }
        guard CoreAIModelLibrary.shared.isDownloaded(selectedModel) else {
            run.failure = "\(selectedModel.name) isn't downloaded"
            if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
            return (nil, run)
        }
        // Pass 32: it closed the app while reading this episode, and this job
        // is only resuming after that — don't walk into the same crash in a
        // loop. Pass 43 (his 19 Oct phone: every resumed job kept an earlier
        // result and called the episode finished): after one closure it gets
        // one more try of its own; after two the episode waits for him, still
        // owed the model's read. Find Ads (or Find Ads Again) clears it.
        if let closed = CoreAICrashGuard.closedLastTime(model: selectedModel.id, episode: episode.guid) {
            if closed.count > CoreAICrashGuard.triesAfterClosing {
                run.closedBefore = true
                run.waitsForYou = true
                run.failure = "\(closed.name) closed PodSkipper \(closed.count) times while reading this episode\(closed.stage.isEmpty ? "" : ", last at " + closed.stage), so it isn't started again on its own — tap Find Ads Again to try it again"
                if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
                return (nil, run)
            }
            BackgroundLog.shared.note("Trying \(closed.name) once more on this episode after it closed PodSkipper\(closed.stage.isEmpty ? "" : " (" + closed.stage + ")") — \(episode.title)")
        }
        // Pass 33: a model that has closed the app more than once lately is
        // not started by work he didn't ask for. His own Find Ads still runs it.
        if currentOrigin != .user, CoreAIStability.avoidForAutomaticWork(selectedModel.id) {
            run.closedBefore = true
            run.waitsForYou = true
            run.failure = "\(selectedModel.name) has closed PodSkipper more than once lately, so it isn't started on its own — tap Find Ads Again to use it"
            if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
            return (nil, run)
        }

        if UIApplication.shared.applicationState != .active && !SignedEntitlements.backgroundGPU {
            // Pass 58: the CPU copy of Qwen3.5 4B reads it now instead.
            // Pass 62: the chosen CPU model. Pass 63: off screen only.
            if CPUReading.isAvailable,
               let read = try await readOffScreenOnCPU(episode, segments: segments, readerAds: readerAds, inserted: inserted,
                                                       produced: produced, hints: hints, silences: silences, settings: settings,
                                                       forceFull: false, quiet: quiet, checkpoint: checkpoint, progress: progress) {
                return read
            }
            run.deferred = true
            run.failure = "needs PodSkipper open on screen; it reads this episode when you next open the app"
            if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
            return (nil, run)
        }

        let lines = segments.map { TimedLine(text: $0.text, start: $0.start, end: $0.end) }
        let duration = episode.duration > 0 ? episode.duration : (lines.last?.end ?? 0)
        let evidence = ModelFinder.evidence(inserted: inserted, produced: produced)
        let corrections = ModelFinder.correctionsBlock(episode.podcast?.corrections ?? [])
        let show = episode.podcast?.title ?? ""
        let throttle = ProgressThrottle(progress)
        let statusThrottle = StatusThrottle()
        let runtimeToken = jobToken
        let runtimeGUID = episode.guid
        let runtimeID = UUID()
        finderRuntimeID = runtimeID
        if !quiet { finderModelLabel = "Core AI · " + selectedModel.name }
        defer {
            if finderRuntimeID == runtimeID { finderRuntimeStatus = nil; finderRuntimeID = nil; finderModelLabel = nil }
        }

        // Pass 30: a model that holds ~1,000 tokens on iPhone reads only the
        // stretches the reader and the audio flagged (±90 s), the first and
        // last 3 minutes and any SponsorBlock labels; a full read would cost
        // it most of an hour on a long episode.
        let focused = selectedModel.readsFocused
        let only: [Range<Int>]? = focused
            ? ModelFinder.fastRanges(lines: lines, readerCuts: readerAds, duration: duration,
                                     evidence: evidence, hints: hints)
            : nil
        for attempt in 1...ModelFinder.attempts {
            try Task.checkCancellation()
            run.mode = (focused ? ModelFinder.Mode.focused : ModelFinder.Mode.full).rawValue
            run.attempts = attempt
            if !quiet { finderPhase = .reading(fast: false) }
            do {
                let report = try await CoreAIAdJudge.shared.judgeReport(
                    lines: lines, show: show, title: episode.title,
                    notes: episode.plainDescription, evidence: evidence,
                    corrections: corrections, modelID: selectedModel.id, only: only, progress: { throttle.report($0) },
                    status: { [weak self] message in
                        guard statusThrottle.admits(message) else { return }
                        Task { @MainActor in
                            guard !quiet, self?.finderRuntimeID == runtimeID, self?.currentEpisodeGUID == runtimeGUID,
                                  self?.jobToken == runtimeToken, self?.isRunning == true else { return }
                            self?.finderRuntimeStatus = message
                        }
                    },
                    episodeGUID: episode.guid,
                    checkpoint: checkpoint
                )
                if !report.failedLines.isEmpty {
                    if report.parts.isEmpty, report.failedLines.count >= report.stats.windows {
                        throw CoreAIAdJudge.JudgeError.allPartsFailed(report.stats.failureDetails ?? "no readable answer")
                    }
                    throw CoreAIAdJudge.JudgeError.failed("\(report.failedLines.count) of \(report.stats.windows) Core AI parts could not be read: \(report.stats.failureDetails ?? "no readable answer")")
                }
                run.finder = "coreAI"
                run.modelName = selectedModel.name
                run.failure = nil
                CoreAICrashGuard.forget(episode: episode.guid)
                run.windows = report.stats.windows
                run.tokensPerSecond = report.stats.readTokensPerSecond
                run.seconds = Date().timeIntervalSince(started)
                let checked = ModelFinder.checkedCuts(
                    from: report.parts, lines: lines, readerCuts: readerAds,
                    inserted: inserted, evidence: evidence, silences: silences,
                    padding: settings.boundaryPadding, duration: duration,
                    corrections: episode.podcast?.corrections ?? [], globalCorrections: GlobalCorrections.all,
                    readerShow: readerShowSpans(episode)
                )
                noteCheck(checked, parts: report.parts, lines: lines, run: &run, episode: episode, stats: report.stats,
                          engineID: CoreAIQwen3.benchmarkID(for: selectedModel.id), read: only, readerCuts: readerAds)
                return (checked.cuts, run)
            } catch {
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                if case CoreAIAdJudge.JudgeError.needsForeground = error {
                    run.deferred = true
                    run.failure = "needs PodSkipper open on screen; it reads this episode when you next open the app"
                    return (nil, run)
                }
                if error is ThermalPacing.TooHot {
                    run.deferred = true
                    run.failure = error.localizedDescription
                    BackgroundLog.shared.note("Core AI stopped: \(Diagnostics.deviceName) stayed too hot for 5 min. The reader's cuts stand for now — \(episode.title)")
                    if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
                    return (nil, run)
                }
                // Pass 43: short of memory — not asked again at once; owed, and
                // read when PodSkipper is next open (a try, so not forever).
                if case CoreAIAdJudge.JudgeError.lowMemory = error {
                    run.failure = error.localizedDescription
                    run.seconds = Date().timeIntervalSince(started)
                    BackgroundLog.shared.note("Core AI: \(error.localizedDescription) — \(episode.title)")
                    if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
                    return (nil, run)
                }
                run.failure = error.localizedDescription
                BackgroundLog.shared.note("Core AI ad judge, try \(attempt) of \(ModelFinder.attempts): \(error.localizedDescription) — \(episode.title)")
                // Every part failed the same way: asking again the same way
                // gives the same answer (his 5 Oct phone: three identical
                // passes of 16 failed parts). Use the reader's cuts now.
                if case CoreAIAdJudge.JudgeError.allPartsFailed = error { break }
                if attempt < ModelFinder.attempts {
                    try await Task.sleep(for: ModelFinder.retryWait)
                }
            }
        }

        run.seconds = Date().timeIntervalSince(started)
        if !quiet { finderPhase = .readerForNow(Self.whyNotModel(run)) }
        return (nil, run)
    }

    /// Pass 43: after an attempt that gave no result, whether the chosen
    /// model still owes the episode its read, and who starts it.
    enum Owed: Equatable { case no, automatically, waitsForYou }

    nonisolated static func stillOwed(_ run: ModelFinder.Run) -> Owed {
        if run.waitsForYou == true { return .waitsForYou }
        if run.deferred == true || run.attempts > 0 { return .automatically }
        return .no
    }

    /// Why the reader's cuts were saved though the model is the chosen finder.
    static func whyNotModel(_ run: ModelFinder.Run) -> String {
        guard let failure = run.failure else { return "the on-device model couldn't run" }
        return run.attempts == 0 ? "the on-device model \(failure)" : "the on-device model couldn't run: \(failure)"
    }

    /// One plain line on the episode about who found its ads.
    static func finderSummary(_ run: ModelFinder.Run) -> String {
        if run.byModel {
            let who = run.modelName ?? "the on-device model"
            if run.mode == ModelFinder.Mode.fast.rawValue { return "Found by \(who)'s fast check while locked" }
            if run.mode == ModelFinder.Mode.focused.rawValue { return "Found by \(who), reading the stretches the reader and the audio flagged" }
            return "Found by \(who)"
        }
        if run.finder == "apple" {
            return run.deferred == true
                ? "Found with Apple Intelligence for now: \(run.modelName ?? "the on-device model") reads it when you next open PodSkipper"
                : "Found with Apple Intelligence"
        }
        if run.deferred == true { return "Found by the reader for now: \(run.modelName ?? "the on-device model") reads it when you next open PodSkipper" }
        if run.waitsForYou == true { return "Found by the reader for now: " + (run.failure ?? "the chosen model is waiting for you") }
        guard run.failure != nil || run.attempts > 0 else { return "Found by PodSkipper's reader" }
        return "Found by the reader for now: " + whyNotModel(run)
    }

    /// Pass 43 (his 19 Oct request): who found the cuts on an episode now —
    /// the engine and exact model — and whether that's the one he chose: an
    /// earlier result kept while the chosen model is still to read it, the
    /// reader standing in, or a model waiting for him. From the newest
    /// attempt (`FinderAttemptLog`, newest first).
    nonisolated static func provenance(modelPending: Bool, attempts: [FinderAttempt]) -> String? {
        guard let newest = attempts.first else { return nil }
        let run = newest.run
        let chosen = run.modelName ?? "the chosen model"
        let pending: String? = modelPending
            ? chosen + (run.waitsForYou == true ? " waits for you" : " reads it later") : nil
        if let kept = run.keptEarlier {
            return kept + " (kept) · " + (pending ?? chosen + " couldn't run")
        }
        if run.byModel {
            return newest.method + (run.mode == ModelFinder.Mode.fast.rawValue ? ", quick check" : "")
        }
        if run.finder == "apple" {
            return "Apple Intelligence" + (pending.map { " for now · " + $0 } ?? "")
        }
        if let pending { return "Reader for now · " + pending }
        if run.failure != nil, run.modelName != nil { return "Reader · " + chosen + " not used" }
        return "PodSkipper Reader"
    }

    /// The Activity screen's line for the model (task 05): "Reading with the
    /// on-device model — part 3 of 7 (82 words/s)". Windows done are the
    /// progress; nothing is estimated.
    var finderStatus: String? {
        guard let finderPhase else { return nil }
        let monitor = LocalJudgeMonitor.shared
        let total = monitor.windowsTotal
        let part = total > 0 ? " — part \(min(monitor.windowsDone + 1, total)) of \(total)" : ""
        let speed = monitor.wordsPerSecond > 0 ? " (\(Int(monitor.wordsPerSecond.rounded())) words/s)" : ""
        let who = finderModelLabel ?? "the on-device model"
        switch finderPhase {
        case .reading(let fast):
            if let finderRuntimeStatus { return finderModelLabel.map { $0 + ": " + finderRuntimeStatus } ?? finderRuntimeStatus }
            if monitor.isRunning, total == 0 { return "Loading " + who }
            return (fast ? "Fast check of suspicious parts (\(Diagnostics.deviceName) locked)" : "Reading with " + who) + part + speed
        case .retrying(let attempt):
            return "Retrying (\(attempt) of \(ModelFinder.attempts))"
        case .readerForNow(let why):
            return "Using the reader for now — \(why)"
        }
    }

    /// "Keep reader's cuts" from the notification: stored by the delegate
    /// (the app may not be set up yet when it arrives) and applied here.
    nonisolated static let keepReaderKey = "keepReaderCutsFor"

    /// Straight away, when the app is already set up.
    func applyKeptReaderCutsNow() {
        if let modelContext { applyKeptReaderCuts(modelContext) }
    }

    private func applyKeptReaderCuts(_ context: ModelContext) {
        let guids = UserDefaults.standard.stringArray(forKey: Self.keepReaderKey) ?? []
        guard !guids.isEmpty else { return }
        UserDefaults.standard.removeObject(forKey: Self.keepReaderKey)
        for guid in guids {
            var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
            descriptor.fetchLimit = 1
            guard let episode = try? context.fetch(descriptor).first else { continue }
            episode.modelPending = false
            episode.needsFullModelRead = false
            ModelFinder.settle(guid)
            episode.finderNote = "Found by the reader (you kept its cuts)"
            BackgroundLog.shared.note("Kept the reader's cuts, as you asked: \(episode.title)")
        }
        context.saveOrReport()
    }

    /// Episodes read while locked, or that the model couldn't read, read in
    /// full now the app is open: one at a time, newest first, and only
    /// while it stays open. Their unreviewed cuts are replaced. Then, while
    /// charging, up to five a day of the episodes the reader alone labelled.
    func catchUpModelReads() {
        guard modelCatchUpTask == nil, !isRunning, !pausedLine.isPaused, !DemoData.isEnabled, let context = modelContext, let settings
        else { return }
        // Pass 58: the model's owed reads also run in the overnight task on a
        // charger, on the CPU copy (never on battery off screen: work the app
        // starts by itself waits for a charger — his rule, 23 Sep).
        let onScreen = UIApplication.shared.applicationState == .active
        guard onScreen || (CPUReading.isAvailable && OvernightWindow.allowsFullSpeed && CPUBudget.heavyModelsAllowed) else { return }
        applyKeptReaderCuts(context)
        // The downloaded model, or (pass 27b) Apple Intelligence re-reading
        // what the reader did while the phone was locked on battery.
        let byApple = settings.adFinder == AdFinderChoice.apple.rawValue && AdDetector.availability() == nil
        // Pass 27f: open-source models no longer re-read old episodes on
        // their own at launch — that held the model for minutes and greyed
        // out the model list. Pass 30 (his 5 Oct question): but an episode
        // he asked for, that the chosen model had to leave to the reader or
        // Apple Intelligence because he left the app, is read again by that
        // model when he's back — as a job in the line, so Activity shows it
        // and Stop works.
        guard byApple else {
            requeueOwedModelReads(context: context, settings: settings)
            return
        }
        guard onScreen else { return }
        let request: FinderRequest = .appleFull
        let token = UUID()
        modelCatchUpToken = token
        modelCatchUpTask = Task { [weak self] in
            defer {
                if let self, self.modelCatchUpToken == token {
                    self.modelCatchUpTask = nil
                    self.modelCatchUpRemaining = 0
                    self.modelCatchUpTitle = nil
                }
            }
            // Not on top of the app's own start (pass 27).
            try? await Task.sleep(for: ModelFinder.catchUpDelay)
            while !Task.isCancelled {
                guard let self, !self.isRunning, UIApplication.shared.applicationState == .active else { return }
                // A background re-label for a new reader goes first; it takes seconds.
                if self.maintenanceTask != nil {
                    try? await Task.sleep(for: .seconds(5))
                    continue
                }
                let waiting = FetchDescriptor<Episode>(
                    predicate: #Predicate { $0.needsFullModelRead || $0.modelPending },
                    sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
                let pending = (try? context.fetch(waiting)) ?? []
                // A few tries in all, across launches (pass 27, his request),
                // then the reader's cuts stay for good.
                for episode in pending where ModelFinder.catchUpTriesSoFar(episode.guid) >= ModelFinder.catchUpTries {
                    episode.modelPending = false
                    episode.needsFullModelRead = false
                    episode.finderNote = "Found by the reader: the on-device model couldn't read it in \(ModelFinder.catchUpTries) tries"
                    ModelFinder.setCatchUpTries(episode.guid, nil)
                    BackgroundLog.shared.note("Keeping the reader's cuts: the on-device model couldn't read it in \(ModelFinder.catchUpTries) tries — \(episode.title)")
                }
                context.saveOrReport()
                var list = pending.filter { $0.modelPending || $0.needsFullModelRead }
                    .filter { !self.modelCatchUpTried.contains($0.guid) && !$0.isExcludedFromAdSkipping }
                var old = false
                if list.isEmpty, !byApple, let next = self.oldEpisodeForModel(excluding: self.modelCatchUpTried) {
                    list = [next]
                    old = true
                }
                self.modelCatchUpRemaining = list.count
                guard let episode = list.first else { return }
                let lease: HeavyWorkCoordinator.Lease
                do {
                    lease = try await HeavyWorkCoordinator.shared.acquire(owner: "catchup:" + episode.guid, priority: .maintenance)
                } catch { return }
                defer { HeavyWorkCoordinator.shared.release(lease) }
                guard !Task.isCancelled, !self.isRunning else { return }
                self.modelCatchUpTried.insert(episode.guid)
                self.modelCatchUpTitle = episode.title
                let lines = await episode.loadTranscript()
                guard lines.count >= 10 else {
                    episode.needsFullModelRead = false
                    episode.modelPending = false
                    episode.modelVersion = ModelFinder.version
                    context.saveOrReport()
                    continue
                }
                let segments = lines.map { TranscriptSegment(text: $0.text, start: $0.start, end: $0.end,
                                                             words: $0.words ?? []) }
                // Counted before the read, so a read iOS ends by closing the
                // app still counts as a try.
                let tries = ModelFinder.catchUpTriesSoFar(episode.guid) + 1
                ModelFinder.setCatchUpTries(episode.guid, tries)
                do {
                    JobHeartbeat.shared.startJob()
                    let seconds = try await self.detectAndSave(episode, segments: segments,
                                                               silences: episode.silenceRanges,
                                                               inserted: episode.insertedSpans,
                                                               produced: episode.producedSpans,
                                                               context: context, settings: settings,
                                                               quiet: true, finder: request)
                    let run = self.lastFinderRun
                    if run?.byModel == true || run?.finder == "apple" {
                        if run?.finder == "apple" {
                            episode.modelPending = false
                            context.saveOrReport()
                        }
                        ModelFinder.setCatchUpTries(episode.guid, nil)
                    } else if run?.deferred == true {
                        // He left the app: not a try. The rest wait for him.
                        ModelFinder.setCatchUpTries(episode.guid, tries - 1)
                        self.modelCatchUpTried.remove(episode.guid)
                        return
                    }
                    if old, run?.byModel == true { Self.countOldEpisodeRead() }
                    BackgroundLog.shared.note((run?.logLine(totalSeconds: seconds) ?? "Checked")
                                              + (old ? " · an older episode, while charging" : " · catching up") + " — \(episode.title)")
                    self.recordTiming(episode, seconds: seconds, audioSeconds: segments.last?.end ?? episode.duration,
                                      relabel: true, run: run)
                    if PlayerEngine.shared.currentEpisode?.guid == episode.guid {
                        PlayerEngine.shared.refreshSkipRanges()
                    }
                    CountsCache.invalidate(episode.podcast)
                } catch {
                    return
                }
            }
        }
    }

    /// Pass 30: episodes the chosen MLX or Core AI model owes a read (he
    /// left the app, or the phone was too hot), back into the line once per
    /// launch each, a few tries in all. Only with the app open, after the
    /// app's own start, and only when that model is downloaded and on.
    @ObservationIgnored private var owedRequeueTask: Task<Void, Never>?
    private func requeueOwedModelReads(context: ModelContext, settings: AppSettings) {
        let engine = settings.adFinder
        let ready: Bool
        switch engine {
        case AdFinderChoice.coreAI.rawValue: ready = CoreAIModelLibrary.shared.isReady
        case AdFinderChoice.model.rawValue: ready = ModelStore.shared.isReady
        case AdFinderChoice.cpu.rawValue: ready = CPUReading.isReady
        default: ready = false
        }
        // Pass 58: overnight on a charger the CPU copy reads what's owed.
        let overnight = UIApplication.shared.applicationState != .active && CPUReading.isAvailable && OvernightWindow.allowsFullSpeed
        guard ready || overnight, owedRequeueTask == nil, !ModelFinder.owedReads.isEmpty else { return }
        owedRequeueTask = Task { [weak self] in
            defer { self?.owedRequeueTask = nil }
            try? await Task.sleep(for: ModelFinder.catchUpDelay)
            guard let self, !Task.isCancelled,
                  UIApplication.shared.applicationState == .active || (CPUReading.isAvailable && OvernightWindow.allowsFullSpeed),
                  !self.pausedLine.isPaused else { return }
            let name = self.selectedEngine().modelName ?? "the chosen model"
            for guid in ModelFinder.owedReads {
                guard !self.modelCatchUpTried.contains(guid), !self.isWaiting(guid),
                      self.currentEpisodeGUID != guid else { continue }
                var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
                descriptor.fetchLimit = 1
                guard let episode = try? context.fetch(descriptor).first, episode.modelPending else {
                    ModelFinder.settle(guid)
                    continue
                }
                let tries = ModelFinder.catchUpTriesSoFar(guid) + 1
                guard tries <= ModelFinder.catchUpTries else {
                    ModelFinder.settle(guid)
                    ModelFinder.setCatchUpTries(guid, nil)
                    episode.modelPending = false
                    episode.finderNote = "Found by the reader: \(name) couldn't read it in \(ModelFinder.catchUpTries) tries"
                    context.saveOrReport()
                    continue
                }
                ModelFinder.setCatchUpTries(guid, tries)
                self.modelCatchUpTried.insert(guid)
                BackgroundLog.shared.note(UIApplication.shared.applicationState == .active
                    ? "Reading again with \(name) now you're back (it had to wait while you were away) — \(episode.title)"
                    : "Reading overnight with \(CPUReading.displayName) on the charger (it had to wait while you were away) — \(episode.title)")
                _ = self.addToLine(episode)
            }
        }
    }

    /// A catch-up read in the timing log, like a re-label's.
    private func recordTiming(_ episode: Episode, seconds: Double, audioSeconds: Double,
                              relabel: Bool, run: ModelFinder.Run?) {
        let battery = UIDevice.current.batteryState
        TimingLog.shared.record(ProcessingTiming(
            date: .now, show: episode.podcast?.title ?? "", episode: episode.title,
            audioSeconds: audioSeconds, transcribeSeconds: nil, analyzeSeconds: nil, detectSeconds: seconds,
            thermalAtStart: Diagnostics.thermalName, thermalAtEnd: Diagnostics.thermalName,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            onPower: battery == .charging || battery == .full,
            foreground: UIApplication.shared.applicationState == .active,
            device: Diagnostics.deviceModel, build: BuildInfo.commit,
            adFree: nil, detectorVersion: AdDetector.version, relabel: relabel, finder: run))
    }

    private func stopModelCatchUp() {
        modelCatchUpTask?.cancel()
        modelCatchUpTask = nil
        modelCatchUpRemaining = 0
        modelCatchUpTitle = nil
        modelCatchUpToken = UUID()
    }

    /// An episode the reader alone labelled, for the model to read — at most
    /// five a day, only while the app is open and the phone is charging.
    private func oldEpisodeForModel(excluding tried: Set<String>) -> Episode? {
        guard let context = modelContext, Self.oldEpisodeReadsToday() < ModelFinder.oldEpisodesPerDay else { return nil }
        let battery = UIDevice.current.batteryState
        guard battery == .charging || battery == .full else { return nil }
        let current = ModelFinder.version
        var descriptor = FetchDescriptor<Episode>(
            predicate: #Predicate { $0.lastProcessedAt != nil && $0.modelVersion < current },
            sortBy: [SortDescriptor(\.lastProcessedAt, order: .reverse)])
        descriptor.fetchLimit = 10
        return ((try? context.fetch(descriptor)) ?? []).first { !tried.contains($0.guid) && $0.hasTranscript }
    }

    private static let oldReadsKey = "modelOldEpisodeReads"

    private static func oldEpisodeReadsToday() -> Int {
        guard let entry = UserDefaults.standard.dictionary(forKey: oldReadsKey),
              let day = entry["day"] as? String, day == today else { return 0 }
        return entry["count"] as? Int ?? 0
    }

    private static func countOldEpisodeRead() {
        UserDefaults.standard.set(["day": today, "count": oldEpisodeReadsToday() + 1], forKey: oldReadsKey)
    }

    private static var today: String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    // MARK: - Keeping processed episodes current (D14, D22)

    /// The maintenance loop, held so a job someone asks for can stop it.
    @ObservationIgnored private var maintenanceTask: Task<Void, Never>?
    @ObservationIgnored private var maintenanceToken = UUID()
    @ObservationIgnored private var styleTask: Task<Void, Never>?
    /// Which call to `detectAndSave` installed `AdDetector.replyCache`.
    @ObservationIgnored private var cacheOwner: UUID?

    /// Whether heavy background re-labelling may run now: plugged in (when
    /// the "only while charging" setting is on), not in Low Power Mode, and
    /// not hot.
    private func mayMaintain() -> Bool {
        guard let settings, !DemoData.isEnabled else { return false }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return false }
        // Pass 45 (his 22 Oct export: two days after the retrained Reader,
        // 46 of his 64 episodes still had the old one's cuts — This American
        // Life's "Reaching Out" with 56 minutes of it marked — because his
        // phone sits at serious most of the time it is open): a re-label is
        // seconds of the processor per episode, so only critical stopped it.
        // Pass 100: a hundred of them in a row are an hour of it (5,442 to
        // 7,746 s a day on 23 to 27 Dec), and the overnight windows, all at
        // nominal, do them anyway. A hot phone is left alone.
        if Self.heatHoldNow { return false }
        if settings.processOnlyWhileCharging {
            let battery = UIDevice.current.batteryState
            // Pass 25: a re-label is PodSkipper's own reader over a stored
            // transcript — seconds of the processor, no Apple model — so it
            // also runs on battery while he has the app open. Away from the
            // app on battery, still nothing starts on its own.
            guard battery == .charging || battery == .full
                    || UIApplication.shared.applicationState == .active else { return false }
        }
        return true
    }

    /// Re-labels, from their stored transcripts, the episodes whose cuts an
    /// older ad finder made (D22): newest first, one at a time, and only
    /// while nothing else is running. Never transcribes, and asks hosts only for
    /// the pieces `LaterComparison` compares, once nothing is left to re-label; cuts
    /// the listener touched are kept by `detectAndSave`.
    func maintain(limit: Int = 100) {
        _ = LaterComparison.since()
        guard maintenanceTask == nil, modelCatchUpTask == nil, !isRunning, !pausedLine.isPaused, backgroundJob == nil, mayMaintain(),
              let context = modelContext, let settings else { return }
        rebuildReaderLearningIfNeeded(context: context)
        let token = UUID()
        maintenanceToken = token
        maintenanceTask = Task { [weak self] in
            defer { if self?.maintenanceToken == token { self?.maintenanceTask = nil } }
            let current = AdDetector.version
            for _ in 0..<limit {
                guard let self, !Task.isCancelled, !self.isRunning, self.mayMaintain() else { return }
                var descriptor = FetchDescriptor<Episode>(
                    predicate: #Predicate { $0.lastProcessedAt != nil && $0.detectorVersion < current },
                    sortBy: [SortDescriptor(\.lastProcessedAt, order: .reverse)])
                descriptor.fetchLimit = 1
                guard let episode = try? context.fetch(descriptor).first else {
                    await self.compareOlderDownloads(limit: limit, context: context, settings: settings)
                    return
                }
                do {
                    let lease = try await HeavyWorkCoordinator.shared.acquire(owner: "maintenance:" + episode.guid, priority: .maintenance)
                    defer { HeavyWorkCoordinator.shared.release(lease) }
                    try Task.checkCancellation()
                    // Decoded off the main thread, and a pause between episodes,
                    // so re-labelling after an update doesn't make scrolling stutter.
                    let lines = await episode.loadTranscript()
                    guard lines.count >= 10 else {
                        // Nothing to re-label from; don't keep finding it.
                        episode.detectorVersion = current
                        context.saveOrReport()
                        continue
                    }
                    let segments = lines.map { TranscriptSegment(text: $0.text, start: $0.start, end: $0.end,
                                                                 words: $0.words ?? []) }
                    // Processed before pass 18: fingerprint it now if its audio
                    // is still here (seconds of one core, off the main thread),
                    // so the re-label finds the show's repeated recordings too.
                    if episode.producedSpansData == nil, let file = episode.analysableFileURL {
                        let showKey = episode.podcast?.feedURL ?? episode.podcast?.title ?? ""
                        let guid = episode.guid
                        let found = await Task.detached(priority: .utility) { () -> [AdPrints.Produced] in
                            guard let landmarks = try? AdPrints.landmarks(fileURL: file) else { return [] }
                            let previous = AdPrints.previous(show: showKey, excluding: guid)
                            AdPrints.remember(landmarks, show: showKey, guid: guid)
                            return AdPrints.produced(in: landmarks, previous: previous)
                        }.value
                        episode.producedSpansData = try? JSONEncoder().encode(found)
                    }
                    do {
                        // Its own count of unanswered questions (pass 22).
                        JobHeartbeat.shared.startJob()
                        let seconds = try await self.detectAndSave(episode, segments: segments,
                                                                   silences: episode.silenceRanges,
                                                                   inserted: episode.insertedSpans,
                                                                   produced: episode.producedSpans,
                                                                   context: context, settings: settings, quiet: true,
                                                                   finder: .readerOnly)
                        self.tally.relabelled += 1
                        let battery = UIDevice.current.batteryState
                        TimingLog.shared.record(ProcessingTiming(
                            date: .now, show: episode.podcast?.title ?? "", episode: episode.title,
                            audioSeconds: segments.last?.end ?? episode.duration,
                            transcribeSeconds: nil, analyzeSeconds: nil, detectSeconds: seconds,
                            thermalAtStart: Diagnostics.thermalName, thermalAtEnd: Diagnostics.thermalName,
                            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                            onPower: battery == .charging || battery == .full,
                            foreground: UIApplication.shared.applicationState == .active,
                            device: Diagnostics.deviceModel, build: BuildInfo.commit,
                            adFree: nil, detectorVersion: current, relabel: true, finder: self.lastFinderRun))
                        if PlayerEngine.shared.currentEpisode?.guid == episode.guid {
                            PlayerEngine.shared.refreshSkipRanges()
                        }
                        self.classifyMissingStyles([episode])
                    } catch {
                        // The model is unavailable or the task was stopped: try
                        // again another time rather than marking it done.
                        return
                    }
                } catch { return }
                // Release the resource before resting between episodes.
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    /// Pass 98: exact breaks for downloads that were processed before they could be found (`LaterComparison`).
    private func compareOlderDownloads(limit: Int, context: ModelContext, settings: AppSettings) async {
        guard settings.useAdFreeCopy else { return }
        let step = LaterComparison(context: context) { episode, url in
            let (enclosure, feed) = (episode.audioURL, episode.podcast?.feedURL ?? "")
            let (show, title, stated) = (episode.podcast?.title ?? "", episode.title, episode.duration)
            let job = Task.detached(priority: .utility) {
                await AdFreeCopy.compare(fileURL: url, enclosure: enclosure, feedURL: feed, showTitle: show,
                                         episodeTitle: title, statedDuration: stated)
            }
            return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
        } relabel: { [weak self] episode, found in
            guard let self else { throw CancellationError() }
            let lease = try await HeavyWorkCoordinator.shared.acquire(owner: "maintenance:" + episode.guid, priority: .maintenance)
            defer { HeavyWorkCoordinator.shared.release(lease) }
            let lines = await episode.loadTranscript()
            try Task.checkCancellation()
            guard lines.count >= 10 else { return }
            JobHeartbeat.shared.startJob()
            _ = try await self.detectAndSave(episode, segments: lines.map {
                TranscriptSegment(text: $0.text, start: $0.start, end: $0.end, words: $0.words ?? [])
            }, silences: episode.silenceRanges, inserted: found, produced: episode.producedSpans, context: context,
               settings: settings, quiet: true, finder: .readerOnly)
            self.tally.relabelled += 1
            if PlayerEngine.shared.currentEpisode?.guid == episode.guid { PlayerEngine.shared.refreshSkipRanges() }
            self.classifyMissingStyles([episode])
        } mayGoOn: { [weak self] in
            guard let self else { return false }
            return !self.isRunning && self.mayMaintain() && !NetworkStatus.shared.isOffline && !NetworkStatus.shared.isExpensive
        }
        await step.run(limit: limit)
        context.saveOrReport()
    }

    /// The same, waited for: the overnight processing task must not report
    /// itself finished while the work is still going.
    func maintainNow() async {
        maintain()
        await maintenanceTask?.value
    }

    /// Stops re-labelling at once: someone asked for a real job.
    private func stopMaintenance() {
        maintenanceTask?.cancel()
        maintenanceTask = nil
        maintenanceToken = UUID()
    }

    /// Pass 64: a model test or the PodSkipper Test he starts doesn't wait
    /// behind re-labelling old episodes (each holds the heavy-work slot for a
    /// whole read); it stops at its next step and starts again on its own
    /// trigger later. Nothing it finished is lost.
    func pauseMaintenanceForUserWork() {
        guard maintenanceTask != nil else { return }
        stopMaintenance()
        BackgroundLog.shared.note("Re-labelling older episodes paused for a test you started; it carries on later")
    }

    /// How each found ad was delivered — host-read, and played for laughs —
    /// for the keep-host-reads and keep-funny-reads switches (funny reads are
    /// kept by default). PodSkipper's reader settles produced spots itself
    /// (stitched in, a recording heard in other episodes, small print); the
    /// rest is one short question per ad to Apple's model, asked only when
    /// iOS lets it answer at once — on screen, or on power — and never as
    /// part of a job, so finding ads never waits for it (pass 25). An ad not
    /// yet known to be a bit is cut. With no episodes given: the one playing
    /// and the Up Next queue.
    func classifyMissingStyles(_ only: [Episode]? = nil) {
        guard styleTask == nil, let context = modelContext, AdDetector.styleQuestionsAllowed else { return }
        var episodes: [Episode]
        if let only {
            episodes = only
        } else {
            let descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.isInQueue })
            episodes = (try? context.fetch(descriptor)) ?? []
            if let playing = PlayerEngine.shared.currentEpisode { episodes.insert(playing, at: 0) }
        }
        styleTask = Task { [weak self] in
            guard let self else { return }
            defer { self.styleTask = nil }
            for episode in episodes.prefix(10) {
                // Pass 56: and once, a model's own funny flag from an older
                // read (his 31 Oct export: 20 such cuts, most of them plain
                // sponsor reads — Warby Parker, Moon Pay, Hims — kept playing
                // under Keep Funny Ads).
                let missing = episode.adSegments.filter {
                    $0.kind == .ad && !$0.isReviewed && ($0.deliveryRaw.isEmpty || ComedyRecheck.isOwed($0, episode: episode))
                }
                guard !missing.isEmpty else { continue }
                let lease: HeavyWorkCoordinator.Lease
                do {
                    lease = try await HeavyWorkCoordinator.shared.acquire(owner: "styles:" + episode.guid, priority: .maintenance)
                } catch { return }
                defer { HeavyWorkCoordinator.shared.release(lease) }
                guard !Task.isCancelled else { return }
                let lines = await episode.loadTranscript()
                var changed = false
                for segment in missing {
                    guard AdDetector.styleQuestionsAllowed, !self.isRunning || self.currentEpisodeGUID != episode.guid else { break }
                    let text = lines.filter { $0.start < segment.end && $0.end > segment.start }.map(\.text).joined(separator: " ")
                    guard !text.isEmpty else { continue }
                    let probe = DetectedSegment(start: segment.start, end: segment.end, kind: .ad, sponsor: segment.sponsor, confidence: segment.confidence)
                    if let style = await self.detector.classifyStyle(of: probe, text: text) {
                        guard !Task.isCancelled else { return }
                        if ComedyRecheck.isOwed(segment, episode: episode), style.comedyBit != segment.isComedyBit {
                            BackgroundLog.shared.note("Checked a model's funny flag on \(segment.sponsor.isEmpty ? "an ad" : segment.sponsor) in \(episode.title): " + (style.comedyBit ? "a comedy bit" : "a plain sponsor read, now skipped like one"))
                        }
                        segment.deliveryRaw = style.hostRead ? "host" : "produced"
                        segment.isComedyBit = style.comedyBit
                        ComedyRecheck.done(segment, episode: episode)
                        changed = true
                    }
                }
                if changed {
                    context.saveOrReport()
                    if PlayerEngine.shared.currentEpisode?.guid == episode.guid { PlayerEngine.shared.refreshSkipRanges() }
                }
            }
        }
    }

    /// Pass 56: the funny flags already checked by the delivery question,
    /// by episode and the cut's detected start, so each is asked once.
    enum ComedyRecheck {
        private static let key = "comedyRecheck.done.v1"
        static func id(_ segment: AdSegment, episode: Episode) -> String {
            episode.guid + "@" + String(format: "%.1f", segment.detectedStart)
        }
        static func isOwed(_ segment: AdSegment, episode: Episode, defaults: UserDefaults = .standard) -> Bool {
            segment.isComedyBit && segment.detailRaw != CutDetail.comedy.rawValue
                && !(defaults.stringArray(forKey: key) ?? []).contains(id(segment, episode: episode))
        }
        static func done(_ segment: AdSegment, episode: Episode, defaults: UserDefaults = .standard) {
            var all = defaults.stringArray(forKey: key) ?? []
            let one = id(segment, episode: episode)
            guard !all.contains(one) else { return }
            all.append(one)
            defaults.set(Array(all.suffix(2_000)), forKey: key)
        }
    }

    /// Process an explicit set of episodes, in order. Used by the batch
    /// selection on the Publish screen.
    func process(_ episodes: [Episode]) async {
        // Into his line, all at once, so the Activity screen shows them and a
        // relaunch keeps them. They used to go straight to `process` one
        // after another and never appeared in the line at all (pass 21).
        let jobs = episodes.filter { !isProcessing($0) }.compactMap { addToLine($0) }
        for (index, job) in jobs.enumerated() {
            queueRemaining = jobs.count - index - 1
            await job.value
        }
        queueRemaining = 0
    }

    /// Get episodes ready that nobody has asked for yet.
    ///
    /// The difference between this and `process` is who is waiting. A tap on
    /// Find Ads has someone watching a progress bar; this is speculative work
    /// for autoplay, and it must never push in front of the other kind or make
    /// the app feel busy. So it: does nothing while a job is already running,
    /// skips anything already processed or already queued, and takes the first
    /// one only — the rest are picked up the next time an episode loads.
    func enqueueBackground(_ episodes: [Episode]) {
        // Not failed ones: those would be retried every time anything asked,
        // forever. A failure is retried when someone presses Find Ads.
        let worth = episodes.filter {
            $0.processingState != .ready && $0.processingState != .failed && !stoppedByUser.contains($0.guid)
                && !$0.isExcludedFromAdSkipping   // Pass 76
        }
        guard !worth.isEmpty, !pausedLine.isPaused else { return }
        // Busy with something someone asked for: remember the list and start
        // it when that finishes. It used to be dropped, and nothing asked
        // again until the next episode loaded — so one Find Ads tap while
        // listening cancelled preparing ahead for the rest of the episode.
        guard !isRunning, backgroundJob == nil else {
            // Kept either way. It was only kept when no speculative job was
            // running, so a new "next two" arriving mid-job was dropped.
            let known = Set(deferredSpeculative.map(\.guid))
            deferredSpeculative += worth.filter { !known.contains($0.guid) }
            return
        }
        deferredSpeculative = []

        backgroundJobStartedAt = .now
        let jobID = UUID()
        backgroundJobID = jobID
        let job = Task { [weak self] in
            guard let self else { return }
            defer {
                // Only clear the slot if it is still this job's. A cancelled
                // job finishing late used to clear the reference to the job
                // that replaced it.
                if self.backgroundJobID == jobID {
                    self.backgroundJob = nil
                    self.backgroundJobStartedAt = nil
                    self.speculativePausedReason = nil
                }
                if !self.deferredSpeculative.isEmpty, !self.isRunning {
                    let waiting = self.deferredSpeculative
                    self.deferredSpeculative = []
                    Task { @MainActor [weak self] in self?.enqueueBackground(waiting) }
                }
            }
            // A beat of grace so this never competes with the work of actually
            // starting the episode someone just pressed play on.
            try? await Task.sleep(for: .seconds(3))

            // All of them, not just the first.
            //
            // The setting says "Prepare 2 episodes ahead" and the caller
            // duly handed over two — and this then processed one and stopped,
            // so autoplay was still a wait every other episode. The cap is
            // belt and braces: the caller already limits the list.
            let list = Array(worth.prefix(4))
            for (index, episode) in list.enumerated() {
                guard !Task.isCancelled else { return }
                // Work nobody is waiting for waits for a cool, charged-enough
                // phone. Transcription is the heaviest thing the app does; in
                // Low Power Mode, or once iOS reports the phone as hot, doing
                // it speculatively is what makes a phone warm in a pocket.
                // Find Ads pressed by hand is not held back.
                while let reason = Self.speculativeHoldReason, !Task.isCancelled {
                    self.speculativePausedReason = reason
                    try? await Task.sleep(for: .seconds(30))
                }
                self.speculativePausedReason = nil
                self.backgroundJobStartedAt = .now
                // Never in front of a job someone is watching a progress bar
                // for. Checked every time round, not once at the start — and
                // what is left is kept for when that job finishes.
                guard !self.isRunning else {
                    self.deferredSpeculative = Array(list[index...])
                    return
                }
                guard episode.processingState != .ready,
                      !self.stoppedByUser.contains(episode.guid) else { continue }
                self.backgroundJobStartedAt = .now
                await self.process(episode)
                self.backgroundJobStartedAt = .now
            }
        }
        backgroundJob = job
    }

    /// Find the ads in this episode now — the player's Find Ads.
    ///
    /// Reported: pressing Find Ads in the player was greyed out for a while
    /// after playback started, then worked. Getting the next episodes ready
    /// had just started in the background, and the button was disabled while
    /// anything at all was running. Now speculative work is cancelled — it
    /// stops at the next stage boundary and keeps its transcript — and this
    /// runs as soon as it has; a job someone else asked for is waited out.
    ///
    /// Every button that finds ads comes here — Find Ads, Find Ads Again,
    /// Try Again, Resume — never straight to `process`. Pressed on a job
    /// that has stopped moving, it restarts it.
    func processNow(_ episode: Episode) async {
        // Callers such as publishing join the real task, including an
        // existing rerun whose episode still has older ready results.
        if pausedLine.contains(episode.guid) { resumeLine() }
        jobs.deferRetry(episode.guid, until: nil)
        if isProcessing(episode) {
            if stalledSince != nil { await restart(episode) }
            else if let job = userTasks[episode.guid] ?? currentJob { await job.value }
            return
        }
        guard let job = addToLine(episode) else { return }
        await job.value
    }

    /// Several at once (a selection): all join the line in this order at
    /// once. They used to be asked for one after another, each waiting for
    /// the one before it to *finish*, so the line showed one episode and the
    /// rest existed only in a loop that a relaunch forgot (pass 21).
    func processNow(_ episodes: [Episode]) {
        if episodes.contains(where: { pausedLine.contains($0.guid) }) { resumeLine() }
        for episode in episodes where !isProcessing(episode) {
            jobs.deferRetry(episode.guid, until: nil)
            _ = addToLine(episode)
        }
    }

    /// Joins the line now, synchronously, and returns the job's task. The
    /// wait for its turn runs in a task of its own, so whatever asked (a
    /// sheet, a row) going away can't cancel it out of the line.
    @ObservationIgnored private var userTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var userTaskTokens: [String: UUID] = [:]

    @discardableResult
    private func scheduleUserJob(_ episode: Episode) -> Task<Void, Never> {
        let guid = episode.guid
        if let existing = userTasks[guid] { return existing }
        let token = UUID()
        userTaskTokens[guid] = token
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.userTaskTokens[guid] == token {
                    self.userTasks[guid] = nil
                    self.userTaskTokens[guid] = nil
                    Task { @MainActor [weak self] in self?.resumeUnfinished() }
                }
            }
            await self.process(episode, origin: .user)
        }
        userTasks[guid] = task
        return task
    }

    @discardableResult
    private func addToLine(_ episode: Episode) -> Task<Void, Never>? {
        if let existing = userTasks[episode.guid] {
            if waitingQueue.contains(episode.guid) || isProcessing(episode) { return existing }
            // A task left over from a job no longer in the line or running
            // (pass 29): Find Ads must start a fresh one, not silently join it.
            existing.cancel()
            userTasks[episode.guid] = nil
            userTaskTokens[episode.guid] = nil
        }
        guard jobs.storageError == nil else {
            BackgroundLog.shared.note(jobs.storageError ?? "Processing history is unavailable")
            return nil
        }
        // Pass 32: he asked again, so a Core AI model that closed the app
        // on this episode before gets another try.
        CoreAICrashGuard.forget(episode: episode.guid)
        if !waitingQueue.contains(episode.guid) { enqueue(episode.guid) }
        cancelBackgroundWork()
        if isRunning, currentOrigin == .automatic { cancelCurrentJob() }
        BackgroundLog.shared.note("Joined the line (\(waitingQueue.count) waiting): \(episode.title)")
        let task = scheduleUserJob(episode)
        if pausedLine.isPaused { resumeLine() }
        return task
    }

    /// His jobs waiting their turn, first in line first. Reported (23 Sep):
    /// Find Ads on a second episode took the first one's place instead of
    /// joining the line, and the same episode could be queued twice.
    var waitingQueue: [String] {
        get { jobs.waiting }
        set { jobs.setWaitingOrder(newValue) }
    }
    /// Jobs of his finished, and in total, since the line was last empty —
    /// the banner's "2/5".
    private(set) var batchDone = 0
    private(set) var batchTotal = 0

    /// The first episode in line (kept for older callers).
    var waitingToProcess: String? { waitingQueue.first }

    /// Pass 43: whose turn it is. A job told to wait (errors while he was
    /// away: until he's back) no longer holds up the episodes behind it.
    var headOfLine: String? {
        let now = Date.now
        return waitingQueue.first { (jobs.record($0)?.retryAfter ?? .distantPast) <= now }
    }

    var resourceWaitingReason: String? {
        guard !isRunning, let first = waitingQueue.first else { return nil }
        if let retry = jobs.record(first)?.retryAfter, retry > .now {
            return retry == .distantFuture ? "Waiting until you open PodSkipper or choose Resume"
                : "Waiting briefly before retrying after an interruption"
        }
        guard let owner = resources.current?.owner else { return nil }
        if owner.hasPrefix("benchmark:") { return "Waiting for the model comparison to finish" }
        return "Waiting for the previous task to release its resources"
    }

    func isWaiting(_ guid: String?) -> Bool {
        guard let guid else { return false }
        return waitingQueue.contains(guid)
    }

    private func enqueue(_ guid: String) {
        if !isRunning && waitingQueue.isEmpty { batchDone = 0; batchTotal = 0; prepCredit = [:] }
        markStopped(guid, false)
        waitingQueue.append(guid)
        batchTotal += 1
        // Written down the moment it joins the line, not when its turn
        // comes. Reported (27 Sep): an episode he added to the line was
        // gone later. The line lived only in memory, and the app crashed
        // (a separate bug, fixed) while it waited; after the relaunch only
        // the job that had started came back.
        setUnfinished(guid, true)
    }

    /// Stops his running job for good: it is not picked up again later.
    /// The transcript and answers so far are kept for next time.
    ///
    /// Reported (24 Sep): Stop didn't stop an automatic job stuck in
    /// transcription. The transcriber ignored the cancel, and the job the
    /// app had given itself started the same episode again a few seconds
    /// later. Now Stop lets go of a step that doesn't end within four
    /// seconds (as Restart does), and the app doesn't pick the episode up by
    /// itself again: only Find Ads does.
    func stopJob(_ episode: Episode) {
        guard isProcessing(episode) else { return }
        let guid = episode.guid
        setUnfinished(guid, false)
        markStopped(guid, true)
        dropPrep(guid)
        BackgroundLog.shared.note("Stopped by you at \(stage.label) \(Int(overallFraction * 100))%")
        stopping = true
        let token = jobToken
        if currentOrigin == .automatic {
            cancelBackgroundWork()
            deferredSpeculative.removeAll { $0.guid == guid }
        }
        cancelCurrentJob()
        Task { @MainActor [weak self] in
            let deadline = Date().addingTimeInterval(4)
            while let self, self.isRunning, self.jobToken == token, Date() < deadline {
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard let self, self.isRunning, self.jobToken == token else { return }
            BackgroundLog.shared.note("Stop: the step didn't end by itself within 4 s; let go of it")
            self.endJob(token, abandoned: true)
            if episode.processingState != .ready { episode.processingState = .notStarted }
            self.modelContext?.saveOrReport()
        }
    }

    // MARK: - Pause and resume (task 14)

    /// Pauses his line: the running job stops at the end of its step, keeping
    /// its download, transcript and answers (the same things Stop keeps), and
    /// it and everything waiting behind it are held, in order, until he
    /// resumes. Held jobs are not outstanding work, so continued processing
    /// ends and nothing else starts.
    ///
    /// A step that can't be interrupted (a model window, a transcription
    /// chunk) finishes first; `pausing` is true until then. Like Stop, a step
    /// that hasn't ended within four seconds is let go of, and the log says so.
    func pauseJob(_ episode: Episode) {
        guard isProcessing(episode), !pausing, !stopping else { return }
        let guid = episode.guid
        pausing = true
        pausedLine.hold(running: guid, waiting: waitingQueue)
        // Out of the live line, so nothing starts behind it when it ends.
        // The tasks waiting their turn see they are gone and return.
        for held in pausedLine.guids { setUnfinished(held, false) }
        waitingQueue = []
        cancelBackgroundWork()
        deferredSpeculative.removeAll()
        BackgroundLog.shared.note("Paused by you at \(stage.label) \(Int(overallFraction * 100))% (\(pausedLine.guids.count) held)")
        let token = jobToken
        cancelCurrentJob()
        Task { @MainActor [weak self] in
            let deadline = Date().addingTimeInterval(4)
            while let self, self.isRunning, self.jobToken == token, Date() < deadline {
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard let self, self.isRunning, self.jobToken == token else { return }
            BackgroundLog.shared.note("Pause: the step didn't end by itself within 4 s; let go of it")
            self.endJob(token, abandoned: true)
            if episode.processingState != .ready { episode.processingState = .notStarted }
            self.modelContext?.saveOrReport()
        }
    }

    /// Carries on from where it stopped: everything held rejoins the line in
    /// its old order. The transcript and answers are reused, so it continues
    /// from the same place rather than starting again.
    func resumeLine() {
        guard pausedLine.isPaused, let context = modelContext else { return }
        let order = pausedLine.release()
        BackgroundLog.shared.note("Resumed by you (\(order.count) in the line)")
        for guid in order where !waitingQueue.contains(guid) {
            var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
            descriptor.fetchLimit = 1
            guard let episode = try? context.fetch(descriptor).first else { continue }
            // If Pause is still unwinding, its task schedules the resumed
            // record when cleanup ends. Keep this episode in its old place.
            enqueue(guid)
            if !isProcessing(episode) { _ = scheduleUserJob(episode) }
        }
    }

    /// Pull to refresh on the activity window (his 24 Sep report: it checked
    /// feeds instead). Re-reads the line, drops anything already finished,
    /// flags a job that hasn't moved for a minute so Restart shows at once,
    /// asks iOS again to carry on, and picks up a paused job of his.
    func refreshLine() async {
        jobs.flush()
        if let context = modelContext {
            for guid in waitingQueue {
                var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
                descriptor.fetchLimit = 1
                if let found = try? context.fetch(descriptor), found.isEmpty { cancelWaiting(guid) }
            }
        }
        if isRunning {
            let last = max(lastProgressAt, JobHeartbeat.shared.last)
            if Date().timeIntervalSince(last) > 60, stalledSince == nil { stalledSince = last }
            if currentOrigin == .user { BackgroundWork.shared.workStarted() }
        } else {
            resumeUnfinished()
        }
        BackgroundLog.shared.note("Line refreshed by you: \(isRunning ? "\(stage.label) \(Int(overallFraction * 100))%" : "nothing running"), \(waitingQueue.count) waiting")
        try? await Task.sleep(for: .milliseconds(400))
    }

    /// Errors hit while he was away, per episode: tried again twice, then
    /// left for when he's back (pass 21b).
    @ObservationIgnored private var awayRetries: [String: Int] = [:]

    /// Stop was pressed and the job hasn't ended yet (up to 4 s): the
    /// button says Stopping… rather than looking ignored.
    private(set) var stopping = false

    /// Episodes he stopped. The app's own work (getting Up Next ready,
    /// the overnight window) leaves them alone until he presses Find Ads.
    var stoppedByUser: Set<String> { jobs.stopped }

    private func markStopped(_ guid: String, _ on: Bool) {
        if on { jobs.stop(guid) } else { jobs.permitRetry(guid) }
    }

    /// "2 of 5" while one of his jobs runs and more than one was asked for.
    var batchLabel: String? {
        guard isRunning, currentOrigin == .user, batchTotal > 1 else { return nil }
        return "\(min(batchDone + 1, batchTotal)) of \(batchTotal)"
    }

    /// The place in line, counting from 1, of an episode waiting its turn.
    func linePosition(_ guid: String) -> Int? {
        waitingQueue.firstIndex(of: guid).map { $0 + 1 }
    }

    /// Drag to reorder on the Activity screen. The next job is simply
    /// whichever is first when the current one ends.
    func moveInLine(from offsets: IndexSet, to destination: Int) {
        waitingQueue.move(fromOffsets: offsets, toOffset: destination)
        saveLineOrder()
    }

    /// A paused job he doesn't want resumed (swipe on the Activity screen).
    func forgetPaused(_ guid: String) {
        if pausedLine.contains(guid) {
            pausedLine.drop(guid)
                // Stopped, not just dropped: the app must not pick it up itself.
            markStopped(guid, true)
        }
        setUnfinished(guid, false)
        dropPrep(guid)
    }

    /// Takes an episode out of the line before it starts.
    func cancelWaiting(_ guid: String) {
        guard waitingQueue.contains(guid) else { return }
        markStopped(guid, true)
        batchTotal = max(batchDone, batchTotal - 1)
        setUnfinished(guid, false)
        dropPrep(guid)
        // The task waiting its turn goes too, even mid-wait for the shared
        // slot; otherwise Find Ads on this episode later found it still
        // "scheduled" and did nothing (his 5 Oct phone).
        if !(isRunning && currentEpisodeGUID == guid) {
            userTasks[guid]?.cancel()
            userTasks[guid] = nil
            userTaskTokens[guid] = nil
        }
        BackgroundLog.shared.note("Taken out of the line by you")
    }
    /// A download is waiting for the connection to come back.
    var waitingForConnection = false

    /// Why getting episodes ready ahead is waiting, in words, when it is.
    var speculativePausedReason: String?
    private var backgroundJobStartedAt: Date?
    private var backgroundJobID = UUID()

    var hasBackgroundJob: Bool { backgroundJob != nil }

    static var speculativeHoldReason: String? {
        // His rule: nothing heavy starts in the background on its own.
        if UIApplication.shared.applicationState == .background { return "Waiting until you open PodSkipper" }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return "Waiting — Low Power Mode is on" }
        return heatHoldNow
            ? "Waiting for the \(Diagnostics.deviceName) to cool down" : nil
    }

    // MARK: Heat (Pass 100)

    nonisolated static func isHot(_ state: ProcessInfo.ThermalState) -> Bool { state == .serious || state == .critical }

    /// How long a warm device is left alone before the next piece of work nobody asked for. In his 18 to 29 Dec logs, new
    /// episodes begun on a warm phone made it hot 5 times in 10, against 2 in 57 on a cool one, mostly one started right
    /// after another. All 29 warm spells that turned hot did so within 20 minutes; 50 of the 52 that cooled did too.
    /// One still only warm after this long is staying there (a hot day), and goes on, one episode per wait.
    nonisolated static let warmFor: TimeInterval = 20 * 60

    /// When the last job nobody asked for ended.
    private(set) static var automaticEndedAt: Date?

    static var heatHoldNow: Bool {
        heatHold(ProcessInfo.processInfo.thermalState, warmSince: HeatLog.warmSince(), lastWork: automaticEndedAt)
    }

    /// Whether work nobody asked for waits because of heat.
    nonisolated static func heatHold(_ state: ProcessInfo.ThermalState, warmSince: Date?, lastWork: Date?, now: Date = .now) -> Bool {
        if isHot(state) { return true }
        guard state != .nominal, let since = [warmSince, lastWork].compactMap({ $0 }).max() else { return false }
        return now.timeIntervalSince(since) < warmFor
    }

    /// Called at each change of the device's heat. Heat was looked at only before an automatic job began: on 29 Dec one
    /// made his phone hot, and then ran on for another three minutes until he left the app. It stops now, keeping its transcript and
    /// answers; `PrepareAhead` asks for it again each minute, and it carries on once the device is cool. A job he
    /// started goes on: he is waiting for it, and it paces itself (`ThermalPacing`).
    func heatChanged(_ state: ProcessInfo.ThermalState) {
        ReaderPacing.refresh()
        guard Self.isHot(state) else {
            if UIApplication.shared.applicationState == .active { PrepareAhead.shared.refresh() }
            return
        }
        if maintenanceTask != nil {
            stopMaintenance()
            BackgroundLog.shared.note("Re-labelling older episodes stopped for the heat; it starts again another time")
        }
        stopModelCatchUp()
        styleTask?.cancel()
        if isRunning, currentOrigin == .automatic {
            BackgroundLog.shared.note("Automatic job stopped for the heat at \(stage.label) \(Int(overallFraction * 100))% (what it has done is kept)")
            cancelCurrentJob()
        }
        if isRunning ? currentOrigin == .automatic : backgroundJob != nil { cancelBackgroundWork() }
    }

    /// A speculative job that has sat for minutes without starting anything
    /// is stuck, not busy. Reported: two episodes in Up Next showed
    /// "Waiting" indefinitely and never began. Called on a timer by
    /// `PrepareAhead`; restarts the job with whatever it was holding.
    func restartBackgroundWorkIfStalled() {
        guard let started = backgroundJobStartedAt, !isRunning,
              speculativePausedReason == nil,
              Date().timeIntervalSince(started) > 120 else { return }
        backgroundJob?.cancel()
        backgroundJob = nil
        backgroundJobStartedAt = nil
        backgroundJobID = UUID()
    }

    /// Speculative work that arrived while a real job was running.
    private var deferredSpeculative: [Episode] = []

    /// Stop speculative work. Called when a real job starts.
    func cancelBackgroundWork() {
        backgroundJob?.cancel()
        backgroundJob = nil
        backgroundJobStartedAt = nil
        backgroundJobID = UUID()
    }

    // MARK: - Getting the next job ready while the model waits (pass 20)
    //
    // His 24 Sep diagnostics: with the phone locked, iOS makes the on-device
    // model wait (3–15 times per trip away) and then ends the task whose bar
    // has stopped moving. The model is the only step iOS slows like that.
    // So while his job waits on it away from the app, the next job in his
    // line does everything that needs no model — download, transcript,
    // silences, fingerprints, the ad-free comparison — and the Lock Screen
    // bar keeps moving with real work. When that job's turn comes it goes
    // straight to finding ads.

    /// The ad-free comparison's share of the "Finding ads" step.
    static let adFreeShare = 0.03

    struct Prepared {
        var inserted: [InsertedSpan]
        /// Nil when getting ready stopped short of the fingerprints (pass
        /// 21b: in the background it only downloads and compares).
        var produced: [AdPrints.Produced]?
        var adFree: AdFreeCopy.Outcome?
    }
    @ObservationIgnored private var prepared: [String: Prepared] = [:]
    @ObservationIgnored private var prepJob: Task<Void, Never>?
    /// The episode being got ready ahead of its turn.
    private(set) var preparingGUID: String?
    /// Each prepared (or preparing) episode's share of its job already done.
    @ObservationIgnored private var prepCredit: [String: Double] = [:]
    /// The running job's share done ahead of its turn.
    @ObservationIgnored private var currentCredit = 0.0

    /// Jobs finished plus the share of the ones under way, 0...batchTotal —
    /// the Lock Screen's number. Only ever rises while the line runs.
    var batchCompleted: Double {
        let current = isRunning && currentOrigin == .user ? currentCredit + (1 - currentCredit) * overallFraction : 0
        return min(Double(max(1, batchTotal)), Double(batchDone) + current + prepCredit.values.reduce(0, +))
    }

    func isPreparing(_ guid: String?) -> Bool { guid != nil && preparingGUID == guid }

    func startPrepIfUseful() {
        guard prepJob == nil, isRunning, currentOrigin == .user, stage == .detecting,
              UIApplication.shared.applicationState == .background,
              let context = modelContext, let settings else { return }
        // Not on a hot phone (pass 21). His 27 Sep Diagnostics: getting the
        // next one ready (a second transcriber beside the model) ran while
        // the phone went to "serious", and iOS ends background tasks first
        // under that kind of pressure. His own job matters more than a head
        // start on the next.
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical:
            BackgroundLog.shared.note("Not getting the next one ready: the \(Diagnostics.deviceName) is hot")
            return
        default: break
        }
        for guid in waitingQueue.prefix(2) where prepared[guid] == nil {
            var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
            descriptor.fetchLimit = 1
            guard let episode = try? context.fetch(descriptor).first, !episode.isVideo,
                  episode.processingState != .ready else { continue }
            let plan = Self.plan(for: episode)
            let total = Stage.ordered.reduce(0) { $0 + (plan[$1] ?? 0) }
            let ahead = plan[.downloading] ?? 0   // only the download is done ahead now (pass 21b)
            let share = total > 0 ? ahead / total : 0
            preparingGUID = guid
            BackgroundLog.shared.note("Getting the next one ready while this one finishes — \(episode.title)")
            prepJob = Task { @MainActor [weak self] in
                guard let self else { return }
                await self.prepare(episode, share: share, settings: settings, context: context)
                if self.preparingGUID == guid { self.preparingGUID = nil }
                self.prepJob = nil
                self.startPrepIfUseful()
            }
            return
        }
    }

    private func notePrep(_ guid: String, share: Double, _ fraction: Double, transcribing: Double? = nil) {
        if currentEpisodeGUID == guid {
            // Its turn came while it was still being got ready: its own row
            // and bar follow the transcript being made.
            if let transcribing { stage = .transcribing; stageFraction = max(stageFraction, transcribing) }
        } else if prepared[guid] == nil {
            prepCredit[guid] = max(prepCredit[guid] ?? 0, share * fraction)
        }
    }

    private func prepare(_ episode: Episode, share: Double, settings: AppSettings, context: ModelContext) async {
        let guid = episode.guid
        do {
            let hasAudio = episode.analysableFileURL != nil
            if !hasAudio {
                let filename = try await download(episode)
                guard !episode.wasRemoved else {
                    try? FileManager.default.removeItem(at: FileStore.episodesDirectory.appendingPathComponent(filename))
                    throw CancellationError()
                }
                episode.localFilename = filename
                FileIndex.insert(filename)
                LibraryTotals.shared.invalidate()
                context.saveOrReport()
            }
            notePrep(guid, share: share, 0.1)
            try Task.checkCancellation()
            // Only fetch the bytes ahead. Comparing decoded audio waits for
            // the episode's owned heavy-work slot, preserving phone memory.
            prepared[guid] = Prepared(inserted: [], produced: nil, adFree: nil)
            notePrep(guid, share: share, 1)
            BackgroundLog.shared.note("Got ready ahead (download): \(episode.title)")
        } catch {
            prepCredit[guid] = nil
            guard !episode.wasRemoved else { return }
            BackgroundLog.shared.note("Getting ahead stopped (\(Task.isCancelled ? "cancelled" : error.localizedDescription)): \(episode.title)")
        }
    }

    /// The ad-free comparison's answer, waited for at most two minutes.
    private static func awaitAdFree(_ job: Task<AdFreeCopy.Outcome, Never>?) async -> AdFreeCopy.Outcome? {
        guard let job else { return nil }
        return await withTaskGroup(of: AdFreeCopy.Outcome?.self) { group in
            group.addTask { await job.value }
            group.addTask {
                try? await Task.sleep(for: .seconds(120))
                job.cancel()
                return nil
            }
            var result: AdFreeCopy.Outcome?
            for await value in group {
                if let value { result = value; group.cancelAll() }
            }
            return result ?? AdFreeCopy.Outcome()
        }
    }

    /// Drops what was got ready for an episode taken out of the line.
    private func dropPrep(_ guid: String) {
        if preparingGUID == guid { prepJob?.cancel() }
        prepared[guid] = nil
        prepCredit[guid] = nil
    }

    /// Waits for the getting-ready of this episode, if it's under way, before
    /// its own job does the same work twice.
    private func joinPrep(_ guid: String) async {
        guard preparingGUID == guid, let prep = prepJob else { return }
        stage = .downloading
        await withTaskCancellationHandler {
            await prep.value
        } onCancel: {
            prep.cancel()
        }
    }

    // MARK: - Feed refresh
    //
    // One refresh at a time. Pulling down on the Library while the overnight
    // refresh is running, or pulling twice, joins the refresh already in
    // progress instead of starting a second one that merges the same feeds
    // over the top of it. A refresh only ever adds episodes and fills in
    // details (video, people, ratings) — it never touches a transcript, a
    // found ad, a download or anything being published — so it is safe to
    // run while ads are being found or episodes published.

    private var allFeedsRefresh: Task<Int, Never>?
    private var showRefreshes: [String: Task<Int, Never>] = [:]
    private static let lastRefreshKey = "lastFeedRefresh"

    /// When every feed was last checked, for "Updated 5m ago" and for
    /// deciding whether opening the app should check again.
    static var lastFeedRefresh: Date? {
        let stamp = UserDefaults.standard.double(forKey: lastRefreshKey)
        return stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
    }

    /// Check every subscribed show for new episodes. Returns how many were added.
    @discardableResult
    func refreshAllFeeds(queueNewEpisodes: Bool = false) async -> Int {
        if let running = allFeedsRefresh { return await running.value }
        let task = Task { @MainActor in await self.refreshFeeds(nil, queueNewEpisodes: queueNewEpisodes) }
        allFeedsRefresh = task
        let before = tally.showsChecked
        let added = await task.value
        allFeedsRefresh = nil
        // Pass 93: only when a feed really was read (or there are none to read). It used to be stamped after a check
        // that had no library or no connection, and the next one was then skipped as recent.
        if tally.showsChecked > before || (try? modelContext?.fetchCount(FetchDescriptor<Podcast>())) == 0 {
            UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Self.lastRefreshKey)
        }
        return added
    }

    /// Check one show. Joins a refresh of everything if one is running,
    /// since that covers this show too.
    @discardableResult
    func refreshFeed(of podcast: Podcast, queueNewEpisodes: Bool = false) async -> Int {
        if let running = allFeedsRefresh { return await running.value }
        let key = podcast.feedURL
        if let running = showRefreshes[key] { return await running.value }
        let id = podcast.persistentModelID
        let task = Task { @MainActor in await self.refreshFeeds([id], queueNewEpisodes: queueNewEpisodes) }
        showRefreshes[key] = task
        let added = await task.value
        showRefreshes[key] = nil
        return added
    }

    /// For the background tasks, which have no view to read settings from.
    func refreshFeedsInBackground() async {
        guard await libraryProblem() == nil, !Task.isCancelled else { return }
        await refreshAllFeeds(queueNewEpisodes: settings?.autoQueueNewEpisodes ?? false)
    }

    /// The system's feed check (the `refresh` background task), recorded like a processing window.
    func refreshWindow() async {
        begin(.refresh)
        let problem = await libraryProblem()
        if problem == nil, !Task.isCancelled {
            await refreshAllFeeds(queueNewEpisodes: settings?.autoQueueNewEpisodes ?? false)
        }
        guard !Task.isCancelled else { return }
        endWindow(problem == nil ? .finished : .notReady,
                  reason: problem ?? (NetworkStatus.shared.isOffline ? "no connection" : "no show answered"))
    }

    /// Opening the app checks for new episodes when it has been a while.
    func refreshIfStale(queueNewEpisodes: Bool, olderThan interval: TimeInterval = 30 * 60) {
        if let last = Self.lastFeedRefresh, Date.now.timeIntervalSince(last) < interval { return }
        Task { await refreshAllFeeds(queueNewEpisodes: queueNewEpisodes) }
    }

    @ObservationIgnored private var catchUpTask: Task<Void, Never>?

    /// What follows opening the app — checking the feeds, filling in back
    /// catalogues, re-labelling older episodes — one after another, a few
    /// seconds apart, instead of all in the first second, which is exactly
    /// when he starts scrolling. His report after installing e89234b: the
    /// Library stuttered, then settled by itself (pass 19).
    func catchUpAfterOpening(queueNewEpisodes: Bool) {
        catchUpTask?.cancel()
        catchUpTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, !Task.isCancelled else { return }
            if !DemoData.isEnabled, (Self.lastFeedRefresh.map { Date.now.timeIntervalSince($0) >= 30 * 60 } ?? true) {
                _ = await self.refreshAllFeeds(queueNewEpisodes: queueNewEpisodes)
            }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            // Do not compete with the first interactive scroll on a hot phone.
            // Catalogue indexing and transcript migration are useful housekeeping,
            // but they are not launch-critical work.
            if UIApplication.shared.applicationState == .active,
               Diagnostics.thermalName == "nominal",
               !ProcessInfo.processInfo.isLowPowerModeEnabled {
                LibraryIndexStatus.shared.indexCatalogues()
                await LibraryIndexStatus.shared.moveTranscriptsToFiles()
            }
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, UIApplication.shared.applicationState == .active else { return }
            self.maintain()
            self.classifyMissingStyles()
        }
    }

    private func refreshFeeds(_ only: [PersistentIdentifier]?, queueNewEpisodes: Bool) async -> Int {
        guard let context = modelContext else { return 0 }
        guard let podcasts = try? context.fetch(FetchDescriptor<Podcast>()) else { return 0 }

        // Merged in the background — see `LibraryIndex`. Feeds are fetched a
        // few at a time rather than one after another, and only episodes
        // published since the last refresh count as new for Up Next and
        // notifications.
        let wanted = only.map(Set.init)
        let shows = podcasts
            .filter { !$0.isArchived && (wanted?.contains($0.persistentModelID) ?? true) }
            .map { ($0.persistentModelID, $0.feedURL, $0.title) }
        var freshIDs: [PersistentIdentifier] = []
        var catalogDue: [(PersistentIdentifier, String, String)] = []
        await withTaskGroup(of: (PersistentIdentifier, String, String, ParsedFeed?).self) { group in
            var iterator = shows.makeIterator()
            func addNext() {
                guard let (id, url, title) = iterator.next() else { return }
                group.addTask { (id, url, title, try? await FeedParser.fetch(url)) }
            }
            for _ in 0..<4 { addNext() }
            while let (id, url, title, feed) = await group.next() {
                if let feed {
                    let result = await LibraryIndexStatus.shared.merge(feed, into: id)
                    freshIDs += result.freshIDs
                    tally.showsChecked += 1
                    tally.newEpisodes += result.freshIDs.count
                }
                if only != nil {
                    // One show pulled down: its catalog now.
                    await LibraryIndexStatus.shared.mergeAppleCatalog(into: id, title: feed?.title ?? title,
                                                                      feedURL: url, force: true)
                } else if LibraryIndexStatus.isCatalogDue(feedURL: url) {
                    catalogDue.append((id, feed?.title ?? title, url))
                }
                addNext()
            }
        }
        // Apple's catalog: video streams, clean lengths and episodes older
        // than the feed, daily per show. A few shows per refresh, one at a
        // time with a pause between, after the feeds: on the first run after
        // an update every show was due at once, and thousands of older
        // episodes landing in the library together made scrolling stutter.
        for (id, title, url) in catalogDue.prefix(4) {
            if Task.isCancelled { break }
            await LibraryIndexStatus.shared.mergeAppleCatalog(into: id, title: title, feedURL: url, force: false)
            try? await Task.sleep(for: .seconds(2))
        }
        var fresh: [Episode] = []
        for id in freshIDs {
            // Fetched, not `model(for:)`: that never says no, and an
            // identifier that names nothing comes back as a shell whose
            // first property read is a crash.
            var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.persistentModelID == id })
            descriptor.fetchLimit = 1
            guard let episode = try? context.fetch(descriptor).first else { continue }
            if queueNewEpisodes, episode.podcast?.autoQueueNew == true { episode.isInQueue = true }
            fresh.append(episode)
        }
        if !fresh.isEmpty { context.saveOrReport() }

        if !fresh.isEmpty {
            await NotificationService.notifyNewEpisodes(fresh, settings: settings ?? AppSettings())
        }

        // The automatic download rules — see `AutoDownload`.
        if let settings {
            await AutoDownload.apply(context: context, settings: settings, pipeline: self)
        }
        return fresh.count
    }

    /// Total bytes of downloaded audio sitting on disk.
    nonisolated static func downloadedBytes() -> Int64 {
        episodeFileSizes().values.reduce(0, +)
    }

    /// Pass 65: each downloaded file's size by name, one directory listing.
    nonisolated static func episodeFileSizes() -> [String: Int64] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: FileStore.episodesDirectory,
                                                      includingPropertiesForKeys: [.fileSizeKey]) else {
            return [:]
        }
        var sizes: [String: Int64] = [:]
        for url in files {
            sizes[url.lastPathComponent] = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return sizes
    }

    /// Pass 65: the same, measured off the main thread, for views (Settings
    /// and Backup listed the whole Episodes folder on the main thread).
    nonisolated static func measuredDownloads() async -> Int64 {
        await Task.detached(priority: .utility) { downloadedBytes() }.value
    }

    /// Only live or queued owners protect data. Historical completion and
    /// explicit stops do not prevent the listener from reclaiming storage.
    var protectedCleanupGUIDs: Set<String> {
        let processing = jobs.records.values.filter { $0.status == .queued || $0.status == .running }.map(\.guid)
        let publishing = PublishQueue.shared.jobs.filter { !$0.state.isFinished }.map(\.episodeGUID)
        let owners = [resources.current?.owner].compactMap { $0 } + resources.waitingOwners
        return Self.cleanupProtectedGUIDs(active: [currentEpisodeGUID, preparingGUID,
            PlayerEngine.shared.currentEpisode?.guid, FeedPublisher.shared.currentEpisodeGUID],
            queued: Set(processing + publishing), owners: owners).union(VideoAudio.protectedGUIDs)
    }

    static func cleanupProtectedGUIDs(active: [String?], queued: Set<String>, owners: [String]) -> Set<String> {
        var guids = queued.union(active.compactMap { $0 })
        for owner in owners {
            for prefix in ["episode:", "catchup:", "maintenance:", "styles:", "video:", "publish:"]
                where owner.hasPrefix(prefix) {
                let guid = String(owner.dropFirst(prefix.count))
                if !guid.isEmpty { guids.insert(guid) }
            }
        }
        return guids
    }

    /// Called only after explicit transcript/cache deletion succeeds, after
    /// every reader of that episode has unwound. Pause/stop intent is kept.
    @discardableResult
    func invalidateDeletedTranscript(_ guid: String, keepDownloadStage: Bool = true) -> Bool {
        guard !protectedCleanupGUIDs.contains(guid),
              jobs.invalidateTranscriptCheckpoint(guid, keepDownloadStage: keepDownloadStage) else { return false }
        prepared[guid] = nil
        prepCredit[guid] = nil
        return true
    }

    /// Delete downloaded audio. Transcripts and detected ads are kept, so a
    /// cleared episode only needs re-downloading, not re-analysing.
    ///
    /// Enumeration runs off the main thread. Each short unlink shares an
    /// actor turn with its live ownership check, with a yield between chunks.
    /// Failed files keep their references and do not count as freed space.
    @discardableResult
    func clearDownloads(in directory: URL = FileStore.episodesDirectory,
                        removeItem: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) },
                        retire: @escaping @Sendable (String) -> Void = { FileIndex.remove($0) }) async
        -> (files: Int, bytes: Int64, failed: Int, kept: Int) {
        guard let context = modelContext else { return (0, 0, 0, 0) }
        let descriptor = FetchDescriptor<Episode>(predicate: #Predicate {
            $0.localFilename != nil || $0.extractedAudioFilename != nil
        })
        guard let episodes = try? context.fetch(descriptor) else { return (0, 0, 1, 0) }
        let referenced = Set(episodes.flatMap { [$0.localFilename, $0.extractedAudioFilename].compactMap { $0 } })
        let files = await Task.detached(priority: .userInitiated) { () -> Set<String> in
            let fm = FileManager.default
            return Set(((try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
                .map(\.lastPathComponent))
        }.value
        var result = FileStore.DeletionResult(), kept = Set<String>()
        var protectedNames = Set<String>(), companions = Set<String>()
        var unknownWriter = false
        for (index, name) in files.union(referenced).sorted().enumerated() {
            if Task.isCancelled { break }
            // Recheck in the same actor turn as unlinking. A background
            // deletion with an old snapshot could remove a newly started job.
            if index % 16 == 0 {
                if index > 0 { await Task.yield() }
                if Task.isCancelled { break }
                let protected = protectedCleanupGUIDs
                let live = episodes + [currentEpisode, PlayerEngine.shared.currentEpisode].compactMap { $0 }
                protectedNames = Set(live.filter { protected.contains($0.guid) }
                    .flatMap { [$0.localFilename, $0.extractedAudioFilename].compactMap { $0 } })
                companions = Set(protectedNames.map { MediaExtractor.audioFilename(for: $0) })
                // A queued/prepared episode can acquire a filename after the
                // initial database snapshot. Its bytes are temporarily an
                // unreferenced file here, even after its downloader finishes.
                unknownWriter = !protected.isEmpty || preparingGUID != nil ||
                    (isRunning && stage == .downloading) || FeedPublisher.shared.isPublishing
            }
            if protectedNames.contains(name) || companions.contains(name) || VideoAudio.protectedFilenames.contains(name)
                || (!referenced.contains(name) && unknownWriter) {
                kept.insert(name); continue
            }
            let one = FileStore.deleteNamedFiles([name], in: directory, removeItem: removeItem, retire: retire)
            result.removed.formUnion(one.removed); result.absent.formUnion(one.absent)
            result.failed.formUnion(one.failed); result.bytes += one.bytes
        }
        for episode in episodes {
            if let name = episode.localFilename, result.canRetireAudioReference(name) { episode.localFilename = nil }
            if let name = episode.extractedAudioFilename, result.canRetireAudioReference(name) { episode.extractedAudioFilename = nil }
        }
        LibraryTotals.shared.invalidate()
        var saveFailures = 0
        do { try context.save() } catch { saveFailures = 1 }
        return (result.removed.count, result.bytes, result.failed.count + saveFailures, kept.count)
    }

    /// Work through everything queued that hasn't been processed yet.
    func processPending(limit: Int = 5, origin: Origin = .automatic) async {
        guard let context = modelContext else { return }
        // Note: SwiftData predicates are unreliable with enum comparisons,
        // so we fetch the queue and filter in memory instead.
        let descriptor = FetchDescriptor<Episode>(
            predicate: #Predicate { $0.isInQueue },
            sortBy: [SortDescriptor(\.queueOrder)]
        )
        guard let queued = try? context.fetch(descriptor) else { return }
        let waiting = queued.filter {
            $0.processingState != .ready
                && (origin == .user || (!stoppedByUser.contains($0.guid) && !$0.isExcludedFromAdSkipping))
        }
        // Pass 93: in a background window's few minutes, the episode nearest to done goes first; within the same
        // stage, the order he will hear them in.
        let pending = Array((origin == .user ? waiting : Self.nearestToDoneFirst(waiting)).prefix(limit))
        for (index, episode) in pending.enumerated() {
            guard !Task.isCancelled else { break }
            // Pass 100: one stopped for the heat isn't followed by the next.
            if origin == .automatic, Self.heatHoldNow { break }
            queueRemaining = pending.count - index - 1
            await process(episode, origin: origin)
        }
        queueRemaining = 0
    }

    /// Episodes whose ads were part-way found, then ones with a transcript (or part of one), then the rest; each in
    /// the order given.
    static func nearestToDoneFirst(_ episodes: [Episode], cacheDirectory: URL = URL.cachesDirectory) -> [Episode] {
        let fm = FileManager.default
        func stage(_ e: Episode) -> Int {
            if fm.fileExists(atPath: DetectionCheckpoint.fileURL(guid: e.guid, cacheDirectory: cacheDirectory).path) { return 0 }
            if e.hasTranscript { return 1 }
            return fm.fileExists(atPath: TranscriptCheckpointStore.url(e.guid).path) ? 2 : 3
        }
        return episodes.enumerated().map { (stage($0.element), $0.offset, $0.element) }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    /// The system's processing window (the `processing` background task),
    /// which iOS opens when it chooses — soon after he leaves the app with a
    /// job of his running, or overnight.
    ///
    /// First his own job: carried on if it is still going, resumed if iOS
    /// stopped it. Then feeds are checked (light). Anything heavy the app
    /// would start on its own — getting Up Next ready, re-labelling older
    /// episodes — only on a charger (his rule, 23 Sep).
    func backgroundWindow() async {
        begin(.processing)
        let charging = openWindow?.charging ?? false
        // Pass 93: iOS often has to start the app for the window, and its work used to run before the library was
        // there — 112 of 124 such windows on his iPad did nothing at all.
        if let problem = await libraryProblem() {
            endWindow(.notReady, reason: problem)
            return
        }
        func waitForJob() async {
            while isRunning || headOfLine != nil {
                if Task.isCancelled { return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        await waitForJob()
        resumeUnfinished(inBackground: true)
        await waitForJob()
        guard !Task.isCancelled else { return }
        // iOS opens a window about every half hour overnight, for some five minutes: one in four checks the feeds
        // (seconds, up to a minute on a slow connection), and the rest go straight to finding ads.
        if Self.lastFeedRefresh.map({ Date.now.timeIntervalSince($0) >= 2 * 60 * 60 }) ?? true {
            await refreshFeedsInBackground()
        }
        guard !Task.isCancelled else { return }
        if charging {
            await processPending()
            await maintainNow()
            // Pass 58: what the model still owes (left for the screen earlier),
            // read by the CPU copy while the phone charges.
            if CPUReading.isAvailable, OvernightWindow.allowsFullSpeed, !Task.isCancelled {
                catchUpModelReads()
                try? await Task.sleep(for: ModelFinder.catchUpDelay + .seconds(2))
                await waitForJob()
            }
        }
        guard !Task.isCancelled else { return }
        endWindow(.finished, reason: idleReason(charging: charging))
    }

    private func begin(_ kind: BackgroundWindow.Kind) {
        let battery = UIDevice.current.batteryState
        let window = BackgroundWindow(kind: kind, opened: .now, startedApp: modelContext == nil,
                                      charging: battery == .charging || battery == .full, build: BuildInfo.commit)
        touched = []
        openWindow = (window.id, tally, window.charging)
        windowLog.open(window)
        guard kind == .processing else { return }
        BackgroundLog.shared.note("\(Diagnostics.systemName) opened a processing window (\(window.charging ? "charging" : "on battery"))"
                                  + (window.startedApp ? " — started PodSkipper for it" : "")
                                  + (isRunning ? " — job running" : "") + (unfinishedJobs.isEmpty ? "" : " — \(unfinishedJobs.count) of yours unfinished"))
    }

    private func endWindow(_ ending: BackgroundWindow.Ending, reason: String?) {
        guard let window = openWindow else { return }
        openWindow = nil
        if isRunning, let guid = currentEpisodeGUID { touched.insert(guid) }
        var work = tally - window.before
        work.carriedOn = max(0, touched.count - work.finished)
        windowLog.close(window.id, ending: ending, work: work, setup: LaunchSetup.shared.seconds, reason: reason)
    }

    /// iOS wants its time back: everything finished so far goes to disk, and a job of his asks for the next window
    /// as soon as iOS is willing rather than waiting for tonight's charger.
    func windowExpired() {
        activeCheckpoint?.save()
        jobs.flush()
        endWindow(.expired, reason: "it was still getting ready")
        if !unfinishedJobs.isEmpty { Self.scheduleNext(soon: true) }
    }

    /// Why a window that ran to its end found nothing heavy to do, in plain words.
    private func idleReason(charging: Bool) -> String {
        if pausedLine.isPaused { return "you paused finding ads" }
        if let error = jobs.storageError { return "the list of jobs couldn’t be read (\(error))" }
        if !charging { return "nothing of yours was waiting, and other work waits for a charger" }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return "Low Power Mode is on" }
        if Self.isHot(ProcessInfo.processInfo.thermalState) { return "the \(Diagnostics.deviceName) was too hot" }
        return "every episode was up to date"
    }

    // MARK: - Reusing a transcript

    /// The transcript already stored on this episode, if it is complete enough
    /// to trust.
    ///
    /// "Complete enough" means it reaches the end of the audio. A transcript
    /// that stops at eleven minutes of a fifty-minute episode is the wreckage
    /// of a run that was killed part way, and reusing it would silently mean
    /// no ads are ever found in the other thirty-nine minutes. When the
    /// episode's duration is unknown — some feeds simply don't say — a
    /// transcript with real content in it is taken at face value, because the
    /// alternative is re-transcribing an hour of audio every single time.
    private static func reusableTranscript(for episode: Episode) async -> [TranscriptSegment]? {
        let lines = await episode.loadTranscript()
        guard lines.count >= 10, let last = lines.last else { return nil }

        if episode.duration > 0 {
            // Generous: the tail of an episode is often music or silence and
            // produces no words at all, so demanding the last second would
            // reject perfectly good transcripts.
            let shortfall = episode.duration - last.end
            guard shortfall <= max(60, episode.duration * 0.08) else { return nil }
        }

        return lines.map { TranscriptSegment(text: $0.text, start: $0.start, end: $0.end, words: $0.words ?? []) }
    }

    // MARK: - Download

    /// Makes sure an episode's audio is on disk, downloading it if it is not.
    ///
    /// Publishing needs the file — it has to cut the ads out of something —
    /// and it used to `continue` silently past any episode whose audio had been
    /// deleted to save space. The result was a Publish that reported success
    /// and quietly published nothing, which is the most confusing possible
    /// outcome.
    ///
    /// It does not touch the transcript or the detection: an episode that is
    /// already `.ready` stays ready.
    @discardableResult
    func ensureDownloaded(_ episode: Episode) async -> Bool {
        if let url = episode.localFileURL,
           FileManager.default.fileExists(atPath: url.path) { return true }
        let ownership = VideoAudio.protect(guid: episode.guid)
        defer { VideoAudio.release(ownership) }
        guard let filename = try? await download(episode) else { return false }
        guard !episode.wasRemoved else {
            try? FileManager.default.removeItem(at: FileStore.episodesDirectory.appendingPathComponent(filename))
            return false
        }
        episode.localFilename = filename
        FileIndex.insert(filename)
        modelContext?.saveOrReport()
        return true
    }

    private static let downloadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 60 * 60 * 3
        return URLSession(configuration: config)
    }()

    /// Pass 31 (his 6 Oct Diagnostics): a download that stands still is
    /// started again rather than left to hang — "No progress for 2 min at
    /// Downloading audio 0%" on screen, and a locked-phone job iOS ended
    /// after the bar stood at "Downloading audio 19%" (a bar that doesn't
    /// move is also what makes iOS ask whether to keep going).
    nonisolated static let downloadStallLimit: TimeInterval = 45
    struct DownloadStalled: LocalizedError {
        var errorDescription: String? { "The download stood still for \(Int(ProcessingPipeline.downloadStallLimit)) s" }
    }

    private func download(_ episode: Episode) async throws -> String {
        var attempt = 1
        while true {
            do {
                return try await downloadOnce(episode)
            } catch is DownloadStalled where attempt < 3 {
                attempt += 1
                BackgroundLog.shared.note("Download stood still for \(Int(Self.downloadStallLimit)) s; starting it again (try \(attempt) of 3): \(episode.title)")
                try Task.checkCancellation()
            }
        }
    }

    private func downloadOnce(_ episode: Episode) async throws -> String {
        guard let url = URL(string: episode.audioURL) else {
            throw URLError(.badURL)
        }
        // No connection: wait for one instead of failing the job. A download
        // that loses signal part-way also waits (`waitsForConnectivity`)
        // rather than erroring at once.
        if NetworkStatus.shared.isOffline {
            waitingForConnection = true
            await NetworkStatus.shared.waitUntilOnline()
            waitingForConnection = false
            try Task.checkCancellation()
        }
        // Keep the original extension; AVAudioFile cares.
        let ext = url.pathExtension.isEmpty ? "mp3" : url.pathExtension
        let filename = "\(UUID().uuidString).\(ext)"
        let destination = FileStore.episodesDirectory.appendingPathComponent(filename)

        // Pass 24: the bar moves with the bytes. His 29 Sep Diagnostics
        // (81eb4a3): "iOS ended the carry-on task early after 31 s at
        // Downloading audio 0%" — the old one-shot download said nothing
        // until the whole file was in, so iOS saw a job standing still.
        let box = DownloadTaskBox()
        let token = jobToken
        let watcher = Task { @MainActor [weak self] in
            var lastBytes: Int64 = -1
            var lastChange = Date.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                // Bytes standing still: start again (any job, ahead or not).
                let bytes = box.received
                if bytes != lastBytes { lastBytes = bytes; lastChange = .now }
                else if Date.now.timeIntervalSince(lastChange) > Self.downloadStallLimit,
                        !NetworkStatus.shared.isOffline {
                    box.stall()
                    return
                }
                guard let self, self.jobToken == token, self.isRunning,
                      self.currentEpisodeGUID == episode.guid, self.stage == .downloading else { continue }
                if let fraction = box.fraction, fraction > 0 { self.stageFraction = min(0.99, fraction) }
            }
        }
        defer { watcher.cancel() }
        let response: URLResponse = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URLResponse, Error>) in
                // The temporary file is gone once this handler returns, so it
                // is moved inside it.
                let task = Self.downloadSession.downloadTask(with: url) { tempURL, response, error in
                    if box.stalled { continuation.resume(throwing: DownloadStalled()); return }
                    if let error { continuation.resume(throwing: error); return }
                    guard let tempURL, let response else { continuation.resume(throwing: URLError(.badServerResponse)); return }
                    do {
                        try? FileManager.default.removeItem(at: destination)
                        try FileManager.default.moveItem(at: tempURL, to: destination)
                        continuation.resume(returning: response)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
                box.set(task)
                task.resume()
                if Task.isCancelled { task.cancel() }
            }
        } onCancel: {
            box.cancel()
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: destination)
            throw URLError(.badServerResponse)
        }
        return filename
    }

    // MARK: - Background scheduling

    /// Register at launch. iOS decides when to actually run this — typically
    /// overnight while charging on Wi-Fi, which is exactly when you want an
    /// hour of transcription happening.
    static func registerBackgroundTask(handler: @escaping @Sendable () async -> Void) {
        // Registering a name Info.plist doesn't declare stops the app at
        // launch; under an unexpected bundle ID it simply goes without.
        guard BackgroundIDs.isDeclaredForThisApp else { return }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: backgroundTaskID, using: nil) { task in
            guard let task = task as? BGProcessingTask else { return }
            // Pass 58: inside a task that waited for a charger, iOS lifts its
            // background CPU limit — the CPU copy of the model reads flat out.
            OvernightWindow.began()
            Task { @MainActor in ReaderPacing.refresh() }
            // Before the work: a job the window can't finish then asks for an earlier one (`windowExpired`).
            scheduleNext()
            run(handler, finish: FinishOnce { task.setTaskCompleted(success: $0) }, onExpiration: { task.expirationHandler = $0 }) {
                OvernightWindow.ended()
                Task { @MainActor in ReaderPacing.refresh() }
            }
        }
    }

    /// Runs a background task's work and answers iOS once, whichever ends first (Pass 93). When the time runs out
    /// the work is told to stop and what it has is saved, within a second even if the main thread is busy.
    private static func run(_ handler: @escaping @Sendable () async -> Void, finish: FinishOnce,
                            onExpiration: (@escaping () -> Void) -> Void, ended: @escaping @Sendable () -> Void) {
        let work = Task {
            await handler()
            // Cancelled: the expiration below saves first, then answers.
            guard !Task.isCancelled else { return }
            ended()
            await MainActor.run { AwayMemory.releaseIfAway() }
            finish(success: true)
        }
        onExpiration {
            ended()
            work.cancel()
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 1) { finish(success: false) }
            Task { @MainActor in
                shared.windowExpired()
                AwayMemory.releaseIfAway(working: false)
                finish(success: false)
            }
        }
    }

    /// Checking feeds for new episodes, on the system's schedule. A short
    /// task — iOS allows about thirty seconds — so it only fetches and
    /// merges; finding ads is the processing task's job.
    static var refreshTaskID: String { BackgroundIDs.refresh }

    static func registerRefreshTask(handler: @escaping @Sendable () async -> Void) {
        guard BackgroundIDs.isDeclaredForThisApp else { return }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            scheduleRefresh()
            run(handler, finish: FinishOnce { task.setTaskCompleted(success: $0) },
                onExpiration: { task.expirationHandler = $0 }) {}
        }
    }

    /// Asks for the next check in about two hours. iOS decides when it
    /// actually runs, learning from when the app is used.
    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 60 * 60)
        Task {
            do { try await BackgroundWork.submit(request) }
            catch { BackgroundLog.shared.note("\(Diagnostics.systemName) did not schedule background work: \(await BackgroundWork.explain(error))") }
        }
    }

    /// `soon` drops the fifteen-minute floor and the power requirement. Used
    /// when the app is backgrounded with a job already in flight — the work
    /// was already started deliberately, so waiting for the overnight window
    /// would just look like the app had stopped.
    ///
    /// Otherwise it always waits for a charger: the overnight window only
    /// does heavy work the app started on its own, and that never runs on
    /// battery in the background (his rule, 23 Sep).
    static func scheduleNext(soon: Bool = false) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: backgroundTaskID)
        let request = BGProcessingTaskRequest(identifier: backgroundTaskID)
        request.requiresNetworkConnectivity = true   // downloads
        request.requiresExternalPower = !soon
        OvernightWindow.noteRequest(needsPower: !soon)
        let earliest: Date? = soon ? nil : Date(timeIntervalSinceNow: 15 * 60)
        request.earliestBeginDate = earliest
        Task {
            do { try await BackgroundWork.submit(request) }
            catch { BackgroundLog.shared.note("\(Diagnostics.systemName) did not schedule background work: \(await BackgroundWork.explain(error))") }
        }
    }
}

/// Passes progress to the screen a few times a second at most.
///
/// The transcriber and the analyser report after every buffer — hundreds of
/// times a second — and each report was its own hop onto the main thread and
/// its own redraw of every view showing the bar. Four a second looks the same
/// and leaves the main thread free to scroll.
final class ProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var lastValue = -1.0
    private var lastTime = 0.0
    private let apply: @MainActor (Double) -> Void

    init(_ apply: @escaping @MainActor (Double) -> Void) { self.apply = apply }

    func report(_ value: Double) {
        let now = CFAbsoluteTimeGetCurrent()
        let send: Bool = lock.withLock {
            let finished = value >= 1 && lastValue < 1
            guard finished || (now - lastTime >= 0.25 && abs(value - lastValue) >= 0.003) else { return false }
            lastTime = now
            lastValue = value
            return true
        }
        guard send else { return }
        let apply = self.apply
        Task { @MainActor in apply(value) }
    }
}

/// Pass 45: the model's own status words ("Writing its answer · 37 tokens")
/// came once per token — a main-thread hop and a redraw of the Now card and
/// the activity bar each time, while he scrolled Activity during Find Ads.
/// Now at most four a second; a new kind of message (a new part, reading
/// instead of writing) still goes at once.
final class StatusThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var lastShape = ""
    private var lastTime = 0.0

    /// Whether `message` should be shown now.
    func admits(_ message: String) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        let shape = message.filter { !$0.isNumber }
        return lock.withLock {
            guard shape != lastShape || now - lastTime >= 0.25 else { return false }
            lastShape = shape
            lastTime = now
            return true
        }
    }
}

/// The running download, shared between the pipeline (which reads its
/// progress twice a second) and the cancellation handler (pass 24).
private final class DownloadTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDownloadTask?

    private var didStall = false

    func set(_ task: URLSessionDownloadTask) { lock.withLock { self.task = task } }
    func cancel() { lock.withLock { task }?.cancel() }
    /// Bytes in so far.
    var received: Int64 { lock.withLock { task?.countOfBytesReceived ?? 0 } }
    /// Gave up on it for standing still (pass 31).
    func stall() { lock.withLock { didStall = true }; cancel() }
    var stalled: Bool { lock.withLock { didStall } }

    /// Nil until the server has said how big the file is.
    var fraction: Double? {
        guard let progress = lock.withLock({ task?.progress }), progress.totalUnitCount > 0 else { return nil }
        return progress.fractionCompleted
    }
}
