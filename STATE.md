# STATE — PodSkipper (updated 2026-12-07, Pass 82)

Short tracker that survives compaction. Detail: [HANDOFF](claude/HANDOFF.md) (§1z18 = Pass 82, §1z17 = Pass 81),
[TASKS](TASKS.md), [REQUEST-CATALOG](claude/REQUEST-CATALOG.md) (X80), [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md),
[FINISH-PLAN](claude/FINISH-PLAN.md). Latest user instruction wins; live code at HEAD wins over any doc.

## North star and open objectives (never drop silently)
Release-quality personal-sideload app matching Apple Podcasts iOS 27.2/27.3, finding and skipping ads on device.
1. **Phone pass (his):** PHONE-CHECKLIST on the 726243e IPA, plus Pass 76's four fixes: position after a call / AirPods
   format change, removing the playing episode (Up Next, Playing Next, Home), Exclude from Automatic Ad-Skipping,
   hero-card Follow/Play. Nothing since Pass 58 is phone-verified. Pass 77 changed no app code.
2. **Reader quality (D05):** Pass 81 shipped the distilled Ettin-68M student (one model, CPU) + Reader-led detector
   (version 68): eval v2 90.72 % ad seconds at 4.76 s/h show cut vs finalv4 84.47 / 6.53 (`build/p81/eval-v2.md`).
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
- Pass 76 code **726243e** (IPA run 46439914367 success): unit 726/0/3, UI 17/17, device build OK. Pass 77: no app change.
- Shipped Reader finalv4: folds Sens 89.64 / Spec 99.85 / PPV 97.91 / LR+ 609; clean multi-genre 80.28 / 99.83 / 95.42 / 461.
- Pass 77 Track 1 (`build/p77/s2_calib.py`, val-only b_show to finalv4's val show cut 1,263.4 s) — **FAILED as
  pre-registered**: P76 TCN cal clean 81.18 / 651.6 s, p67 87.79 / 1,553.0 (✗✗); P76 GRU cal 81.36 / 853.1, p67 87.83 /
  1,500.8 (✗✓); **2B TCN (PROMO_W 1 + noisy base) cal 81.45 / 587.1 s (C1 ✗ by 17 s), p67 88.70 / 1,369.9 (✓, beats finalv4
  on both axes)**. Bars: C1 clean Sens > 80.75 & show ≤ 569.9; C2 p67 Sens > 86.68 & show ≤ 1,542.2.
- Pass 77 Track 2 Gate L: 3,133 episodes, 0 on 11 checks; smoke: Ettin 68.2 M, 1.35 s/step @2×2048 MPS, 9.2 GiB,
  fp16 |Δp| 2.8e-7, torch.export OK, ≈ 7.4 h/epoch.
- Pass 78 (`build/p78/architecture-decision.md`): Pass 77 stall = 14 GB footprint (8.9 MPS + 5.4 heap) → swap. Probe E
  (packed window cache + exact banded local attention + 1×2 accum, fp32): 1.24–1.31 s/step, 5.2 GiB MPS, 7.0 GB process,
  swap flat, trend 1.04 (A–F in `build/p78/probe-*.json`). Banded attention within fp32 noise of SDPA (test).
- Lab tests 30 Nov (Pass 78, fresh): p73 kaggle_auto/max_sessions/weak_over_show, p74 edge2 5, p75 mid_batch 6, p76
  s2_pilot 4, p77 merge 6/6 + s2_calib 3/3, p78 test_tagger_train 9/9 — all exit 0.

- **Pass 79 app code 3ac75fa** (pushed alone, IPA run 46699217478 success): unit **742/0/3** (16 new Pass 79 tests incl. pre-79 JSON fixture
  `Tests/Fixtures/Pre79Feedback.json` + the pre-76 library copy opening with empty reasons); `./Scripts/device-build.sh`
  BUILD SUCCEEDED; UI `testPass79NotAnAdAsksWhatItWas` passed; `testSkipEditorTypeAndGrade` passed alone (failed only
  run second in one build: scroll flake); lab `build-segments`/`detect` binaries compile. No phone check yet.
- Phone-1029 feedback use: 1 of 366 cuts marked "Not an ad", 29 confirmed, 336 untouched (`build/p79/phone-rejections.json`).
- **Pass 79 Ettin-68M stage 1** (`build/p79/ettin-stage1-result.json`, P77 scorer, b_show −0.198 val-calibrated): clean
  Sens 88.91 / show 609.4 s (C1 ✗ +39.5 s), p67 91.37 / 1,586.9 s (C2 ✗ +44.7 s); PPV 95.57 / 94.18, LR+ 477 / 333.
  Checkpoint `build/p77/ettin/stage1.pt` (260 MB) kept; predict 517 eps in 20 min on MPS (B=16 × 2,048, 5.3 GB).
- **Pass 79 E1 = Ettin ⊕ finalv4 geometric mean, α 0.5** (pre-registered `build/p79/next-wave.md`): clean 84.64 /
  574.7 s (**C1 ✗ by 4.8 s**), p67 90.66 / 1,510.4 s (**C2 ✓**, beats finalv4 on both axes; LR+ 481.5 / 347.5).
- Keyword-FP breakdown (`build/p79/keyword_fp.py`): finalv4's show cut = ~55 % edge spill around real ads, ~38 %
  false-alarm cuts with selling words, ~7 % keyword-only. Ettin adds spill (clean 308→410 s, p67 812→979 s); its
  keyword-only FAs fall on clean (41→0 s) but rise on p67 (82→200 s: podcast, sponsors, free, download, store).
- Lab tests 1 Dec: `build/p79/test_tagger_banded_batch.py` 3/3 (CPU+MPS), `build/p78/test_tagger_train.py` 9/9.

- **Pass 80 diagnosis** (`build/p80/diag-val.json`, `diag-lead-*.json`): the extra show seconds are cut starts. Lead
  spill clean finalv4 153.8 → Ettin 268.9 → E1 284.4 s; p67 505.5 → 616.1 → 650.0 s; tails flat; false alarms fall. ~Half
  of lead sentences have the engine's own P(promo) < 0.5 (detector edge walks). Val shows none of it (Ettin val lead
  485.7 < finalv4 617.6; val is ~in-sample for finalv4: val Sens 92.25 vs clean 80.28).
- **Pass 80 W1 G1 onset gate** (pre-registered `build/p80/architecture-decision.md` §3, `w1-result.json`): clean 84.56 /
  649.4 s (**C1 ✗ +79.5 s**), p67 90.74 / 1,417.8 s (C2 ✓). Val calibration moved b −0.945 → −1.248 → +70 s false alarms
  on clean; lead −13 s only. Leakcheck 0/11 (`leakcheck-w1.txt`).

## Next / in progress (Pass 82, 6–7 Dec)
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
