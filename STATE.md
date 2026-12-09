# STATE — PodSkipper (updated 2026-12-08, Pass 84)

Short tracker that survives compaction. Detail: [HANDOFF](claude/HANDOFF.md) (§1z20 = Pass 84, §1z19 = Pass 83),
[TASKS](TASKS.md), [REQUEST-CATALOG](claude/REQUEST-CATALOG.md) (X80), [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md),
[FINISH-PLAN](claude/FINISH-PLAN.md). Latest user instruction wins; live code at HEAD wins over any doc.

## North star and open objectives (never drop silently)
Release-quality personal-sideload app matching Apple Podcasts iOS 27.2/27.3, finding and skipping ads on device.
1. **Phone pass (his):** PHONE-CHECKLIST on the 726243e IPA, plus Pass 76's four fixes: position after a call / AirPods
   format change, removing the playing episode (Up Next, Playing Next, Home), Exclude from Automatic Ad-Skipping,
   hero-card Follow/Play. Nothing since Pass 58 is phone-verified. Pass 77 changed no app code.
2. **Reader quality (D05):** Ettin-68M student (CPU) + **detector v70 (Pass 83): breaks decoded from the Reader in one
   Viterbi pass** (τ 10, 5 s floor, b 1.00). Eval v8 (941 eps / 239 shows): cost 18.22 → 16.23 s/h, Sens 92.71 → 93.38.
   Open: phone check; iPhone CPU time/thermal for the 68 M reader (Mac: ~15 s per audio hour, 256 MB peak).
3. **Labels lever:** mid-episode Gemma merged from Account A only (A 2,248 + B-on-A 2,432 = 4,680 of 6,648 windows,
   0 dups) → `build/p79/weak/mid-agree-avail.json`: **2,206 episodes** with agreed labels (merged 1 Dec 08:02). Account B
   ignored; the B share's other 1,968 windows were never answered. Positive-only (no agreed show). Pass 80 trains on
   their interiors (`build/p80/weak/mid-core.json`: run's first 2 / last 1 dropped; 40,109 sentences, 1,857 episodes).
4. **False-positive feedback (Pass 79, Objective 2):** "Not an ad" asks what it was (`NotAdReason`, 8 reasons) and every
   detector reads it (`FalseAlarmGuard` + reason-aware memory/learner/prompts). Code **3ac75fa** pushed; IPA run 46699217478 success (latest release 1 Dec 17:29 UTC); not phone-checked.
5. **27.3 parity:** hero cards built and interactive; live category pages and the video switch need a 27.3 device.
6. **App Store:** separate future decision (SponsorBlock data is CC BY-NC-SA).

## Verified (command → result)
- Pass 76–80 detail (finalv4, P77 stage 2, P78 probe E, P79 E1/keyword FPs, P80 onset gate): HANDOFF §1z12–§1z16.
- **Pass 83 eval v8** (`build/p83/eval-v8.md`, `evalv8.py`, `evalx.py`, `decide_x.py` → `decision-x.json`): 1-SE plateau
  centre of the smoothed cost curve, both sides cross-fitted, 941 held-out eps (313 + mgx 340 + val 288), show-cluster
  bootstrap. Pass 82's e150 "cost win" on 313 was the asymmetric reference: −3.18 (v7) → −0.27 [−2.78, +2.32] (v8).
- **Pass 83 span decoder** pre-registered on the 628 new eps vs S0 (student + v69): cost **−2.51 s/h [−3.84, −1.42]**,
  Sens +0.64 [0.34, 1.15], show cut −0.73 [−1.28, −0.23]; all 941 −1.99 [−2.88, −1.14]; 313 −0.80; mgx −2.97; val −2.05.
  Amendment A (before confirmatory numbers): τ 7 failed Hard v6 (90–92) → τ 10 + 5 s floor. App path Basic 98 / Hard 97.

## Pass 84 (8 Dec) — done / in progress
- **Eval v9** (`build/p84/eval-v9.md`): leakcheck on v8's 941 eps (student/e150 as trained + 16.8k t2): no leak
  (1 title collision, distinct). 925 disagreement regions (5.0 h) adjudicated blind: ~⅓ of "show cut" seconds are
  unmarked real ads, ~⅓ of "missed ad" seconds aren't ads. v9 cross-fitted cost: S0 12.42, **SB (shipped) 10.30**,
  E0 10.96, EB 9.15; E0−S0 −1.47 [−3.48, −0.17] (e150's edge was hidden by noise); EB−SB −1.15 [−3.17, +0.19].
  New candidates need their regions pooled+judged first (`pool_v9.py build <cut files>`, `adj/`, `evalv9.py`).
- **P4 code 7fde895 (pushed; IPA run unchecked): ask each 20 s block on its own** (`BlockStyle.each`,
  `BlockScorer.ask`, `LocalJudge.askAnswer`, mlx-lab `LAB_EACH`). Held-out (32 eps) cost vs current plan: Llama 3B
  124.7 vs 308.4, Qwen3.5 2B 128.5 vs 228.1, Granite 1B 143.5 vs 278.4, Bonsai 1.7B 137.5 vs 448.0, MiniCPM5 2B
  119.5 vs listen 188.7, LFM2.5 350M 220.5 vs 255.1 (≈ nothing cut 216; catalog: not recommended). MiniCPM5 1B
  keeps listen. `build/p84/p4/README.md`. Speed not cleanly measured (1.4–2.5× listen wall time under load).
- `testSkipEditorTypeAndGrade` fixed (drag a header/transcript row, not the slider edge). unit 799/0/3, device ✓.
- **S2 (full-data student) — not shipped** (`build/p84/eval-v9.md` §4): one epoch, 171,530 windows (16,815 sporc66
  eps, soft ⅔ e150 + ⅓ student; s1b's t2 outputs broken → dropped). Parity 6.1e-6, CPU/memory = shipped. v9 S2B 9.50
  vs SB 10.31, Δ −0.81 [−1.63, −0.07] at b −0.75; v8 tie +0.17 [−0.44, +0.87]; Hard 91 at b 1.0, 81 at −0.75 (misses
  the resumed Hushwell read at every b). Weights: SSD `p84/export-s2`, `p84/s2out/throck`. Lab bench with
  `LAB_OPPOINT`: `build/p84/lab/lab-bench-op`. IPA run 48172267207 (7fde895) success.
- **Next Reader pass:** v9 puts every reader's best point below 1.0, Hard v6 (1 episode) disagrees — build a larger
  Hard-style set (interrupted reads, traps) before tuning; try single-teacher (e150) targets, not averaged ones.

## Pass 82 (6–7 Dec, condensed; HANDOFF §1z18)
- **Milestone 1 pushed: code aa97257** (detector v69 + P2 models-folder/compiled-only import + P3 one Delete, CPU in
  Models & Caches). unit 769/0/3, device build ✓. Not phone-checked. IPA run 47779452244 success.
- Detector v69 = v82 tags at `tailFloor` 0.3 (`sureCore` 15 s, `plugTrimReads`, `joinKeepsReads`), same student b +1.25.
  decide82 vs 0dcae74 (`build/p82/decision82.json`): iso +0.70 Sens [0.29, 1.22] PASS v7; cost Δ −2.37 s/h
  [−4.45, −0.72]. Tail 0.5 equal in the lab (−2.40) but trimmed E45's tour plug / E21's spot tail on his phone
  transcripts (`build/p82/phone_cmp.py 12 21 34 41 45`; tags ship / v82 / v82t3).
- **Ettin-150M (Kaggle A p82-ettin150, 1.5 ep, 8.8 h) does NOT ship: v7 ✓✗✗** (`build/p82/decide-e150.txt`,
  `decision82-e150.json`; candidate `e150` in evalv2.py). On v69 iso: Sens 92.50 vs 90.72 (+1.78 [0.76, 2.93]), cost
  −3.18 [−5.88, −0.50], clean and p67 both better; b +1.25 alike (−3.10). Fails rules 2/3 at the cross-fitted cost
  point (fold picks b 1.0–2.5: Δcost −2.01 [−4.50, +0.54]; clean upper +3.61). Rules 4–5 (Basic/Hard, phone CPU ~2×) not
  run. Use it as a teacher. `p82-teacher2` (student/s1b soft labels, all remaining sporc66) RUNNING on A since 22:24.
- **Milestone 2: code 17a3e07** + 48f1891 (build stamp by characters; AX Compare test). IPA run 47907107129 ✓ (Actions outage
  cancelled 47846376886). unit 788/0/3, device build ✓, UI 7/7 Compare set (`build/p82/ui-m2c.log`). Not phone-checked.
- P4 = the listener's block reading (`Profile.blocks`, MLX only): hear ≈20 s blocks one at a time, ask "what was the
  last piece" on a KV-cache copy, read 5-word odds, cut when best skip word − "show" > margin (`BlockScorer.listen`,
  `LocalJudge.listenAnswer`). Line-range answers (lean/guided) and numbered blocks (AUC 0.50–0.53) are dead for small
  models. Ships for **MiniCPM5 1B @−0.5** (held-out 32 eps: heard 181 vs 212 s/h, show 17.2 vs 16.7) and **MiniCPM5 2B
  @−1.0** (fixed before held-out; 147 vs 217, show 20.7 vs 0 — its plan found no ads). Not shipped: LFM2.5 350M (dev
  gain gone on held-out), Granite 1B, Bonsai 1.7B, Qwen3.5 2B, Llama 3.2 3B (cost-best margin ≈ cut nothing). Lab:
  `build/p82/models{,-listen,-heldout}`, `sweep.sh`, `pick_margin.py` (PICK + COST PICK), `run-heldout.sh`.
- Every catalog model maps to a non-fallback plan (`Pass82PromptPlanTests`). P5 Compare: `ModelBadge` strip, Alone +
  Checked tiles, compact latest lines (`Pass82CompareTests`, `Pass82LatestLineTests`).
- UI: `testModelDownloadControls` made robust (toggle could stop under the bottom bar; open state persists).
  `testAccessibleCompareFoldsStayPut` fixed (48f1891): the pages outgrew its 12-swipe budgets at AX sizes; folds pass.

## Blocked / waiting on him
- Phone checks (above). Cancelling B's queued run is his call (web UI only; CLI can't cancel). Gemma banned on this Mac.

## Dead ends (with evidence; don't repeat)
- Decoder evidence weighted by raw sentence length (P83 τ 7): bridges short banter between reads → Hard 90–92. Keep a 5 s floor.
- Eval v2 rule v7 / discrete cost argmin on 313 eps: underpowered and outlier-driven (P83). Use eval v8.
- Probability-space onset gate on E1 (P80 G1): C1 ✗ +79.5 s — val calibration converts its val savings into a lower b.
- Ettin stage 1 alone at the val-calibrated point (P79): +8.6 / +4.7 Sens but +7 % show cut → C1/C2 ✗. E1 α 0.5
  (P79): C1 ✗ by 4.8 s. Don't re-run either with a new α / target picked after seeing the benchmarks.
- Stage 2 over frozen finalv4 (P76 ×2 at natural threshold, P77 ×3 calibrated): closed — best (2B) misses C1 by 17 s.
- Edge/decoder stages on a near-clone base: multi-genre 80.0 ± 0.3 every time (P72–P74). Near-clone ensembles share
  ~97 % of missed seconds (P72). Learned decoder C1 trades Spec for Sens (P72). 4× FP penalty: wrong direction (P72).
- Averaging the Reader's window views (V1/V2, P75): more conservative, Sens down on both benchmarks.
- Route 2 audio side features: AUC 0.56 in sample (P74), 0.58 out of sample (P75).
- SPoRC + SponsorBlock title joins: 38 episodes (P65). A local 4B teacher: 64.5 vs Reader 91.8 (P65).
- Simulator can't run 27.3 binaries (arm64e). coreai-build crashes for the Neural Engine; compile for the GPU.
- Kaggle: Quick Save in the web UI hides runs from the CLI; a stuck QUEUED usually means capacity — wait.
- UI tests: `swipeRight` on a list row is the back gesture (P76); grow hero touch areas with `contentShape` insets (P76).
- Don't score a new reader at the detector's finalv4-tuned threshold: calibrate b_show on held-out val shows (P77).
- Long-window MPS training (P78): fp16 autocast gives no speed on M1 (memory only); grad-ckpt costs +60 %; the corpus as
  Python lists costs ~5 GB of heap — use the packed cache. Batch 2 at 2,048 swaps; 1 × 2 accumulated doesn't.

## Key commands and paths
- Lab Python: `~/Developer/pk-ml/bin/python -I`. Pools: `~/Developer/pk-data/{sb58,sb65,sb66}` (audio on the SSD).
- Unit: `./Scripts/unit-test.sh`; UI: `./Scripts/uitest.sh <tests,…> <tag> "iPhone 16 Pro"`; device: `./Scripts/device-build.sh`.
  Push: `~/Developer/pk-tools/gitauth.sh push origin "${SHA}:refs/heads/main"` — code alone first, docs `[skip ci]` after.
- Long jobs: `~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py <log> <cmd…>`.
- Leakcheck: `reader_distill.py leakcheck build/phone-1029/results.json` with the run's exact env.
- Stage-2 cache: SSD `PodSkipper/p76-s2/`; calibration `build/p77/s2_calib.py calib|retrain`; Ettin `build/p77/ettin_{smoke,train,score}.py`.
- Tagger backbones: `BACKBONE`/`MAXLEN` env; token types only when the encoder has them (P77). P78 knobs: `ITEMS_CACHE`,
  `ATTN=banded`, `CKPT`/`CKPT_EVERY`, `ACCUM`, `AMP`, `GRAD_CKPT`, `TPAD`/`ROWPAD`/`BUCKET`, `PROBE` (`build/p78/run-probe.sh`).
- Ship rule v6: `build/p71/rule_v6.py`. Clinical: `build/p72/clinical.py`.
- Pass 80: `LEAD_W`/`LEAD_REACH` tagger knobs; `build/p80/{diag_val,diag_lead,onset_gate,mid_core,w2_score}.py`;
  W2 env `build/p80/w2-env.sh`; SSD `PodSkipper/p80/` (window cache, SPoRC mid episodes, s1b checkpoint/weights/logits).
