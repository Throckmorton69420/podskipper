# STATE — PodSkipper (updated 2026-12-29; next: Pass 97, [PASS97-PROMPT](claude/PASS97-PROMPT.md); before that Pass 96, [PASS96-PROMPT](claude/PASS96-PROMPT.md); before that the Reader round, [READER-ROUND-PROMPT](claude/READER-ROUND-PROMPT.md), Pass 94, 93)

Short tracker that survives compaction. Detail: [HANDOFF](claude/HANDOFF.md) (§1z21 = Pass 85, §1z20 = Pass 84),
[TASKS](TASKS.md), [REQUEST-CATALOG](claude/REQUEST-CATALOG.md) (X85), [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md),
[FINISH-PLAN](claude/FINISH-PLAN.md). Latest user instruction wins; live code at HEAD wins over any doc.

## Pass 97 (29 Dec, top priority) — the history Pass 96 did not bring back
- **Finish line:** the iPhone's Listening History shows the full past again, and can't be lost again. Code `a4abed7`, IPA: built on the Mac, `iCloud Drive/PodSkipper/PodSkipper Pass 97.ipa` (build 401, same file list as GitHub's); GitHub's run 52468555607 was still waiting for a machine at 02:10 EST. **Waiting on the phone:** install, then Restore From a File (steps in PASS97-PROMPT).
- **Why Pass 96 fell short:** History reads listening sessions, which were never synced or backed up; sync held about 1,500 marks; the repair skipped marks with no date.
- **Verified:** 973 unit tests ran, 0 failures (9 skipped); the restore file against the live feeds: 3,546 marked, 3,537 dated, 1,180 days (30 Jun 2017 to 17 Nov 2026); the pages toured on both 27.3 simulators; device and Mac builds.
- **Exposed until updated:** the iPad (old build, library still in the shared file). EMSSuitController still uses that file.

## Pass 96, Part 0 (28 Dec; Pass 97 continues it) — the lost listening history
- **Finish line:** the user's phone shows the played episodes again. Code `6d5cb1f` (IPA ✓ run 52391069871), also in every later build; **waiting on the phone.** Brief §0 has cause, fix, limits and what to look for in new diagnostics.
- **Cause:** the library was `default.store` in the App Group folder every app signed with the same certificate shares; EMSSuitController opened it and SwiftData dropped PodSkipper's tables. Now in PodSkipper's own folder.
- **Verified:** 944 unit tests, 0 failures; the move replayed in the iPad simulator with a real App Group (1,449 played marks kept); Mac build. No UI tests run.

## Pass 96, Parts A and B (28 Dec) — done here, waiting on the phone; round 2's second step runs by itself
- **Part A:** code `f5fc1da` pushed, IPA ✓ (run 52423359871, release `latest`, 28 Dec 20:44). 961 unit tests, UI tours on both 27.3 simulators, device and Mac builds pass. HANDOFF §1z34; phone: PHONE-CHECKLIST items 0 and 4b.
- **Part B:** round 2's rule said go, at the point only. stu4's trio fails G3b (Δ +0.34 [−0.48, +1.67]) and doesn't ship. `build/p95/r3drive.py` (PID 57040, state `build/p95/r3-state.json`) labels the rest, builds windows and trains stu5; GPU hours refresh 1 Jan 19:00 EST.
  Its rule is in `build/p91/PLAN.md`. The Mac has to stay on power; the supervisor doesn't restart it, so after a reboot run the detach line in its header. `touch build/p91/hold-mac` keeps it off the Mac during tests; remove it afterwards.
- **Next:** new diagnostics from the phone (Part 0). When `r3drive.log` says "== round 2, second step complete": judge stu5 by the rule.
- **Check:** `tail -3 build/p95/r3drive.log`

## Reader round (from 25 Dec 23:35 EST) — round 1 closed; round 2's decision is in Pass 96
- **Finish line:** (1) stu1/2/3 trained, compared with t400+s3b, their disputed regions judged blind, G3 decided; (2) the Qwen4
  thinking-on test judged, rule (a/b/c) applied; (3) round 2 chosen by the written plan and running unattended. A student that passes G3
  also needs NE packages, Swift runner, tests, IPA and one phone check. Rules and every result: `build/p91/PLAN.md`.
- **Round 1 decided 26 Dec 06:01:** all stu2 and all-student blends fail G3a. stu1+t400+s3b passes with the highest PR-AUC, a tie with the pair (+0.007 [−0.013, +0.027]; Δcost −0.04). Shipped as an optional second reader (Pass 95).
- **Pass 95 pushed (`d5412ba`), 26 Dec 09:25:** the optional second larger reader. stu1 on the Neural Engine matches over 941 episodes (PR-AUC 99.470 both ways). `ReaderT400B.aar` is in iCloud Drive/PodSkipper. IPA built (run 51960210441, release `latest`, 26 Dec 09:53).
  His 11 episodes: trio heard 13.9 / cut 1.8 vs pair 11.9 / 0.9 s/h (unresolved, reported only): advised to leave the second reader out.
- **Qwen4 thinking on:** judged 26 Dec, rule (c), closed as a labeller.
- **Found 26 Dec: SPoRC lines are broken at speaker-label flips**, in the training text and the podcast test set (not in the app or eval v9). Repaired
  (`build/p95/rejoin.py`), the pair's podcast cost falls 108.6 → 34.9 (144 episodes); 48 % of the ad seconds taught to round 1 vanish.
- **Finish line met 26 Dec 09:55** (round 1 decided and shipped as optional, Qwen4 closed, round 2 running unattended). When `build/p95/r2drive.log` says "== round 2 chain complete": stu4's podcast predictions (`build/p91/rss2stu/run.py`), then the
  round 2 rule in `build/p91/PLAN.md`. PIDs 26 Dec: supervisor 63986, r2drive 74295. The Mac has to stay on power for the local steps.
- **26 Dec 17:28:** all 31 label shards done, 173,547 repaired windows; stu4's first session (`pandscar/p95-stu4-s1`, up to 10.8 h) is training. About 36 GPU hours in all, so a second and third session follow by themselves.
- **Round 2 running:** stu4 = stu1 on repaired text and fresh labels. `build/p95/r2drive.py` does labels → windows → training on C/A → diag by itself.
- **Jobs** (PIDs in `<log>.pid`): `build/p90/logs/supervisor.log` (restarts the driver and round 2), `build/p91/logs/driver.log`, `build/p95/r2drive.log`.
- **Check:** `tail -2 build/p95/r2drive.log build/p91/logs/driver.log build/p90/logs/supervisor.log`

## North star and open objectives (never drop silently)
Release-quality personal-sideload app matching Apple Podcasts iOS 27.2/27.3, finding and skipping ads on device.
1. **Phone pass (his):** PHONE-CHECKLIST on the 6250756 IPA (Pass 93), plus Pass 76's four fixes: position after a call / AirPods
   format change, removing the playing episode (Up Next, Playing Next, Home), Exclude from Automatic Ad-Skipping,
   hero-card Follow/Play. Nothing since Pass 58 is phone-verified. Pass 77 changed no app code.
2. **Reader program — Pass 90 (his 15 Dec direction; `build/p90/READER-PLAN.md`):** a Reader that learns from every
   usable episode (~695k transcribed SPoRC), aims at the most accurate Reader achievable with the resources we have (Mac, three Kaggle accounts, the SSD corpus), trained on as many episodes as possible, aiming at flawless (17 Dec: his hypothetical about terabyte devices meant 'unbeatable because near-perfect', not literally benchmarking frontier models; every route decision is mine), runs in the background on the NE/CPU
   within ~2 min per audio hour. Route decisions are mine. First: P1 NE-faithful 400M + app runner (Mac) ∥ P3 TPU proof
   + DAPT probe (Kaggle) → R1 = T400+S3b pair ships after G1. Kaggle CLI: A and B both answer again (a
   refusal at 10:35 was transient; re-checked later the same morning). Supervisor PID 3642 still running (Kaggle watch; restarts nothing).
   **Reader quality (D05), shipped:** Ettin-68M **S3b** (Pass 86, code e09d588) at operating point **0.00**, detector v72 (span
   decoder τ 10, 5 s floor). v9 vs S2: PR-AUC 99.28 → 99.43 [Δ +0.04, +0.26], cost 9.67 → 8.83 s/h [Δ −3.7, +1.0].
   Open: phone check (IPA run 48485324318 ✓); iPhone CPU/thermal (Mac 4.8 s per audio hour, 264 MB); S4 (below).
3. **Labels lever:** mid-episode Gemma merged from Account A only (A 2,248 + B-on-A 2,432 = 4,680 of 6,648 windows,
   0 dups) → `build/p79/weak/mid-agree-avail.json`: **2,206 episodes** with agreed labels (merged 1 Dec 08:02). Account B
   ignored; the B share's other 1,968 windows were never answered. Positive-only (no agreed show). Pass 80 trains on
   their interiors (`build/p80/weak/mid-core.json`: run's first 2 / last 1 dropped; 40,109 sentences, 1,857 episodes).
4. **False-positive feedback (Pass 79, Objective 2):** "Not an ad" asks what it was (`NotAdReason`, 8 reasons) and every
   detector reads it (`FalseAlarmGuard` + reason-aware memory/learner/prompts). Code **3ac75fa** pushed; IPA run 46699217478 success (latest release 1 Dec 17:29 UTC); not phone-checked.
5. **27.3 parity:** hero cards built and interactive; live category pages and the video switch need a 27.3 device.
6. **App Store:** separate future decision (SponsorBlock data is CC BY-NC-SA).

## Pass 94 (22 Dec) — Ad Skipping in three pages ([PASS94-PROMPT](claude/PASS94-PROMPT.md); HANDOFF §1z32, catalog X94)
- **Finish line:** option A pushed with its IPA built; the show header's "more" link settled with numbers; the whole UI set run on both
  devices with every failure fixed or explained; notes updated; his newest Diagnostics export read if one arrives.
- **Done, code `3eee3c5` + `8fd1ad2`, both IPAs built:** option A; C6 (15.07 / 12.84 / 15.07, was 3.96 on green); all 113 UI tests' latest result a pass on both simulators but for 12 on-request
  lab measurements and one iPhone-only test; unit 918, 0 failures; device and Mac builds. **Open:** his devices (PHONE-CHECKLIST) and his next Diagnostics export.
- **23 Dec, merged on his word (`2ff0f7e`):** backups leave the larger reader out and a restore keeps the installed one (X94-08). Unit 926 tests, 0 failures, 6 skipped; device and Mac builds; restore, backup and audit UI tests pass on both simulators. IPA: run 51263064651 (built). Not tried with the real 757 MB file or on a phone.
- **Reader jobs restarted on his word, 22 Dec 21:44** (stopped since the Mac's restart at 03:44): details under Pass 93.
- **Evidence:** `build/p94/PLAN.md` (log), `build/p94/{unit,a1,a2,a3}.out`, pictures `build/shots-p94-*`. No Diagnostics export newer than 1797278041 has arrived.

## Pass 93 (from 21 Dec) — whole-app pass while Kaggle waits ([PASS93-PROMPT](claude/PASS93-PROMPT.md); HANDOFF §1z31, catalog X93)
- **Finish line:** every finding A1–E2 fixed with before/after numbers or written down with why not; unit + UI green on both
  27.3 simulators; device and Mac builds; IPA + one phone checklist. Findings `build/p93/AUDIT.md`, route `build/p93/PLAN.md`.
- **Batches 1 and 2 pushed:** e5d34f3, 6a8402a (IPA: the run for 6a8402a holds both; `curl …/actions/runs?per_page=2`).
- **Batch 3 pushed: 765561f** (one Up Next on both devices, search off the main thread, less memory held, fewer hangs, idle 4.0 → 0.4 wake-ups/s,
  text sizes and contrast, links that start the app, removed shows let go). 907 unit tests, UI on both, no crash report left by any run.
- **Batch 4 pushed: 30c2cb5** (the Mac app with a 74-show library; menus that took no taps on the iPad; the Activity card's margins).
  GitHub never found a machine for batch 3's IPA run.
- **Batch 5 pushed: 69b604f** (the player on an iPhone on its side, similar shows that open, no white launch flash).
- **Batch 6 pushed: `8f83950`** (Search and New fit after turning back, tiles take their own taps, "Download Kept"). IPA run 50991829651 succeeded.
- **Batch 7 pushed: `6250756`** (a log line writes a line, not the whole log: about 100 MB a day less on his phone). Its IPA holds everything: run 50996405243 succeeded.
- **Left:** one phone pass (his: [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md)). His answer on Ad Skipping came 22 Dec: option A, built in Pass 94.
- **Tools:** `build/p93/unit.sh <tag> ALL`, `ui.sh <tag> tests`, `same-finds.sh`, `meter.py <iphone|ipad>` (wake-ups, CPU, writes, memory).
- *(superseded: restarted 23:34, see the top)* Reader jobs stopped on the Mac, 25 Dec between 21:34 and 22:01 (supervisor, driver, `saturday.sh`). The students' session 4 runs on Kaggle regardless, until about
  06:00 EST 26 Dec. A new session restarts them and owns the Reader: **[READER-ROUND-PROMPT](claude/READER-ROUND-PROMPT.md)**.

## Pass 92 (20 Dec 23:25) — GPU week spent; Bonsai out; fusion unresolved; boundary stage dropped; rematch staged ([PLAN](build/p91/PLAN.md) "Pass 92")
- Kaggle: A/B/C at 29/30 GPU h until **Sat 26 Dec 00:00 UTC**; students (≈ 7/11/7 h left, checkpoints saved) resume
  then via the driver (PID in build/p91/logs, supervisor). Holds released.
- Bonsai 27B: Δcost +49.5 [36.5, 64.8] alone → not a labeller. **Qwen4 fusion at 400 eps (all judged):** Δcost −0.87
  [−2.02, +0.17], Δsens +0.29 [−0.19, 0.96] → not in round-2 targets (promising, unresolved). vLLM closed (too big).
- **Thinking-on rematch:** dry run OK (schema + thinking, 45/45 valid, median 648 tokens, 34 s/window/account,
  llama-server prebuilt). Full 490 windows staged: `build/p92/q4think/saturday.sh` detached (PID in
  build/p92/logs/q4think-full.log.pid) waits for 26 Dec 00:05 UTC + first finished B/C student, holds it, runs ≈ 4.6 h,
  collects and scores to "ready to judge" (then judge batches, score.py/fuse.py report q4think, rule a/b/c in PLAN).
- **Acoustic boundary stage B dropped:** even fit on eval's own other folds with a cost target, Δcost −0.07 [−0.27,
  +0.10] (≤ 3 %). The probe's −14.5 % was partly a mapping artifact; 65 % of heard ads are untouched breaks or > 4
  sentences from an edge → round 2 = new label information for the Reader.
- SponsorBlock instrument: supply used up (39 unused podcast channels; looser finder adds only non-podcasts) → deferred.
- If the rematch rule says (a)/(b): push `<owner>/p92-q4-think-r2` on B and C (kits uploaded; 240 eps ≈ 4.2 h each).
- Check: `tail -3 build/p92/logs/q4think-full.log build/p91/logs/driver.log`

## Pass 91c (16 Dec) — self-assessment, rethink, gates restored ([RETHINK](build/p91/RETHINK.md))
- **Where the pair's v9 cost (8.03 s/h) is** (`build/p91/errors*.py`): 45 % ads heard inside breaks it cut (edge
  sentences), 30 % breaks never touched (147 runs: half plain sponsor reads, a third sketch ads, a few non-English),
  26 % show cut — almost all next to real ads; invented breaks 0.02 s/h. Worst 10 % of episodes = 69 % of cost.
- **Gates were stricter than his Amendment C** (G3 CI-lower/+0.5; Qwen4 cost CI < 0 at n=160). Restored to Amendment C
  in PLAN.md "Amendment 16 Dec" before any student result. Qwen4 fusion = promising, unresolved (heard −1.66
  [−3.66, −0.18], sens +1.25 [0.13, 2.75]; cost CI upper +1.36 > +1.0): round 2 item 1 = 240 more eval-v9 episodes.
- **P7:** Qwen3.5-4B Instruct alone vs pair Δcost +16.17 [8.23, 25.59], checked +1.43 [−2.01, 4.73] (out20 judged).
  Bonsai 27B reading (log `build/p90/logs/p7-bonsai-27b.log`) — score + judge next session.
- **Mac NE labeller** died 3× on shard 67 (ANE error 47 under ~10 GB swap from Bonsai reads); restarts itself after Bonsai
  finishes (`build/p91/after-bonsai-ne.sh`, log `logs/after-bonsai-ne.log`). Spare capacity only.
- **Live at 16 Dec 14:13:** labelled 47/93 shards, windows built 48, queue 27; C `p91-lab8-5` running; A and B out of
  quota until Sat 19 Dec 00:00 UTC, then the driver fills them. Students start when the queue is empty (or 23 Dec).
- **Round 2 item 1 prepared:** `build/p91/q4-r2-subset.py` → `build/p90/q4/subset-r2.json` (240 new eval-v9 episodes,
  162 shows, 256 h) + `subset-400.json`; `build/p90/q4/batch-input-r2.jsonl` (882 windows ≈ 2.2 h of one 2×T4 session at
  the measured 8.8 s/window). Next session: upload it as the Qwen4 kernel's input (`build/p90/q4/kernel`), run, collect
  (`q4teacher.py collect`), then score.py/fuse.py with SUBSET pointed at subset-400.json, judge new regions, decide by
  PLAN.md "Amendment 16 Dec". Transcript files stay out of git.
- **17 Dec 13:25, before his Mac restart:** Bonsai reads done (score next session). Mac NE labeller retired (ANE error 47
  on shard 67 again with Bonsai stopped); its claim on 67 moved to `build/p88/stage1/ledger-released/` so Kaggle labels it.
  Driver: 78/93 labelled, 84 built, queue 8, no Kaggle session running (quota back Sat 19 Dec 00:00 UTC). After the restart
  start ONLY the supervisor (within 5 min it restarts the driver and the window builder from their dead pid files; starting
  them by hand too would run two drivers): `python3 -I Tools/ReaderData/detach.py build/p90/logs/supervisor.log zsh build/p90/supervisor.sh`.
- **17 Dec 14:00:** he handed over every route decision; route written in PLAN.md "Route (17 Dec". Mac restarted 14:05: supervisor PID 2147, driver 2165 (restarted by it), window builder 2418 (started by hand; its old log, which held a stale "== r1-data done" line from 15 Dec, is now `logs/r1-data-to-1217.log`, so the supervisor can restart it again).
- **17 Dec 14:15, unattended until the reset:** q4-r2 chain (PID in `build/p91/logs/q4-r2.log.pid`, holds account A via `build/p91/hold-A`; the driver now honours hold files), bonsai-prep (`logs/bonsai-prep.log`), driver restarted 14:14 with the hold check. Next-session prompt: `build/p91/NEXT-SESSION.md`.
- **Claude usage:** 91 % of the week at 16:00, resets 21 Dec 01:59 UTC. Everything above runs unattended (driver PID
  85663, r1-data 85571, supervisor 53423). Check: `tail -3 build/p91/logs/driver.log build/p90/logs/supervisor.log`.

## Pass 91 (15 Dec 18:50) — the whole corpus, unattended ([PLAN](build/p91/PLAN.md), "Pass 91b")
622,782 usable episodes (of 701,630 transcribed; < 40 sentences, his shows and eval shows excluded): 110,928 already
trained on, 408,889 stage 1 (shards 0–74), 102,965 stage 1b (75–92). Labels = T400+S3b (S3b whole episode, T400 on
its most ad-heavy 120-sentence span) on A/B/C's T4s + the Mac NE; three 400M students (C/A/B, a third of the shards
each + T400's gold corpus) start once all shards are labelled (or 23 Dec); each is scored on eval v9 by the PLAN's
rule. Qwen4-35B measured 20:40 (160 eps, all judged): alone Δcost +5.02 [−1.2, 11.27] vs the pair, fused −1.04
[−3.40, 1.36] → by the 15 Dec rule nothing (rule too strict: see Pass 91c). No Kaggle account gets a TPU via the API (C = CPU image too).
  P7: Qwen3.5-4B alone vs the pair Δcost +16.27 [10.4, 23.0] (Reader wins); G4 fails (1B: 0 ops on the NE, 9.3 s/window).
- **Driver** `build/p91/driver.py` (log `build/p91/logs/driver.log`, state `driver-state.json`): pushes lab8 label
  sessions (`p91-lab8-<k>`, shards per session adapt) to free accounts, marks labelled shards (`labout/ready-<g>`),
  freezes + uploads each student's data, chains sessions, scores (`build/p91/diag-*.json`), fetches Qwen4 + app check,
  C's TPU probe (CPU image, 19:35). Supervised by `build/p90/supervisor.sh` (log `build/p90/logs/supervisor.log`).
- **Running:** C `pandscar/p91-lab8-1` (shards 1 2 7–14, from 19:06); B `ionisger/p91-lab7` (T400 full, shards 3–6,
  STOP 7.8 h from 18:16); Mac NE shard 0 then 74→8 (`logs/label-ne.log`, ~17 h a shard); stage-1b build + upload
  (`logs/build-1b.log`); dataset uploads (`logs/upload-all.log`); windows `logs/r1-data.log` → SSD p91/items.
- **Quotas** (refresh Sat 19 Dec 00:00 UTC): A 9.2 h, B 8.5 h, C 30 h + TPU 20 h (C can run notebooks since 18:46).
- Check: `tail -5 build/p91/logs/driver.log build/p91/logs/label-ne.log build/p91/logs/r1-data.log build/p91/logs/build-1b.log`.

## Pass 90 (15 Dec) — Reader program, live status
- **R1 shipped (code 519dc8c, IPA run 49646301051 ✓, release `latest`):** T400 on the Neural Engine beside S3b. G1 passed (eval v9 PR-AUC
  99.501 NE = PyTorch; S3b 99.430). Settings › Add Larger Ad Reader… takes `ReaderT400.aar` (733,547,044 B, sha256
  cd0b28c2…; SSD p90/readers and his iCloud Drive › PodSkipper). Swift–Python parity 6.5e-5 / pair 1.8e-5; unit
  Pass90NeuralReaderTests 8/8; Mac and device builds ✓; simulator add/ready/remove checked, two fixes in 8c98fdb (honest
  CPU/Neural Engine label, Remove tap). Phone acceptance = PHONE-CHECKLIST B16 (his), on the IPA for 8c98fdb.
- **P7 running (Mac GPU):** Qwen 3.5 4B on 160 eval-v9 episodes, `build/p90/logs/p7-q35-4b.log` (PID in .pid; resumable:
  `~/Developer/pk-ml/bin/python -u build/p90/p7/generalist.py run q35-4b`), ETA ~22:20.
- **P3 running:** A `throck/p90-dapt` (setup → parity → sizing → DAPT on bucket a, 1.29B tokens) QUEUED for a TPU since
  13:58; watcher `build/p90/logs/watch-dapt-a.log` → SSD p90/daptout. Code smoke-tested end to end on B's CPU image
  (B gets no TPU). Next on A after it: `build/p90/kaggle/ft` (`throck/p90-ft`: G2 base vs dapt with T400's recipe, then
  teacher v2 `tv2:dapt:s3b:47056`), inputs on A: p84-s2-base, p84-s2-t2, p85-s3b-data, p90-stage1 (408,889 eps).
- **Running (detached):** supervisor `build/p90/supervisor.sh` (log `build/p90/logs/supervisor.log`: restarts P7 if it
  dies, Kaggle CHANGE lines, STATUS every 30 min); P7 reads (ETA ~22:20); G4 `build/p90/p6/g4.sh` (log
  `build/p90/logs/g4.log`) waits for P7, then converts Ettin-1B (on the SSD) for the Neural Engine and times a window.
- Ready to push the moment A's TPU frees: `throck/p90-ft` (RUNS base,dapt → G2), then teacher v2, then the stage-1
  labelling (`ft.py` LABEL mode, smoke-tested on B).
- P7 chain on the Mac: Qwen 3.5 4B (log `build/p90/logs/p7-q35-4b.log`) → G4 → 4B Instruct (`p7-q35-4b-ins.log`) →
  Bonsai 27B (`p7-bonsai-27b.log`). Then per model: `score.py check|pool <t>`, judge `build/p84/adj/batchN.json`, `report`.
- GPU DAPT hedge on B: `ionisger/p90-dapt-gpu` v2 (v1 out of GPU memory); output → SSD `p90/daptgpu-b`.
- Qwen4-35B-A3B teacher check on A's 2×T4: `throck/p90-q4-teacher` (llama.cpp b13356, UD-Q4_K_XL; 535 windows of the
  160 P7 episodes). When COMPLETE: `kaggle kernels output throck/p90-q4-teacher -p build/p90/q4/out`, then
  `q4teacher.py collect build/p90/q4/out/batch-output.jsonl`, `score.py check|pool|report q4-35b`, judge,
  `q4/fuse.py cuts|pool|report q4-35b`; decide by the rule in `build/p90/q4/q4teacher.py`.
- Check: `tail -3 build/p90/logs/supervisor.log`; `~/Developer/pk-ml/bin/kaggle kernels status throck/p90-dapt`.

## Passes 82–89
Moved to [the archive](claude/archive/2026-12-21-pass93/STATE-pass82-89.md) on 21 Dec; handoffs in HANDOFF §1z18–§1z25.

## Open-items reconciliation (13 Dec; STATE + TASKS + REQUEST-CATALOG + FINISH-PLAN)
- **Done (verified in code/tests):** Pass 76 removal crash fix (UI test ✓ again 13 Dec); route/format resume (Pass 87,
  unit); sync re-apply loop (Pass 87, unit); detector v72 + S3b shipped (Pass 86); Kaggle 409 (Pass 87).
- **Partial / regressed:** Hard v6 98/97 → 93 (S3b; diagnosed above); phone verification of everything since Pass 58
  (PHONE-CHECKLIST; his); S4 / full-corpus scale-up (running); TASKS.md rows 127–131, 212, 246, 440, 470–483 are
  superseded by Passes 79–87 (labels merged, Ettin shipped, Gemma banned on the Mac) — kept for history only.
- **Suboptimal habits to stop:** tuning on <6 % of the corpus; single-episode benches as gates (Amendment C);
  shipping without a phone diagnostics read-back; detached chains with no failure watch (after-reset.sh died on a 409
  for a day; after-label.sh 13 Dec started with `nohup … &` from the agent's shell died with it → always `detach.py`); writing UI tests that full-swipe (runs the action) or trust `tapTab("Home")` to pop a pushed page.

## Verified (command → result)
- Pass 76–80 detail (finalv4, P77 stage 2, P78 probe E, P79 E1/keyword FPs, P80 onset gate): HANDOFF §1z12–§1z16.
- **Pass 83 eval v8** (`build/p83/eval-v8.md`, `evalv8.py`, `evalx.py`, `decide_x.py` → `decision-x.json`): 1-SE plateau
  centre of the smoothed cost curve, both sides cross-fitted, 941 held-out eps (313 + mgx 340 + val 288), show-cluster
  bootstrap. Pass 82's e150 "cost win" on 313 was the asymmetric reference: −3.18 (v7) → −0.27 [−2.78, +2.32] (v8).
- **Pass 83 span decoder** pre-registered on the 628 new eps vs S0 (student + v69): cost **−2.51 s/h [−3.84, −1.42]**,
  Sens +0.64 [0.34, 1.15], show cut −0.73 [−1.28, −0.23]; all 941 −1.99 [−2.88, −1.14]; 313 −0.80; mgx −2.97; val −2.05.
  Amendment A (before confirmatory numbers): τ 7 failed Hard v6 (90–92) → τ 10 + 5 s floor. App path Basic 98 / Hard 97.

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
- Kaggle: Quick Save in the web UI hides runs from the CLI. A stuck QUEUED: check `kaggle quota`; delete + fresh push (A ran in 5 min, 14 Dec); B stalls alone (27 Nov, 14 Dec) → mirror inputs to A.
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
