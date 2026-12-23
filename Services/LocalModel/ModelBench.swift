import Foundation
import Observation
import UIKit
import Darwin

/// One finder's answer to one sample.
struct BenchResult: Codable, Sendable, Equatable, Identifiable {
    var runID: UUID
    var policyVersion: Int
    var sampleVersion: Int
    var engine: String
    var name: String
    var sample: BenchSample
    var date: Date
    var score: Double?
    var readTPS: Double
    var writeTPS: Double
    var seconds: Double
    var peakBytes: Int
    var found: [String]
    var error: String?
    var answerStart: String
    var modelIdentity: String?
    var thermalBefore: Int
    var thermalAfter: Int
    var batteryDelta: Double?
    var freeMemoryBefore: Int
    var freeMemoryAfter: Int
    /// Pass 36 (his request: every attempt traceable): what happened, the
    /// app build it ran on, and how far it got. nil on records made before.
    var outcome: Outcome?
    var appBuild: String?
    var stage: String?
    /// Pass 54: the sample's checks, kind by kind (version 2 samples).
    var checks: BenchChecks?
    /// Pass 63: the four parts of the score (ads cut, show kept, edges,
    /// kinds). For a model, `score`/`quality` are what PodSkipper would
    /// save — its answer after the app's cut check — and `rawScore`/
    /// `rawQuality` the model's own answer before it. Nil on earlier records
    /// and for the Reader and Apple Intelligence (nothing checks them).
    var quality: PodTestScore.Quality?
    var rawScore: Double?
    var rawQuality: PodTestScore.Quality?
    /// The share of the sample's lines the model was shown (Hard: the
    /// stretches Find Ads would show it).
    var shareRead: Double?

    /// Pass 36: each attempt's ending, so an earlier success can't hide a new
    /// failure and a stop or a closure is its own record.
    enum Outcome: String, Codable, Sendable, CaseIterable {
        case completed
        /// It answered, but not a complete, readable classification.
        case invalidOutput
        /// The model couldn't be prepared or loaded.
        case loadFailed
        /// Failed after loading (or before, for another reason).
        case failed
        /// He stopped it.
        case stopped
        /// PodSkipper closed while it ran (iOS, a crash, or a forced quit —
        /// Reports from iOS may say which).
        case interrupted

        var title: String {
            switch self {
            case .completed: "Completed"
            case .invalidOutput: "Incomplete or unreadable answer"
            case .loadFailed: "Couldn't load"
            case .failed: "Failed"
            case .stopped: "Stopped by you"
            case .interrupted: "PodSkipper closed during the test"
            }
        }
    }

    /// The ending, for records made before Pass 36 too.
    var resolvedOutcome: Outcome {
        if let outcome { return outcome }
        guard let error else { return .completed }
        if error.contains("closed") { return .interrupted }
        if error.hasPrefix("Loading") || error.contains("Couldn't load") { return .loadFailed }
        if error.contains("answer limit") || error.contains("incomplete or invalid") { return .invalidOutput }
        return .failed
    }

    init(engine: String, name: String, sample: BenchSample, date: Date, score: Double?,
         readTPS: Double = 0, writeTPS: Double = 0, seconds: Double = 0, peakBytes: Int = 0,
         found: [String] = [], error: String? = nil, answerStart: String = "",
         thermalBefore: Int = -1, thermalAfter: Int = -1, batteryDelta: Double? = nil,
         freeMemoryBefore: Int = 0, freeMemoryAfter: Int = 0,
         policyVersion: Int? = nil, sampleVersion: Int? = nil, runID: UUID = UUID(), modelIdentity: String? = nil,
         outcome: Outcome? = nil, appBuild: String? = BuildInfo.commit, stage: String? = nil) {
        self.modelIdentity = modelIdentity
        self.outcome = outcome; self.appBuild = appBuild; self.stage = stage
        self.runID = runID; self.policyVersion = policyVersion ?? Self.currentPolicy(for: engine)
        self.sampleVersion = sampleVersion ?? sample.version
        self.engine = engine; self.name = name; self.sample = sample; self.date = date; self.score = score
        self.readTPS = readTPS; self.writeTPS = writeTPS; self.seconds = seconds; self.peakBytes = peakBytes
        self.found = found; self.error = error; self.answerStart = answerStart
        self.thermalBefore = thermalBefore; self.thermalAfter = thermalAfter
        self.batteryDelta = batteryDelta; self.freeMemoryBefore = freeMemoryBefore; self.freeMemoryAfter = freeMemoryAfter
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runID = try c.decodeIfPresent(UUID.self, forKey: .runID) ?? UUID()
        policyVersion = try c.decodeIfPresent(Int.self, forKey: .policyVersion) ?? 0
        sampleVersion = try c.decodeIfPresent(Int.self, forKey: .sampleVersion) ?? 0
        engine = try c.decode(String.self, forKey: .engine)
        name = try c.decode(String.self, forKey: .name)
        sample = try c.decode(BenchSample.self, forKey: .sample)
        date = try c.decode(Date.self, forKey: .date)
        score = try c.decodeIfPresent(Double.self, forKey: .score)
        readTPS = try c.decodeIfPresent(Double.self, forKey: .readTPS) ?? 0
        writeTPS = try c.decodeIfPresent(Double.self, forKey: .writeTPS) ?? 0
        seconds = try c.decodeIfPresent(Double.self, forKey: .seconds) ?? 0
        peakBytes = try c.decodeIfPresent(Int.self, forKey: .peakBytes) ?? 0
        found = try c.decodeIfPresent([String].self, forKey: .found) ?? []
        error = try c.decodeIfPresent(String.self, forKey: .error)
        modelIdentity = try c.decodeIfPresent(String.self, forKey: .modelIdentity)
        answerStart = try c.decodeIfPresent(String.self, forKey: .answerStart) ?? ""
        thermalBefore = try c.decodeIfPresent(Int.self, forKey: .thermalBefore) ?? -1
        thermalAfter = try c.decodeIfPresent(Int.self, forKey: .thermalAfter) ?? -1
        batteryDelta = try c.decodeIfPresent(Double.self, forKey: .batteryDelta)
        freeMemoryBefore = try c.decodeIfPresent(Int.self, forKey: .freeMemoryBefore) ?? 0
        freeMemoryAfter = try c.decodeIfPresent(Int.self, forKey: .freeMemoryAfter) ?? 0
        outcome = try c.decodeIfPresent(Outcome.self, forKey: .outcome)
        appBuild = try c.decodeIfPresent(String.self, forKey: .appBuild)
        stage = try c.decodeIfPresent(String.self, forKey: .stage)
        checks = try? c.decodeIfPresent(BenchChecks.self, forKey: .checks)
        quality = try? c.decodeIfPresent(PodTestScore.Quality.self, forKey: .quality)
        rawScore = try? c.decodeIfPresent(Double.self, forKey: .rawScore)
        rawQuality = try? c.decodeIfPresent(PodTestScore.Quality.self, forKey: .rawQuality)
        shareRead = try? c.decodeIfPresent(Double.self, forKey: .shareRead)
    }

    /// "Ads cut 96% · Show kept 100%", when this record has the parts.
    var breakdown: String? { quality?.short }

    /// "Model alone 71% · with PodSkipper's check 93%", for a model's run.
    var rawAndChecked: String? {
        guard let rawScore, let score else { return nil }
        return "Model alone \(PodTestScore.Quality.percent(rawScore)) · with PodSkipper’s check \(PodTestScore.Quality.percent(score))"
    }

    var id: UUID { runID }
    var lookupKey: String { engine + "/" + sample.rawValue }
    var isComparable: Bool { policyVersion == Self.currentPolicy(for: engine) && sampleVersion == sample.version }

    /// Pass 31: open models are asked differently now (short answer, each
    /// stretch numbered from 0, thinking handled per template), so their
    /// earlier results are marked "earlier policy". Apple Intelligence is
    /// asked as before.
    /// Pass 70: the Reader's Basic and Hard follow the detector — its
    /// policy is `readerPolicy(detector:)`, so a new `AdDetector.version`
    /// (new Readers, new rules) marks every earlier Reader result "earlier
    /// policy" by itself. Records saved before Pass 70 hold 2, which names
    /// no detector, so they read as earlier policy too; they still decode
    /// and stay in the history.
    static func currentPolicy(for engine: String, detector: Int = AdDetector.version) -> Int {
        switch engine {
        case "reader": readerPolicy(detector: detector)
        case "apple": 2
        default: 3
        }
    }

    /// 1,000 + the detector version (1,066 for detector 66): never equal to
    /// the policies before Pass 70 (0, 2, 3).
    static let readerPolicyBase = 1_000
    static func readerPolicy(detector: Int = AdDetector.version) -> Int { readerPolicyBase + detector }

    /// The detector a Reader result was measured with (nil before Pass 70).
    var readerDetectorVersion: Int? {
        engine == "reader" && policyVersion > Self.readerPolicyBase ? policyVersion - Self.readerPolicyBase : nil
    }
}

/// Every result, kept across launches, and which finders are turned on.
@MainActor
@Observable
final class ModelBench {
    static let shared = ModelBench()

    private(set) var results: [String: BenchResult] = [:]
    private(set) var history: [BenchResult] = [] {
        didSet { byEngine = nil }
    }
    /// Pass 56: every run per engine, newest first, made once per change to
    /// `history` — the Compare page's ~60 rows each filtered and sorted all
    /// of it (461 runs on his phone) every time they were drawn.
    @ObservationIgnored private var byEngine: [String: [BenchResult]]?
    private(set) var disabled: Set<String> = []
    /// The finder being tested now, and its current step.
    private(set) var running: String?
    private(set) var runningName: String?
    private(set) var runningSample: BenchSample?
    private(set) var step = ""
    private(set) var stopping = false
    private(set) var waiting = false
    private(set) var startedAt: Date?
    /// 0–1 through the test, as far as the model reports it (pass 29).
    private(set) var fraction: Double = 0
    private(set) var requestError: String?
    /// Pass 33: which engine's row the request error belongs to, so it is
    /// shown where he tapped rather than at the top of the page.
    private(set) var requestErrorEngine: String?
    @ObservationIgnored private var cooledAtStart: Double = 0
    @ObservationIgnored private var activeRunID: UUID?
    @ObservationIgnored private var task: Task<Void, Never>?

    private static let resultsKey = "modelBench.results.v1"
    private static let historyKey = "modelBench.history.v2"
    @ObservationIgnored private let defaults: UserDefaults
    private static let disabledKey = "modelBench.disabled.v1"

    /// Pass 64: the heavy-work slot it waits for (tests give it their own).
    @ObservationIgnored let coordinator: HeavyWorkCoordinator

    init(defaults: UserDefaults = .standard, recoverInterrupted: Bool = true,
         coordinator: HeavyWorkCoordinator? = nil) {
        self.defaults = defaults
        self.coordinator = coordinator ?? .shared
        let d = defaults
        if let data = d.data(forKey: Self.resultsKey),
           let saved = try? JSONDecoder().decode([String: BenchResult].self, from: data) {
            results = saved
        }
        disabled = Set(d.stringArray(forKey: Self.disabledKey) ?? [])
        if let data = d.data(forKey: Self.historyKey),
           let saved = try? JSONDecoder().decode([BenchResult].self, from: data) {
            history = saved
            for result in saved.sorted(by: { $0.date < $1.date }) { results[result.lookupKey] = result }
        } else {
            history = Array(results.values)
        }
        importOldSelfTests()
        // Pass 36: the test that was running when an earlier launch ended is
        // its own record — always, even when the model has earlier results
        // (it used to be added only when it had none, so a new closure could
        // hide behind an old success).
        if recoverInterrupted, let attempt = BenchAttempt.staleFromEarlierLaunch(defaults: defaults) {
            save(attempt.interruptedResult())
        }
        // Read at launch, so a model that got the app closed shows it at once.
        if recoverInterrupted, let killed = Breadcrumb.staleFromEarlierLaunch() {
            let smaller = Breadcrumb.lowerCap(model: killed.model, below: killed.window)
            BackgroundLog.shared.note("Last time iOS closed PodSkipper while \(LocalModelSpec.named(killed.model).name) was reading parts of \(killed.window) tokens. From now on it reads at most \(smaller) at a time.")
        }
        if recoverInterrupted, let preparing = CoreAIPreparation.staleFromEarlierLaunch() {
            BackgroundLog.shared.note("Last time PodSkipper closed while Core AI was preparing \(preparing.name) for this \(Diagnostics.deviceName) (\(CoreAIPreparation.clock(Date.now.timeIntervalSince(preparing.started))) after it started, or less). Core AI doesn't resume a preparation; the next load starts it again. No crash report means it was most likely closed by hand or by iOS; see Reports from iOS.")
        }
        if recoverInterrupted, let stopped = CoreAIInFlight.staleFromEarlierLaunch() {
            // Pass 43: said as it was (his 19 Oct notes blamed an on-phone
            // compile for closures mid-answer on part 5 of 5).
            BackgroundLog.shared.note(CoreAIInFlight.launchNote(stopped))
            // Pass 32: an episode it closed the app on isn't read by it again
            // in a loop; a test's own result says so. Pass 43: iOS closing
            // PodSkipper in the background isn't held against the model.
            if !stopped.away {
                CoreAICrashGuard.remember(stopped)
                CoreAIStability.record(stopped)
            }
        }
    }

    /// The newest attempt (whatever its ending).
    func result(_ engine: String, _ sample: BenchSample) -> BenchResult? { results[engine + "/" + sample.rawValue] }

    /// Pass 36: the newest attempt that scored under today's sample and
    /// policy — kept for ranking when a later attempt fails or is stopped.
    func lastScored(_ engine: String, _ sample: BenchSample) -> BenchResult? {
        runs(engine).first { $0.sample == sample && $0.isComparable && $0.score != nil }
    }

    /// Every run of one engine, newest first.
    func runs(_ engine: String) -> [BenchResult] {
        _ = history   // observed, so a new run redraws the rows that show it
        if byEngine == nil {
            byEngine = Dictionary(grouping: history, by: \.engine).mapValues { $0.sorted { $0.date > $1.date } }
        }
        return byEngine?[engine] ?? []
    }

    /// 0–1 across the samples it has taken, or nil if never tested.
    /// Pass 64: a model's own answer (before PodSkipper's check) where the
    /// record has it — what picks the next model when one is deleted — so a
    /// model that finds nothing doesn't rank on the Reader's cuts.
    func score(_ engine: String) -> Double? {
        let scores = BenchSample.allCases.compactMap { lastScored(engine, $0) }.compactMap { $0.rawScore ?? $0.score }
        guard !scores.isEmpty else { return nil }
        return scores.reduce(0, +) / Double(scores.count)
    }

    /// Pass 46: the best score of any engine that ran a model of this name
    /// (Core AI ids or MLX ones), for a read logged by name only.
    func score(named name: String, coreAI: Bool) -> Double? {
        Set(history.filter { $0.name == name && $0.engine.hasPrefix("coreai.") == coreAI }.map(\.engine))
            .compactMap(score).max()
    }

    /// Accuracy is always the primary ordering; speed only breaks equal scores.
    func rank(_ engine: String) -> Double { score(engine) ?? -1 }
    func speed(_ engine: String) -> Double {
        BenchSample.allCases.compactMap { lastScored(engine, $0) }.map(\.readTPS).max() ?? 0
    }

    /// Every result as text, for the Diagnostics file.
    var summary: String {
        let sorted = history.sorted { ($0.name, $0.sample.rawValue) < ($1.name, $1.sample.rawValue) }
        return sorted.map(Self.line).joined(separator: "  ||  ")
    }

    private static func line(_ r: BenchResult) -> String {
        let score: String = r.score.map { "\(Int(($0 * 100).rounded()))%" } ?? "✕ \(r.error ?? "")"
        let found: String = r.found.isEmpty ? "nothing" : r.found.joined(separator: ", ")
        let began: String = r.answerStart.isEmpty ? ""
            : " · began: " + String(r.answerStart.replacingOccurrences(of: "\n", with: " ").prefix(160))
        let speed = "\(Int(r.readTPS.rounded())) tok/s · \(Int(r.seconds.rounded())) s"
        var device = ""
        if r.thermalBefore >= 0 || r.thermalAfter >= 0 { device += " · thermal \(r.thermalBefore)→\(r.thermalAfter)" }
        if let delta = r.batteryDelta { device += String(format: " · battery %.1f%%", delta * 100) }
        let build = r.appBuild.map { " · build " + $0 } ?? ""
        var stage = (r.stage.map { " · at: " + $0 } ?? "") + (r.checks.map { " · checks: " + $0.summary } ?? "")
        if let q = r.quality { stage += " · " + q.summary }
        if let raw = r.rawScore { stage += " · model alone \(Int((raw * 100).rounded()))%" + (r.rawQuality.map { " (" + $0.short + ")" } ?? "") }
        if let share = r.shareRead { stage += " · shown \(Int((share * 100).rounded()))% of the lines" }
        return "\(r.name) [\(r.engine)] · run \(r.runID.uuidString) · \(r.sample.title) · \(r.resolvedOutcome.rawValue)\(build)\(stage) · policy \(r.policyVersion) · \(score) · \(speed) · found: \(found)\(began)\(device)"
    }

    func clearRequestError() { requestError = nil; requestErrorEngine = nil }

    func isEnabled(_ engine: String) -> Bool { !disabled.contains(engine) }

    func setEnabled(_ engine: String, _ on: Bool) {
        if on { disabled.remove(engine) } else { disabled.insert(engine) }
        defaults.set(Array(disabled), forKey: Self.disabledKey)
    }

    func latestSummary(_ engine: String) -> String? {
        let results = BenchSample.allCases.compactMap { sample -> String? in
            guard let result = result(engine, sample) else { return nil }
            return sample.title + ": " + ((result.rawScore ?? result.score).map { "\(Int(($0 * 100).rounded()))%" } ?? result.resolvedOutcome.title)
                + (result.isComparable ? "" : " · earlier policy")
        }
        return results.isEmpty ? nil : results.joined(separator: " · ")
    }

    var isRunning: Bool { running != nil }

    // MARK: Running

    /// Both samples with the selected downloaded model.
    func testSelectedModel(sample: BenchSample) {
        let spec = ModelStore.shared.selected
        guard ModelStore.shared.isReady, isEnabled(spec.id) else {
            requestError = "Download the selected MLX model before testing it."
            requestErrorEngine = spec.id
            return
        }
        testModel(spec, sample: sample)
    }

    /// Pass 32 (his 7 Oct request): Basic or Hard on any downloaded,
    /// switched-on MLX model, from its own row — it doesn't have to be the
    /// chosen one.
    func testModel(_ spec: LocalModelSpec, sample: BenchSample) {
        guard ModelStore.shared.isDownloaded(spec), isEnabled(spec.id) else {
            requestError = "Download " + spec.name + " and switch it on before testing it."
            requestErrorEngine = spec.id
            return
        }
        start(engine: spec.id, name: spec.name, sample: sample, modelIdentity: spec.id + " @ " + spec.revision) { sample in
            let plan = try await self.readingPlan(sample, engine: spec.id, focused: sample.usesFocus)
            let report = try await LocalJudge.shared.judgeReport(
                lines: plan.lines, show: sample.show, title: sample.episode, notes: sample.notes,
                evidence: [], only: plan.only, model: spec, progress: self.progressHandler(),
                status: self.statusHandler(engine: spec.id), requireCompleteAnswer: true)
            try Task.checkCancellation()
            return Self.classificationResult(report, engine: spec.id, name: spec.name, sample: sample, plan: plan)
        }
    }

    /// Pass 59 (his 7 Nov question: why isn't the CPU copy in Compare
    /// Models?): Basic or Hard on the CPU copy of Qwen3.5 4B. The test runs
    /// with PodSkipper on screen, so it reads at full speed, as overnight.
    nonisolated static var cpuEngineID: String { CPUReading.twin.id + CPUReading.engineSuffix }

    /// Pass 62: Basic or Hard on any CPU model of the catalog, at full speed.
    func testCPU(_ model: CPUModel, sample: BenchSample) {
        let engine = model.engineID
        // Pass 63, screenshot and UI-test runs (`-CPUModelDemo`): the
        // simulator has no CPU engine, so a stand-in read drives the same
        // progress reporting, and the Reader's cuts stand in for an answer.
        if CPUReading.isDemo, model.isDownloaded, isEnabled(engine) {
            start(engine: engine, name: model.name, sample: sample, modelIdentity: model.identity) { sample in
                // The Reader reads the sample meanwhile, so the result is ready when the bar is full.
                async let reader = Self.readerCuts(sample)
                try await CPUJudge.demoRead(progress: self.progressHandler(), status: self.statusHandler(engine: engine))
                try Task.checkCancellation()
                let scored = sample.report(cuts: Self.podCuts(try await reader))
                var result = BenchResult(engine: engine, name: model.name, sample: sample, date: .now, score: scored.quality.score,
                                         readTPS: 492, writeTPS: 21, found: ["HOST_READ_AD 28–39"])
                result.checks = scored.checks
                result.quality = scored.quality
                result.rawScore = scored.quality.score
                result.rawQuality = scored.quality
                result.shareRead = 1
                return result
            }
            return
        }
        guard CPUReading.engineIncluded else {
            requestError = "CPU models run on iPhone only."
            requestErrorEngine = engine
            return
        }
        guard model.isDownloaded, isEnabled(engine) else {
            requestError = "Download \(model.name) and switch it on before testing it: Settings › Ad Skipping › Ad Finder › Models and Tests › CPU Model Library."
            requestErrorEngine = engine
            return
        }
        start(engine: engine, name: model.name, sample: sample, modelIdentity: model.identity) { sample in
            let plan = try await self.readingPlan(sample, engine: engine, focused: sample.usesFocus)
            let report = try await CPUJudge.shared.judgeReport(
                lines: plan.lines, show: sample.show, title: sample.episode, notes: sample.notes,
                evidence: [], only: plan.only, corrections: "", model: model, budget: { CPUBudget(mode: .full) },
                progress: self.progressHandler(), status: self.statusHandler(engine: engine), checkpoint: nil)
            try Task.checkCancellation()
            return Self.classificationResult(report, engine: engine, name: model.name, sample: sample, plan: plan)
        }
    }

    @available(iOS 27.0, *)
    func testCoreAI(sample: BenchSample) {
        guard let selected = CoreAIModelLibrary.shared.selectedEntry else {
            requestError = "Choose a Core AI model before testing it."
            requestErrorEngine = "coreAI"
            return
        }
        guard CoreAIModelLibrary.shared.isReady else {
            requestError = "Download " + selected.name + " before testing it."
            requestErrorEngine = CoreAIQwen3.benchmarkID(for: selected.id)
            return
        }
        testCoreAI(selected, sample: sample)
    }

    /// Pass 32: Basic or Hard on any downloaded, usable Core AI model, from
    /// its own row.
    @available(iOS 27.0, *)
    func testCoreAI(_ selected: CoreAIModelDescriptor, sample: BenchSample) {
        let library = CoreAIModelLibrary.shared
        guard selected.canRun, library.isDownloaded(selected),
              isEnabled(CoreAIQwen3.benchmarkID(for: selected.id)) else {
            requestError = "Download " + selected.name + " and switch it on before testing it."
            requestErrorEngine = CoreAIQwen3.benchmarkID(for: selected.id)
            return
        }
        let engine = CoreAIQwen3.benchmarkID(for: selected.id)
        let name = "Core AI · " + selected.name
        start(engine: engine, name: name, sample: sample, modelIdentity: selected.repo + " @ " + (selected.revision ?? "Unknown revision") + " / " + (selected.variant ?? "Unknown variant")) { sample in
            // Core AI models read the flagged stretches only, as in Find Ads.
            let plan = try await self.readingPlan(sample, engine: engine, focused: sample.usesFocus && selected.readsFocused,
                                                  fast: true)
            let report = try await CoreAIAdJudge.shared.judgeReport(
                lines: plan.lines, show: sample.show, title: sample.episode,
                notes: sample.notes, evidence: [], corrections: "", modelID: selected.id, only: plan.only,
                progress: self.progressHandler(), status: self.statusHandler(engine: engine), requireCompleteAnswer: true, expectedModel: selected)
            try Task.checkCancellation()
            return Self.classificationResult(report, engine: engine, name: name, sample: sample, plan: plan)
        }
    }

    /// Pass 64 (his 13 Nov export: the screen stopped responding for up to
    /// 392 s on Compare Models while tests ran): at most four bar updates a
    /// second reach the main thread (an engine reports every token).
    private func progressHandler() -> @Sendable (Double) -> Void {
        let runID = activeRunID
        let throttle = ProgressThrottle { [weak self] value in
            guard let self, self.activeRunID == runID, !self.stopping else { return }
            self.fraction = max(self.fraction, min(1, value))
        }
        return { value in throttle.report(value) }
    }

    /// How long this test took last time it finished, for "about N left".
    var expectedSeconds: Double? {
        guard let engine = running, let sample = runningSample,
              let last = result(engine, sample), last.error == nil, last.seconds > 1 else { return nil }
        return last.seconds
    }

    /// Pass 33: what the test is doing, said plainly on its panel. Only
    /// reading and writing are work the bar and the time left count.
    enum RunState: Equatable {
        case queued, preparing, preparingModel, loading, cooling, reading, writing
        var label: String {
            switch self {
            case .queued: "Queued"
            case .preparing: "Preparing"
            case .preparingModel: "Preparing the model for this \(Diagnostics.deviceName)"
            case .loading: "Loading the model"
            case .cooling: "Paused while \(Diagnostics.deviceName) cools down"
            case .reading: "Reading the sample"
            case .writing: "Writing its answer"
            }
        }
    }

    func runState() -> RunState {
        if waiting { return .queued }
        if ThermalPacing.coolingSince != nil { return .cooling }
        if startedAt == nil { return .preparing }
        if let job = CoreAIPreparation.shared.current, job.stopRequestedAt == nil,
           running.map({ $0 == CoreAIQwen3.benchmarkID(for: job.modelID) }) == true { return .preparingModel }
        if step.hasPrefix("Loading") { return .loading }
        if step.contains("Writing") || step.contains("reasoning") { return .writing }
        if step.hasPrefix("Reading") && step != "Reading sample" || fraction > 0 { return .reading }
        return .preparing
    }

    /// Seconds of this run spent working: wall time less the time it waited
    /// for the phone to cool.
    func workSeconds(now: Date) -> Double {
        guard let startedAt else { return 0 }
        let waited = ThermalPacing.cooledSeconds(now: now) - cooledAtStart
        return max(0, now.timeIntervalSince(startedAt) - waited)
    }

    /// Seconds left: from the model's own progress once it is under way,
    /// else from how long the last run took. Pass 33: counted in work time,
    /// so a wait to cool down never makes it run down.
    func secondsLeft(now: Date) -> Double? {
        guard startedAt != nil else { return nil }
        let worked = workSeconds(now: now)
        // Pass 31: the work meter's own count (tokens left to read and
        // write at this model's measured speeds), ticking down between its
        // updates — but not while nothing is being worked on.
        if let (left, _) = LocalJudgeMonitor.shared.meterReading {
            return max(0, left - LocalJudgeMonitor.shared.workSinceReading(now: now))
        }
        // Pass 63: never from how long an earlier run took — only from this
        // run's own work so far.
        if fraction > 0.1 { return max(0, worked / fraction - worked) }
        return nil
    }

    /// Pass 32 (his 7 Oct phone: the time left still wasn't right): said as
    /// honestly as the numbers allow. Until this model's speed on this phone
    /// is known, it says it is measuring; while an answer runs longer than
    /// usual, it gives the most it could take (every answer to its cap) as
    /// well as the likely time.
    func timeLeftText(now: Date) -> String? {
        let monitor = LocalJudgeMonitor.shared
        if let since = ThermalPacing.coolingSince {
            let paused = Duration.seconds(max(0, now.timeIntervalSince(since)).rounded()).formatted(.time(pattern: .minuteSecond))
            let rest = secondsLeft(now: now).map { " · about " + Duration.seconds(max(1, $0.rounded())).formatted(.time(pattern: .minuteSecond)) + " of work left after that" } ?? ""
            return "Waiting " + paused + " so far" + rest
        }
        // Pass 63: until this run has measured its own speed, no time is
        // guessed from an earlier run.
        if monitor.meterReading != nil, !monitor.speedKnown { return "Measuring speed…" }
        guard let left = secondsLeft(now: now) else {
            let state = runState()
            return state == .reading || state == .writing ? "Measuring speed…" : nil
        }
        func clock(_ s: Double) -> String { Duration.seconds(max(1, s.rounded())).formatted(.time(pattern: .minuteSecond)) }
        if monitor.meterReading != nil {
            let worst = monitor.worstSecondsLeft.map { max(0, $0 - now.timeIntervalSince(monitor.secondsLeftAt ?? now)) }
            if let worst, !monitor.estimateConfident || worst > left * 1.5, worst - left >= 20 {
                return "About " + clock(left) + " left · up to " + clock(worst) + " if it writes its longest answer"
            }
        }
        return left >= 1 ? "About " + clock(left) + " left" : "Finishing"
    }

    /// 0–1 for the bar: the work done, as the model reports it.
    ///
    /// Pass 33 (his 9 Oct phone: while the iPhone cooled, the bar ran
    /// ahead with no model work happening). Before the model's first report
    /// this used to be the time since the start against the last run's
    /// time, so a wait to cool down — which comes before the first part —
    /// filled the bar. Now it is only ever the work done: 0 until the model
    /// has started, unchanged while it waits.
    func shownFraction(now: Date) -> Double { fraction }

    private func statusHandler(engine: String) -> @Sendable (String) -> Void {
        let runID = activeRunID
        let throttle = StatusThrottle()
        return { [weak self] message in
            // Pass 64: a new kind of step at once; the same step's numbers
            // at most four times a second.
            guard throttle.admits(message) else { return }
            Task { @MainActor in
                guard let self, self.activeRunID == runID, self.running == engine, !self.stopping else { return }
                self.step = message
                let state = self.runState()
                if state != self.shownState { self.shownState = state; self.stateSince = .now }
                BenchAttempt.update(stage: state.label + " · " + message, defaults: self.defaults)
            }
        }
    }

    /// Pass 63: what a model is given for a sample, as a Find Ads job gives
    /// it an episode: the Reader's cuts (made first, always), and for Hard
    /// the stretches the app would show the model (`ModelFinder.focusRanges`;
    /// Core AI: `fastRanges`). Basic is read whole.
    struct ReadingPlan: Sendable {
        var lines: [TimedLine]
        var readerCuts: [DetectedSegment]
        var only: [Range<Int>]?
        var share: Double
        /// Pass 64: the Reader's show probabilities, for the check's veto.
        var readerShow: [ReaderShowSpan] = []
    }

    /// The Reader on a sample, exactly as `testDetector` runs it.
    nonisolated static func readerCuts(_ sample: BenchSample, progress: (@Sendable (Double) -> Void)? = nil) async throws -> [DetectedSegment] {
        try await readerDetection(sample, progress: progress).segments
    }

    /// Pass 64: the Reader's whole answer (cuts and show probabilities).
    nonisolated static func readerDetection(_ sample: BenchSample, progress: (@Sendable (Double) -> Void)? = nil) async throws -> DetectionResult {
        let previous = SegmentDetector.tuning
        SegmentDetector.tuning.ownReader = true
        defer { SegmentDetector.tuning = previous }
        return try await AdDetector().detectSentences(
            segments: sample.transcript, silences: sample.silences, showTitle: sample.show,
            episodeTitle: sample.episode, showNotes: sample.notes, audioDuration: sample.duration,
            padding: Self.padding, progress: progress)
    }

    /// Settings' default boundary padding: tests read the same input for everyone.
    nonisolated static let padding = 0.4

    func readingPlan(_ sample: BenchSample, engine: String, focused: Bool, fast: Bool = false) async throws -> ReadingPlan {
        statusHandler(engine: engine)("Reading sample · PodSkipper Reader first")
        let lines = sample.lines
        let detection = try await Self.readerDetection(sample)
        let cuts = detection.segments
        try Task.checkCancellation()
        guard focused else { return ReadingPlan(lines: lines, readerCuts: cuts, only: nil, share: 1, readerShow: detection.readerShow) }
        let only = fast
            ? ModelFinder.fastRanges(lines: lines, readerCuts: cuts, duration: sample.duration, evidence: [], hints: [])
            : ModelFinder.focusRanges(lines: lines, readerCuts: cuts, duration: sample.duration, evidence: [], hints: [])
        return ReadingPlan(lines: lines, readerCuts: cuts, only: only, share: ModelFinder.share(only, of: lines),
                           readerShow: detection.readerShow)
    }

    nonisolated static func podCuts(_ cuts: [DetectedSegment]) -> [PodTestCut] {
        cuts.map { PodTestCut(start: $0.start, end: $0.end, kind: $0.kind.rawValue) }
    }

    /// Pass 63: a model's answer scored twice — as it stands, and after the
    /// app's cut check with the Reader's cuts (what a Find Ads job saves).
    nonisolated static func classificationResult(_ report: JudgeReport, engine: String, name: String, sample: BenchSample,
                                                 plan: ReadingPlan) -> BenchResult {
        let stats = report.stats
        let lines = plan.lines
        var raw: BenchReport?, checked: BenchReport?
        if report.failedLines.isEmpty {
            // Its own cuts: a part it called funny still counts as cut here
            // (Keep Funny Ads is his switch, not a miss).
            let own = ModelFinder.cuts(from: report.parts, lines: lines, readerCuts: [], inserted: [],
                                       silences: sample.silences, padding: padding, duration: sample.duration)
            let outcome = ModelFinder.checkedCuts(from: report.parts, lines: lines, readerCuts: plan.readerCuts, inserted: [],
                                                  evidence: [], silences: sample.silences, padding: padding,
                                                  duration: sample.duration, readerShow: plan.readerShow)
            raw = sample.report(cuts: podCuts(own))
            checked = sample.report(cuts: podCuts(outcome.cuts))
        }
        let checks = checked?.checks
        var result = BenchResult(engine: engine, name: name, sample: sample, date: .now,
                           score: checked?.quality.score,
                           readTPS: stats.readTokensPerSecond, writeTPS: stats.writeTokensPerSecond,
                           seconds: stats.loadSeconds + stats.promptSeconds + stats.generateSeconds,
                           peakBytes: stats.peakMemoryBytes,
                           found: report.parts.map { "\($0.label.rawValue) \($0.firstLine)–\($0.lastLine)" },
                           error: report.failedLines.isEmpty ? nil : (stats.failureDetails ?? BenchError.unreadableAnswer.localizedDescription),
                           answerStart: stats.answerSample,
                           outcome: report.failedLines.isEmpty ? .completed : .invalidOutput)
        result.checks = checks
        result.quality = checked?.quality
        result.rawScore = raw?.quality.score
        result.rawQuality = raw?.quality
        result.shareRead = plan.share
        return result
    }

    func testDetector(apple: Bool, sample: BenchSample) {
        let engine = apple ? "apple" : "reader"
        let name = apple ? "Apple Intelligence" : "PodSkipper reader"
        start(engine: engine, name: name, sample: sample) { sample in
            if apple, let why = AdDetector.availability() { throw BenchError.unavailable(why) }
            let lines = sample.lines
            let segments = sample.transcript
            let started = Date.now
            let previousTuning = SegmentDetector.tuning
            SegmentDetector.tuning.ownReader = !apple
            defer { SegmentDetector.tuning = previousTuning }
            // Pass 54 (his 30 Oct phone: Apple Intelligence's Basic/Hard sat
            // at 0 % until they finished): the detector's own progress — its
            // questions answered, stage by stage — and what it is doing, as
            // an episode's Find Ads shows them. Nothing is estimated.
            var progress: (@Sendable (Double) -> Void)?
            if apple {
                JobHeartbeat.shared.startJob()
                self.step = "Reading the sample with Apple Intelligence"
                let report = self.progressHandler()
                let status = self.statusHandler(engine: engine)
                progress = { value in
                    report(value)
                    let phase = JobHeartbeat.shared.detail.phase
                    status(phase.isEmpty ? "Reading the sample with Apple Intelligence" : "Reading the sample · " + phase)
                }
            }
            let result = try await AdDetector().detectSentences(
                segments: segments, silences: sample.silences, showTitle: sample.show, episodeTitle: sample.episode,
                showNotes: sample.notes, audioDuration: sample.duration, padding: Self.padding, progress: progress)
            try Task.checkCancellation()
            let scored = sample.report(cuts: Self.podCuts(result.segments))
            let checks = scored.checks
            let found = result.segments.map { segment -> String in
                let inside = lines.indices.filter { (lines[$0].start + lines[$0].end) / 2 >= segment.start
                    && (lines[$0].start + lines[$0].end) / 2 <= segment.end }
                return "\(segment.kind.rawValue) \(inside.first ?? 0)–\(inside.last ?? 0)"
            }
            var bench = BenchResult(engine: engine, name: name, sample: sample, date: .now,
                                    score: checks.score, seconds: Date.now.timeIntervalSince(started),
                                    found: found)
            bench.checks = checks
            bench.quality = scored.quality
            return bench
        }
    }

    /// Pass 36 (his 12 Oct phone: Stop did nothing while Qwen3 4B loaded):
    /// the request is acknowledged at once. Where the work can stop, it
    /// stops at its next step; Core AI's preparation can't be interrupted,
    /// so the test says it will end when that finishes, and keeps the slot
    /// until it really has (`CoreAIPreparation`).
    ///
    /// Pass 64 (his 13 Nov phone: "Stop does not always stop the test"): the
    /// panel ends at once and the stopped record is written then. The test's
    /// task is cancelled and its engine told to stop (llama.cpp mid-batch,
    /// MLX at its next token, Core AI's generation); it keeps the heavy-work
    /// slot until its work has really returned, so the next test waits for
    /// it ("Waiting for the previous test to stop") — and nothing it reports
    /// after Stop reaches the screen or the records (`activeRunID`).
    func stop() {
        guard running != nil, !stopping else { return }
        stopping = true
        stopRequestedAt = .now
        stoppedDuring = runState()
        task?.cancel()
        Feel.warning.play()
        recordStop?()
        endVisibleRun()
    }

    /// Pass 64: what a stop writes, set by the run once it has started.
    @ObservationIgnored private var recordStop: (() -> Void)?

    /// Pass 64: the panel's state back to idle (Stop, or the run's own end).
    private func endVisibleRun() {
        ScreenAwake.release("model test")
        BenchAttempt.clear(defaults: defaults)
        shownState = nil
        stateSince = nil
        stopRequestedAt = nil
        stoppedDuring = nil
        activeRunID = nil
        running = nil
        runningName = nil
        runningSample = nil
        step = ""
        stopping = false
        waiting = false
        startedAt = nil
        fraction = 0
        recordStop = nil
    }

    /// Pass 36: the step shown and since when, for "Loading for 2:10".
    @ObservationIgnored private var shownState: RunState?
    @ObservationIgnored private var stateSince: Date?

    /// One plain line on the step under way when it has no percentage:
    /// how long it has taken so far, what to expect, and whether a Stop
    /// is still waiting for it.
    func stageDetail(now: Date) -> String? {
        let clock = CoreAIPreparation.clock
        if runState() == .preparingModel, let job = CoreAIPreparation.shared.current {
            return "Preparing for " + clock(now.timeIntervalSince(job.started))
                + (CoreAIPreparation.shared.lastDuration(job.modelID).map { " · took " + clock($0) + " last time" } ?? "")
        }
        if let asked = stopRequestedAt { return "Stop requested " + clock(now.timeIntervalSince(asked)) + " ago; waiting for the current step to end." }
        if runState() == .loading, let since = stateSince { return "Loading for " + clock(now.timeIntervalSince(since)) }
        return nil
    }

    /// When Stop was asked for, while the test is still ending.
    private(set) var stopRequestedAt: Date?
    @ObservationIgnored private var stoppedDuring: RunState?

    func start(engine: String, name: String, sample: BenchSample, modelIdentity: String? = nil,
                       run: @escaping @MainActor (BenchSample) async throws -> BenchResult) {
        guard running == nil else {
            requestError = "A test is already running. Stop it before starting another."
            requestErrorEngine = engine
            return
        }
        requestError = nil
        requestErrorEngine = nil
        cooledAtStart = ThermalPacing.cooledSeconds()
        activeRunID = UUID()
        running = engine
        runningName = name
        runningSample = sample
        stopping = false
        fraction = 0
        // Pass 33 (his 9 Oct Diagnostics: three "Started (automatic)" jobs —
        // getting the next episodes ready — each stopped by hand within half
        // a minute so a model test could run): a test he taps doesn't wait
        // behind speculative preparation. That work stops at its next step,
        // keeps what it has done, and is picked up again after the test.
        let pipeline = ProcessingPipeline.shared
        let pausedPreparation = pipeline.isRunning && pipeline.currentOrigin == .automatic
        if pausedPreparation { pipeline.cancelBackgroundWork() }
        pipeline.pauseMaintenanceForUserWork()
        waiting = coordinator.isBusy
        // Say what it waits for (his 5 Oct phone: "waiting for other
        // processing" with nothing visibly running).
        let owner = coordinator.current?.owner ?? ""
        step = !waiting ? "Starting test"
            : pausedPreparation ? "Pausing getting the next episodes ready; the test starts when it has stopped"
            : owner.hasPrefix("episode:") ? "Waiting for Find Ads on an episode to finish. Pause it in Activity to test now."
            : owner.hasPrefix("benchmark:") ? "Waiting for the previous test to stop"
            : owner.hasPrefix("coreai-prepare:") ? "Waiting for Core AI to finish preparing \(CoreAIPreparation.shared.current?.name ?? "a model") (it can't be interrupted; it was kept running after a stopped test)"
            : "Waiting for background work to finish (getting episodes ready)"
        let attempt = BenchAttempt(runID: activeRunID ?? UUID(), engine: engine, name: name, sample: sample,
                                   modelIdentity: modelIdentity, started: .now, stage: "Queued")
        attempt.write(defaults: defaults)
        ScreenAwake.hold("model test")
        let runID = activeRunID
        task = Task { @MainActor in
            var lease: HeavyWorkCoordinator.Lease?
            defer {
                // Pass 64: only the run still on screen is ended here; one he
                // stopped was ended at Stop, and a newer test may be waiting.
                if activeRunID == runID {
                    endVisibleRun()
                    task = nil
                }
                // Pass 62: MLX's GPU buffers go back to iOS before anything
                // else loads (each reader frees its model when it returns).
                MLXMemory.release()
                if let lease { coordinator.release(lease) }
                if pausedPreparation && running == nil { PrepareAhead.shared.refresh() }
            }
            var before: BenchDeviceSnapshot?
            do {
                lease = try await coordinator.acquire(owner: "benchmark:" + engine, priority: .user)
                try Task.checkCancellation()
                guard activeRunID == runID else { return }
                waiting = false
                startedAt = .now
                step = "Reading sample"
                before = BenchDeviceSnapshot.capture()
                let shot = before
                recordStop = {
                    let after = BenchDeviceSnapshot.capture()
                    let during = (self.stoppedDuring ?? self.runState()).label
                    self.save(BenchResult(engine: engine, name: name, sample: sample, date: .now, score: nil,
                                          seconds: self.startedAt.map { Date.now.timeIntervalSince($0) } ?? 0,
                                          error: "Stopped by you while \(during.lowercased()).",
                                          thermalBefore: shot?.thermal ?? -1, thermalAfter: after.thermal,
                                          freeMemoryBefore: shot?.freeMemory ?? 0, freeMemoryAfter: after.freeMemory,
                                          runID: attempt.runID, modelIdentity: modelIdentity,
                                          outcome: .stopped, stage: during))
                }
                var result = try await run(sample)
                // Pass 64: an answer that arrives after Stop is dropped.
                try Task.checkCancellation()
                guard activeRunID == runID else { return }
                result.runID = attempt.runID
                result.modelIdentity = modelIdentity
                let after = BenchDeviceSnapshot.capture()
                result.thermalBefore = before?.thermal ?? -1
                result.thermalAfter = after.thermal
                result.freeMemoryBefore = before?.freeMemory ?? 0
                result.freeMemoryAfter = after.freeMemory
                if let a = before?.battery, let b = after.battery { result.batteryDelta = b - a }
                result.seconds = startedAt.map { Date.now.timeIntervalSince($0) } ?? result.seconds
                save(result)
                Feel.confirm.play()
            } catch {
                // Pass 64: a run he stopped wrote its record at Stop.
                guard activeRunID == runID else { return }
                // Pass 36: a stop is a record of its own too (his request:
                // every attempt traceable), saying where it was stopped.
                let stopped = stopping || error is CancellationError || Task.isCancelled
                // Stopped while still queued: no model work happened, so it
                // isn't an attempt.
                if stopped && startedAt == nil { return }
                let after = BenchDeviceSnapshot.capture()
                let during = (stoppedDuring ?? runState()).label
                let loading = step.hasPrefix("Loading") || step.hasPrefix("Preparing") || error is CoreAIPreparation.PreparationError
                save(BenchResult(engine: engine, name: name, sample: sample, date: .now, score: nil,
                                 seconds: startedAt.map { Date.now.timeIntervalSince($0) } ?? 0,
                                 error: stopped ? "Stopped by you while \(during.lowercased())." : step + ": " + error.localizedDescription,
                                 thermalBefore: before?.thermal ?? -1, thermalAfter: after.thermal,
                                 freeMemoryBefore: before?.freeMemory ?? 0, freeMemoryAfter: after.freeMemory, runID: attempt.runID,
                                 modelIdentity: modelIdentity,
                                 outcome: stopped ? .stopped : (loading ? .loadFailed : .failed), stage: during))
            }
        }
    }

    /// Pass 33, screenshot runs only (`-BenchHistoryDemo`): nine earlier
    /// runs for an engine near the top, middle and bottom of Compare, like
    /// his phone's "All 9 runs", so the fold test has rows to open.
    func seedDemoHistoryIfAsked(engines: [(id: String, name: String)]) {
        guard DemoData.isEnabled, ProcessInfo.processInfo.arguments.contains("-BenchHistoryDemo") else { return }
        for engine in engines where history.filter({ $0.engine == engine.id }).count < 9 {
            for i in 0..<9 {
                save(BenchResult(engine: engine.id, name: engine.name, sample: i.isMultiple(of: 2) ? .basic : .hard,
                                 date: .now.addingTimeInterval(Double(-3_600 * (i + 1))), score: 0.3 + Double(i) * 0.07,
                                 readTPS: 120, writeTPS: 14, seconds: 60 + Double(i * 7),
                                 found: ["HOST_READ_AD 13–17", "SELF_PROMO 33–36"],
                                 answerStart: "{\"parts\":[{\"first_line\":13,\"last_line\":17,\"label\":\"HOST_READ_AD\"}]}",
                                 thermalBefore: 1, thermalAfter: 2, modelIdentity: engine.id + " @ demo revision"))
            }
        }
    }

    func save(_ result: BenchResult) {
        results[result.lookupKey] = result
        history.append(result)
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: Self.historyKey) }
        if let data = try? JSONEncoder().encode(results) {
            defaults.set(data, forKey: Self.resultsKey)
        }
    }

    /// His 30 Sep self-tests (one text line per model) become Basic results.
    private func importOldSelfTests() {
        guard let all = defaults.dictionary(forKey: "localJudge.selfTests") as? [String: String] else { return }
        for (name, line) in all {
            guard let spec = LocalModelSpec.all.first(where: { $0.name == name }),
                  result(spec.id, .basic) == nil else { continue }
            if line.contains("failed:") {
                let why = line.components(separatedBy: "failed: ").last ?? "failed"
                save(BenchResult(engine: spec.id, name: name, sample: .basic, date: .distantPast, score: nil, error: why, policyVersion: 0))
                continue
            }
            let tps = Double(Self.capture(line, #"read (\d+) tok/s"#) ?? "") ?? 0
            let wtps = Double(Self.capture(line, #"wrote ([\d.]+) tok/s"#) ?? "") ?? 0
            let foundText = Self.capture(line, #"found: (.*?)( · answer began:|$)"#) ?? "nothing"
            var cut = Set<Int>(), found: [String] = []
            if foundText != "nothing" {
                for piece in foundText.components(separatedBy: ", ") {
                    let bits = piece.split(separator: " ")
                    guard bits.count == 2, let label = JudgeLabel(rawValue: String(bits[0])) else { continue }
                    let range = bits[1].split(separator: "–").compactMap { Int($0) }
                    guard range.count == 2, range[0] <= range[1] else { continue }
                    found.append(piece)
                    if label.segmentKind != nil { cut.formUnion(range[0]...range[1]) }
                }
            }
            save(BenchResult(engine: spec.id, name: name, sample: .basic, date: .distantPast,
                             score: BenchSample.basic.score(cut: cut), readTPS: tps, writeTPS: wtps, found: found, policyVersion: 0,
                             sampleVersion: 1))
        }
    }

    private static func capture(_ text: String, _ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
/// Pass 36: the test running now, kept while it runs, so a test that
/// PodSkipper closed during becomes a record of its own at the next launch
/// (which model, version, sample, build, and how far it had got).
struct BenchAttempt: Codable, Equatable, Sendable {
    var runID: UUID
    var engine: String
    var name: String
    var sample: BenchSample
    var modelIdentity: String?
    var started: Date
    var stage: String
    var build: String = BuildInfo.commit
    var launch: String = BenchAttempt.launch

    static let launch = UUID().uuidString
    private static let key = "modelBench.attempt.v1"

    func write(defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    static func update(stage: String, defaults: UserDefaults) {
        guard let data = defaults.data(forKey: key), var attempt = try? JSONDecoder().decode(BenchAttempt.self, from: data),
              attempt.stage != stage else { return }
        attempt.stage = stage
        attempt.write(defaults: defaults)
    }

    static func clear(defaults: UserDefaults) { defaults.removeObject(forKey: key) }

    /// An earlier launch's test, taken once.
    static func staleFromEarlierLaunch(defaults: UserDefaults) -> BenchAttempt? {
        guard let data = defaults.data(forKey: key), let attempt = try? JSONDecoder().decode(BenchAttempt.self, from: data),
              attempt.launch != launch else { return nil }
        clear(defaults: defaults)
        return attempt
    }

    func interruptedResult(now: Date = .now) -> BenchResult {
        BenchResult(engine: engine, name: name, sample: sample, date: now, score: nil,
                    error: "PodSkipper closed during this test (at: \(stage)). iOS, a crash or closing the app by hand can each do this; Reports from iOS shows a crash if there was one.",
                    runID: runID, modelIdentity: modelIdentity, outcome: .interrupted, appBuild: build, stage: stage)
    }
}

enum BenchError: LocalizedError {
    case unavailable(String)
    case jobRunning
    case unreadableAnswer
    var errorDescription: String? {
        switch self {
        case .unavailable(let why): return "Apple Intelligence isn't available: \(why)"
        case .jobRunning: return "An episode is being processed; run this test when it's done."
        case .unreadableAnswer: return "The model did not return a complete, readable classification."
        }
    }
}

private struct BenchDeviceSnapshot {
    let thermal: Int
    let battery: Double?
    let freeMemory: Int

    static func capture() -> BenchDeviceSnapshot {
        let device = UIDevice.current
        if !device.isBatteryMonitoringEnabled { device.isBatteryMonitoringEnabled = true }
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        let battery = device.batteryLevel >= 0 ? Double(device.batteryLevel) : nil
        return BenchDeviceSnapshot(thermal: thermal, battery: battery,
                                   freeMemory: Int(os_proc_available_memory()))
    }
}
