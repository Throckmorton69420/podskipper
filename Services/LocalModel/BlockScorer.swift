import Foundation
import MLX
import MLXLMCommon

/// Pass 82: the block answer (`JudgePrompt.Profile.blocks`) decided from the model's own odds, on MLX.
///
/// The small models can't write a usable list of line ranges (they restate the stretch or answer empty), and asked
/// for one word per numbered block they did no better: their odds told ads from the show no better than chance
/// (Mac lab, 25 of his labelled episodes, AUC 0.50–0.53 for LFM2.5 350M, MiniCPM5 1B and Granite 4.0-H 1B, whether
/// each block's word followed the last answer or was asked on its own). So the stretch is heard as a listener hears
/// it (`listen`): one block at a time, and after each block the model is asked what it just heard, with nothing to
/// number or find again. Its log-probabilities for the five words are read there, and a block is something to skip
/// only when the likeliest skip word beats "show" by `margin` (nats; chosen per family in the lab,
/// `ModelPromptPlan.blockMargin`). Nothing the model answers is fed back, so one lab run can be scored at any margin.
enum BlockScorer {
    struct Block: Sendable, Equatable {
        /// Log-probability of each of `JudgePrompt.blockWords` (its first token), in that order.
        var logProbs: [Float]
        /// The likeliest skip word's log-probability minus "show"'s.
        var margin: Float { (logProbs.dropFirst().max() ?? -.infinity) - logProbs[0] }
        /// The likeliest skip word (index into `blockWords`, 1…4).
        var skipWord: Int { (1..<logProbs.count).max { logProbs[$0] < logProbs[$1] } ?? 1 }
        /// The likeliest word of all, the one written back.
        var likeliest: Int { logProbs.indices.max { logProbs[$0] < logProbs[$1] } ?? 0 }
    }

    /// The answer text for these blocks at `margin`: `{"b0": "show", …}` (read back by `JudgePrompt.blockAnswer`).
    static func answer(_ blocks: [Block], margin: Float) -> String {
        "{" + blocks.enumerated().map { n, block in
            "\"b\(n)\": \"" + JudgePrompt.blockWords[block.margin > margin ? block.skipWord : 0] + "\""
        }.joined(separator: ", ") + "}"
    }

    /// Each word's first token. Words whose first tokens collide count as one (the first of them names it).
    static func firstTokens(_ tokenizer: any MLXLMCommon.Tokenizer) -> [Int] {
        JudgePrompt.blockWords.map { tokenizer.encode(text: $0, addSpecialTokens: false).first ?? 0 }
    }

    /// Pass 82: the listener's reading (`JudgePrompt.listenRules`). `head` is the prompt up to where the transcript
    /// goes, `blocks` each block's own tokens, `tail` the question and the answer's opening. The transcript is read once,
    /// a block at a time; after each block the question is asked on a copy of what has been read, and dropped.
    static func listen(head: [Int], blocks: [[Int]], tail: [Int], model: any LanguageModel,
                       tokenizer: any MLXLMCommon.Tokenizer, step: Int = 256,
                       progress: (Int) -> Void = { _ in }) throws -> [Block] {
        let cache = try model.newCache(parameters: nil)
        func feed(_ tokens: [Int], _ cache: [KVCache]) -> MLXArray? {
            var last: MLXArray?
            var start = 0
            while start < tokens.count {
                let end = Swift.min(tokens.count, start + step)
                let chunk = MLXArray(tokens[start..<end].map { Int32($0) })
                last = model(LMInput.Text(tokens: chunk)[text: .newAxis], cache: cache, state: nil).logits[0, -1]
                eval(cache.flatMap(\.state))
                start = end
            }
            return last
        }
        _ = feed(head, cache)
        let firsts = firstTokens(tokenizer)
        var out: [Block] = []
        for (n, block) in blocks.enumerated() {
            try Task.checkCancellation()
            _ = feed(block, cache)
            guard let logits = feed(tail, cache.map { $0.copy() }) else { break }
            out.append(odds(logits, firsts: firsts))
            progress(n + 1)
        }
        return out
    }

    /// Pass 84: the block reading where each block is asked about on its own (`JudgePrompt.askQuestion`): the prompt
    /// before the excerpt (`head`) is read once; each block's words and the question after them (`tail`) are read on a
    /// copy of it, and dropped, so no block hears another. Read that way the small models told ads from the show far
    /// better than as a listener (Mac lab, his labelled episodes: Llama 3.2 3B AUC 0.89 against 0.65).
    static func ask(head: [Int], blocks: [[Int]], tail: [Int], model: any LanguageModel,
                    tokenizer: any MLXLMCommon.Tokenizer, step: Int = 256,
                    progress: (Int) -> Void = { _ in }) throws -> [Block] {
        let cache = try model.newCache(parameters: nil)
        func feed(_ tokens: [Int], _ cache: [KVCache]) -> MLXArray? {
            var last: MLXArray?
            var start = 0
            while start < tokens.count {
                let end = Swift.min(tokens.count, start + step)
                let chunk = MLXArray(tokens[start..<end].map { Int32($0) })
                last = model(LMInput.Text(tokens: chunk)[text: .newAxis], cache: cache, state: nil).logits[0, -1]
                eval(cache.flatMap(\.state))
                start = end
            }
            return last
        }
        _ = feed(head, cache)
        let words = yesNoTokens(tokenizer)
        var out: [Block] = []
        for (n, block) in blocks.enumerated() {
            try Task.checkCancellation()
            guard let logits = feed(block + tail, cache.map { $0.copy() }) else { break }
            out.append(yesNo(logits, yes: words.yes, no: words.no))
            progress(n + 1)
        }
        return out
    }

    /// The first tokens "yes" and "no" can start with, in the usual spellings; a token both could start with counts for neither.
    static func yesNoTokens(_ tokenizer: any MLXLMCommon.Tokenizer) -> (yes: [Int], no: [Int]) {
        func firsts(_ words: [String]) -> Set<Int> {
            Set(words.compactMap { tokenizer.encode(text: $0, addSpecialTokens: false).first })
        }
        let yes = firsts(["yes", "Yes", " yes", " Yes", "YES"]), no = firsts(["no", "No", " no", " No", "NO"])
        return (yes.subtracting(no).sorted(), no.subtracting(yes).sorted())
    }

    /// A yes/no answer as a block's odds: "show" holds the odds of no, "ad" those of yes, the other words none, so the
    /// block's `margin` is how much likelier yes is than no (nats).
    static func yesNo(_ logits: MLXArray, yes: [Int], no: [Int]) -> Block {
        let scores = logits.asType(.float32)
        let logProbs = scores - scores.logSumExp(axis: -1, keepDims: true)
        func total(_ ids: [Int]) -> Float {
            ids.isEmpty ? -.infinity : logProbs.take(MLXArray(ids.map { Int32($0) }), axis: 0).logSumExp().item(Float.self)
        }
        return Block(logProbs: [total(no), total(yes), -.infinity, -.infinity, -.infinity])
    }

    /// The five words' log-probabilities at `logits` (the model's next token).
    static func odds(_ logits: MLXArray, firsts: [Int]) -> Block {
        let scores = logits.asType(.float32)
        let logProbs = scores - scores.logSumExp(axis: -1, keepDims: true)
        let picked = logProbs.take(MLXArray(firsts.map { Int32($0) }), axis: 0).asArray(Float.self)
        // Colliding first tokens: only the first word keeps the odds.
        var seen = Set<Int>()
        return Block(logProbs: picked.enumerated().map { i, p -> Float in seen.insert(firsts[i]).inserted ? p : -.infinity })
    }
}
