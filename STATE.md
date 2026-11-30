# STATE — PodSkipper (updated 2026-11-29, Pass 75)

Short tracker that survives compaction. The detail lives in [HANDOFF](claude/HANDOFF.md) (§1z10 = Pass 74),
[FINISH-PLAN](claude/FINISH-PLAN.md), [TASKS](TASKS.md) (per-pass checklists), [REQUEST-CATALOG](claude/REQUEST-CATALOG.md)
and [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md). Latest user instruction wins over everything here.

## North star and open objectives (never drop silently)
Release-quality personal-sideload app (decided 25 Nov), matching Apple Podcasts iOS 27.2, finding and skipping ads on device.
1. **Phone pass (his):** PHONE-CHECKLIST items 1–25 on the current IPA, then one Diagnostics export (all ~120
   built-but-unseen features close there). Nothing since Pass 58 is phone-verified. His 26 Nov export was still
   detector 66 (finalv4 has not re-read anything on the phone yet).
2. **Reader quality (D05):** shipped finalv4 pair, detector 67. No candidate since has cleared rule v6 + the clinical bar.
   The open gap is clean multi-genre sensitivity (≈ 80.0 vs four's 80.75). 57 % of its misses are mid-episode sponsor reads.
3. **Route 2 (audio side features):** Pass 74 parked it on in-sample misses. Pass 75 re-tests it out of sample (below).
4. **Labels lever (needs his OK):** a Kaggle teacher batch aimed at mid-episode sponsor reads in the pools. No batch built yet.
5. **27.3 parity:** hero cards built (f199fb6). Live category pages and the video switch need screens from a 27.3 device.
6. **App Store:** a separate future decision (licensing: SponsorBlock data is CC BY-NC-SA).

## Verified (command → result)
- Unit suite 718 / 0 / 3, UI 14 / 14, device build OK: Pass 72 (`build/p72`), on code 8972543. No Swift change since.
- IPA builds: GitHub "Build unsigned IPA" **success** for 8972543, 73ccace, fc7905c, e1b1af3, 9b54597 (checked 29 Nov,
  unauthenticated api.github.com). cfa102a (Tools/ only) built no IPA; the app is unchanged from 8972543.
- Shipped Reader finalv4 (Pass 71): folds 84.9, clean multi-genre 66.6, 11 test 90.0 (heard 14.5, cut 5.7 s/h),
  Basic 93 / Hard 96, parity 5.7e-6. Clinical (folds, s): Sens 89.64, Spec 99.85, PPV 97.91, LR+ 609, LR− 0.104.
- Candidates measured since and **not** shipped: finalv6, ens4_v4v6 (P71); finalv7pu (P73, passes v6, fails clinical);
  finalv8 (P73); edge re-scorer (P73); edge v2, ens2, ens2+edge τ 0.9 (P74). Tables: HANDOFF §1z7–§1z10.

## In progress (Pass 75, 29 Nov)
- Route 2 out-of-sample go/no-go, pre-registered in `build/p75/r2-oos-prereg.md`: held-out multi-genre channels'
  pool episodes, excluding both benchmarks. Scripts `build/p75/heldout_census.py`, `build/p75/r2_oos_probe.py`.
  Status: census first ran with a key bug (pool `show` is "YouTube @<channel id>", benchmarks use the bare id), now
  fixed, not yet re-run. Quick count: 452 sb66 picks with audio sit in clean-113's 53 channels, 339 of them outside
  the benchmark (whether all have transcripts in sb66/episodes.json is unchecked). Next: run the census, then
  `~/Developer/pk-ml/bin/python -I build/p75/r2_oos_probe.py` (detached; ~10–20 min CPU), and apply the pre-registered verdict.

## Blocked / waiting on him
- Phone checks (above). Kaggle GPU runs and any upload of his data need his explicit go-ahead each time.
- Gemma inference is banned on this Mac (froze/rebooted it); Gemma runs only on Kaggle.

## Dead ends (with evidence; don't repeat)
- Edge/decoder stages on a near-clone base: multi-genre 80.0 ± 0.3 for every candidate (P72–P74).
- Near-clone ensembles: share ~97 % of missed seconds (P72: 2,444 of 2,516).
- Bigger backbone (ettin 68m/150m): no evidence capacity is the limit; 3–10× background CPU (P74 §2).
- SPoRC + SponsorBlock title joins: 38 episodes (P65). A local 4B teacher: 64.5 vs Reader 91.8 (P65).
- Learned decoder C1: trades Spec for Sens (LR+ 609 → 388, P72). 4× false-positive penalty: wrong direction (P72).
- Simulator can't run 27.3 binaries (arm64e, P72). coreai-build crashes for the Neural Engine; compile for the GPU.
- Kaggle: Quick Save in the web UI hides runs from the CLI. A stuck QUEUED usually means capacity, so wait.

## Key commands and paths
- Lab Python: `~/Developer/pk-ml/bin/python -I`. Pools: `~/Developer/pk-data/{sb58,sb65,sb66}` (audio on the SSD).
- Unit tests: iOS 27.2 sim iPhone 16 Pro `A445E4D5…`. Device build: `./Scripts/device-build.sh`.
- Push: `~/Developer/pk-tools/gitauth.sh push ORIGIN "${SHA}:refs/heads/main"`. Push code alone, then docs `[skip ci]`.
- Long jobs: `python3 -I Tools/ReaderData/detach.py <log> <cmd…>` (terminal-tab jobs die with the tab).
- Ship rule v6: `build/p71/rule_v6.py`. Clinical scorecard: `build/p72/clinical.py`. Pilot bars P1–P9: `build/p74/architecture-decision.md`.
