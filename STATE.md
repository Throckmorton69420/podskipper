# STATE — PodSkipper (updated 2026-12-01, Pass 79)

Short tracker that survives compaction. Detail: [HANDOFF](claude/HANDOFF.md) (§1z14 = Pass 78, §1z13 = Pass 77),
[TASKS](TASKS.md), [REQUEST-CATALOG](claude/REQUEST-CATALOG.md) (X79), [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md),
[FINISH-PLAN](claude/FINISH-PLAN.md). Latest user instruction wins; live code at HEAD wins over any doc.

## North star and open objectives (never drop silently)
Release-quality personal-sideload app matching Apple Podcasts iOS 27.2/27.3, finding and skipping ads on device.
1. **Phone pass (his):** PHONE-CHECKLIST on the 726243e IPA, plus Pass 76's four fixes: position after a call / AirPods
   format change, removing the playing episode (Up Next, Playing Next, Home), Exclude from Automatic Ad-Skipping,
   hero-card Follow/Play. Nothing since Pass 58 is phone-verified. Pass 77 changed no app code.
2. **Reader quality (D05):** shipped finalv4 pair. Open gap: clean multi-genre Sens 80.28 vs four 80.75. Pass 79: Ettin
   stage 1 and E1 (Ettin ⊕ finalv4) both raise Sens a lot but miss C1 on show seconds (see Verified). No candidate locked.
3. **Labels lever:** mid-episode Gemma — A's 2,248 merged (`build/p79/weak/mid-agree-avail.json`, 1,016 episodes);
   B-on-A (2,432 windows) RUNNING on Kaggle A; a waiter re-merges when its follower (PID 44304) exits. Account B ignored.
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

## Next / in progress (detached — don't sleep-poll)
- **Kaggle A** `mid-gemma-b-on-a` RUNNING (pushed 30 Nov 22:20, -t 39,600 s); follower PID 44304, log
  `build/p77/mid-gemma-b-on-a.log`. Check: `unset KAGGLE_CONFIG_DIR; ~/Developer/pk-ml/bin/kaggle kernels status
  throck/podskipper-run-mid-gemma-b-on-a-b`. When it lands: `~/Developer/pk-ml/bin/python -I build/p79/merge_mid_avail.py`
  → `build/p79/weak/mid-agree-avail.json` (A + B-on-A, no fixed gate) — already armed: detached waiter PID 82515,
  log `build/p79/wait-merge.log` (`MERGE_EXIT=` line when done). Quota A 8.33 GPU-h at 04:19 (resets 5 Dec); run cap ≈ 09:25.
- Reader next (needs a decision, not run): the miss is edge spill, not keyword FAs. Options: (a) stage 2 over Ettin
  features with the P77 2B recipe (Ettin pooled vectors for the 3,133-episode pool ≈ 2 h MPS) + mid-agree labels;
  (b) Ettin stage 1 retrain with mid-agree + more spill-aware weighting (≈ 6.3 h MPS); (c) ship-path work for E1
  (Swift ModernBERT + BPE port → C3, OOF folds, rule v6, the 11-episode held-out check — his go-ahead).

## Blocked / waiting on him
- Phone checks (above). Cancelling B's queued run is his call (web UI only; CLI can't cancel). Gemma banned on this Mac.

## Dead ends (with evidence; don't repeat)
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
