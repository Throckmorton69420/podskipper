import Foundation
import MLX
import MLXNN
import MLXGuidedGeneration
import MLXLLM
import MLXLMCommon
import Observation
import UIKit
import os

/// Pass 62: hands MLX's GPU buffer cache back to iOS between two models
/// (the PodSkipper test and Basic/Hard load one model after another).
///
/// Only once an MLX model has loaded in this launch: touching MLX's memory
/// before then creates its Metal device, which aborts where there is none
/// to make (the simulator — his 7 Nov crash report, `Device::Device()`
/// from `clear_cache()` after a Reader test).
enum MLXMemory {
    private static let loadedValue = LockedValue<Bool>(false)
    private static var loaded: Bool { get { loadedValue.value } set { loadedValue.value = newValue } }
    /// LocalJudge calls this before it loads a model.
    static func noteLoaded() { loaded = true }
    static var mayRelease: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return loaded
        #endif
    }
    static func release() {
        guard mayRelease else { return }
        Memory.clearCache()
    }
}

/// Numbers from one `judge` run, for the screen and Diagnostics.
struct JudgeStats: Sendable, Equatable {
    var model: String
    var windows = 0
    var failedWindows = 0
    var reusedWindows = 0
    /// Pass 62: parts read again in halves after an answer ran out of room.
    var splitWindows = 0
    /// Tokens read (prompts) and the time spent reading them.
    var promptTokens = 0
    var promptSeconds = 0.0
    /// Tokens written (answers) and the time spent writing them.
    var generatedTokens = 0
    var generateSeconds = 0.0
    var loadSeconds = 0.0
    /// Always 0 since pass 27: the model never runs on the CPU (kept so old
    /// screens and exports still read).
    var cpuWindows = 0
    /// Tokens per window this run used, and the free memory iOS reported
    /// before loading.
    var windowTokens = 0
    var availableBeforeLoad = 0
    /// The start of the last answer, as written (pass 27b: his self-test
    /// wrote 745 tokens and "found nothing"; this says what it wrote).
    var answerSample = ""
    var failureDetails: String?
    /// Parts the answers named before they were matched to lines; more than
    /// were found means the model's quoted words didn't match the lines.
    var partsParsed = 0
    /// Whether answers were held to the JSON schema while being written.
    var constrained = false
    var peakMemoryBytes = 0
    var finishedAt = Date.distantPast
    /// Pass 30: prompt tokens kept from the part before (the shared rules
    /// and show notes) instead of read again.
    var reusedPromptTokens = 0
    /// Pass 39: one line per part read — the heat when it began, the rest
    /// before it, what it read and wrote and how fast — so whether resting
    /// a warm phone pays for itself can be measured, not assumed.
    var partReads: [String] = []
    /// Seconds this read spent waiting for the phone to cool.
    var cooledSeconds = 0.0
    /// Pass 40: tokens read and written by attempts whose answer wasn't used
    /// (a retry's or a half's work is counted again on its own).
    var wastedPromptTokens = 0
    var wastedGeneratedTokens = 0
    /// Pass 40: the heat policy in force, and iOS's heat states over the read
    /// ("0 s fair", "+72 s serious") with seconds spent in each.
    /// Pass 40: prompt tokens of the parts answered, counted as if each were
    /// read whole (kept prefix included), and when the read began — so
    /// throughput over the wall clock compares across builds and policies.
    var classifiedPromptTokens = 0
    var startedAt = Date.distantPast
    var heatPolicy = ""
    var heatTimeline: [String] = []
    var secondsByHeat: [String: Double] = [:]

    func classifiedTokensPerMinute() -> Double? {
        let wall = finishedAt.timeIntervalSince(startedAt)
        guard classifiedPromptTokens > 0, wall > 1, startedAt != .distantPast else { return nil }
        return (Double(classifiedPromptTokens) / wall * 60).rounded()
    }

    var readTokensPerSecond: Double { promptSeconds > 0 ? Double(promptTokens) / promptSeconds : 0 }
    var writeTokensPerSecond: Double { generateSeconds > 0 ? Double(generatedTokens) / generateSeconds : 0 }
}

/// Everything `judge` found, including what it couldn't read.
struct JudgeReport: Sendable {
    var parts: [JudgedPart]
    /// Line ranges of windows whose answer couldn't be read even after a
    /// retry. Nothing is invented for them.
    var failedLines: [ClosedRange<Int>]
    var stats: JudgeStats
}

/// The latest run, watched by the model screen and readable by Diagnostics.
@MainActor
@Observable
final class LocalJudgeMonitor {
    static let shared = LocalJudgeMonitor()
    private(set) var isRunning = false
    /// Fraction of windows done in the current run.
    private(set) var progress = 0.0
    private(set) var lastStats: JudgeStats?
    private(set) var lastError: String?
    /// For "part 3 of 7 (82 words/s)" on the Activity screen: windows read
    /// so far, how many there are, and transcript words read a second.
    private(set) var windowsDone = 0
    private(set) var windowsTotal = 0
    private(set) var wordsPerSecond = 0.0

    /// Pass 30: when the first part began and the latest one ended, for the
    /// time left on the Activity screen.
    private(set) var firstPartStartedAt: Date?
    private(set) var lastPartEndedAt: Date?
    /// Pass 31: seconds left from the work meter (tokens still to read and
    /// write at this model's measured speeds), and when it was said.
    private(set) var secondsLeft: Double?
    private(set) var secondsLeftAt: Date?

    func started() {
        isRunning = true; progress = 0; lastError = nil
        windowsDone = 0; windowsTotal = 0; wordsPerSecond = 0
        firstPartStartedAt = nil; lastPartEndedAt = nil
        secondsLeft = nil; secondsLeftAt = nil
        worstSecondsLeft = nil; estimateConfident = false; speedKnown = false
    }
    /// Seconds left and when, while a metered read runs.
    var meterReading: (Double, Date)? {
        guard isRunning, let secondsLeft, let secondsLeftAt else { return nil }
        return (secondsLeft, secondsLeftAt)
    }
    func metered(_ fraction: Double, secondsLeft left: Double) {
        progress = max(progress, fraction)
        secondsLeft = left
        secondsLeftAt = .now
        cooledAtReading = ThermalPacing.cooledSeconds()
    }
    /// Pass 33: time spent cooling when the reading was taken.
    @ObservationIgnored private var cooledAtReading: Double = 0
    /// Seconds of work since the last reading: a wait to cool doesn't count.
    func workSinceReading(now: Date) -> Double {
        guard let secondsLeftAt else { return 0 }
        let waited = ThermalPacing.cooledSeconds(now: now) - cooledAtReading
        return max(0, now.timeIntervalSince(secondsLeftAt) - waited)
    }
    /// Pass 32: the worst case (every answer to its cap) and whether the
    /// estimate rests on measured speeds, for an honest time-left line.
    private(set) var worstSecondsLeft: Double?
    private(set) var estimateConfident = false
    private(set) var speedKnown = false
    func metered(_ reading: WorkMeterBox.Reading) {
        metered(reading.fraction, secondsLeft: reading.secondsLeft)
        worstSecondsLeft = reading.worstSecondsLeft
        estimateConfident = reading.confident
        speedKnown = reading.speedKnown
    }
    func planned(_ windows: Int) {
        windowsTotal = windows
        firstPartStartedAt = .now
    }
    func advanced(_ value: Double, done: Int, wordsPerSecond speed: Double) {
        progress = value
        windowsDone = done
        wordsPerSecond = speed
        lastPartEndedAt = .now
    }
    func finished(_ stats: JudgeStats?, error: String?) {
        isRunning = false
        if let stats { lastStats = stats }
        lastError = error
    }
}

/// Finds ads with the downloaded Bonsai model, inside the app.
///
/// The transcript is read in windows (about 12,000 tokens overlapping by
/// 1,000 for the 8B models, 6,000 and 800 for the 27B), one prompt each: an
/// 8 GB phone can't hold a whole episode's context. Parts found twice in an
/// overlap are merged. The model is loaded for one job and let go straight
/// after.
///
/// Background: iOS 27's continued-processing task uses MLX's GPU path when the
/// signed build carries Background GPU Access. The background window is kept
/// conservative to leave room for the model, cache, and the rest of the app.
/// Signed without it (his 1 Oct developer certificate), iOS refuses the GPU
/// off screen and the CPU is far too slow (pass 27: 90 s of CPU without
/// finishing one window, then iOS's CPU-limit kill), so leaving the app ends
/// the read with `.needsForeground`; the reader's cuts stand and the episode
/// is read again on screen. See `SignedEntitlements.backgroundGPU`.
///
/// Memory: no refusal up front (iOS reported 3.2 GB free and the refusal
/// stopped every job). The window is the largest that fits, never smaller
/// than the smallest step, and a breadcrumb written before loading tells
/// the next launch that iOS stopped the app mid-read, so the next try uses
/// a smaller window.
actor LocalJudge {
    static let shared = LocalJudge()

    // Window sizes are per model (`LocalModelSpec.windowTokens8B` etc.):
    // tokens per window, and how many the next window repeats so a part cut
    // by a window edge is still seen whole once.

    /// Lines read either side of each range in the "check the suspicious
    /// stretches" mode.
    /// Pass 31: 15, was 40. The flagged stretches already carry 90 s either
    /// side; forty more lines (two to three minutes) put most of an episode
    /// back in (his 27 exported episodes: 32 % of the transcript at 40
    /// lines, 25 % at 15).
    static let contextLines = 15
    static func heatName(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }

    /// Prompt tokens per prefill forward.
    nonisolated static let prefillStep = 256
    /// The answer is a short JSON list; this stops a runaway one.
    static let maxAnswerTokens = 1_536
    /// The attention cache in 8 bits: half the memory of full precision,
    /// which is what lets an 8B model read a 12,000-token window on an 8 GB
    /// phone, for a loss too small to change a JSON answer.
    static let kvBits = 8
    /// Low: the job loads, runs and lets go, so there is nothing worth
    /// caching between windows, and the memory is better left free.
    static let gpuCacheLimit = 64 * 1024 * 1024

    /// One job at a time. The actor alone doesn't ensure it: a job waits
    /// inside, and a second one would load a second model beside it.
    private var busy = false
    // Only accessed on this actor, while the parent run waits for its joined
    // inference task. Avoid transferring MLX's non-Sendable context to a closure.
    private var activeInferenceContext: ModelContext?

    enum JudgeError: LocalizedError {
        case notDownloaded
        case notEnoughMemory(available: Int, needed: Int)
        case needsForeground
        case loadFailed(String)
        /// Some windows couldn't be read. `found` is everything the others gave.
        case someWindowsFailed(found: [JudgedPart], failedLines: [ClosedRange<Int>])

        var errorDescription: String? {
            switch self {
            case .notDownloaded:
                return "The on-device ad model isn't downloaded yet. Download it in Settings → On-device ad model, then try again."
            case .notEnoughMemory(let available, let needed):
                return "Not enough free memory for the ad model: \(Self.gb(available)) free, it needs about \(Self.gb(needed)). Closing other apps may help, or choose a smaller model."
            case .needsForeground:
                return "The ad model needs PodSkipper open on screen: the \(Diagnostics.deviceName) locked or another app opened, and it can't use the graphics chip in the background."
            case .loadFailed(let why):
                return "Couldn't load the ad model: \(why)"
            case .someWindowsFailed(_, let failed):
                return "The ad model couldn't read \(failed.count) part\(failed.count == 1 ? "" : "s") of the episode."
            }
        }

        private static func gb(_ bytes: Int) -> String {
            String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
        }
    }

    /// Finds the commercial and structural parts of an episode.
    ///
    /// - Parameters:
    ///   - lines: the episode's transcript lines; parts refer to their indexes.
    ///   - evidence: audio evidence, shown to the model as «I» and «R».
    ///   - ranges: read only these line ranges, plus 40 lines either side.
    ///     nil reads everything.
    ///   - corrections: the listener's past verdicts on this show, as a
    ///     block before the transcript ("" for none).
    ///   - progress: fraction of windows done.
    /// - Throws: `JudgeError.someWindowsFailed` carrying what was found when
    ///   a window couldn't be read; the other errors when nothing could run.
    func judge(lines: [TimedLine], show: String, title: String, notes: String,
               evidence: [EvidenceSpan], only ranges: [Range<Int>]?, corrections: String = "",
               progress: @escaping @Sendable (Double) -> Void) async throws -> [JudgedPart] {
        let report = try await judgeReport(lines: lines, show: show, title: title, notes: notes,
                                           evidence: evidence, only: ranges, corrections: corrections,
                                           progress: progress)
        if !report.failedLines.isEmpty {
            throw JudgeError.someWindowsFailed(found: report.parts, failedLines: report.failedLines)
        }
        return report.parts
    }

    func judgeReport(lines: [TimedLine], show: String, title: String, notes: String,
                     evidence: [EvidenceSpan], only ranges: [Range<Int>]?, corrections: String = "",
                     model: LocalModelSpec? = nil, progress: @escaping @Sendable (Double) -> Void,
                     status: @escaping @Sendable (String) -> Void = { _ in },
                     requireCompleteAnswer: Bool = false, checkpoint: DetectionCheckpoint? = nil) async throws -> JudgeReport {
        // A job still winding down (cancelled, finishing its window) first.
        while busy { try await Task.sleep(for: .milliseconds(250)) }
        busy = true
        defer { busy = false }

        let (spec, folder) = await MainActor.run { () -> (LocalModelSpec, URL?) in
            let spec = model ?? ModelStore.shared.selected
            // Pass 64: this iPhone's copy, or the external drive's.
            let folder = ModelStore.shared.isDownloaded(spec) ? ModelStore.shared.loadFolder(for: spec) : nil
            return (spec, folder)
        }
        // Pass 31: how this model is asked, from its architecture and template.
        let plan = ModelPromptPlan.plan(for: spec, folder: folder)
        try await Self.waitUntilCool(status: status)
        status("Loading " + spec.name)
        var stats = JudgeStats(model: spec.name)
        guard !lines.isEmpty else { return JudgeReport(parts: [], failedLines: [], stats: stats) }
        guard let folder else { throw JudgeError.notDownloaded }

        // Off screen only with Background GPU Access (see the type's note).
        if await Self.mustWaitForScreen() { throw JudgeError.needsForeground }

        // No refusal up front (pass 27, his call: let iOS manage memory).
        // The window is the largest step that fits what iOS says is free —
        // weights + 8-bit attention cache + working room — and never smaller
        // than the smallest step; if iOS stopped the app during an earlier
        // read, no larger than the step below that one.
        let available = os_proc_available_memory()
        if let killed = Breadcrumb.staleFromEarlierLaunch() {
            let smaller = Breadcrumb.lowerCap(model: killed.model, below: killed.window)
            await MainActor.run {
                let name = LocalModelSpec.named(killed.model).name
                // Pass 36: a test running then is recorded by BenchAttempt.
                BackgroundLog.shared.note("Last time iOS closed PodSkipper while \(name) was reading parts of \(killed.window) tokens. From now on it reads at most \(smaller) at a time.")
            }
        }
        let steps = LocalModelSpec.windowSteps.filter { $0 <= spec.windowTokens }
        let smallest = steps.last ?? spec.windowTokens
        let fitted = spec.windowThatFits(available: Int64(available)) ?? smallest
        let foregroundWindow = Swift.min(fitted, Breadcrumb.cap(model: spec.id) ?? spec.windowTokens, plan.maxWindowTokens)
        // Continued-processing uses a smaller prefill window for memory stability
        // instead of discarding a user-started job when the screen locks.
        let window = await Self.inBackground()
            ? Swift.min(6_000, foregroundWindow)
            : foregroundWindow
        stats.windowTokens = window
        stats.availableBeforeLoad = available

        await MainActor.run { LocalJudgeMonitor.shared.started() }
        MLXMemory.noteLoaded()
        Memory.cacheLimit = Self.gpuCacheLimit
        // Written before loading, removed when the read ends either way: one
        // still there at the next launch means iOS stopped the app mid-read.
        Breadcrumb.write(model: spec.id, window: window)
        // The model lives only inside `run`; once it returns, its memory can go.
        defer { Memory.clearCache(); Breadcrumb.clear() }
        do {
            let report = try await run(lines: lines, show: show, title: title, notes: notes,
                                       evidence: evidence, ranges: ranges, corrections: corrections, folder: folder,
                                       spec: spec, plan: plan, window: window, stats: &stats, progress: progress, status: status, requireCompleteAnswer: requireCompleteAnswer, checkpoint: checkpoint)
            let final = report.stats
            await MainActor.run { LocalJudgeMonitor.shared.finished(final, error: final.failureDetails) }
            return report
        } catch {
            let message = error.localizedDescription
            let partial = stats
            await MainActor.run { LocalJudgeMonitor.shared.finished(partial.windows > 0 ? partial : nil, error: message) }
            throw error
        }
    }

    private func run(lines: [TimedLine], show: String, title: String, notes: String,
                     evidence: [EvidenceSpan], ranges: [Range<Int>]?, corrections: String, folder: URL,
                     spec: LocalModelSpec, plan: ModelPromptPlan, window: Int, stats: inout JudgeStats,
                     progress: @escaping @Sendable (Double) -> Void,
                     status: @escaping @Sendable (String) -> Void,
                     requireCompleteAnswer: Bool, checkpoint: DetectionCheckpoint?) async throws -> JudgeReport {
        Memory.peakMemory = 0
        stats.heatPolicy = ThermalPacing.policy.rawValue

        // Foreground and iOS 27 continued-processing both use the GPU. The
        // latter is legal only in a signed build carrying Background GPU Access.
        // Keep the background window conservative to control jetsam risk.
        let device = Device.gpu
        let loadStart = Date.now
        stats.startedAt = loadStart
        LocalModelSpec.patchConfig(of: spec, in: folder)
        await PrismBonsai2.register()
        let context: ModelContext
        do {
            context = try await withError {
                try await Device.withDefaultDevice(device) {
                    try await LLMModelFactory.shared.load(from: folder, using: LocalTokenizerLoader())
                }
            }
        } catch {
            if await Self.mustWaitForScreen() { throw JudgeError.needsForeground }
            throw JudgeError.loadFailed(error.localizedDescription)
        }
        if await Self.mustWaitForScreen() { throw JudgeError.needsForeground }
        stats.loadSeconds = Date.now.timeIntervalSince(loadStart)

        // Every line formatted once; windows are planned in the model's own tokens.
        let formatted = lines.indices.map { JudgePrompt.line($0, lines[$0], spans: evidence) }
        let tokenCounts = formatted.map { context.tokenizer.encode(text: $0 + "\n", addSpecialTokens: false).count }
        let proposedWindows = Self.windows(tokenCounts: tokenCounts,
                                   segments: Self.segments(ranges, lineCount: lines.count),
                                   budget: window, overlap: Swift.min(spec.overlapTokens, window / 8))
        let identity = ModelWindowCheckpoint.identity(fields: [
            "mlx-classification-v2-local", spec.id, spec.revision,
            ProcessInfo.processInfo.operatingSystemVersionString,
            plan.profile.system, plan.profile.schema, plan.identity,
            "kv8-prefill256-remainder-greedy-guided-or-temperature0.2-free-heldcap2",
            JudgePrompt.user(show: show, title: title, notes: notes, lines: lines,
                             window: 0..<lines.count, formatted: formatted, corrections: corrections),
            lines.map { "\($0.start):\($0.end)" }.joined(separator: ","),
            Self.segments(ranges, lineCount: lines.count).description
        ])
        let saved = checkpoint.map { ModelWindowCheckpoint(checkpoint: $0, identity: identity) }
        let windows = saved?.plan(proposed: proposedWindows, lineCount: lines.count,
            fits: { tokenCounts[$0].reduce(0, +) <= window },
            split: { Self.windows(tokenCounts: tokenCounts, segments: [$0], budget: window,
                                  overlap: Swift.min(spec.overlapTokens, window / 8)) },
            isReusable: { JudgePrompt.parseComplete($0) != nil }) ?? proposedWindows
        stats.windows = windows.count
        let planned = windows.count
        await MainActor.run { LocalJudgeMonitor.shared.planned(planned) }
        // Transcript words read a second, for the Activity screen.
        let wordCounts = lines.map { $0.text.split(whereSeparator: \.isWhitespace).count }
        var wordsRead = 0
        let readingStarted = Date.now

        // The answer held to the schema while it is written, when the grammar
        // engine takes it; otherwise free text read leniently.
        let grammar = Self.grammarTokenizer(for: context).map { GuidedSetup(tokenizer: $0, context: context, schema: plan.profile.schema) }
        stats.constrained = grammar != nil

        // Pass 31: the bar and the time left count the real work — every
        // part's prompt tokens (known now) at this model's measured reading
        // speed, and its answer (capped) at its writing speed. See WorkMeter.
        let system = plan.profile.system
        // Pass 31: each stretch numbered from 0, with its place in the
        // episode and the sponsors the notes name (`JudgePrompt.userLocal`).
        let users = windows.map { JudgePrompt.userLocal(profile: plan.profile, show: show, title: title, notes: notes,
                                                         lines: lines, window: $0, spans: evidence,
                                                         corrections: corrections) }
        let systemTokens = context.tokenizer.encode(text: system, addSpecialTokens: false).count
        // Pass 39: the run of tokens every part to be read starts with (the
        // rules and the episode header), read once and reused.
        let toRead = windows.indices.filter { saved?.answer(windows[$0]) == nil }
        var prompts: [Int: [Int]] = [:]
        if toRead.count >= 2 {
            for i in toRead {
                let prepared = try await context.processor.prepare(input: UserInput(
                    chat: [.system(system), .user(users[i])], additionalContext: ["enable_thinking": false]))
                prompts[i] = prepared.text.tokens.reshaped([-1]).asArray(Int.self)
            }
        }
        let prefixPlan = PromptPrefixCache.sharedPrefix(toRead.compactMap { prompts[$0] }).map(PrefixPlan.init)
        let measured = WorkMeter.rates(for: spec.id)
        let expectedAnswer = Swift.min(plan.answerCap, Int(measured?.answer ?? 60))
        let meter = WorkMeterBox(WorkMeter(
            parts: users.enumerated().map { i, user in
                WorkMeter.Part(promptTokens: saved?.answer(windows[i]) != nil ? 0
                                : prompts[i].map { $0.count - (prefixPlan != nil && i != toRead.first ? prefixPlan!.tokens.count : 0) }
                                    ?? systemTokens + context.tokenizer.encode(text: user, addSpecialTokens: false).count + 24,
                               expectedAnswer: saved?.answer(windows[i]) != nil ? 0 : expectedAnswer,
                               answerCap: plan.answerCap)
            },
            readRate: measured?.read ?? 150, writeRate: measured?.write ?? 14, loadSeconds: 0,
            ratesKnown: measured != nil))
        let report: @Sendable ((inout WorkMeter) -> Void) -> Void = { change in
            let now = meter.updateReading(change)
            progress(now.fraction)
            if meter.shouldPublish(now) { Task { @MainActor in LocalJudgeMonitor.shared.metered(now) } }
        }
        report { $0.modelLoaded() }

        var found: [JudgedPart] = []
        var failed: [ClosedRange<Int>] = []
        for (index, window) in windows.enumerated() {
            try Task.checkCancellation()
            let user = users[index]
            var parts = saved?.answer(window).flatMap(JudgePrompt.parseComplete).map { JudgePrompt.shifted($0, window: window, lines: lines, maxShare: plan.maxCutShare) }
            let reused = parts != nil
            if reused {
                stats.reusedWindows += 1
                status("Reusing saved classification · part \(index + 1) of \(windows.count)")
            }
            var failure: String?
            // One retry, and the retry writes freely: a constrained answer is
            // greedy, so asking the same way again would give the same text.
            let total = windows.count
            let events = AnswerEvents(
                read: { done, _ in report { $0.reading(part: index, done: done) } },
                wrote: { written in
                    report { $0.writing(part: index, written: written) }
                    if written == 1 || written % 16 == 0 {
                        let expected = Swift.max(expectedAnswer, written + 8)
                        status("Writing its answer · \(written) of about \(Swift.min(plan.answerCap, expected)) tokens · part \(index + 1) of \(total)")
                    }
                })
            // Pass 33: what each attempt did, for Diagnostics (it used to
            // keep only the last attempt's text, so the first, held-to-the-
            // format attempt's failure was never seen).
            var attemptLog: [String] = []
            var failedHere: [Range<Int>] = []
            if parts == nil {
                // Pass 40: retries and halves start from the shared prefix too
                // (they read only their own lines again, not the rules).
                func read(_ part: Range<Int>, _ prompt: String, held: Bool, _ label: String) async throws -> PartRead {
                    try await readPart(context: context, plan: plan, system: system, user: prompt, window: part,
                                       lines: lines, grammar: held ? grammar : nil, events: events,
                                       prefix: prefixPlan, requireCompleteAnswer: requireCompleteAnswer,
                                       label: label, total: total, stats: &stats, status: status)
                }
                let first = try await read(window, user, held: true, "part \(index + 1)")
                attemptLog.append(first.log(attempt: 1))
                stats.answerSample = attemptLog.joined(separator: "\n")
                if let got = first.parts, !(first.restated && window.count >= Self.splitMinimumLines) {
                    parts = got
                    if JudgePrompt.parseComplete(first.text) != nil, let saved, !saved.store(first.text, window: window) {
                        status(saved.checkpoint.storageError ?? "Could not save this classification for resuming.")
                    }
                } else if first.ranOutOfRoom || first.restated, window.count >= Self.splitMinimumLines {
                    // Pass 40 (his 15 Oct WMBD run, part 4): a stretch with
                    // more to name than the answer has room for — a round of
                    // plugs — used to be asked again in free text, which
                    // named nothing, and that was kept as "no ads here". Now
                    // the stretch is read as two halves, each held to the
                    // format, so every line is still read and every answer
                    // is a whole one.
                    report { $0.retrying(part: index) }
                    var collected: [JudgePrompt.RawPart] = []
                    let middle = window.lowerBound + window.count / 2
                    for (h, half) in [window.lowerBound..<middle, middle..<window.upperBound].enumerated() {
                        status("Reading again in two halves · \(h + 1) of 2 · part \(index + 1) of \(total)")
                        let prompt = JudgePrompt.userLocal(profile: plan.profile, show: show, title: title,
                                                           notes: notes, lines: lines, window: half, spans: evidence,
                                                           corrections: corrections)
                        let got = try await read(half, prompt, held: true, "part \(index + 1) half \(h + 1)")
                        attemptLog.append(got.log(attempt: 2 + h))
                        if let halfParts = got.parts { collected += halfParts } else { failedHere.append(half) }
                    }
                    stats.answerSample = attemptLog.joined(separator: "\n")
                    parts = failedHere.count == 2 ? nil : collected
                    if failedHere.count == 2 { failedHere = [] }
                    // Pass 64: halves of a restated answer that can't be read
                    // leave what the first answer kept (nothing), not a failure.
                    if first.restated, parts == nil { parts = first.parts }
                } else {
                    // One retry, and the retry writes freely: a constrained
                    // answer is greedy, so asking the same way again would
                    // give the same text.
                    report { $0.retrying(part: index) }
                    let second = try await read(window, user, held: false, "part \(index + 1) again")
                    // A free answer naming nothing, after the held one ran
                    // out of room naming things, is not "no ads here".
                    if !Self.keepsRetry(after: first, retry: second) {
                        attemptLog.append(second.log(attempt: 2) + " · not kept: the first answer had more to name")
                    } else {
                        attemptLog.append(second.log(attempt: 2))
                        parts = second.parts
                    }
                    stats.answerSample = attemptLog.joined(separator: "\n")
                }
                failure = parts == nil ? attemptLog.last : nil
                if !failedHere.isEmpty {
                    failure = "Part of a stretch couldn't be read: " + (attemptLog.last ?? "")
                }
            }
            for half in failedHere {
                failed.append(half.lowerBound...(half.upperBound - 1))
                await BackgroundLog.shared.note("MLX \(spec.name) half of part \(index + 1) failed: \(failure ?? "")")
            }
            if let parts {
                found += parts.compactMap { JudgePrompt.resolve($0, lines: lines) }
                if !failedHere.isEmpty { stats.failureDetails = failure }
            } else {
                failed.append(window.lowerBound...(window.upperBound - 1))
                stats.failureDetails = failure
                await BackgroundLog.shared.note("MLX \(spec.name) window failed: \(failure ?? "No readable classification")")
            }
            stats.failedWindows = failed.count
            report { $0.finished(part: index, written: 0) }
            let done = meter.snapshot.fraction
            if !reused { wordsRead += wordCounts[window].reduce(0, +) }
            let elapsed = Date.now.timeIntervalSince(readingStarted)
            let speed = elapsed > 0 ? Double(wordsRead) / elapsed : 0
            let windowsDone = index + 1
            await MainActor.run { LocalJudgeMonitor.shared.advanced(done, done: windowsDone, wordsPerSecond: speed) }
        }

        let heat = HeatLog.timeline(from: loadStart)
        stats.heatTimeline = Array(heat.lines.prefix(30))
        stats.secondsByHeat = heat.seconds.mapValues { ($0 * 10).rounded() / 10 }
        // What this model actually does on this phone, for the next bar.
        let answered = Swift.max(1, windows.count - stats.reusedWindows)
        WorkMeter.remember(model: spec.id, read: stats.readTokensPerSecond, write: stats.writeTokensPerSecond,
                           load: stats.loadSeconds, answer: Double(stats.generatedTokens) / Double(answered))
        stats.peakMemoryBytes = Memory.peakMemory
        stats.finishedAt = .now
        return JudgeReport(parts: Self.merge(found), failedLines: failed, stats: stats)
    }

    /// Pass 40 (his WMBD part 4 on 8839e72: "GuidedGenerationError error 0",
    /// i.e. the answer reached its limit before the list closed). The schema
    /// allows eight parts, but MLX models write the held answer indented —
    /// about 50 tokens a part (Mac lab, Qwen3.5 4B) — so eight needed ~400
    /// of the 320 tokens allowed, and near the limit the loop pushes the list
    /// closed early. The held answer may now be as long as the most parts
    /// the schema allows. Greedy answers that ended before the old limit's
    /// closing zone (all of his phone's parts: 5–148 tokens) come out token
    /// for token as before; only longer ones change, by being finished.
    /// (Holding the answer to one line instead was tried and rejected: see
    /// Tools/MLXLab/LabGrammar.swift.)
    static func heldAnswerCap(_ plan: ModelPromptPlan) -> Int {
        let room: Int
        switch plan.profile {
        case .full: return plan.answerCap
        case .lean, .listener, .listenerEdges, .guided: room = 8 * 60
        case .compact, .compactListener, .compactTight: room = 4 * 60
        case .leanReasoned: room = 8 * 90
        case .candidate: room = 3 * 50
        // Pass 82: nothing is written (the odds are read, `BlockScorer.listen`).
        case .blocks: room = 0
        }
        return Swift.max(plan.answerCap, room + 16)
    }

    /// Pass 40: parts with this many lines or more are read again in two
    /// halves when the answer runs out of room.
    static let splitMinimumLines = 6

    /// Pass 40: a free answer naming nothing is not kept when the first,
    /// held answer ran out of room naming things.
    static func keepsRetry(after first: PartRead, retry: PartRead) -> Bool {
        !(first.ranOutOfRoom && retry.parts?.isEmpty == true)
    }

    /// Pass 40: one read of one stretch — what it found, and what it cost.
    struct PartRead {
        var parts: [JudgePrompt.RawPart]?
        var text = ""
        var failure: String?
        /// The answer, held to the format, reached the token limit before
        /// it was complete (GuidedGenerationError.incompleteOutput).
        var ranOutOfRoom = false
        var held = false
        var generatedTokens = 0
        /// Pass 64: every part it named was the stretch restated (its first
        /// line to its last, or most of it) and so dropped — read again in
        /// halves rather than taken as "nothing here".
        var restated = false

        func log(attempt: Int) -> String {
            "Attempt \(attempt) (\(held ? "held to the format" : "free text")): " + (failure ?? "read")
                + " · \(generatedTokens) tokens · " + String(text.prefix(held ? 220 : 360))
        }
    }

    /// Pass 40: reads one stretch once — the heat check first, then the
    /// prompt and the answer — and records what it cost in `stats` and one
    /// `partReads` line, whether it succeeded or not, so a failed attempt's
    /// tokens and time are counted as work done (they were).
    private func readPart(context: ModelContext, plan: ModelPromptPlan, system: String, user: String,
                          window: Range<Int>, lines: [TimedLine], grammar: GuidedSetup?, events: AnswerEvents,
                          prefix: PrefixPlan?, requireCompleteAnswer: Bool, label: String, total: Int,
                          stats: inout JudgeStats,
                          status: @escaping @Sendable (String) -> Void) async throws -> PartRead {
        if await Self.mustWaitForScreen() { throw JudgeError.needsForeground }
        let heat = ThermalPacing.state
        let cooledBefore = ThermalPacing.cooledSeconds()
        try await Self.waitUntilCool(status: status)
        let rested = ThermalPacing.cooledSeconds() - cooledBefore
        stats.cooledSeconds += rested
        let freeMemory = os_proc_available_memory()
        let started = Date.now
        var result = PartRead(held: grammar != nil)
        var answer = Answer()
        // Pass 82: a block reading hears the stretch piece by piece (`BlockScorer.listen`).
        // Pass 84: or each block is asked about on its own (`BlockScorer.ask`).
        let blocks = plan.profile.isBlocks && plan.blockMargin != nil
            ? (plan.blockStyle == .each ? JudgePrompt.askPieces(lines: lines, window: window)
                                        : JudgePrompt.listenPieces(lines: lines, window: window)) : nil
        do {
            status("Reading · \(label) of \(total)")
            answer = try await ask(context: context, plan: plan, system: system, user: user,
                                   grammar: grammar, events: events, prefix: prefix, blocks: blocks)
            // Pass 82: a block answer is read back as the usual list of parts (and saved that way).
            answer.text = JudgePrompt.answerText(answer.text, profile: plan.profile, lines: lines, window: window)
            result.text = answer.text
            let raw = requireCompleteAnswer ? JudgePrompt.parseComplete(answer.text) : JudgePrompt.parse(answer.text)
            result.parts = raw.map { JudgePrompt.shifted($0, window: window, lines: lines, maxShare: plan.maxCutShare) }
            result.restated = JudgePrompt.restatedOnly(raw: raw, kept: result.parts, window: window, lines: lines,
                                                       maxShare: plan.maxCutShare)
            result.failure = result.parts == nil ? (answer.loopStopped
                ? "The model started repeating itself, so it was stopped."
                : ModelAnswerFailure.describe(answer: answer.text, generatedTokens: answer.generatedTokens, limit: plan.answerCap)) : nil
            stats.partsParsed += result.parts?.count ?? 0
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // The GPU refused because the app just left the screen (no
            // Background GPU Access): read again on screen.
            if await Self.mustWaitForScreen() { throw JudgeError.needsForeground }
            if let partial = error as? PartialAnswerError {
                answer = partial.answer
                answer.text = JudgePrompt.answerText(answer.text, profile: plan.profile, lines: lines, window: window)
                result.text = answer.text
                result.ranOutOfRoom = partial.ranOutOfRoom
                result.failure = partial.ranOutOfRoom
                    ? "The answer ran out of room (\(Self.heldAnswerCap(plan)) tokens) before it was complete."
                    : "Inference failed: " + partial.underlying.localizedDescription
            } else {
                result.failure = "Inference failed: " + error.localizedDescription
            }
        }
        try Task.checkCancellation()
        result.generatedTokens = answer.generatedTokens
        stats.promptTokens += answer.promptTokens + answer.prefixTokens
        stats.promptSeconds += answer.promptSeconds + answer.prefixSeconds
        stats.reusedPromptTokens += answer.reusedPromptTokens
        stats.generatedTokens += answer.generatedTokens
        stats.generateSeconds += answer.generateSeconds
        if result.parts != nil {
            stats.classifiedPromptTokens += answer.promptTokens + answer.reusedPromptTokens
        } else {
            stats.wastedPromptTokens += answer.promptTokens
            stats.wastedGeneratedTokens += answer.generatedTokens
        }
        let readRate = answer.promptSeconds > 0 ? Double(answer.promptTokens) / answer.promptSeconds : 0
        let writeRate = answer.generateSeconds > 0 ? Double(answer.generatedTokens) / answer.generateSeconds : 0
        var line = String(format: "%@: heat %@→%@, rested %.0f s, read %d tok (%d kept from before) at %.0f tok/s, wrote %d at %.1f tok/s, %.0f s, free %@",
                          label, Self.heatName(heat), Self.heatName(ThermalPacing.state), rested, answer.promptTokens,
                          answer.reusedPromptTokens, readRate, answer.generatedTokens, writeRate,
                          Date.now.timeIntervalSince(started), ModelStore.gigabytes(Int64(freeMemory)))
        if result.ranOutOfRoom { line += " · ran out of room" } else if result.parts == nil { line += " · unreadable" }
        if grammar == nil { line += " · free text" }
        // What it answered, so a part that changed between runs can be seen.
        line += " · " + answer.text.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "  ", with: "").prefix(160)
        stats.partReads.append(line)
        return result
    }

    /// What one prompt cost, and the answer.
    private struct Answer: Sendable {
        var text = ""
        var promptTokens = 0
        var promptSeconds = 0.0
        var generatedTokens = 0
        var generateSeconds = 0.0
        /// Pass 33: stopped because it was repeating itself (`AnswerLoop`).
        var loopStopped = false
        /// Pass 39: prompt tokens taken from the shared prefix instead of
        /// read, and (once per episode) the prefix's own reading.
        var reusedPromptTokens = 0
        var prefixTokens = 0
        var prefixSeconds = 0.0
    }

    /// Pass 40: an answer that failed part-way, with what it had written.
    private struct PartialAnswerError: Error {
        var answer: Answer
        var ranOutOfRoom: Bool
        var underlying: Error
    }

    /// Pass 39: the shared prefix, read on the first part that needs it.
    final class PrefixPlan: @unchecked Sendable {
        let tokens: [Int]
        var cache: PromptPrefixCache?
        var failed = false
        init(tokens: [Int]) { self.tokens = tokens }
    }

    /// Pass 31: what the model has read and written so far, for the meter.
    struct AnswerEvents: Sendable {
        var read: @Sendable (_ done: Int, _ total: Int) -> Void
        var wrote: @Sendable (_ tokens: Int) -> Void
    }

    /// One prompt, one answer.
    private func ask(context: ModelContext, plan: ModelPromptPlan, system: String, user: String,
                     grammar: GuidedSetup?, events: AnswerEvents, prefix: PrefixPlan? = nil,
                     blocks: [String]? = nil) async throws -> Answer {
        guard !SignedEntitlements.backgroundGPU else {
            return try await generateAnswer(context: context, plan: plan, system: system, user: user,
                                            grammar: grammar, events: events, prefix: prefix, blocks: blocks)
        }
        // Cancel during prefill too, before iOS takes the scene's background
        // snapshot. Previously foreground checks only ran between windows.
        let resignations = NotificationInterruption(UIApplication.willResignActiveNotification)
        defer { resignations.finish() }
        if await Self.mustWaitForScreen() { throw JudgeError.needsForeground }
        activeInferenceContext = context
        defer { activeInferenceContext = nil }
        return try await InterruptibleOperation.run {
            try await self.generateActiveAnswer(plan: plan, system: system, user: user,
                                                 grammar: grammar, events: events, prefix: prefix, blocks: blocks)
        } monitor: {
            for await _ in resignations.events {
                try Task.checkCancellation()
                throw JudgeError.needsForeground
            }
            throw CancellationError()
        }
    }

    private func generateActiveAnswer(plan: ModelPromptPlan, system: String, user: String, grammar: GuidedSetup?,
                                      events: AnswerEvents, prefix: PrefixPlan?, blocks: [String]?) async throws -> Answer {
        guard let context = activeInferenceContext else { throw CancellationError() }
        return try await generateAnswer(context: context, plan: plan, system: system, user: user,
                                        grammar: grammar, events: events, prefix: prefix, blocks: blocks)
    }

    /// Paces the read by heat (see `ThermalPacing`): a short rest between
    /// parts when warm, a bounded pause when critical. Never an open-ended
    /// wait that holds the model and the line (his 5 Oct report).
    private static func waitUntilCool(status: @escaping @Sendable (String) -> Void) async throws {
        if await mustWaitForScreen() { throw JudgeError.needsForeground }
        // Free the GPU's spare buffers only when the read is about to stop.
        if ThermalPacing.state == .critical || (ThermalPacing.state == .serious && ThermalPacing.policy == .restBetweenParts) {
            Memory.clearCache()
        }
        try await ThermalPacing.beforePart(status: status)
        if await mustWaitForScreen() { throw JudgeError.needsForeground }
    }

    /// Pass 31: a template that always opens a reasoning block (LFM2.5
    /// 2.6B) has it closed before the model writes: on his phone it spent
    /// every test's 1,536 tokens "analysing" and never answered.
    private static func closingOpenThinkBlock(_ input: LMInput, plan: ModelPromptPlan,
                                              tokenizer: any Tokenizer) -> LMInput {
        guard plan.thinking == .closeOpenBlock else { return input }
        let flat = input.text.tokens.reshaped([-1])
        let count = flat.dim(0)
        guard count > 0 else { return input }
        let tail = flat[Swift.max(0, count - 6)..<count].asArray(Int.self)
        guard tokenizer.decode(tokenIds: tail).trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("<think>") else {
            return input
        }
        let extra = tokenizer.encode(text: "\n</think>\n\n", addSpecialTokens: false)
        let joined = concatenated([flat, MLXArray(extra.map { Int32($0) }).asType(flat.dtype)])
        let shaped = input.text.tokens.ndim == 2 ? joined.reshaped([1, -1]) : joined
        return LMInput(tokens: shaped)
    }

    /// Pass 38: `text` appended to a prepared prompt, as the model's own
    /// first words.
    private static func appending(_ text: String, to input: LMInput, tokenizer: any Tokenizer) -> LMInput {
        let flat = input.text.tokens.reshaped([-1])
        let extra = tokenizer.encode(text: text, addSpecialTokens: false)
        guard !extra.isEmpty else { return input }
        let joined = concatenated([flat, MLXArray(extra.map { Int32($0) }).asType(flat.dtype)])
        return LMInput(tokens: input.text.tokens.ndim == 2 ? joined.reshaped([1, -1]) : joined)
    }

    /// Pass 82: `user` with its pieces (`JudgePrompt.userLocal(profile: .blocks)`) heard one at a time. The chat is
    /// written out twice with a stand-in for the pieces; what the two share before and after is the head (rules,
    /// show, episode) and the tail (the question and the answer's opening), each in the template's own tokens.
    private static func listenAnswer(context: ModelContext, plan: ModelPromptPlan, system: String, user: String,
                                     pieces: [String], margin: Float, events: AnswerEvents) async throws -> Answer {
        guard let range = user.range(of: pieces.joined()) else { return Answer() }
        func render(_ stand: String) async throws -> [Int] {
            let prepared = try await context.processor.prepare(input: UserInput(
                chat: [.system(system), .user(user.replacingCharacters(in: range, with: stand))],
                additionalContext: ["enable_thinking": false]))
            let closed = closingOpenThinkBlock(prepared, plan: plan, tokenizer: context.tokenizer)
            return closed.text.tokens.reshaped([-1]).asArray(Int.self)
                + context.tokenizer.encode(text: JudgePrompt.listenOpening, addSpecialTokens: false)
        }
        let a = try await render("APPLE ORCHARD"), b = try await render("ZEBRA CROSSING")
        var head = 0
        while head < min(a.count, b.count), a[head] == b[head] { head += 1 }
        var tail = 0
        while tail < min(a.count, b.count) - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
        var answer = Answer()
        let started = Date.now
        let tokens = pieces.map { context.tokenizer.encode(text: $0, addSpecialTokens: false) }
        let scored = try BlockScorer.listen(
            head: Array(a[..<head]), blocks: tokens, tail: Array(a[(a.count - tail)...]),
            model: context.model, tokenizer: context.tokenizer, step: prefillStep
        ) { done in
            events.wrote(done)
            ThermalPacing.holdWhileCritical()
        }
        try Task.checkCancellation()
        answer.promptTokens = head + tokens.reduce(0) { $0 + $1.count } + tail * pieces.count
        answer.promptSeconds = Date.now.timeIntervalSince(started)
        answer.generatedTokens = scored.count
        answer.text = BlockScorer.answer(scored, margin: margin)
        return answer
    }

    /// Pass 84: each piece asked about on its own (`JudgePrompt.askQuestion`, `BlockScorer.ask`). The question is
    /// written out twice with a stand-in for the piece; what the two share before is read once (the head), what they
    /// share after (the rest of the question and the turn's opening) follows every piece.
    private static func askAnswer(context: ModelContext, plan: ModelPromptPlan, pieces: [String], margin: Float,
                                  events: AnswerEvents) async throws -> Answer {
        func render(_ stand: String) async throws -> [Int] {
            let prepared = try await context.processor.prepare(input: UserInput(
                chat: [.user(JudgePrompt.askQuestion(stand))], additionalContext: ["enable_thinking": false]))
            let closed = closingOpenThinkBlock(prepared, plan: plan, tokenizer: context.tokenizer)
            return closed.text.tokens.reshaped([-1]).asArray(Int.self)
        }
        let a = try await render("APPLE ORCHARD"), b = try await render("ZEBRA CROSSING")
        var head = 0
        while head < min(a.count, b.count), a[head] == b[head] { head += 1 }
        var tail = 0
        while tail < min(a.count, b.count) - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
        var answer = Answer()
        let started = Date.now
        let tokens = pieces.map { context.tokenizer.encode(text: $0, addSpecialTokens: false) }
        let scored = try BlockScorer.ask(
            head: Array(a[..<head]), blocks: tokens, tail: Array(a[(a.count - tail)...]),
            model: context.model, tokenizer: context.tokenizer, step: prefillStep
        ) { done in
            events.wrote(done)
            ThermalPacing.holdWhileCritical()
        }
        try Task.checkCancellation()
        answer.promptTokens = head + tokens.reduce(0) { $0 + $1.count } + tail * pieces.count
        answer.promptSeconds = Date.now.timeIntervalSince(started)
        answer.generatedTokens = scored.count
        answer.text = BlockScorer.answer(scored, margin: margin)
        return answer
    }

    private func generateAnswer(context: ModelContext, plan: ModelPromptPlan, system: String, user: String,
                                grammar: GuidedSetup?, events: AnswerEvents, prefix: PrefixPlan? = nil,
                                blocks: [String]? = nil) async throws -> Answer {
        context.model.train(false)
        // Pass 39: fixed 256-token chunks from the start (`.remainder`), so a
        // part read after the shared prefix is chunked exactly as the whole
        // prompt would be.
        let prefill = PrefillParameters(stepSize: Self.prefillStep, chunking: .remainder) { done, total in
            events.read(done, total)
            // Pass 40: a part can take a minute; critical heat holds it here
            // between chunks instead of only between parts.
            ThermalPacing.holdWhileCritical()
        }
        return try await withError {
            try await Device.withDefaultDevice(Device.gpu) {
                // Thinking off where the template has a switch (the answer is
                // short, and a reasoning model would otherwise spend the
                // budget before answering); closed where it has none.
                // Pass 82: the listener's block reading, decided from the model's odds (`BlockScorer.listen`).
                if let blocks, let margin = plan.blockMargin, plan.blockStyle == .each {
                    return try await Self.askAnswer(context: context, plan: plan, pieces: blocks, margin: margin, events: events)
                }
                if let blocks, let margin = plan.blockMargin {
                    return try await Self.listenAnswer(context: context, plan: plan, system: system, user: user,
                                                       pieces: blocks, margin: margin, events: events)
                }
                let prepared = try await context.processor.prepare(input: UserInput(
                    chat: [.system(system), .user(user)],
                    additionalContext: ["enable_thinking": false]))
                let closed = Self.closingOpenThinkBlock(prepared, plan: plan, tokenizer: context.tokenizer)
                var answer = Answer()
                // Pass 38: a free answer starts as the list (Granite wrote
                // prose, Phi and Ministral fences, Llama the schema); the
                // grammar-held answer needs no help.
                let primed = grammar == nil && plan.primeAnswer
                let opening = CoreAIPromptFormat.opening
                let whole = primed ? Self.appending(opening, to: closed, tokenizer: context.tokenizer) : closed
                var input = whole
                // Pass 39: start from the shared prefix when this prompt
                // begins with it; read it first if no part has yet.
                var reused: PromptPrefixCache?
                if let prefix, !prefix.failed {
                    if prefix.cache == nil {
                        let started = Date.now
                        do {
                            prefix.cache = try PromptPrefixCache.build(prefix.tokens, model: context.model)
                            answer.prefixTokens = prefix.tokens.count
                            answer.prefixSeconds = Date.now.timeIntervalSince(started)
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            prefix.failed = true
                        }
                    }
                    if let cache = prefix.cache,
                       let suffix = cache.suffix(of: whole.text.tokens.reshaped([-1]).asArray(Int.self)) {
                        input = LMInput(tokens: MLXArray(suffix.map { Int32($0) }))
                        answer.reusedPromptTokens = cache.tokens.count
                        reused = cache
                    }
                }
                answer.promptTokens = input.text.tokens.size

                if let grammar {
                    let constraint = try GrammarConstraint(tokenizer: grammar.tokenizer, jsonSchema: plan.profile.schema,
                                                           fastForward: true, hostTokenizer: context.tokenizer)
                    var text = ""
                    var firstToken: Date?
                    var pieces = 0
                    let started = Date.now
                    let loopContext = reused.map {
                        ModelContext(configuration: context.configuration,
                                     model: PrefixedLanguageModel(base: context.model, prefix: $0),
                                     processor: context.processor, tokenizer: context.tokenizer)
                    } ?? context
                    let written: Int
                    do {
                    written = try GuidedGenerationLoop.run(
                        input: input, context: loopContext, constraint: constraint,
                        maxTokens: Self.heldAnswerCap(plan), vocabSize: grammar.tokenizer.vocabSize,
                        kvBits: Self.kvBits,
                        // Pass 33 (his 9 Oct phone: most MLX models stopped at
                        // "the 320-token answer limit"): the library's own
                        // forced completion — near the cap, closing tokens are
                        // favoured so the list ends as valid JSON instead of
                        // being cut off — and its whitespace-run penalty, so
                        // the budget isn't spent on spaces and line breaks.
                        completionReserve: grammar.reserve,
                        closingBias: grammar.closing,
                        whitespaceBias: grammar.whitespace,
                        whitespaceTokenIDs: grammar.whitespaceIDs,
                        prefill: prefill
                    ) { delta in
                        if firstToken == nil { firstToken = .now }
                        text += delta
                        pieces += 1
                        events.wrote(pieces)
                        if pieces % 8 == 0 { ThermalPacing.holdWhileCritical() }
                        return !Task.isCancelled
                    }
                    } catch let error as GuidedGenerationError {
                        // Pass 40: what it wrote before it failed is kept for
                        // the record (it used to be lost with the error).
                        answer.promptSeconds = (firstToken ?? .now).timeIntervalSince(started)
                        answer.generatedTokens = pieces
                        answer.generateSeconds = Date.now.timeIntervalSince(started) - answer.promptSeconds
                        answer.text = text
                        var ranOutOfRoom = false
                        if case .incompleteOutput = error { ranOutOfRoom = true }
                        throw PartialAnswerError(answer: answer, ranOutOfRoom: ranOutOfRoom, underlying: error)
                    }
                    try Task.checkCancellation()
                    // The first piece of the answer arrives once the prompt is read.
                    answer.promptSeconds = (firstToken ?? .now).timeIntervalSince(started)
                    answer.generatedTokens = written
                    answer.generateSeconds = Date.now.timeIntervalSince(started) - answer.promptSeconds
                    answer.text = text
                    return answer
                }

                var parameters = GenerateParameters(maxTokens: plan.answerCap, kvBits: Self.kvBits,
                                                    temperature: plan.temperature, topP: plan.topP, topK: plan.topK)
                parameters.repetitionPenalty = plan.repetitionPenalty
                parameters.prefill = prefill
                let stream = try MLXLMCommon.generate(input: input, cache: reused?.copies(), parameters: parameters,
                                                      context: context)
                var pieces = 0
                var listDone = false
                var gotInfo = false
                let started = Date.now
                var firstPiece: Date?
                if primed { answer.text = opening }
                for await item in stream {
                    switch item {
                    case .chunk(let piece):
                        if firstPiece == nil { firstPiece = .now }
                        answer.text += piece
                        pieces += 1
                        events.wrote(pieces)
                        // Pass 33: a short run of characters over and over
                        // ("/&/&/&…", "commercial, commercial, …") never
                        // becomes an answer; stop instead of writing to the cap.
                        if pieces % 16 == 0, AnswerLoop.isLooping(answer.text) {
                            answer.loopStopped = true
                        }
                        // Pass 38: the list is closed; anything after it is chatter.
                        if primed, pieces % 4 == 0, CoreAIAnswerText.listClosed(answer.text) { listDone = true }
                    case .info(let info):
                        gotInfo = true
                        answer.promptTokens = info.promptTokenCount
                        answer.promptSeconds = info.promptTime
                        answer.generatedTokens = info.generationTokenCount
                        answer.generateSeconds = info.generateTime
                    default:
                        break
                    }
                    if Task.isCancelled || answer.loopStopped || listDone { break }
                }
                try Task.checkCancellation()
                if answer.loopStopped { answer.generatedTokens = max(answer.generatedTokens, pieces) }
                // Pass 40 (his 15 Oct export: "read 4549 tok at 0 tok/s, wrote
                // 0"): a list closed early ends the stream before its summary,
                // so the times and count come from the pieces themselves.
                if !gotInfo {
                    answer.generatedTokens = max(answer.generatedTokens, pieces)
                    answer.promptSeconds = (firstPiece ?? .now).timeIntervalSince(started)
                    answer.generateSeconds = Date.now.timeIntervalSince(started) - answer.promptSeconds
                }
                return answer
            }
        }
    }

    /// Pass 33: everything guided generation needs for one loaded model,
    /// worked out once per load rather than once per part.
    struct GuidedSetup: @unchecked Sendable {
        let tokenizer: GrammarTokenizer
        let closing: MLXArray
        let whitespace: MLXArray
        let whitespaceIDs: Set<Int>
        /// Tokens kept back for closing the answer: the shortest valid
        /// answer, plus room to finish the part under way.
        let reserve: Int

        init(tokenizer: GrammarTokenizer, context: ModelContext, schema: String) {
            self.tokenizer = tokenizer
            closing = ClosingTokenBias.compute(tokenizer: context.tokenizer, eosTokenId: context.tokenizer.eosTokenId)
            let ws = WhitespaceTokenBias.compute(tokenizer: context.tokenizer)
            whitespace = ws.bias
            whitespaceIDs = ws.tokenIDs
            reserve = CompletionReserve.estimate(schemaJSON: schema, tokenizer: context.tokenizer) + 40
        }
    }

    /// The grammar engine's view of this model's vocabulary, or nil if it
    /// can't take it (the job then reads free-text answers).
    private static func grammarTokenizer(for context: ModelContext) -> GrammarTokenizer? {
        let vocab = TokenizerVocabExtractor.extractForGrammar(from: context.tokenizer)
        guard let eos = context.tokenizer.eosTokenId else { return nil }
        return try? GrammarTokenizer(vocab: vocab.vocab, vocabType: vocab.vocabType, eosTokenId: Int32(eos))
    }

    @MainActor private static func currentlyInBackground() -> Bool {
        UIApplication.shared.applicationState != .active
    }

    private static func inBackground() async -> Bool {
        await MainActor.run { currentlyInBackground() }
    }

    /// Off screen in a build signed without Background GPU Access.
    private static func mustWaitForScreen() async -> Bool {
        guard !SignedEntitlements.backgroundGPU else { return false }
        return await inBackground()
    }

    // MARK: Windows

    /// The line ranges to read: everything, or each asked-for range widened
    /// by `contextLines` either side, with overlapping ones joined.
    static func segments(_ ranges: [Range<Int>]?, lineCount: Int) -> [Range<Int>] {
        guard let ranges else { return [0..<lineCount] }
        let widened = ranges.map {
            Swift.max(0, $0.lowerBound - contextLines)..<Swift.min(lineCount, $0.upperBound + contextLines)
        }.filter { !$0.isEmpty }.sorted { $0.lowerBound < $1.lowerBound }
        var joined: [Range<Int>] = []
        for range in widened {
            if let last = joined.last, range.lowerBound <= last.upperBound {
                joined[joined.count - 1] = last.lowerBound..<Swift.max(last.upperBound, range.upperBound)
            } else {
                joined.append(range)
            }
        }
        return joined
    }

    /// Windows of about `budget` tokens; each after the first starts
    /// `overlap` tokens before the previous one ended.
    static func windows(tokenCounts: [Int], segments: [Range<Int>], budget: Int, overlap: Int) -> [Range<Int>] {
        var result: [Range<Int>] = []
        for segment in segments {
            var start = segment.lowerBound
            while start < segment.upperBound {
                var end = start
                var sum = 0
                while end < segment.upperBound, end == start || sum + tokenCounts[end] <= budget {
                    sum += tokenCounts[end]
                    end += 1
                }
                result.append(start..<end)
                guard end < segment.upperBound else { break }
                var back = end
                var repeated = 0
                while back > start + 1, repeated < overlap {
                    back -= 1
                    repeated += tokenCounts[back]
                }
                start = Swift.max(back, start + 1)
            }
        }
        return result
    }

    /// Parts from overlapping windows: the same label on overlapping lines
    /// is one part.
    static func merge(_ parts: [JudgedPart]) -> [JudgedPart] {
        var merged: [JudgedPart] = []
        for part in parts.sorted(by: { ($0.firstLine, $0.lastLine) < ($1.firstLine, $1.lastLine) }) {
            if let i = merged.lastIndex(where: {
                $0.label == part.label && $0.firstLine <= part.lastLine && part.firstLine <= $0.lastLine
            }) {
                var kept = merged[i]
                let stronger = part.confidence > kept.confidence
                kept.firstLine = Swift.min(kept.firstLine, part.firstLine)
                kept.lastLine = Swift.max(kept.lastLine, part.lastLine)
                kept.funny = kept.funny || part.funny
                if kept.sponsor.isEmpty || (stronger && !part.sponsor.isEmpty) { kept.sponsor = part.sponsor }
                if stronger { kept.why = part.why }
                kept.confidence = Swift.max(kept.confidence, part.confidence)
                merged[i] = kept
            } else {
                merged.append(part)
            }
        }
        return merged
    }
}

/// A note written just before the model loads and removed when its read
/// ends, however it ends. One still there at the next launch means iOS
/// closed the app mid-read; a breadcrumb cannot establish why. It leaves no
/// report MetricKit can pass on — his 26d0ec7 runs left only empty ones.
/// Each such close lowers that model's largest window by one step.
enum Breadcrumb {
    struct Note: Codable, Sendable {
        var model: String
        var window: Int
        var launch: String
        var date: Date
    }

    private static let key = "localJudge.inFlight"
    private static func capKey(_ model: String) -> String { "localJudge.maxWindow." + model }
    /// Tells this launch's note from an earlier one's.
    static let launch = UUID().uuidString

    static func write(model: String, window: Int) {
        let note = Note(model: model, window: window, launch: launch, date: .now)
        UserDefaults.standard.set(try? JSONEncoder().encode(note), forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// An earlier launch's note, taken (so it is counted once).
    static func staleFromEarlierLaunch() -> Note? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let note = try? JSONDecoder().decode(Note.self, from: data),
              note.launch != launch else { return nil }
        clear()
        return note
    }

    /// The largest window this model may use, when a close lowered it.
    static func cap(model: String) -> Int? {
        let value = UserDefaults.standard.integer(forKey: capKey(model))
        return value > 0 ? value : nil
    }

    /// Lowers the cap to the step below `window` (or the smallest step)
    /// and returns it.
    @discardableResult
    static func lowerCap(model: String, below window: Int) -> Int {
        let steps = LocalModelSpec.windowSteps
        let lower = steps.first { $0 < window } ?? steps.last ?? window
        let current = cap(model: model) ?? Int.max
        let value = Swift.min(current, lower)
        UserDefaults.standard.set(value, forKey: capKey(model))
        return value
    }

    /// Whether the last launch ended mid-read, for Diagnostics, without
    /// taking the note.
    static var pendingFromEarlierLaunch: Bool {
        guard let data = UserDefaults.standard.data(forKey: key),
              let note = try? JSONDecoder().decode(Note.self, from: data) else { return false }
        return note.launch != launch
    }
}

/// The latest self-test's numbers as one line, kept across launches for
/// the Diagnostics file (pass 27: the speed on his phone is the measurement
/// every other model decision waits on).
enum SelfTestRecord {
    private static let key = "localJudge.lastSelfTest"

    /// Pass 27d: one line per model, so he can test several and share
    /// one Diagnostics file.
    private static let allKey = "localJudge.selfTests"
    static var last: String? {
        let all = (UserDefaults.standard.dictionary(forKey: allKey) as? [String: String]) ?? [:]
        if all.isEmpty { return UserDefaults.standard.string(forKey: key) }
        return all.keys.sorted().compactMap { all[$0] }.joined(separator: "  ||  ")
    }

    @MainActor static func save(_ report: JudgeReport?, error: String?) {
        let stamp = Date.now.formatted(date: .abbreviated, time: .shortened)
        let line: String
        if let report {
            let s = report.stats
            let found = report.parts.map { "\($0.label.rawValue) \($0.firstLine)–\($0.lastLine)" }.joined(separator: ", ")
            line = "\(stamp) · \(s.model) · read \(Int(s.readTokensPerSecond.rounded())) tok/s (\(s.promptTokens) in \(String(format: "%.1f", s.promptSeconds)) s) · wrote \(String(format: "%.1f", s.writeTokensPerSecond)) tok/s (\(s.generatedTokens)) · load \(String(format: "%.1f", s.loadSeconds)) s · peak \(ModelStore.gigabytes(Int64(s.peakMemoryBytes))) · free before \(ModelStore.gigabytes(Int64(s.availableBeforeLoad))) · parts of \(s.windowTokens) tokens · named \(s.partsParsed) part(s) · found: \(found.isEmpty ? "nothing" : found) · answer began: \(s.answerSample.replacingOccurrences(of: "\n", with: " ").prefix(400))"
        } else {
            line = "\(stamp) · \(ModelStore.shared.selected.name) · failed: \(error ?? "unknown")"
        }
        UserDefaults.standard.set(line, forKey: key)
        var all = (UserDefaults.standard.dictionary(forKey: allKey) as? [String: String]) ?? [:]
        all[report?.stats.model ?? ModelStore.shared.selected.name] = line
        UserDefaults.standard.set(all, forKey: allKey)
    }
}
