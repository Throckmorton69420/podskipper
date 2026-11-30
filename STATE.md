# STATE — PodSkipper (updated 2026-11-30, Pass 76)

Short tracker that survives compaction. Detail: [HANDOFF](claude/HANDOFF.md) (§1z12 = Pass 76, §1z11 = Pass 75),
[TASKS](TASKS.md), [REQUEST-CATALOG](claude/REQUEST-CATALOG.md) (X76), [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md),
[FINISH-PLAN](claude/FINISH-PLAN.md). Latest user instruction wins; live code at HEAD wins over any doc.

## North star and open objectives (never drop silently)
Release-quality personal-sideload app matching Apple Podcasts iOS 27.2/27.3, finding and skipping ads on device.
1. **Phone pass (his):** PHONE-CHECKLIST on the 726243e IPA, plus Pass 76's four fixes: position after a call / AirPods
   format change, removing the playing episode (Up Next, Playing Next, Home), Exclude from Automatic Ad-Skipping,
   hero-card Follow/Play. Nothing since Pass 58 is phone-verified.
2. **Reader quality (D05):** shipped finalv4 pair. Open gap: clean multi-genre Sens ≈ 80.3 vs four 80.75. Misses are
   mostly within partly cut reads (context, 43 % / 32 %) and whole reads never seen (labels, 11 % / 22 %).
3. **Labels lever (running):** mid-episode dual-teacher batch on Kaggle since 30 Nov 06:24 (see Next).
4. **Context lever (Pass 76 pilot, falsified as pre-registered):** stage 2 over frozen finalv4 lifts clean Sens
   80.28 → 84.91 (GRU) / 83.86 (TCN) but ≈ 1.8× show cut. Next: same layer at finalv4's show-cut rate, pre-registered.
5. **27.3 parity:** hero cards built and interactive; live category pages and the video switch need a 27.3 device.
6. **App Store:** separate future decision (SponsorBlock data is CC BY-NC-SA).

## Verified (command → result)
- Pass 76 code **726243e** (pushed alone, 63e6351..726243e; "Build unsigned IPA" run 46439914367 **success**):
  `./Scripts/unit-test.sh` → **726 / 0 failures / 3 skipped**; `./Scripts/uitest.sh <17 tests> p76gate "iPhone 16 Pro"`
  → **17 / 17** (sim `A445E4D5-AF9E-486E-A1D8-5D069BBCEA49`, iOS 27.2); `./Scripts/device-build.sh` → BUILD SUCCEEDED,
  same 7 warnings as Pass 71, none in touched files. Regression check: Pass76AudioTests fail with the fix removed.
- Shipped Reader finalv4: folds Sens 89.64 / Spec 99.85 / PPV 97.91 / LR+ 609; clean multi-genre 80.28 / 99.83 / 95.42 / 461.
- Python finalv4 pair ↔ Swift cuts: 113/113 clean, 200/200 p67 (Pass 76 Gate 0).
- Kaggle 30 Nov: A and B 30.00 GPU-h each before launch; refreshAt 2026-12-05 = next reset.
- Lab tests 30 Nov: test_kaggle_auto 2/2, test_weak_over_show 1/1, test_max_sessions 1/1, test_edge2 5/5,
  test_mid_batch 6/6, test_s2_pilot 4/4.

## Next / in progress
- Kaggle (detached, don't sleep-poll): `mid-q36` PID 77621 (A, RUNNING), `mid-gemma-b` PID 77615 (B, still QUEUED 376 min at 12:42 — Kaggle capacity; not re-pushed),
  `mid-gemma-a` PID 77629 (A, waits for 77621). Logs `build/p75/teacher/mid-*-kaggle.log`. When both teachers are done:
  `sporc_teacher_batch.py labels build/p75/teacher/mid build/p75/teacher/mid-gemma-all.jsonl
  build/p75/teacher/mid-q36/batch-output.jsonl build/p75/weak/mid-agree.json --show-veto 0.85 --no-veto-patterns mid`,
  then the v7pu recipe + `WEAK_OVER_SHOW=1` → rule v6 + `build/p72/clinical.py`.
- Stage 2 equal-show-cut test: PROMO_W 1, operating point fixed on the pool's val shows to finalv4's show-cut rate, same
  C1/C2 bars; features already on the SSD (`p76-s2/`), TCN trains in ~5 min. Pre-register in `build/p76/` first.

## Blocked / waiting on him
- Phone checks (above). Gemma inference is banned on this Mac (froze/rebooted it); Gemma runs only on Kaggle.

## Dead ends (with evidence; don't repeat)
- Edge/decoder stages on a near-clone base: multi-genre 80.0 ± 0.3 every time (P72–P74). Near-clone ensembles share
  ~97 % of missed seconds (P72). Learned decoder C1 trades Spec for Sens (P72). 4× FP penalty: wrong direction (P72).
- Averaging the Reader's window views (V1/V2, P75): more conservative, Sens down on both benchmarks.
- Stage 2 trained with PROMO_W 2 + PU at its natural threshold (P76): Sens +3.6–4.6 pt but show cut ≈ 1.8×.
- Route 2 audio side features: AUC 0.56 in sample (P74), 0.58 out of sample (P75).
- SPoRC + SponsorBlock title joins: 38 episodes (P65). A local 4B teacher: 64.5 vs Reader 91.8 (P65).
- Simulator can't run 27.3 binaries (arm64e). coreai-build crashes for the Neural Engine; compile for the GPU.
- Kaggle: Quick Save in the web UI hides runs from the CLI; a stuck QUEUED usually means capacity — wait.
- UI tests: `swipeRight` on a list row is the back gesture (popped Up Next, P76); a 44-pt *frame* on hero buttons
  changes layout — grow touch areas with `contentShape` insets instead (P76).

## Key commands and paths
- Lab Python: `~/Developer/pk-ml/bin/python -I`. Pools: `~/Developer/pk-data/{sb58,sb65,sb66}` (audio on the SSD).
- Unit: `./Scripts/unit-test.sh`; UI: `./Scripts/uitest.sh <tests,…> <tag> "iPhone 16 Pro"` (resolves the 27.2 UDID);
  device: `./Scripts/device-build.sh`. Push: `~/Developer/pk-tools/gitauth.sh push origin "${SHA}:refs/heads/main"`
  — code alone first, docs `[skip ci]` after.
- Long jobs: `~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py <log> <cmd…>`.
- Leakcheck: `build/p75/batch_leakcheck.py <dir with episodes.json + batch-input.jsonl>`.
- Stage-2 pilot: `build/p76/s2_pilot.py pool|run` (features on the SSD `PodSkipper/p76-s2/`).
- Ship rule v6: `build/p71/rule_v6.py`. Clinical: `build/p72/clinical.py`. Pre-76 library copy: `build/p76/migration/`.
