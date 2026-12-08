import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import MLXGuidedGeneration

/// Pass 43 lab: a whole episode read the way the app reads it — the
/// stretches it is told to read (LAB_ONLY, seconds, the app's focus ranges
/// computed by phone_judge.py), widened by 15 lines and planned into parts in
/// the model's own tokens, each part held to the answer's schema, a part that
/// runs out of room read again as two halves — with the instructions chosen
/// by LAB_VARIANT. Writes the cuts the parts name (before the app's cut
/// check) to LAB_OUT as [[start, end, kind, label, sponsor]].
///
/// Variants: `app` — the app's lean instructions as they ship (the
/// reference); any other name — `LabPrompts.system(variant)` and, when it
/// has one, `LabPrompts.reminder(variant)` after the stretch.
enum LabJudge {
    static let contextLines = 15

    static func run(context: ModelContext, show: String, title: String, lines: [TimedLine],
                    env: [String: String]) async throws {
        let variant = env["LAB_VARIANT"] ?? "app"
        let budget = env["LAB_BUDGET"].flatMap(Int.init) ?? 4_000
        let profile = JudgePrompt.Profile.lean
        let system = variant == "app" ? profile.system : LabPrompts.system(variant)
        let reminder = variant == "app" ? nil : LabPrompts.reminder(variant)
        let schema = variant == "app" ? profile.schema : LabPrompts.schema(variant)
        // Pass 82: the block form (`p-blocks`) — its own user message, schema and answer per stretch.
        let blockForm = LabPrompts.appProfile(variant)?.isBlocks ?? false
        func schemaFor(_ w: Range<Int>) -> String {
            schema
        }
        func parsed(_ text: String, _ w: Range<Int>) -> [JudgePrompt.RawPart]? {
            JudgePrompt.parse(blockForm ? JudgePrompt.answerText(text, profile: .blocks, lines: lines, window: w) : text)
        }
        // The app's MLX hold (496); a Core AI profile holds its own
        // (`LAB_CAP`, e.g. 170 for compact).
        let cap = env["LAB_CAP"].flatMap(Int.init) ?? 8 * 60 + 16
        let step = LocalJudge.prefillStep

        // The stretches to read, widened as LocalJudge.segments does.
        var ranges: [Range<Int>] = []
        if let only = env["LAB_ONLY"], !only.isEmpty {
            for part in only.split(separator: ",") {
                let b = part.split(separator: "-").compactMap { Double($0) }
                guard b.count == 2, let first = lines.firstIndex(where: { $0.end >= b[0] }),
                      let last = lines.lastIndex(where: { $0.start <= b[1] }), first <= last else { continue }
                ranges.append(first..<(last + 1))
            }
        } else {
            ranges = [0..<lines.count]
        }
        let widened = ranges.map {
            Swift.max(0, $0.lowerBound - contextLines)..<Swift.min(lines.count, $0.upperBound + contextLines)
        }.sorted { $0.lowerBound < $1.lowerBound }
        var segments: [Range<Int>] = []
        for r in widened {
            if let last = segments.last, r.lowerBound <= last.upperBound {
                segments[segments.count - 1] = last.lowerBound..<Swift.max(last.upperBound, r.upperBound)
            } else {
                segments.append(r)
            }
        }
        let formatted = lines.indices.map { JudgePrompt.line($0, lines[$0], spans: []) }
        let counts = formatted.map { context.tokenizer.encode(text: $0 + "\n", addSpecialTokens: false).count }
        let parts = windows(tokenCounts: counts, segments: segments, budget: budget, overlap: budget / 8)

        func user(_ w: Range<Int>) -> String {
            if blockForm {
                return JudgePrompt.userLocal(profile: .blocks, show: show, title: title, notes: "", lines: lines,
                                             window: w, spans: [])
            }
            var text = JudgePrompt.userLocal(show: show, title: title, notes: "", lines: lines, window: w, spans: [])
            if let reminder { text += "\n\n" + reminder }
            return text
        }
        func tokens(_ u: String) async throws -> [Int] {
            let prepared = try await context.processor.prepare(input: UserInput(
                chat: [.system(system), .user(u)], additionalContext: ["enable_thinking": false]))
            return prepared.text.tokens.reshaped([-1]).asArray(Int.self)
        }
        var prompts: [[Int]] = []
        for w in parts { prompts.append(try await tokens(user(w))) }
        let shared = PromptPrefixCache.sharedPrefix(prompts, step: step)
        var prefix: PromptPrefixCache?
        if let shared { prefix = try PromptPrefixCache.build(shared, model: context.model, stepSize: step) }

        let vocab = TokenizerVocabExtractor.extractForGrammar(from: context.tokenizer)
        let grammarTokenizer = try GrammarTokenizer(vocab: vocab.vocab, vocabType: vocab.vocabType,
                                                    eosTokenId: Int32(context.tokenizer.eosTokenId!))
        let closing = ClosingTokenBias.compute(tokenizer: context.tokenizer, eosTokenId: context.tokenizer.eosTokenId)
        let ws = WhitespaceTokenBias.compute(tokenizer: context.tokenizer)
        let reserve = CompletionReserve.estimate(schemaJSON: schema, tokenizer: context.tokenizer) + 40

        // Pass 82: the block answer decided from the model's odds (`BlockScorer`), at margin LAB_MARGIN; every block's
        // odds go to LAB_BLOCKS so the run can be scored at any margin.
        let scored = blockForm
        // LAB_MARGINS ("0,1.5,3") runs the same reads at several margins: each window is scored once, and every margin's
        // cuts go to LAB_OUT with "@<margin>" before ".json".
        let margins: [Float?] = scored
            ? (env["LAB_MARGINS"].map { $0.split(separator: ",").compactMap { Float(String($0)) } }
                ?? [env["LAB_MARGIN"].flatMap(Float.init) ?? 0])
            : [nil]
        var margin: Float = 0
        // The listener's reading (`BlockScorer.listen`), as LocalJudge.listenAnswer: the chat is rendered twice with
        // different stand-ins for the transcript; what the two share before and after is the head and the tail.
        let listen = blockForm
        var listenHead: [Int] = [], listenTail: [Int] = []
        if listen {
            func render(_ stand: String) async throws -> [Int] {
                let u = JudgePrompt.userHeader(show: show, title: title, notes: "") + "\nTranscript:\n" + stand + "\n\n"
                    + JudgePrompt.listenQuestion
                let prepared = try await context.processor.prepare(input: UserInput(
                    chat: [.system(JudgePrompt.listenRules), .user(u)], additionalContext: ["enable_thinking": false]))
                return prepared.text.tokens.reshaped([-1]).asArray(Int.self)
                    + context.tokenizer.encode(text: JudgePrompt.listenOpening, addSpecialTokens: false)
            }
            let a = try await render("APPLE ORCHARD"), b = try await render("ZEBRA CROSSING")
            var p = 0
            while p < Swift.min(a.count, b.count), a[p] == b[p] { p += 1 }
            var q = 0
            while q < Swift.min(a.count, b.count) - p, a[a.count - 1 - q] == b[b.count - 1 - q] { q += 1 }
            listenHead = Array(a[..<p]); listenTail = Array(a[(a.count - q)...])
        }
        // Pass 84: LAB_EACH=1 — each block asked about on its own (`BlockScorer.ask`), as LocalJudge.askAnswer.
        let each = env["LAB_EACH"] == "1"
        var askHead: [Int] = [], askTail: [Int] = []
        if each {
            func render(_ stand: String) async throws -> [Int] {
                let prepared = try await context.processor.prepare(input: UserInput(
                    chat: [.user(JudgePrompt.askQuestion(stand))], additionalContext: ["enable_thinking": false]))
                var ids = prepared.text.tokens.reshaped([-1]).asArray(Int.self)
                let end = context.tokenizer.decode(tokenIds: Array(ids.suffix(6)))
                if end.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("<think>") {
                    ids += context.tokenizer.encode(text: "\n</think>\n\n", addSpecialTokens: false)
                }
                return ids
            }
            let a = try await render("APPLE ORCHARD"), b = try await render("ZEBRA CROSSING")
            var p = 0
            while p < Swift.min(a.count, b.count), a[p] == b[p] { p += 1 }
            var q = 0
            while q < Swift.min(a.count, b.count) - p, a[a.count - 1 - q] == b[b.count - 1 - q] { q += 1 }
            askHead = Array(a[..<p]); askTail = Array(a[(a.count - q)...])
        }
        var dump: [[String: Any]] = []
        var scoredWindows: [String: [BlockScorer.Block]] = [:]
        // LAB_REPLAY: a run's dumped odds (LAB_BLOCKS) read back instead of the model's, to score more margins.
        if let path = env["LAB_REPLAY"], let data = FileManager.default.contents(atPath: path),
           let windows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for w in windows {
                guard let first = w["first"] as? Int, let last = w["last"] as? Int,
                      let odds = w["logProbs"] as? [[Double]] else { continue }
                scoredWindows["\(first)-\(last + 1)"] = odds.map {
                    BlockScorer.Block(logProbs: $0.map { $0 <= -99 ? -.infinity : Float($0) })
                }
            }
        }
        func read(_ prompt: [Int], _ w: Range<Int>) throws -> (text: String, outOfRoom: Bool, written: Int) {
            if scored {
                let blocks = JudgePrompt.blocks(lines: lines, window: w)
                let key = "\(w.lowerBound)-\(w.upperBound)"
                let odds: [BlockScorer.Block]
                if let known = scoredWindows[key] {
                    odds = known
                } else if each {
                    odds = try BlockScorer.ask(
                        head: askHead,
                        blocks: JudgePrompt.askPieces(lines: lines, window: w).map { context.tokenizer.encode(text: $0, addSpecialTokens: false) },
                        tail: askTail, model: context.model, tokenizer: context.tokenizer, step: step)
                    scoredWindows[key] = odds
                    dump.append(["first": w.lowerBound, "last": w.upperBound - 1,
                                  "blocks": blocks.map { [$0.lowerBound, $0.upperBound - 1] },
                                  "logProbs": odds.map { $0.logProbs.map { $0.isFinite ? Double($0) : -99 } }])
                } else {
                    odds = try BlockScorer.listen(
                        head: listenHead,
                        blocks: blocks.map { context.tokenizer.encode(text: JudgePrompt.listenBlock(lines: lines, block: $0), addSpecialTokens: false) },
                        tail: listenTail, model: context.model, tokenizer: context.tokenizer, step: step)
                    scoredWindows[key] = odds
                    dump.append(["first": w.lowerBound, "last": w.upperBound - 1,
                                  "blocks": blocks.map { [$0.lowerBound, $0.upperBound - 1] },
                                  "logProbs": odds.map { $0.logProbs.map { $0.isFinite ? Double($0) : -99 } }])
                }
                return (BlockScorer.answer(odds, margin: margin), false, blocks.count * 7)
            }
            let schema = schemaFor(w)
            var input = LMInput(tokens: MLXArray(prompt.map { Int32($0) }))
            var loop = context
            if let prefix, let suffix = prefix.suffix(of: prompt) {
                input = LMInput(tokens: MLXArray(suffix.map { Int32($0) }))
                loop = ModelContext(configuration: context.configuration,
                                    model: PrefixedLanguageModel(base: context.model, prefix: prefix),
                                    processor: context.processor, tokenizer: context.tokenizer)
            }
            let constraint = try GrammarConstraint(tokenizer: grammarTokenizer, jsonSchema: schema,
                                                   fastForward: true, hostTokenizer: context.tokenizer)
            let prefill = PrefillParameters(stepSize: step, chunking: .remainder) { _, _ in }
            var text = ""
            var pieces = 0
            do {
                let written = try GuidedGenerationLoop.run(
                    input: input, context: loop, constraint: constraint, maxTokens: cap,
                    vocabSize: grammarTokenizer.vocabSize, kvBits: 8,
                    completionReserve: reserve, closingBias: closing, whitespaceBias: ws.bias,
                    whitespaceTokenIDs: ws.tokenIDs, prefill: prefill
                ) { delta in text += delta; pieces += 1; return true }
                return (text, false, written)
            } catch GuidedGenerationError.incompleteOutput {
                return (text, true, pieces)
            }
        }

        for each in margins {
        if let each { margin = each }
        var found: [JudgePrompt.RawPart] = []
        // Pass 57: every part's raw answer, for a teacher record (LAB_DETAIL).
        var answers: [[String: Any]] = []
        var written = 0
        let started = Date()
        // Pass 82: the app's own checks on every answer (a part restating
        // the stretch, too long for its label, contradicting another) and
        // its Pass 64 rule — an answer whose every cut restated the stretch
        // is read again in halves.
        let share = env["LAB_SHARE"].flatMap(Double.init) ?? JudgePrompt.universalCutShare
        func kept(_ raw: [JudgePrompt.RawPart], _ w: Range<Int>) -> [JudgePrompt.RawPart] {
            JudgePrompt.shifted(raw, window: w, lines: lines, maxShare: share)
        }
        for (i, w) in parts.enumerated() {
            let r = try read(prompts[i], w)
            written += r.written
            let raw = parsed(r.text, w)
            if !r.outOfRoom, let raw, w.count >= 6,
               JudgePrompt.restatedOnly(raw: raw, kept: kept(raw, w), window: w, lines: lines, maxShare: share) {
                let middle = w.lowerBound + w.count / 2
                for half in [w.lowerBound..<middle, middle..<w.upperBound] {
                    let h = try read(try await tokens(user(half)), half)
                    written += h.written
                    found += kept(parsed(h.text, half) ?? [], half)
                    answers.append(["first": half.lowerBound, "last": half.upperBound - 1, "text": h.text, "half": true])
                }
                print("part \(i + 1)/\(parts.count) restated the stretch; read again in halves")
            } else if r.outOfRoom, w.count >= 6 {
                let middle = w.lowerBound + w.count / 2
                for half in [w.lowerBound..<middle, middle..<w.upperBound] {
                    let h = try read(try await tokens(user(half)), half)
                    written += h.written
                    found += kept(parsed(h.text, half) ?? [], half)
                    answers.append(["first": half.lowerBound, "last": half.upperBound - 1, "text": h.text, "half": true])
                }
            } else {
                found += kept(raw ?? [], w)
            }
            answers.append(["first": w.lowerBound, "last": w.upperBound - 1, "text": r.text, "outOfRoom": r.outOfRoom])
            print("part \(i + 1)/\(parts.count) lines \(w.lowerBound)–\(w.upperBound - 1)\(r.outOfRoom ? " · out of room" : "") · " + r.text.prefix(300))
            MLX.Memory.clearCache()
        }
        var cuts: [[String]] = []
        for p in found {
            guard p.firstLine >= 0, p.lastLine < lines.count, p.firstLine <= p.lastLine else { continue }
            let kind: String?
            switch p.label {
            case .paidAd, .hostReadAd: kind = "ad"
            case .networkPromo: kind = "crossPromo"
            case .selfPromo, .guestPlug: kind = "selfPromo"
            case .intro: kind = "intro"
            case .outro, .credits: kind = "outro"
            default: kind = nil
            }
            guard let kind else { continue }
            cuts.append([String(lines[p.firstLine].start), String(lines[p.lastLine].end), kind, p.label.rawValue, p.sponsor])
        }
        print(String(format: "%d parts · wrote %d tokens · %.0f s · %d cuts", parts.count, written,
                     Date().timeIntervalSince(started), cuts.count))
        if let out = env["LAB_OUT"] {
            let path = margins.count > 1 ? out.replacingOccurrences(of: ".json", with: "@\(each!).json") : out
            try JSONSerialization.data(withJSONObject: cuts).write(to: URL(fileURLWithPath: path))
        }
        if let detail = env["LAB_DETAIL"] {
            let entries: [[String: Any]] = found.compactMap { p in
                guard p.firstLine >= 0, p.lastLine < lines.count, p.firstLine <= p.lastLine else { return nil }
                return ["firstLine": p.firstLine, "lastLine": p.lastLine, "start": lines[p.firstLine].start,
                        "end": lines[p.lastLine].end, "label": p.label.rawValue, "sponsor": p.sponsor,
                        "funny": p.funny, "confidence": p.confidence, "why": p.why]
            }
            let record: [String: Any] = ["variant": variant, "budget": budget, "cap": cap, "parts": parts.count,
                                         "written": written, "seconds": Date().timeIntervalSince(started),
                                         "found": entries, "answers": answers]
            try JSONSerialization.data(withJSONObject: record).write(to: URL(fileURLWithPath: detail))
        }
        }
        if let path = env["LAB_BLOCKS"], scored {
            try JSONSerialization.data(withJSONObject: dump).write(to: URL(fileURLWithPath: path))
        }
    }
}
