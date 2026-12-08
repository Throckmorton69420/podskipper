import Foundation

/// Pass 31 (his 6 Oct request): how one particular model is asked to find
/// ads — its instructions, how much transcript it gets at a time, how long
/// its answer may be, how its "thinking" is handled and how it samples —
/// chosen from what the model *is* (its architecture and chat template,
/// read from the downloaded files), not from its size alone.
///
/// Pass 38 (his request: per family, per architecture and per runtime, the
/// same plan for MLX and Core AI). Each family's choices below come from his
/// phone's model tests (Diagnostics 6–14 Oct, 258 runs) and the Mac lab:
///
/// - The answer, not the reading, is what costs time and heat: his phone
///   reads ~150–250 tokens/s (MLX) and writes ~10–30. The short answer
///   (five fields a part, at most eight parts) costs a fifth of the tokens.
/// - Showing a JSON *schema* in the instructions made Llama 3.2, SmolLM3,
///   Phi-4 mini, MiniCPM5 and Bonsai copy the schema back; the short answer
///   is described in words.
/// - Small models label the stretch they are shown as a whole ("lines
///   0–240: INTRO"): LFM2.5 350M, MiniCPM5 1B and Ternary Bonsai 1.7B ran
///   to the answer cap on his phone. They get shorter stretches.
/// - Free-text answers start with `{"parts":[` put in the model's mouth, so
///   it continues the list instead of writing prose, fences or a schema.
struct ModelPromptPlan: Sendable, Equatable {
    enum Thinking: String, Sendable {
        /// The template has no reasoning mode.
        case none
        /// `enable_thinking: false` (the template honours it).
        case templateSwitch
        /// The template always opens `<think>`: it is closed straight away.
        case closeOpenBlock
    }

    /// Where the model runs.
    enum Runtime: Sendable, Equatable {
        case mlx
        /// Core AI, holding `context` tokens of prompt and answer here.
        case coreAI(context: Int)
        /// Pass 82: llama.cpp on the processor (a CPU model, planned from its MLX twin). Like Core AI it gives no way
        /// to read the model's odds, so it never gets the block reading.
        case cpu
    }

    /// How the conversation is written out for the model.
    enum Turns: String, Sendable {
        /// The model's own chat template.
        case template
        /// Gemma 4's `<bos><|turn>role\n…<turn|>` turns, written directly
        /// (its tokenizer may ship without a chat template; CoreAIKit's
        /// `GemmaPromptRenderer` does the same).
        case gemma4
    }

    /// Plain family name, for the model screen and Diagnostics.
    var family: String
    /// Parameters in billions, from the model's name (nil when unknown).
    var billions: Double?
    var runtime: Runtime = .mlx
    var profile: JudgePrompt.Profile
    /// The hard cap on an answer, in tokens.
    var answerCap: Int
    /// Most transcript tokens per part for understanding (memory, and on
    /// Core AI the model's context, may make it smaller still).
    var maxWindowTokens: Int
    /// Pass 46: on Core AI, the most a part's whole prompt (instructions,
    /// header and transcript) may come to; nil: what the context holds.
    var promptCeiling: Int? = nil
    var thinking: Thinking
    var turns: Turns = .template
    /// Free-text retry sampling (the first try is greedy and held to the
    /// answer's grammar).
    var temperature: Float
    var topP: Float
    var topK: Int
    var repetitionPenalty: Float?
    /// A free-text answer is started with `{"parts":[`.
    var primeAnswer = true
    /// The most of a stretch of four minutes or more that one part may
    /// cover; a part over it is the stretch restated and is dropped
    /// (`JudgePrompt.restatesStretch`). Pass 63: every family has one
    /// (`JudgePrompt.universalCutShare`) — on his 10 Nov phone 19 models of
    /// 11 families marked a whole sample as one INTRO, PAID_AD or CREDITS.
    var maxCutShare: Double?
    /// What was decided and why, one line each.
    var notes: [String]
    /// Pass 82: no family matched — the plan is the generic one, not one chosen for this model.
    var isFallback = false
    /// Pass 82: a block answer (`.blocks`) on MLX is decided from the model's odds (`BlockScorer`): a block is
    /// something to skip only when the likeliest skip word beats "show" by this many nats. Nil: the answer is written.
    var blockMargin: Float? = nil
    /// Pass 84: how the blocks are read — heard in turn as a listener (`BlockScorer.listen`), or each asked about on
    /// its own with a yes/no question (`BlockScorer.ask`).
    enum BlockStyle: String, Sendable { case listen, each }
    var blockStyle: BlockStyle = .listen

    /// The identity of the plan, for checkpoints: a saved answer is reused
    /// only if it was asked for the same way.
    var identity: String {
        [family, profile.rawValue, String(answerCap), String(maxWindowTokens), thinking.rawValue, turns.rawValue,
         String(temperature), String(topP), String(topK), repetitionPenalty.map { String($0) } ?? "-",
         primeAnswer ? "primed" : "-", maxCutShare.map { String($0) } ?? "-"]
            .joined(separator: "|") + (promptCeiling.map { "|ceiling \($0)" } ?? "")
            + (blockMargin.map { "|margin \($0)" } ?? "")
            + (blockMargin != nil && blockStyle == .each ? "|each" : "")
    }

    /// Pass 46: see `promptCeiling`; Core AI Qwen3 4B.
    static let qwen3PromptCeiling = 1_536

    /// Pass 46: transcript tokens a part may hold, from what the context
    /// holds and the prompt ceiling: `overhead` is the prompt without the
    /// stretch, `answer` the answer's room.
    func windowRoom(context: Int, overhead: Int, answer: Int) -> Int {
        Swift.min(context - overhead - answer - 24, maxWindowTokens, (promptCeiling ?? .max) - overhead)
    }

    /// The architecture name in the model's own config.json.
    static func modelType(in folder: URL?) -> String {
        guard let folder,
              let data = try? Data(contentsOf: folder.appending(path: "config.json")),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        if let type = object["model_type"] as? String { return type }
        if let text = object["text_config"] as? [String: Any], let type = text["model_type"] as? String { return type }
        return ""
    }

    /// The chat template's text (its own file, or inside tokenizer_config).
    static func template(in folder: URL?) -> String {
        guard let folder else { return "" }
        if let text = try? String(contentsOf: folder.appending(path: "chat_template.jinja"), encoding: .utf8) { return text }
        if let data = try? Data(contentsOf: folder.appending(path: "tokenizer_config.json")),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let text = object["chat_template"] as? String { return text }
        return ""
    }

    /// One line for the model list: how PodSkipper asks it.
    var summary: String { summary(stretch: maxWindowTokens) }

    /// The same with the stretch a reader really shows it at a time (a CPU
    /// model is shown less than the family's limit, `CPUJudge.windowTokens`).
    func summary(stretch: Int) -> String {
        var parts = ["Asked as \(family)"]
        switch profile {
        case .leanReasoned: parts.append("short answer with a reason")
        case .candidate: parts.append("shortest rules and answer")
        case .listener: parts.append("short answer, task repeated after each stretch")
        case .listenerEdges: parts.append("short answer, the episode's edges spelled out, task repeated")
        case .guided: parts.append("short answer, told how to go through the lines")
        case .compact: parts.append("short rules and answer")
        case .compactListener: parts.append("short listener's rules and answer, task repeated")
        case .compactTight: parts.append("short rules, short parts, task repeated")
        case .blocks: parts.append(blockStyle == .each ? "asked of every 20 seconds on its own whether it is advertising"
                                                         : "hears 20 seconds at a time and says what each piece was")
        default: parts.append("short answer")
        }
        switch thinking {
        case .templateSwitch: parts.append("thinking off")
        case .closeOpenBlock: parts.append("thinking block closed")
        case .none: break
        }
        parts.append("\(stretch.formatted())-token stretches")
        return parts.joined(separator: " · ")
    }

    nonisolated(unsafe) private static var cache: [String: ModelPromptPlan] = [:]
    private static let cacheLock = NSLock()

    /// Read once per model per launch (two small files), not every redraw.
    static func cached(for spec: LocalModelSpec) -> ModelPromptPlan {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let plan = cache[spec.id] { return plan }
        let plan = plan(for: spec, folder: ModelStore.folder(for: spec))
        cache[spec.id] = plan
        return plan
    }

    static func plan(for spec: LocalModelSpec, folder: URL?, runtime: Runtime = .mlx) -> ModelPromptPlan {
        plan(id: spec.id, modelType: modelType(in: folder), template: template(in: folder),
             downloadBytes: spec.downloadBytes, runtime: runtime)
    }

    /// Pass 82: a CPU model's plan — its MLX twin's family, asked as the processor can be asked.
    static func cpu(_ model: CPUModel) -> ModelPromptPlan { plan(for: model.twin, folder: nil, runtime: .cpu) }

    // MARK: Size

    /// Parameters in billions from a model's id or name: "Qwen3.5-0.8B",
    /// "LFM2.5-350M", "gemma-4-e2b" (2), "granite-4.0-h-micro" (3).
    static func billions(in name: String) -> Double? {
        let lower = name.lowercased()
        if lower.contains("granite") && lower.contains("micro") { return 3 }
        let pattern = #"(?<![a-z0-9.])e?(\d+(?:\.\d+)?)\s*([bm])(?![a-z])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = lower as NSString
        var best: Double?
        for match in regex.matches(in: lower, range: NSRange(location: 0, length: ns.length)) {
            guard let value = Double(ns.substring(with: match.range(at: 1))) else { continue }
            let unit = ns.substring(with: match.range(at: 2))
            let b = unit == "m" ? value / 1_000 : value
            // "3.0" in "dolphin3.0-llama3.2-3B" has no unit; the first size with one wins.
            if best == nil { best = b }
        }
        return best
    }

    // MARK: Plans

    /// Decided from the architecture and the template; the parameter count
    /// only sets how long a stretch a small model is shown.
    static func plan(id: String, modelType: String, template: String, downloadBytes: Int64,
                     runtime: Runtime = .mlx) -> ModelPromptPlan {
        let type = modelType.lowercased()
        let lowerID = id.lowercased()
        var notes: [String] = []
        // A 4-bit model's bytes are roughly its parameters ÷ 2 when the name says nothing.
        let size = billions(in: id) ?? (downloadBytes > 0 ? Double(downloadBytes) / 550_000_000 : nil)

        // Thinking, from the template.
        var thinking: Thinking
        if template.contains("enable_thinking") {
            thinking = .templateSwitch
            notes.append("Its chat template has a thinking switch; it is turned off (the answer is a short list).")
        } else if template.contains("<think>") {
            thinking = .closeOpenBlock
            notes.append("Its chat template always opens a thinking block, with no switch; the block is closed before it answers.")
        } else {
            thinking = .none
        }

        var family: String
        var temperature: Float = 0.2, topP: Float = 0.95, topK = 20
        var penalty: Float? = nil
        var profile: JudgePrompt.Profile = .lean
        var turns: Turns = .template
        var maxCutShare: Double? = JudgePrompt.universalCutShare
        let promptCeiling: Int? = nil
        // Stretch lengths on MLX, by family and size (tokens of transcript).
        var window = 4_000
        let b = size ?? 4
        var fallback = false

        switch true {
        case type.hasPrefix("qwen3_5") || lowerID.contains("qwen3.5") || lowerID.contains("qwen3_5"):
            family = "Qwen3.5"
            window = b <= 1.0 ? 1_800 : (b <= 2.5 ? 3_000 : 4_000)
            if b <= 1.0 {
                notes.append("Under 1B parameters: it reads 1,800-token stretches around what the reader and the audio flagged; on longer ones it labels conversation as ads.")
            }
            // Pass 43: measured on the 4B only; the smaller ones keep the
            // rules they were tested with.
            if b > 2.5 {
                profile = .listener
                notes.append("Told what a listener would skip, with the task said again after each stretch: on 14 of his hand-labelled episodes it let through 48 s of ads an hour instead of 58, and cut less of the show.")
                // Pass 44: the Instruct 6-bit, on 25 of his labelled
                // episodes, missed 56 breaks of 226 instead of 70 when the
                // episode's edges were spelled out; the 4-bit base model did
                // no better that way, so it keeps the rules above.
                if lowerID.contains("instruct") {
                    profile = .listenerEdges
                    notes.append("The Instruct build is also told how an episode opens and closes (theme, network ident, the plugs given while saying goodbye, the closing music): on 25 of his labelled episodes it let through 71 s of ads an hour instead of 90, and cut 17 s of the show instead of 14.")
                }
            }
        case lowerID.contains("bonsai"):
            // Bonsai and Ternary Bonsai are Qwen3 at 1 or 2 bits.
            family = lowerID.contains("ternary") ? "Ternary Bonsai" : "Bonsai"
            window = b <= 2 ? 1_800 : 3_000
            maxCutShare = 0.5
            notes.append("On his phone it marked whole stretches as one ad (8B: lines 0–212).")
        case type.hasPrefix("qwen2") || lowerID.contains("qwen2.5"):
            // Pass 82: Qwen2.5 1.5B Instruct (Core AI) fell to the generic plan; it has no thinking to switch off.
            family = "Qwen2.5"
            window = b <= 1.5 ? 2_000 : 3_000
            notes.append("An instruct model with no reasoning step: the stretches a Qwen of its size reads.")
        case type.hasPrefix("qwen3") || lowerID.contains("qwen3"):
            family = "Qwen3"
            window = b <= 1.0 ? 1_800 : 4_000
        case type.hasPrefix("gemma4") || lowerID.contains("gemma-4") || lowerID.contains("gemma4"):
            family = "Gemma 4"
            turns = .gemma4
            profile = .leanReasoned
            window = b <= 2.5 ? 3_000 : 4_000
            notes.append("Its turns are written out as Gemma 4's own <|turn> markers, whether or not its tokenizer carries a chat template.")
            notes.append("Gemma writes a few words of evidence before each label: in the lab (E4B) it found more of the ad time that way, 79 % against 70 %, with fewer wrong cuts.")
        case type.hasPrefix("gemma3") || lowerID.contains("gemma-3"):
            family = "Gemma 3"
            profile = .leanReasoned
            window = 4_000
            notes.append("Gemma writes a few words of evidence before each label (79 % against 70 % of the ad time in the lab).")
        case type.hasPrefix("lfm3") || lowerID.contains("lfm3"):
            family = "LFM3"
            // Liquid's own generation settings (generation_config.json).
            temperature = 0.1; topK = 50; penalty = 1.1
            window = 2_400
            profile = .guided
            notes.append("Liquid's sampling (temperature 0.1, top-k 50, repetition penalty 1.1); its thinking is switched off.")
            notes.append("Told how to go through the lines — one entry each time something to skip begins, to its last line, never overlapping: with the usual rules it marked only the first line of each ad (Mac lab, Basic sample: its own answer 6–36 %; this way 94 %).")
        case type.hasPrefix("lfm2") || lowerID.contains("lfm2"):
            family = "LFM2.5"
            // Liquid's own generation settings (generation_config.json).
            temperature = 0.1; topK = 50; penalty = 1.05
            window = b < 0.5 ? 1_500 : (b < 2 ? 2_000 : 3_000)
            if thinking == .none, lowerID.contains("lfm2.5") || type.hasPrefix("lfm2") {
                // Its generation prompt ends in <think> even where the template
                // text read here doesn't say so (Core AI ships it in the tokenizer).
                thinking = .closeOpenBlock
            }
            notes.append("Liquid's sampling (temperature 0.1, top-k 50, repetition penalty 1.05). Line numbers must be whole numbers: its 350M and 1.2B wrote words into them on his phone, and such a part is dropped.")
        case type.hasPrefix("minicpm") || lowerID.contains("minicpm"):
            family = "MiniCPM5"
            window = b <= 1.2 ? 2_000 : 3_000
            notes.append("Its labels are read whatever their case or spelling (\"paid_ad\", \"Host Read Ad\"); on his phone the 1B ran to the answer cap on 4,000-token stretches.")
        case type.hasPrefix("granite") || lowerID.contains("granite"):
            family = "Granite 4.0 H"
            penalty = 1.1
            window = b <= 1.5 ? 2_500 : 3_000
            notes.append("Its micro version looped on numbers and wrote prose instead of the list on his phone; a repetition penalty, and a free answer starts as the list.")
        case type.hasPrefix("phi3") || type.hasPrefix("phi") || lowerID.contains("phi-"):
            family = "Phi"
            // Phi-3 mini holds 4,096 tokens in all: ~1,100 of rules, 320 of answer.
            window = lowerID.contains("4k") ? 2_500 : 3_000
            notes.append("It wraps its JSON in ``` fences; the reader takes the list from inside them.")
        case type.hasPrefix("ministral") || lowerID.contains("ministral"):
            family = "Ministral"
            temperature = 0.1
            window = 3_000
            notes.append("It wraps its JSON in ``` fences and writes labels in its own case; both are read.")
        case type.hasPrefix("llama") || lowerID.contains("llama"):
            family = lowerID.contains("dolphin") ? "Llama 3.2 (Dolphin)" : "Llama 3.2"
            window = 3_000
            maxCutShare = 0.5
            notes.append("On his phone it restated whole stretches as one cut.")
        case type.hasPrefix("smollm") || lowerID.contains("smollm"):
            family = "SmolLM3"
            penalty = 1.1
            window = 3_000
            notes.append("It fell into character loops on his phone (\"/&/&/&\"): a repetition penalty, and the answer stops when it repeats.")
        case type.hasPrefix("nemotron") || lowerID.contains("nemotron"):
            family = "Nemotron"
            window = 4_000
        case type.hasPrefix("mistral") || lowerID.contains("mistral"):
            // Pass 82: Mistral 7B v0.3 (Core AI) was read as "Ministral" by its id; same choices, its own name.
            family = "Mistral"
            temperature = 0.1
            window = 3_000
            notes.append("It wraps its JSON in ``` fences and writes labels in its own case; both are read.")
        case type.hasPrefix("glm") || lowerID.contains("glm-"):
            // Pass 82: GLM-4.7-Flash (Core AI, a 30B mixture of experts) fell to the generic plan.
            family = "GLM"
            window = 4_000
            notes.append("A large mixture-of-experts model: the full-length stretches and the usual short answer.")
        case type.hasPrefix("gpt_oss") || lowerID.contains("gpt-oss"):
            // Pass 82: GPT-OSS 20B (Core AI, built for the Mac) fell to the generic plan.
            family = "GPT-OSS"
            window = 4_000
            notes.append("A large mixture-of-experts reasoning model: its reasoning is switched off where its template allows, and it reads full-length stretches.")
        case lowerID.contains("glimmer"):
            // Pass 82: Muse Glimmer 30B (Core AI, built for the Mac) fell to the generic plan.
            family = "Muse Glimmer"
            window = 4_000
            notes.append("A 30B model built for the Mac: full-length stretches and the usual short answer.")
        case lowerID.contains("nanbeige"):
            family = "Nanbeige"
            window = 3_000
        case lowerID.contains("youtu"):
            family = "Youtu"
            window = 3_000
        default:
            family = modelType.isEmpty ? "Unknown" : modelType
            window = b <= 1.0 ? 2_000 : 4_000
            fallback = true
        }

        // Pass 82: the listener's block reading where it beat the family's own plan in the Mac lab — MLX only, the
        // one runtime that lets PodSkipper read the model's odds (`BlockScorer.listen`).
        var blockMargin: Float?
        var blockStyle = BlockStyle.listen
        if runtime == .mlx, let reading = blockReading(family: family, billions: b) {
            profile = .blocks
            blockMargin = reading.margin
            blockStyle = reading.style
            notes.append(reading.note)
        }

        // The runtime: Core AI tells us how much the model holds here.
        if case .coreAI(let context) = runtime, context > 0 {
            let fitted = JudgePrompt.Profile.forContext(context)
            if fitted == .candidate || fitted == .compact {
                profile = fitted
                notes.append(fitted == .candidate
                    ? "Holds \(context.formatted()) tokens here: the shortest rules (about 140 tokens) and a three-part answer, so each stretch holds 650–700 tokens of transcript."
                    : "Holds \(context.formatted()) tokens here: short rules and a four-part answer.")
                // Pass 44: Qwen3 4B at this size (measured on the Mac at the
                // same budget, 25 of his labelled episodes): the listener's
                // short rules found 119 breaks of 226 instead of 32. Measured
                // for this family only; MiniCPM5 couldn't be read on the Mac.
                if fitted == .compact, family == "Qwen3", b > 2.5 {
                    profile = .compactListener
                    // Pass 46 held each part's prompt under 1,536 tokens after
                    // two closures at ~1,700. Pass 47: it closed again at a
                    // part of 1,093 (27 Oct), and the ceiling cost measured
                    // quality (fused heard 33.7 → 35.0, show 28.5 → 31.8 s/h).
                    // The closures follow the engine's memory growing after
                    // use, not part size (`CoreAIBundleLimits.heldMemory`),
                    // so the parts are what the context holds again.
                    notes.append("Qwen3 is told what a listener would skip, in short, with the task said again after each stretch: on 25 of his labelled episodes it found 119 of 226 breaks instead of 32, though it also marks more of the show, which the cut check then has to drop.")
                }
                // Pass 45: MiniCPM5 read with its own Core AI build on the
                // Mac (the same int8 bundle as his phone, 2,047 tokens, 25 of
                // his labelled episodes). With the short rules it marked
                // whole stretches as one read — about 160 s of the show cut
                // an hour, 125 on his phone; told that a part is short and
                // where it starts and ends, far less.
                if fitted == .compact, family == "MiniCPM5", b > 1.5 {
                    profile = .compactTight
                    notes.append("MiniCPM5 is told that a part is short, starting at its hand-off and ending at its last selling line, with the task said again after each stretch: with the plain short rules it marked whole stretches of conversation as one ad.")
                }
            }
            // The stretch itself is planned in the model's own tokens from
            // what is left; this is only its ceiling.
            window = min(window, max(0, context - 300))
        }
        notes.append("One part may cover at most \(Int(((maxCutShare ?? JudgePrompt.universalCutShare) * 100).rounded())) % of a stretch of four minutes or more, and all its parts together 70 %; an intro over 2½ minutes or an ad over 7 is dropped. The answer lists only what would be skipped, never the show.")
        if profile != .blocks {
            notes.append("Short answer: at most \(profile == .candidate ? "three" : [.compact, .compactListener].contains(profile) ? "four" : "eight") parts, described in words rather than a schema; a free answer starts as the list.")
        }
        return ModelPromptPlan(family: family, billions: size, runtime: runtime, profile: profile,
                               answerCap: profile.answerTokens, maxWindowTokens: window, promptCeiling: promptCeiling,
                               thinking: thinking, turns: turns, temperature: temperature, topP: topP, topK: topK,
                               repetitionPenalty: penalty, primeAnswer: true, maxCutShare: maxCutShare, notes: notes,
                               isFallback: fallback, blockMargin: blockMargin, blockStyle: blockStyle)
    }

    /// Pass 82: the families the listener's block reading suits, with the margin chosen for each in the Mac lab on 25
    /// of his labelled episodes (`build/p82/models/pick_margin.py`), then checked on 32 others it wasn't chosen on
    /// (`build/p82/models-heldout`). Seven small families were swept; a family is listed only where its block reading
    /// let through less ad time than its own plan, cost (ads heard + twice the show cut) at least 5 s/h less, and held
    /// up on the other episodes. Not listed, with the evidence: LFM2.5 350M (dev 283 vs 299 s/h heard, but held-out
    /// 207 vs 209 with more ads missed), Granite 4.0 H 1B, Ternary Bonsai 1.7B, Qwen3.5 2B and Llama 3.2 3B (their
    /// odds told ads from the show no better than chance: the cost-best margin cut nothing at all).
    /// Pass 84: those four ask each block on its own (`.each`, `BlockScorer.ask`): a yes/no question about 20 seconds
    /// the model sees whole, with nothing else in the prompt. Asked that way their odds separate ads from the show
    /// (Mac lab, 700 blocks of his labelled episodes, AUC: Qwen3.5 2B 0.90, Granite 0.89, Llama 0.89, Bonsai 0.88;
    /// as listeners 0.52–0.73). Margins picked by cost on the same 25 episodes (`build/p84/p4/run-each.sh`,
    /// `replay.sh`, `pick_margin.py`), checked on the 32 held-out ones. MiniCPM5 1B (0.65 either way) gains nothing and
    /// keeps its listener reading; LFM2.5 350M (0.67) asks each block at a high margin, better than its own plan but
    /// on held-out episodes no better than skipping nothing. MiniCPM5 2B (0.92 against 0.79) asks each block too.
    static func blockReading(family: String, billions b: Double) -> (margin: Float, style: BlockStyle, note: String)? {
        switch family {
        case "MiniCPM5" where b <= 1.2:
            return (-0.5, .listen, "Hears the stretch 20 seconds at a time and says what each piece was; it is read from the model's own odds. On 32 of his labelled episodes it wasn't tuned on, the 1B let through 181 s of ads an hour instead of 212 with the usual answer, and cut 17 s of the show either way.")
        case "MiniCPM5":
            // Pass 84: asked about each block on its own instead of listening (held-out cost 119.5 vs 188.7 s/h).
            return (0.0, .each, "Asked about every 20 seconds on its own, a yes or no read from the model's own odds. With the usual answer the 2B found no ads; on 32 of his labelled episodes it wasn't tuned on, asked this way it let through 88 s of ads an hour (147 when it heard the stretch as a listener, 217 with nothing skipped), and cut 16 s of the show.")
        case "LFM2.5" where b < 0.5:
            // Pass 84: dominates its own plan on both sets (dev 287 vs 339 s/h, held-out 220 vs 255) but only matches
            // skipping nothing on held-out (216): the catalog says so.
            return (4.0, .each, "Asked about every 20 seconds on its own, a yes or no read from the model's own odds. On 32 of his labelled episodes it wasn't tuned on it let through 184 s of ads an hour instead of 209 with its usual answer, and cut 18 s of the show instead of 23 — still only a little better than skipping nothing.")
        case "Llama 3.2" where b >= 2.5:
            return (0.5, .each, "Asked about every 20 seconds on its own, a yes or no read from the model's own odds. On 32 of his labelled episodes it wasn't tuned on it let through 94 s of ads an hour instead of 183 with its usual answer, and cut 15 s of the show instead of 63.")
        case "Qwen3.5" where b > 1.5 && b < 3:
            return (1.25, .each, "Asked about every 20 seconds on its own, a yes or no read from the model's own odds. On 32 of his labelled episodes it wasn't tuned on it let through 91 s of ads an hour instead of 221 with its usual answer (which found almost none), and cut 19 s of the show instead of 4.")
        case "Granite 4.0 H" where b <= 1.5:
            return (-1.0, .each, "Asked about every 20 seconds on its own, a yes or no read from the model's own odds. On 32 of his labelled episodes it wasn't tuned on it let through 119 s of ads an hour instead of 209 with its usual answer, and cut 12 s of the show instead of 35.")
        case "Ternary Bonsai" where b < 3:
            return (1.0, .each, "Asked about every 20 seconds on its own, a yes or no read from the model's own odds. On 32 of his labelled episodes it wasn't tuned on it let through 121 s of ads an hour instead of 154 with its usual answer, and cut 9 s of the show instead of 147.")
        default:
            return nil
        }
    }

    /// Pass 38: the plan for a Core AI catalog model, the same families as
    /// MLX, from its catalog id and name and the bundle's own chat template.
    static func coreAI(id: String, name: String, template: String, context: Int) -> ModelPromptPlan {
        plan(id: id + " " + name, modelType: "", template: template, downloadBytes: 0, runtime: .coreAI(context: context))
    }
}
