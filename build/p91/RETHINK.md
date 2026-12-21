# Pass 91 rethink and self-assessment (16 Dec 2026, 15:00–19:30)

His 16 Dec brief: an honest self-assessment, then a clean-slate look at the whole system (purpose, requirements,
architecture), challenging its assumptions with evidence. Below, **measured** means run today on existing artifacts
(command named); **literature** means a published result, not tested here; **hypothesis** means untested.

## 1. Where the shipped pair's remaining error is (measured)

Instrument: eval v9 (941 episodes, 239 shows, 1,016 h), the shipped T400+S3b pair through the app's Swift decoder
(v83b, b = 0.25, its cross-fitted pick). `build/p91/errors.py`, `errors2.py`, `errors4.py` → `errors*.json`.

| where the cost is | s/h | share of cost 8.03 |
|---|---|---|
| ads heard **inside breaks the pair did cut** (whole 1–3 s sentences at the edges 2.60, partial sentences 0.98) | 3.59 | 45 % |
| ads heard in **breaks never touched** (147 isolated runs, median 6 s, 90th pct 35 s; + near-cut fragments) | 2.38 | 30 % |
| show cut ×2, **almost all next to a real ad or plug** (isolated false breaks: 0.02 s/h) | 2.06 | 26 % |

What the 147 untouched breaks are (all adjudicated AD, read by hand, `errors3.py`; text not committed): about half
are plain sponsor reads with obvious words ("This segment is brought to you by…", "code goons for 10 % off") —
a better Reader should get these; about a third are produced sketch ads with no selling words until the end (three
Louder with Crowder episodes); a few are non-English episodes (Tamil, Hinglish) with garbage transcripts.

The cost is heavy-tailed: the worst 10 % of episodes carry **69 %** of it, the worst 20 episodes 31 %, the worst 10
shows 40 %. Median sentence length is 1.6 s (quartiles 0.96–3.18 s).

What this means:
- The pair almost never invents a break; nearly all error is **where a break starts and ends**, plus short or
  wordless breaks it never sees.
- A bigger text-only Reader can fix the obvious sponsor-read misses and some edge sentences. It can't hear a pause,
  a music sting or a change in production (Pass 92 test, PLAN "Stage B decided": for this pair, audio at edges is worth
  ≤ 0.27 s/h even fit on eval folds — the edge error is mostly content, not boundaries), and a published result says that's what fixes edges: a 2026 ICASSP paper
  (Freisinger et al., arXiv 2602.06647) found sentence-boundary audio features beat a *larger* text-only model at
  spoken-content segmentation, and held up better under ASR noise (literature).
- Because the average is driven by a few episodes, cost differences between candidates have wide intervals
  (±0.6–1.1 s/h on 941 episodes, ±2.4 s/h on 160). This is why Amendment C put separation first.

## 2. Self-assessment (evidence, then the fix)

1. **Gates stricter than his rule (fixed today, before any student result).** G3a asked for the PR-AUC gain's CI lower
   bound > 0, and G3b for a cost CI upper < +0.5 s/h. His Amendment C (9 Dec) asks for ΔPR-AUC and ΔSens@Spec 99.8 > 0
   at the point estimate with CI lower ≥ −0.05, and cost Δ ≤ +0.25 at the point with CI upper ≤ +1.0. A student equal to
   the pair would have failed G3b from noise alone. PLAN.md now uses Amendment C word for word (§ "Amendment 16 Dec").
2. **Qwen4 judged by a test the instrument couldn't pass.** Its rule required a significant cost *gain*
   (CI upper < 0) on 160 episodes, where the CI half-width is ~2.4 s/h. The measured fusion (pair + Qwen4 spans):
   - ads heard −1.66 s/h [−3.66, −0.18], sensitivity +1.25 [+0.13, +2.75]: both significantly better;
   - show cut +0.31 [−0.25, +1.23] and cost −1.04 [−3.40, +1.36]: not significantly different.
   Under Amendment C it fails only the cost CI upper bound (+1.36 against +1.0). "Labels nothing" was the wrong
   summary; the right one is "promising, unresolved". 240 more episodes (~2 h of one 2×T4 session plus ~45 judged
   regions) would narrow the interval about 1.6×. This is the first round-2 item (PLAN.md).
3. **Stale numbers used as a reason.** Before measuring Qwen4, I cited "27B 83.0 vs Reader 91.6", an older app-check
   number from a different instrument. Measurement replaced it; I shouldn't have leaned on it.
4. **"Complete" claimed early.**
   - "Every episode gets labels" was said before stage 1b existed. The real count: 622,782 usable (≥ 40 sentences,
     English, not his shows or eval shows), 508,647 in stages 1 + 1b. The rest is 110,928 already trained, plus 3,584
     over the per-show cap; 154,688 under 10 minutes are excluded.
   - The 79 % flag rate came from the cue-rich first tranche; it was later measured at 73 %.
5. **Avoidable loss.** About 6 h of window builds were lost to `student-env.sh` resetting paths. A one-shard dry run
   would have caught it (memory: student-env-clobbers).
6. **Low-value duplication.**
   - The Mac Neural Engine labeller did 8 shards in a day; one Kaggle session does ~17.
   - It also crashed three times (ANE error 47) while the Bonsai reads held ~10 GB of swap.
   - It now restarts only after those reads finish (`build/p91/after-bonsai-ne.sh`) and is spare capacity, not the
     plan.
7. **Claims still open.**
   - "The Reader beats every on-device model" is measured against Qwen3.5-4B only. Base and Instruct were scored
     today: the Instruct alone costs +16.17 s/h [+8.23, +25.59] more than the pair; checked by the app, it is +1.43
     [−2.01, +4.73]. Bonsai 27B is still reading, so the claim waits on it.
   - The phone runtime of a 400M student on the NE has not been measured on the phone.
8. **Requests.**
   - Qwen4 as a labeller (his 15 Dec ask): measured, not assumed. Alone it's worse than the pair (cost +5.02
     [−1.2, +11.27], sensitivity −3.86), so labelling with it alone would teach the students its mistakes.
   - The fusion gain was under-weighted (item 2).
   - The skill update (account C, TPU, gates) is done today.
   - Usage: 91 % of the week is used, with 4 days to the reset. The Kaggle chain is set to run unattended until then.

## 3. Assumptions challenged

| assumption | evidence | verdict |
|---|---|---|
| More episodes labelled by the same pair is the main lever | S4 (bigger student, more data, the same kind of teacher) failed gate 1 on 15 Dec, ΔPR −0.067; students copy their labels | Round 1 answers this cheaply, already running. Expect gains on clear-cue misses, not on edges. If round 1 ties, the lever is **new information**, not volume. |
| Eval v9 measures the product | Plugs are neutral (S, unscored) though the app cuts all plugs; his own 11 episodes cut 4.0–4.4 s/h of show vs 1.0–1.3 on v9; YouTube-baked ads only (no inserted ads); non-English episodes among the worst | Keep v9 as the gate (his north star). Report alongside: a plug-scored cost, English-only, and share of episodes meeting his ≤ 10 / ≤ 5 goal (robust to the heavy tail). |
| A 1B can't run on the phone's NE | G4: one 1.96 GB package placed 0 of 1,724 ops on the NE. iOS has a ~1 GB per-model NE limit; ANEMLL runs 1B LLMs on iPhone NEs by splitting into chunks (literature) | An engineering task (2–4 chunks, optional 8-bit palettization), not a wall. Worth building only if round 1 shows capacity limits the students. |
| The transcript is the only input the Reader needs | 45 % of cost is edge sentences; ICASSP 2026 shows audio at sentence boundaries beats a larger text model for segment edges; the app already measures silences and fingerprints and diffs ad-free copies | Add acoustic boundary evidence (hypothesis to test, §4 B) |
| Ads are found by reading | Inserted ads are byte-identical frames apart from the ad; the app already diffs against ad-free copies for Simplecast/Megaphone shows | Extending this to any inserted-ad host by comparing two downloads is a cheap exact detector (hypothesis: needs a 10-feed probe of his library) |

## 4. Alternatives (performance, efficiency, scale)

- **A. Disagreement-targeted teachers.**
  - What: run the big teachers only where the pair is unsure (S3b and T400 disagree, or the ad probability is
    mid-range), and fuse their verdicts into the soft targets. Add SponsorBlock segments where they exist, and his
    in-app corrections.
  - Unlocks: labels better than the pair, the only way a student can clearly beat its teacher, at a fraction of
    whole-episode cost.
  - Evidence: Qwen4 fusion is significantly better on ads heard and sensitivity (above).
  - Cost: Qwen4 at 29.5 s per episode is affordable only on disputed spans; vLLM on T4 is a further untested speed-up.
- **B. Acoustic boundary stage.**
  - What: per sentence boundary, pause length, loudness jump, music-or-speech and speaker change, fed to the decoder
    or the Reader's head. Runs on CPU or NE in the background.
  - Targets: the 45 % edge share, plus wordless produced ads.
  - Blocker: training needs audio. SPoRC is transcripts; his library and the eval-v9 YouTube audio are the sources.
- **C. Exact audio detectors widened.**
  - What: two-download diff for every inserted-ad host, and a fingerprint bank of every ad the Reader has cut, matched
    across all his shows (today AdPrints compares with the previous episode).
  - Unlocks: frame-exact edges and wordless ads, with no inference.
- **D. Chunked 1B on the NE.** Only after round 1.

## 5. The highest-leverage change: information, not volume

The students can only learn what their labels contain. The pair already almost never invents a break (0.02 s/h),
and its misses are edges and wordless or short breaks. More episodes labelled by the same pair mostly repeat what
the students would already learn. S4 is the precedent: the same kind of teacher, more data, no separation gain.

The one measured way past the pair is a better label where the pair is unsure. The Qwen4 fusion lowered ads heard
by 1.66 s/h [0.18, 3.66] on 160 episodes, about a fifth of the pair's cost. So round 2's design is fixed now,
before round 1's numbers:

1. Resolve the fusion on 240 more eval-v9 episodes, judged blind, under Amendment C.
2. If it passes, Qwen4 reads only the disputed spans of the stage-1/1b episodes the quota allows, and its spans
   enter the soft targets through `build/p90/q4/fuse.py`'s fixed +log 4 rule.
3. In parallel, a small audio probe on his library: silence/loudness/music features at the pair's edges, against
   his corrected edges. It tests B before anyone builds it.

What would make this wrong: if round 1's students beat the pair clearly (Amendment C §1 with a large margin), then
volume still helps and round 2 is more volume plus the 1B. The rule for that is in PLAN.md.

Not recommended: replacing the decoder or the Reader wholesale (it does not invent breaks; the residual is targeted),
LLM checking of every cut (Qwen3.5-4B checked: +1.43 s/h [−2.01, +4.73] vs the pair, no gain), or moving detection off
the phone (his settled decision).
