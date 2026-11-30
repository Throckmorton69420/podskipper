# STATE — PodSkipper (updated 2026-11-30, Pass 77)

Short tracker that survives compaction. Detail: [HANDOFF](claude/HANDOFF.md) (§1z13 = Pass 77, §1z12 = Pass 76),
[TASKS](TASKS.md), [REQUEST-CATALOG](claude/REQUEST-CATALOG.md) (X77), [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md),
[FINISH-PLAN](claude/FINISH-PLAN.md). Latest user instruction wins; live code at HEAD wins over any doc.

## North star and open objectives (never drop silently)
Release-quality personal-sideload app matching Apple Podcasts iOS 27.2/27.3, finding and skipping ads on device.
1. **Phone pass (his):** PHONE-CHECKLIST on the 726243e IPA, plus Pass 76's four fixes: position after a call / AirPods
   format change, removing the playing episode (Up Next, Playing Next, Home), Exclude from Automatic Ad-Skipping,
   hero-card Follow/Play. Nothing since Pass 58 is phone-verified. Pass 77 changed no app code.
2. **Reader quality (D05):** shipped finalv4 pair. Open gap: clean multi-genre Sens 80.28 vs four 80.75.
3. **Labels lever (running):** mid-episode dual-teacher batch on Kaggle (see Next).
4. **Long-context backbone (Pass 77 Track 2, running):** Ettin-68M (ModernBERT, 8k positions) stage-1 Reader at
   2,048 tokens over the full labelled corpus — detached, result `build/p77/ettin/result.json`.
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
- Lab tests 30 Nov (Pass 77, fresh): kaggle_auto, weak_over_show, max_sessions, edge2, mid_batch, s2_pilot all exit 0;
  new test_merge_mid_gemma 6/6, test_s2_calib 3/3.

## Next / in progress (detached — don't sleep-poll)
- **Kaggle** (live 17:10: A 19.42 GPU-h left, B 30.00): `mid-q36` done 6,648/6,648. `mid-gemma-a` RUNNING on A (follower PID
  13412, log `build/p75/teacher/mid-gemma-a-kaggle.log`); `mid-gemma-b` QUEUED on B since 06:26 (follower PID 13418, no
  re-push). Fallback `build/p77/run-mid-gemma-b-on-a.sh` PID 13441 (log `build/p77/mid-gemma-b-on-a.log`) waits on 13412,
  then answers B's unanswered windows on A if B isn't RUNNING and A has ≥ 11 GPU-h. Pass 76's followers died unexplained
  (no reboot) — check the PIDs are alive when resuming; re-run the launcher scripts to re-attach (they follow, not push).
- Merge is fail-closed: `build/p77/merge_mid_gemma.py merge --labels` (runs automatically at the end of each follower)
  writes `mid-gemma-all.jsonl` only at exactly 2,248 + 4,400 = 6,648 / 0 dups, then `labels` → `build/p75/weak/mid-agree.json`.
- **Ettin Track 2:** `build/p77/run-ettin.sh` PID 26401, log `build/p77/ettin.log` (12 h cap; train ≈ 6.3 h, then val-cal
  scoring). If it passes C1 + C2 → next pass: stage 2 of the chain (phone labels), Swift ModernBERT + BPE port, C3, OOF folds.
  If it fails narrowly → the chain's stage 2 on the Ettin stage 1 before any verdict on the backbone.

## Blocked / waiting on him
- Phone checks (above). Cancelling B's queued run is his call (web UI only; CLI can't cancel). Gemma banned on this Mac.

## Dead ends (with evidence; don't repeat)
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

## Key commands and paths
- Lab Python: `~/Developer/pk-ml/bin/python -I`. Pools: `~/Developer/pk-data/{sb58,sb65,sb66}` (audio on the SSD).
- Unit: `./Scripts/unit-test.sh`; UI: `./Scripts/uitest.sh <tests,…> <tag> "iPhone 16 Pro"`; device: `./Scripts/device-build.sh`.
  Push: `~/Developer/pk-tools/gitauth.sh push origin "${SHA}:refs/heads/main"` — code alone first, docs `[skip ci]` after.
- Long jobs: `~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py <log> <cmd…>`.
- Leakcheck: `reader_distill.py leakcheck build/phone-1029/results.json` with the run's exact env.
- Stage-2 cache: SSD `PodSkipper/p76-s2/`; calibration `build/p77/s2_calib.py calib|retrain`; Ettin `build/p77/ettin_{smoke,train,score}.py`.
- Tagger backbones: `BACKBONE`/`MAXLEN` env; `tagger.py` passes token types only when the encoder has them (P77, ModernBERT).
- Ship rule v6: `build/p71/rule_v6.py`. Clinical: `build/p72/clinical.py`.
