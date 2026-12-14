# Pass 88 (14 Dec 2026) — compute unblocked, on-device headroom, whole-corpus stage 1, separation vs cutoff

## 1. Kaggle A and B
- Both `throck/p87-t400` (A) and `ionisger/p86-s4` (B) had sat QUEUED 8 h. The watchers' "kernels.get denied"
  lines at 09:26–09:58 EST were the CLI's OAuth tokens expiring (both `credentials.json` rewritten 09:56 / 09:58),
  not the queue — both read QUEUED again right after. `kaggle quota`: A 24.0 h / B 25.0 h GPU left (reset 19 Dec 00:00
  UTC), so not quota. `NvidiaTeslaP100` is retired (CLI: the server runs T4 instead), so it's no way around a T4 queue.
- 12:41 deleted both, re-pushed fresh. **A: RUNNING at 12:46** (watcher `build/p87/logs/watch-t400.log`, PID in
  `.pid`). **B: still QUEUED** — B-specific again (as 27 Nov).
- So S4 can move: B-only inputs `p85-s3b-data` + `p86-s4-data` mirrored to A (`kaggle/upload-s4-to-a.sh`, no quota).
  `kaggle/after-t400.sh` (detached, `logs/after-t400.log`): when T400 leaves A, if B's S4 is still QUEUED → S4 on A
  (`kaggle/s4-chain.sh throck …`: sessions with checkpoint datasets, then cand-eval + his 11; a macOS notification
  asks him to cancel B's copy if both start), else A labels the next stage-1 shards (`kaggle/lab6.sh throck … a1`).
- TPU v5e-8: 20 h/week per account, never used. Smoke `throck/p88-tpu1` (`kaggle/tpu1/tpu1.py`): encoder on XLA at
  one fixed [16, 2048] shape, pooling on the host; e150 + S3b at default and highest matmul precision on 60 already
  T4-labelled episodes → parity + s/ep. Watcher `logs/watch-tpu1.log` → SSD `p88/tpu1out`.

## 2. Separation vs cutoff (`build/p87/discrim.py` → `build/p87/discrim-v9.{md,json}`)
Eval v9: 941 held-out episodes, 239 shows, 1.17 M scored sentences, ad share 5.11 % of scored seconds; show-cluster
bootstrap ×500; reference = shipped S3b.
- **Threshold-free, S3b separates best on every measure**: ROC-AUC 99.942, PR-AUC 99.428, standardised pAUC
  (FPR ≤ 1 %) 98.97, Sens 98.35 at Spec 99.5 (LR+ 197, LR− 0.017). e150 ties within noise (ΔPR −0.06 [−0.16, +0.01]);
  S2 / S3 / S3c / soup23 / student are below S3b with CIs excluding 0 on PR-AUC (Δ −0.14 … −0.22).
- **Separation predicts cost**: cross-fitted eval-v9 cost (s/h) follows the same order — S3b 8.83, e150 9.24,
  S2 9.67, soup23 9.89, S3 9.95, S3c 10.44, student 10.47. The cutoff can only move a reader along its own curve.
- **Cutoff for S3b**: cost is flat from b −0.50 to +0.25 (8.76–8.90), rising to 9.49 at b 1.0 and 11.61 at −2.0.
  Shipped b 0.00 sits on the plateau. Moving b trades heard seconds for show-cut seconds one-for-one along the curve
  (b −1 → +1: heard 4.76 → 7.51, show cut 2.33 → 0.99).
- **Hard v6 is a cutoff artefact, not separation**: S3b 93 at b −0.5…+0.5 and 98 at b 1.0, where eval-v9 cost is
  +0.71 s/h worse. A single episode can't choose b (as Amendment C). e150's Hard is 63–82 across all b with better
  separation than S2 (80–92): the one episode doesn't track separation either.
- Fixed: `build/p85/diag.py`'s per-b rows were sign-flipped (scored s > −b, so its "b 1.0" row was b −1.0); its
  ROC/PR were unaffected. The new script uses b as the app does (added to log p(show); higher b ⇒ fewer cuts) and
  checks it in `test_stage1.py`.
- **Lever**: the remaining gap is separation, so data (S4 → stage 1) and a stronger teacher (T400), not b.

## 3. Whole-SPoRC stage 1 (`build/p88/stage1/`)
- **What's actually on the drive** (the brief's "1.12 M episodes, 12 GB" was the catalog): metadata for 1,124,058
  episodes; `turns/text` 106 of 127 parts (176 M of 185 M turns, ~189 k of 197 k podcasts); `episodes/` (full
  transcripts, 15 GB) and `acoustics/` (14.5 GB) **not downloaded** — README only. A text + acoustics hybrid needs
  that 14.5 GB download first (research-use licence; his call).
- Passes 66–86 used 110,928 SPoRC episodes, all picked for a sponsor/credits cue. Only 124 k of the 701,630
  scanned episodes carry a hand-off/code/URL cue at all, so the cue pool is nearly spent.
- `plan.py` → `sporc66/selection-5.json`: every remaining usable episode — English, 10 min – 4 h, ≥ 80 sentences,
  turns on the drive, never used, not his shows, not an eval-v8/v9 or P76 val show — **408,889 episodes,
  274,592 audio hours, 135,417 shows**, in 25 tranches (16 × 24,000, then a tail), ≤ 4 per show per tranche,
  ≤ 40 per show overall, genres round-robin, each tranche ≥ ⅓ no-cue (show-content negatives — earlier students
  never saw cue-free episodes; the show-cut half of the cost needs them). Tranche 1: 9,919 cue + 14,081 no-cue,
  11,867 shows.
- `build-all.sh` (detached, `logs/build-all.log`): builds + leak-audits all 75 shards (`audit.py` = Pass 86's
  hold-outs + eval guid/title/show/6-gram-shingle audit) → SSD `p88/t6/t6-episodes-<g>.json` (training input) and
  `p88/kdata/new6-episodes-<g>.json` (labeller input). ~2 min per shard.
- Labellers share one ledger (`stage1/ledger/claim-<g>`, `mac-<g>`, `done-<g>`):
  - **Mac** `label-loop.sh` → **`label_cm.py`** (running since 14:19, log `logs/label-mac.log`): lab5's tagger code
    with only the encoder on Core ML fp16 — e150 on the GPU and S3b on the Neural Engine as two processes at once,
    **1.44 s/ep for both teachers** (~60 k episodes/day, no quota). Same 30 shard-0 episodes vs the MPS labeller
    (`label_mac.py`, lab5's exact code, fp32; 2.68 s/ep there): max |Δp| 0.0046, 4 / 11,266 e150 decision flips, 0
    for S3b (`test_stage1.py labeller`). MPS itself vs the T4 labels: max |Δp| 0.009 (e150), 0.0014 (S3b); MPS fp16
    autocast moved labels by median |Δp| 0.03 → off. `LABELLER=mps` falls back to MPS.
  - **Kaggle** `kaggle/lab6.sh <owner> <home> <slot>`: claims the next 4 unlabelled shards, uploads them with the
    teachers, pushes `p88-lab6-<slot>` (2×T4, ~24 k episodes / ~5.5 h), watches it into SSD `p88/labout/<slot>`.
- Whole plan at current rates: the Mac alone ≈ 7 days (75 shards × ~2.4 h); each Kaggle lab6 job adds 4 shards in
  ~5.5 h of one account's T4 quota. Mac + both accounts ≈ 4–5 days; the TPU smoke decides whether TPU quota adds more.
- Checks: `build/p88/test_stage1.py` (plan invariants, audited-shard leak/overlap, discrim metrics and b direction).
  It caught two planner bugs on the first run (one show could get 40 per stratum — 80 — and the per-tranche show cap
  reset between strata — 12); fixed and replanned before anything was labelled.

## 4. On-device headroom (`build/p88/ane/`)
Full tables in `ane/RESULTS.md` (`bench.py` → `bench-{68m,big,band}.json`, `tokdiag.py` → `tokdiag.jsonl`,
`report.py` + `conclusions.md`). Mac M1 Pro, one 2,048-token window, fp16:

| encoder | Neural Engine s/window (band attn) | CPU-s/window on NE | GPU s/window | peak MB (NE) | per audio hour on NE |
|---|---|---|---|---|---|
| 68M (S3b) | 0.256 (0.168) | 0.002 | 0.113 (0.086) | 602 | 3.0 s (2.0 s) |
| 150M | 0.481 | 0.003 | 0.235 | 756 | 5.6 s |
| 400M | 0.928 (0.626) | 0.003 | 0.542 (0.464) | 1,235 | 10.8 s (7.3 s) |

- On the Neural Engine CPU time is ~0 at every size, so `ReaderPacing`'s CPU budget (today: 65.5 s/h paced off screen
  for the Swift 68M) stops binding. Memory fits the 6.33 GB entitlement. **Size is affordable; separation is the
  gate.** e150 does not beat S3b on eval v9.
- int8/int4 weights: no speed-up, and agreement breaks → fp16 only. Band-aware sliding attention is exact and cuts
  about a third of the time.
- Base 150M/400M fp16 on the CPU/NE: 6–22 of 2,048 tokens (punctuation, "the") < 0.99 cos, but sentence means agree
  ≥ 0.998; trained S3b has none.
- NE compile on first load: 39–326 s → compile once per model version in the foreground (or ship `.mlmodelc`).
- Phone confirmation (a Core ML Reader build timed on the 16 Pro) is still open.
