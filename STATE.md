# STATE — PodSkipper (updated 2027-01-02)

What a new session needs first. Everything else: [HANDOFF](claude/HANDOFF.md) (newest section first), [REQUEST-CATALOG](claude/REQUEST-CATALOG.md),
[FINISH-PLAN](claude/FINISH-PLAN.md), the Reader's plan and rules in [PLAN](build/p91/PLAN.md). Passes 76 to 97 as they stood here:
[archive](claude/archive/2026-12-29-state/STATE.md). Latest user instruction wins; live code, logs and CLI output win over any document.

## Now: Pass 98 (29 Dec) — [PASS98-PROMPT](claude/PASS98-PROMPT.md) is the brief
- **Finish line:** the Reader's round 2 judged and closed, and the next diagnostics export confirming the full history (about 3,450 to 3,550 played, back to 30 Jun 2017).
- **Done:** code `10264b5` pushed (HANDOFF §1z36). 980 unit tests, 0 failures; the whole test record run on both simulators; device and Mac builds. IPA ✓ run 52489094393, release `latest`, 29 Dec 04:47 EST.
- **Second and third batch pushed:** `9ef6710` (IPA ✓ 52516063023) and `568e64c`: ads added on download cut exactly on 12 of 14 library shows, pacing over three minutes, slow saves in the log (HANDOFF §1z36). IPA ✓ 52522762645.
- **Fifth batch pushed:** `4a08fc0`: exact breaks already known are never lost by a new comparison (1,001 tests, device and Mac builds). IPA ✓ 52578108711.
- **Sixth batch pushed:** `6fade6f`: playing without a signal, sleep no longer a freeze (1,014 unit tests ran, 0 failures (10 skipped), device and Mac builds). IPA ✓ 52655377075, release `latest`.
- **Seventh batch pushed:** `7aa4f95`: automatic work waits on a warm phone and stops on a hot one (why: `build/p100/HEAT.md`), the log says how busy PodSkipper and the phone were, history falls are logged and put back, the restore is one tap from Statistics (1,024 unit tests, 0 failures, 10 skipped). IPA ✓ 52919476419, release `latest`.
- **Fourth batch pushed:** `69fa9fd` (IPA ✓ 52531908326, built from the empty commit `1b447b8`; GitHub had no runner for the first): older downloads get exact breaks, transcript words out of the library row, time away no longer a freeze. Phone stacks: `build/p98/symbolicate.py` with the IPA's own binary, never a rebuild.
- **40-show probe, done 29 Dec 08:51:** the shipped pair misses 6.0% [3.1, 10.5] of 171 min of exactly known added ads (corrected 2 Jan; 8.3% came from a lab error, PLAN 2 Jan 00:41): still go, after stu5 is judged; on worded seconds 4.6%, the number stu6 has to beat. Design fixed in `build/p91/PLAN.md` (29 Dec 09:00). Shows to learn from: 494 in `build/p98/added-pool.json`; 23 of 24 tried give exact breaks.
- **Running:** `build/p95/r3drive.py` (labels, windows, stu5, scoring) and `build/p95/mac_label.py` on the Mac's GPU. PIDs in `<log>.pid`. GPU hours came back 1 Jan 19:00 EST. all 70 label batches done 1 Jan 23:12; stu5 trains since 23:26 (`pandscar/p95-stu5-s1`, from stu4's weights, 400k windows, about 50 GPU h over several sessions: about 4 Jan). `build/p95/after5.sh` (log `after5.log`) then runs the judge, the podcast-set predictions and, for each G3a passer, the cut grid and blind batch: keep simulators and other heavy work off the Mac until then. The gold parts are already on all three Kaggle accounts (29 Dec 10:36). Wait with `build/p98/wait_event.sh` (background; ends at the first event).
- **Added-ads training set (reasons in PLAN, 1 and 2 Jan 2027):** round 1 collected 2 Jan 00:28: 400 of 494 shows usable, 351 h, 1,184 added min. Running: `added_tx.py` (transcripts, about 7 h from 1 Jan 23:25), then by itself round 2, a second episode per show (`added_get2.py` → `added-set2.json`, `added_tx.py 2`), and `added_pair.py` (the pair's predictions on the Mac's GPU; only after 10 min without input, by choice: it has until about 4 Jan). Logs `build/p98/added_*.log`, files in SSD `p98/added/`, `p98/added-pair/`.
  When all say "== … done": `zsh build/p95/added_items.sh` (joins, counts, windows; rehearsed 2 Jan). Once stu5 is judged: `build/p95/a6drive.py <stu4|stu5>` trains stu6 on them (command in its header; about 5 GPU h).
- **Eighth batch pushed 2 Jan:** `9be5be4`: an ad break ends at 20 s without words (X98-19; 1,026 unit tests, 0 failures, device and Mac builds). IPA ✓ 53258772862, release `latest`, 2 Jan 01:42 EST.
- **The Mac labels only while nobody uses it (31 Dec 12:27, the user: "pretty slow and sluggish"):** `mac_label.py` starts after 10 min without input, writes what it has and quits on any input, and goes on later (`mac_lab9.py`; 70 episodes read again, every label identical; 7.1 → 4.6 GB while running, 0 while the Mac is in use). "waits until the Mac is free" in its log is normal. **12:28: overruled by the user** (BetterDisplay was the bigger load, graphics 85 → 6 % once closed; "resume the labeling ... that takes priority"): while `build/p91/label-always` exists it runs all the time.
- **Check:** `tail -3 build/p95/r3drive.log build/p95/mac_label.log; ~/Developer/pk-ml/bin/python build/p97/left.py`. After a restart of the Mac: `zsh build/p98/after-restart.sh` (starts only what isn't running or finished; used after the real restart of 2 Jan 03:20: all 7 came back), then the watcher `build/p98/wait_event.sh`. `touch build/p91/hold-mac` pauses the Mac's part during tests.
- **Next:** on "== round 2, second step complete" judge stu5 by the rule in `build/p91/PLAN.md` (28 Dec 17:50). stu4's trio failed G3b (Δ +0.34 [−0.48, +1.67]) and doesn't ship.
  Steps, in order: (1) `~/Developer/pk-ml/bin/python build/p95/judge.py stu5` (G3a, and stu1's trio beside it; 18 min on this Mac, run it detached; rehearsed on stu4 29 Dec, same G3a verdicts as recorded); (2) for each that passes: `build/p91/g3.sh grid`, `pool`, then judge the new batches blind under `build/p84/adj/RUBRIC.md`, then `g3.sh cost`; (3) podcast set as for stu4 (`build/p91/logs/rss2-stu4.log`, `rss2-collect.sh`); (4) apply the rule, record in PLAN.
- **Dead ends:** older copies of the listening sessions (none on the phone, the Mac or in iCloud Drive); TPU through the API.

## Reader: where it stands
- **Shipped:** Ettin-68M S3b (operating point 0.00, detector v72); optional larger readers T400 (pair with S3b, b +0.25) and stu1 (Pass 95).
- **Round 1 closed 26 Dec:** stu1 + t400 + s3b ties the pair (PR-AUC +0.007 [−0.013, +0.027]). Qwen4 closed as a labeller. stu4's trio failed G3b.
- **Round 2, second step:** labels, windows, stu5 and scoring run by themselves. No verdict before the log says so.

## North star and open objectives (never drop silently)
A release-quality personal-sideload app that matches Apple Podcasts 27.3 and finds and skips ads on device.
1. **Testing is Claude's:** [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md) is the test record, run here; what needs the real phone is read from the diagnostics exports.
2. **The Reader** (his 15 Dec direction, `build/p90/READER-PLAN.md`): learns from every usable episode, the most accurate our resources allow, in the background, minutes per episode. Every route decision is Claude's.
3. **27.3 parity** on iPhone, iPad and Mac. **App Store:** a separate future decision (SponsorBlock data is CC BY-NC-SA).

## Waiting on the user
- Nothing blocks. Export 1798694089 (31 Dec 00:14 EST, read) has 1,452 played from 8 Nov 2024 and "last restored: Never": the restore file still has to be opened in the app, once, by the user (steps in PASS98-PROMPT §2).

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
- Kaggle: Quick Save in the web UI hides runs from the CLI. A stuck QUEUED: check `kaggle quota`; delete + fresh push (A ran in 5 min, 14 Dec); B stalls alone (27 Nov, 14 Dec) → mirror inputs to A.
- UI tests: `swipeRight` on a list row is the back gesture (P76); grow hero touch areas with `contentShape` insets (P76).
- Don't score a new reader at the detector's finalv4-tuned threshold: calibrate b_show on held-out val shows (P77).
- Long-window MPS training (P78): fp16 autocast gives no speed on M1 (memory only); grad-ckpt costs +60 %; the corpus as
  Python lists costs ~5 GB of heap — use the packed cache. Batch 2 at 2,048 swaps; 1 × 2 accumulated doesn't.

## Key commands and paths
- Unit: `zsh build/p93/unit.sh <tag> ALL` (or class names); screens: `build/p93/ui.sh <tag> <tests,…>`; all with both builds: `build/p98/verify.sh`. `touch build/p91/hold-mac` first, remove it after.
- Builds: `./Scripts/device-build.sh`, `./Scripts/mac-build.sh`. Lab Python: `~/Developer/pk-ml/bin/python -I`.
- Push: `~/Developer/pk-tools/gitauth.sh push ORIGIN "${SHA}:refs/heads/main"`: code alone first, documents with `[skip ci]` after its run has started.
- Long jobs: `python3 -I Tools/ReaderData/detach.py <log> <cmd…>`. Diagnostics: `build/p98/symbolicate.py <export> [kind]`.
