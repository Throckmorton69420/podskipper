# STATE — PodSkipper (updated 2026-11-30, Pass 75)

Short tracker that survives compaction. The detail lives in [HANDOFF](claude/HANDOFF.md) (§1z11 = Pass 75, §1z10 = Pass 74),
[FINISH-PLAN](claude/FINISH-PLAN.md), [TASKS](TASKS.md) (per-pass checklists), [REQUEST-CATALOG](claude/REQUEST-CATALOG.md)
and [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md). Latest user instruction wins over everything here.

## North star and open objectives (never drop silently)
Release-quality personal-sideload app (decided 25 Nov), matching Apple Podcasts iOS 27.2, finding and skipping ads on device.
1. **Phone pass (his):** PHONE-CHECKLIST items 1–25 on the current IPA, then one Diagnostics export (all ~120
   built-but-unseen features close there). Nothing since Pass 58 is phone-verified. His 26 Nov export was still
   detector 66 (finalv4 has not re-read anything on the phone yet).
2. **Reader quality (D05):** shipped finalv4 pair, detector 67. No candidate since has cleared rule v6 + the clinical bar.
   The open gap is clean multi-genre sensitivity (≈ 80.0 vs four's 80.75). 57 % of its misses are mid-episode sponsor reads,
   mostly lines of a read the Reader partly caught (p_skip < 0.2 away from the cue); 11–22 % are whole reads it never sees.
3. **Route 2 (audio side features): parked, confirmed out of sample** (Pass 75, audio AUC 0.58 on held-out misses).
4. **Labels lever (needs his OK):** mid-episode dual-teacher batch STAGED in `build/p75/teacher/mid` (6,648 windows,
   leak-clean, ≈ 20 GPU-h per account). Launch after the 5 Dec quota reset, on his go-ahead only.
5. **Context lever (untried):** a trained episode-level context layer (tagger `CTX > 0`); needs a training run.
6. **27.3 parity:** hero cards built (f199fb6). Live category pages and the video switch need screens from a 27.3 device.
7. **App Store:** a separate future decision (licensing: SponsorBlock data is CC BY-NC-SA).

## Verified (command → result)
- Unit suite 718 / 0 / 3, UI 14 / 14, device build OK: Pass 72 (`build/p72`), on code 8972543. No Swift change since.
- IPA builds: GitHub "Build unsigned IPA" **success** for 8972543, 73ccace, fc7905c, e1b1af3, 9b54597 (checked 29 Nov,
  unauthenticated api.github.com). cfa102a (Tools/ only) built no IPA; the app is unchanged from 8972543.
- Shipped Reader finalv4 (Pass 71): folds 84.9, clean multi-genre 66.6, 11 test 90.0 (heard 14.5, cut 5.7 s/h),
  Basic 93 / Hard 96, parity 5.7e-6. Clinical (folds, s): Sens 89.64, Spec 99.85, PPV 97.91, LR+ 609, LR− 0.104.
- Candidates measured since and **not** shipped: finalv6, ens4_v4v6 (P71); finalv7pu (P73, passes v6, fails clinical);
  finalv8 (P73); edge re-scorer (P73); edge v2, ens2, ens2+edge τ 0.9 (P74); all-views V1/V2 (P75). Tables: §1z7–§1z11.
- Pass 75 (30 Nov): route 2 OOS `build/p75/r2oos/probe.json` — 340 eps, 60 channels, 2,294 missed mid A; audio AUC on
  misses P 0.583 / S 0.468 → park confirmed. Diagnostic `build/p75/mg-miss-diag.json`. All-views pilot
  `build/p75/views/result.json`: clean Sens 79.07 / 78.55 (base 79.94), p67 85.45 / 85.23 (85.68) → falsified.
- finalv7pu LabBench (native, 30 Nov): Basic 93 (kinds 3/4), Hard 97 (16/17).
- Tool tests 30 Nov: test_kaggle_auto 2/2, test_weak_over_show 1/1, test_max_sessions 1/1, test_edge2 5/5, test_mid_batch 6/6.

## Next (Pass 76)
- On his go-ahead after the 2026-12-05T00:00Z reset: `build/p75/teacher/run-mid-gemma-account-b.sh` (B: Gemma, first
  4,400 windows), `run-mid-q36-account-a.sh` (A: Qwen, all), then `run-mid-gemma-account-a.sh` (A: Gemma, last 2,248).
  Then `sporc_teacher_batch.py labels … --no-veto-patterns mid` → weak labels → retrain → rule v6 + clinical.
- Or, without Kaggle: a pre-registered pilot of a trained context layer (CTX > 0) on finalv7pu's recipe.

## Blocked / waiting on him
- Phone checks (above). Kaggle GPU runs and any upload of his data need his explicit go-ahead each time.
- Gemma inference is banned on this Mac (froze/rebooted it); Gemma runs only on Kaggle.

## Dead ends (with evidence; don't repeat)
- Edge/decoder stages on a near-clone base: multi-genre 80.0 ± 0.3 for every candidate (P72–P74).
- Near-clone ensembles: share ~97 % of missed seconds (P72: 2,444 of 2,516).
- Bigger backbone (ettin 68m/150m): no evidence capacity is the limit; 3–10× background CPU (P74 §2).
- Route 2 audio side features: AUC 0.56 in sample (P74), 0.58 out of sample (P75) on missed mid sponsors.
- Averaging the Reader's window views (V1/V2, P75): more conservative, Sens down on both benchmarks.
- SPoRC + SponsorBlock title joins: 38 episodes (P65). A local 4B teacher: 64.5 vs Reader 91.8 (P65).
- Learned decoder C1: trades Spec for Sens (LR+ 609 → 388, P72). 4× false-positive penalty: wrong direction (P72).
- Simulator can't run 27.3 binaries (arm64e, P72). coreai-build crashes for the Neural Engine; compile for the GPU.
- Kaggle: Quick Save in the web UI hides runs from the CLI. A stuck QUEUED usually means capacity, so wait.

## Key commands and paths
- Lab Python: `~/Developer/pk-ml/bin/python -I`. Pools: `~/Developer/pk-data/{sb58,sb65,sb66}` (audio on the SSD).
- Unit tests: iOS 27.2 sim iPhone 16 Pro `A445E4D5…`. Device build: `./Scripts/device-build.sh`.
- Push: `~/Developer/pk-tools/gitauth.sh push ORIGIN "${SHA}:refs/heads/main"`. Push code alone, then docs `[skip ci]`.
- Long jobs: `python3 -I Tools/ReaderData/detach.py <log> <cmd…>` (terminal-tab jobs die with the tab).
- Batch leakcheck: `build/p75/batch_leakcheck.py <dir>`. Python Reader views: `build/p75/views_pilot.py` (MPS, parity 6.5e-6).
- Ship rule v6: `build/p71/rule_v6.py`. Clinical scorecard: `build/p72/clinical.py`. Pilot bars P1–P9: `build/p74/architecture-decision.md`.
