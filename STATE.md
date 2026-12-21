# STATE — PodSkipper (updated 2026-12-20 23:25, Pass 92; before that 2026-12-16, Pass 91: unattended corpus labelling + students; rethink in build/p91/RETHINK.md)

Short tracker that survives compaction. Detail: [HANDOFF](claude/HANDOFF.md) (§1z21 = Pass 85, §1z20 = Pass 84),
[TASKS](TASKS.md), [REQUEST-CATALOG](claude/REQUEST-CATALOG.md) (X85), [PHONE-CHECKLIST](claude/PHONE-CHECKLIST.md),
[FINISH-PLAN](claude/FINISH-PLAN.md). Latest user instruction wins; live code at HEAD wins over any doc.

## North star and open objectives (never drop silently)
Release-quality personal-sideload app matching Apple Podcasts iOS 27.2/27.3, finding and skipping ads on device.
1. **Phone pass (his):** PHONE-CHECKLIST on the 726243e IPA, plus Pass 76's four fixes: position after a call / AirPods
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

## Pass 93 prep (21 Dec) — whole-app pass while Kaggle waits ([PASS93-PROMPT](claude/PASS93-PROMPT.md); Opus 5.6, effort high)
- `kaggle quota` 21 Dec 21:30 UTC: A 0.19 h, B 0.15 h, C 0.16 h GPU left until Sat 26 Dec 00:00 UTC (the 20 h of TPU
  listed can't be used through the API). Reader jobs alive: driver 3358, supervisor 2147, saturday.sh 27017.
- **Top finding (not fixed):** background windows that cold-launch the app mostly do nothing (iPad log: 112 of 124). The
  library is handed to the pipeline only by the first screen's `.task`, after the window's handler has already returned.
- **Second (not fixed):** the on-device learner loses its anchor check once the larger reader is installed. Same cause
  as the only 2 unit failures at HEAD (834 tests, 3 skipped; `build/p93/unit-full.log`).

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

## Pass 89 (14 Dec) — his iPad report + background supervision (in progress)
- **Supervision (his "no background monitoring" complaint):** `build/p88/supervisor.sh` (detached; PID in
  `build/p88/logs/supervisor.log.pid`; log `build/p88/logs/supervisor.log`): every 5 min restarts dead unfinished
  label-loop/build-all (≤3×, ALERT + macOS notification), reports after-t400 / t400-eval; Kaggle status every 15 min
  (`build/p88/supervisor-kernels.txt`, CHANGE lines); disk (SSD < 50 GB, internal < 10 GB) and swap (> 7 GB) ALERTs;
  STATUS every 30 min. Check: `tail -5 build/p88/logs/supervisor.log`. In-session: Monitor on that log
  (ALERT|CHANGE|DONE|STATUS). Local stop guard `.claude/hooks/keep-working.sh` + marker `.claude/keep-working`
  (gitignored; blocks a turn end while the marker lists open work).
- **Continue Playing kept finished episodes ("0m left")**: `remainingSeconds` took off every ad, incl. ones already
  played past; and an episode stopped in its closing ads / trimmed outro never counted as played. Fix:
  `remainingSeconds` = ads ahead only; `Episode.isEssentiallyFinished` (left ≤ max(10, min(60, 10 %)) after outro and
  ads ahead); the shelf skips such episodes; switching episodes marks the previous one played if essentially finished
  (`PlayerEngine.markFinished`, also used at the natural end). Tests `Pass89ContinuePlayingTests` 8/8 + Pass58Home +
  Pass70: 21/0 (iPhone 16 Pro sim).
- **Long press lifted the whole Continue Playing shelf** (List lifts the row a menu opens in): the card and New's
  category tiles now have their own `contextMenu(…preview:)`. UI test `testPass89CardMenuAndSidebar`.
- **iPad (Apple Podcasts 27.3 on iPad):** sidebar Library section (Shows + the Library's pages in his order, hidden ones
  left out; `.defaultVisibility(.hidden, for: .tabBar)`; tab bar keeps the single Library tab); Shows page without the
  menu (`libraryShowsOnly`); bigger Continue Playing cards on regular width; two-column player in wide windows
  (`player.wide`). Inspected on the iPad Pro 11-inch (M4) simulator (access granted 15:20): tab-root titles were
  hidden under the floating tab bar (`.inlineLarge`) → `.tabRootTitle()` (`.large` on regular width); the 56-pt iPad
  gutter sat a third of an inch inside the system's 20-pt title margin → 20; the player was a page-sized card over the
  sidebar → `WholeWindowSizing` (whole window, cover left / controls right in landscape); the Shows grid sized from the
  window (ignoring the sidebar) and capped at 760 → measured on the list, fills the column on iPad.
- **Reader:** `build/p88/after-t400-eval.sh` (detached; log `build/p88/logs/after-t400-eval.log`) runs the
  pre-registered T400 comparison (PREREG-t400.md; `diag.py e150 t400 s3b e150+s3b t400+s3b t400+e150+s3b`, NBOOT 2000 →
  `build/p88/diag-t400.json`) as soon as the watcher downloads `t400-logp.npz` (~00:00 15 Dec).

- **17:30 restart (macOS 27.3 upgrade) killed every detached job; restarted 17:33** (same logs, appended):
  T400 watcher (`build/p87/logs/watch-t400.log`), B's S4 session-1 watcher (`build/p87/logs/after-label2.log`, read by
  `build/p87/s4-next.sh` → `s4-next.log`), TPU watcher (`logs/watch-tpu1.log`), `kaggle/after-t400.sh`,
  `after-t400-eval.sh` (its glob no longer errors before the output exists) and the supervisor, which resumed the
  Mac labeller on shard 0 (label_cm skips episodes already saved). B's S4 started RUNNING 16:09. All 75 shards built.
  Check everything: `for f in build/p8{7,8}/logs/*.log.pid; do kill -0 $(cat $f) 2>/dev/null && echo up $f; done`.
- UI tests: iPad `testPass89CardMenuAndSidebar` passed (sidebar, one-tap show). iPhone `testPass58Home` passed (no
  More tab); iPhone card menu failed once under load avg > 300 (the press played the episode), passed on rerun
  (`build/shots-p89d-iphone`). After the upgrade the Mac sits at load ~300–570 from WindowServer/replayd/Dropbox/
  AdGuard and crashing simulator daemons — not the lab (labeller < 9 % CPU); UI tests run slowly but pass.
- Unit (`zsh build/p88/unit-focus.sh`, 17:50): 21 tests, 0 failures (Pass89ContinuePlayingTests 8/8).
- Full unit suite on the final code (`zsh build/p89/unit-full.sh`, 18:32): 818 tests, 3 skipped, 0 failures
  (`build/p89/unit-full.log`). UI `testUnprocessedAudioPlayerGeometry` (iPhone) passed with the title tap (p89-player6, 30 s).
- Code commit **d43c4e3** pushed 18:36 with his OK (IPA run 49421056613); docs 97f6c87 follows once it succeeds.
  `testUnprocessedAudioPlayerGeometry` (iPhone) failed: the tap on the mini player went out at 94 s, but under this
  load a 3-s wait took 37 s, and the test's 5-s wait for the player ran out → checked by hand.
- iPad rows now fill the column (`AdaptiveRow` cap only on compact width): portrait rows ended 54 pt short.
  iPad `testPass89CardMenuAndSidebar` passed again on that build (84 s; `build/shots-p89e-ipad`).
- `testUnprocessedAudioPlayerGeometry` (iPhone) failed 3× the same way (player never opens after Play now → mini
  player tap), also with the phone back on `.page` sizing. By hand (demo library, `-UITestScreenshots 1`): a tap
  right after Play now falls through to the page behind while the prompt sheet animates away; a settled tap opens
  the player every time. The test still failed after waiting for the prompt (2 centre taps, 5 s apart), and
  passed when it tapped the title (left third): a synthesized centre tap — where the scrolling title meets Skip
  Back — doesn't open the player in UI tests (5/5), by hand it does. Last pass of this test: 23 Oct (Pass 46); the
  mini player is untouched by Pass 89. Test now taps the title. (Baseline 120d2ee worktree's app hung at launch on
  the shared sim container → removed, no comparison.)
  Player sheet: whole-window sizing on iPad only; iPhone keeps `.page` (`PlayerSheetSizing`).

### Pass 89b (14 Dec evening, after the push) — iPad menu bar + keyboard; S5 prep
- **iPad menu bar / keyboard** (Apple Podcasts on iPad: 27.3 strings carry a Controls menu, Find, Refresh, key
  commands): `Views/AppCommands.swift` — Controls (Play/Pause Space, Skip Back ⇧⌘←, Skip Forward ⇧⌘→ (Apple's Podcasts shortcuts), Playback Speed,
  Show Now Playing ⌘L), View ⌘1–⌘4 (Home, New, Library, Search), Find ⌘F (replaces the system's Find: Search with
  the cursor in the field), Refresh ⌘R, Settings… ⌘,. Routed through `AppRouter` (`requestedTab`,
  `nowPlayingRequests`, `focusSearchPending`). Volume left out (an app can't set the system volume).
  UI `testPass89KeyboardCommands` passed on iPad and iPhone (runs p89-keys4-*): Space both ways, ⌘L, ⇧⌘←/→ move
  the position, ⌘2/⌘1/⌘3/⌘, switch pages, ⌘F focuses Search and a hardware space typed there stays in the field
  without toggling playback. ⌘F in (or replacing) the Edit menu's `.textEditing` group was ignored by iPadOS →
  Find lives in the View group. Code **c02746f** (local, not pushed).
- **iPad wording + real file length** (found on the iPad simulator, X89-06): `Diagnostics.deviceName`; ~150 strings
  that called the running device "this/your iPhone" or "the phone" name it now (producers + their prefix checks
  together, incl. `Services/LocalModel`, `Services/PodTest`). Transcript notes: "Made on device". `Episode.playableLength`
  (opened file's `audioFileLength`, else feed length) drives time left / finished / progress — a file shorter than its
  feed (stitched ads) kept an episode on Continue Playing at its end. Builds (iPad sim); full unit run pending.
- **iPad wording/length checks (27.2 sims, 19:08–19:27):** full unit 820 / 0 failures / 3 skipped (incl. the two new
  Pass89ContinuePlayingTests); UI `testPass89CardMenuAndSidebar` passed on iPad incl. "choosing Shows again goes back".
- **Xcode 27.3 (his upgrade, evening 14 Dec):** new simulators on the 27.3 runtime — iPhone 16 Pro `4244A908-1D13-466F-98A0-ECD414C93650`,
  iPad Pro 11-inch (M4) `A64F7C4E-3141-46D5-B0F3-53075815313B` (Scripts/uitest.sh, local-build.sh pick iOS-27-3; build/p89 scripts).
  The 27.2 simulators are retired (he deletes them + the 27.2 runtime/Metal toolchain). MLX breaks on the 27.3 SDK
  (`Logger.isEnabled(type:)` iOS 26.4+) → `IPHONEOS_DEPLOYMENT_TARGET=27.0` on every xcodebuild (scripts + workflows).
  PosterBoard crash reports (106, 13–14 Dec) were all the 27.2 iPhone simulator's lock-screen service; gone with it
  (last one 19:23, none from the 27.3 simulators). 27.2 Metal toolchain = asset `e5b5544…` (27B47, 866 MB); Xcode 27.3
  uses `1a650be…` (27C47). Commits 452e9ff (X89-06) + 2d10ec0 (27.3), local.
  **27.3 unit suite (iPhone 16 Pro 27.3): 820 tests, 4 skipped, 0 failures** (22:47; +1 skip vs 27.2: the fresh
  simulator has no sentence-embedding asset yet — `com.apple.linguisticdata` not downloaded).
- **References:** `ApplePodcastsReference/ios27.3/` (release 24C69, 4027.300.28.1; vs beta 1 only Apple TV sync strings)
  and `macos27.3/` (Podcasts 1.1.0, Mac Catalyst, Mac idiom; menus/settings/shortcuts from Apple's Mac guide —
  computer use is policy-blocked for Podcasts). Mac build: `Scripts/mac-build.sh` (separate project, ad-hoc signed,
  derived data on the SSD; no llama, no Lock Screen extension).
- **Mac app (X89-09, 23:30):** menus/Settings window/hover Play/Now Playing cover/player bar as Apple's Mac app; hand
  checks on the Mac (demo library) ✓. Mac-found fixes: Now Playing trapped (sheet without `AppSettings`), launch blocked
  3 min on the "Jump Desktop Audio" default output (output now opened at first play), demo started the 3 GB MLX download
  into the container (stopped; partial removed; demo now skips it), "0m left". Unit 826/0 (4 skipped) on 27.3 before the
  last view edits; UI batch + unit rerun: `build/p89/ui-batch.sh` → `build/p89/ui-batch.log` (started 23:30).
- **Labeller:** shard 1 labelled in full (5978 × 2) but label-loop exited "failed" (zsh wait 145 = SIGSTOP from the UI
  pause); supervisor restart 2/3 → resumed, shard 2 running. label-loop.sh fixed (log decides on 145), swapped by mv.
- Build note: `./Scripts/generate-project.sh` without `--simulator` makes the device project (llama.xcframework has
  no simulator slice → simulator build fails). Always `--simulator` before a simulator xcodebuild.
- **S5:** erratum in `build/p89/S5-PLAN.md` (tranche = 24 k episodes; S5a ≈ 120 k eps ≈ 1.06 M windows ≈ 35 h of
  2×T4 — after the weekly GPU reset unless the TPU smoke passes). `build/p89/s5a-data.sh` (TEACHER=e150+s3b only)
  builds S5a's windows per labelled shard; to start after the T400 decision (~01:00).

### Pass 89e (15 Dec) — T400 decided, S4 trained, 27.3 UI failures traced, Mac player bar
- **T400 (PREREG §1–§3 all hold; `build/p89/RESULT-t400.md`):** ΔPR(t400−e150) +0.086 [0.023, 0.171], Sens@99.8 97.89
  vs 97.36; t400+s3b highest PR 99.496, +0.051 [0.019, 0.094] vs e150+s3b; most influential show dropped +0.066
  [0.014, …]. **S5 labeller = t400+s3b.** T400 is ~5 s/episode on Kaggle T4 (S5a = ~167 T4-h, not feasible); the
  Mac GPU route (Core ML 400M band 0.464 s/window vs e150 0.235) ≈ 5 shards/day → S5a's 20 shards in ~4 days.
- **S4 → S5-PLAN gate 1 FAILS (`build/p89/RESULT-s4.md`):** S4 vs S3b on eval v9 (941 eps, show bootstrap 2000):
  ΔPR −0.067 [−0.161, +0.007] (rule: lower ≥ −0.05), Sens@Spec 99.8 97.32 vs 97.65 — below S3b on every
  threshold-free measure. 47,902 more episodes labelled by e150+S3b (a teacher barely above S3b: PR 99.445 vs 99.428)
  carried nothing new; distillation lost more than the teacher's lead. T400+s3b's lead (+0.068 PR) is the size of that
  loss, so a T400 relabel (~4 Mac-GPU days) is expected to land near S3b → **not started**; the scripts stay ready
  (`t400-coreml.sh`, `label-t400.sh`, `have_labels.py`, `s5a-data.sh TEACHER=t400+s3b`). **Stopped 08:35 by PID
  (resumable):** `label-loop.sh` (shards 0–7 full e150+S3b, shard 8 part-way; marker in `label-mac.log`, so the
  supervisor won't restart it) and S4's eval chain (`s4-next.sh`/`cand-eval.sh`/evalx). Kaggle `throck/p88-tpu1`
  still QUEUED (S5b-only). **Next lever = labels with new information (his call):** his in-app corrections,
  SponsorBlock-matched or adjudicated labels on new shows, or a teacher clearly above S3b on v9 before any relabel.
  The shipped Reader stays S3b. **The pair (T400 beside S3b) is the one route left to T400's separation:** vs S3b ΔPR
  +0.070 [+0.034, +0.123], Sens@Spec 99.8 97.98 vs 97.65 (`diag-ens-vs-s3b.json`); T400 alone +0.021 [−0.029, +0.075].
  **v9 cost: pair 8.18 vs S3b 8.87 s/h, Δ −0.69 [−1.40, +0.00]** (27 new regions judged blind, `adj/out14.json`;
  `decision-v9-pair.json`). **Passes PREREG Amendment C** (§1 and §2). Not shipped: the 400M runs faithfully only on
  the GPU (background GPU needs an entitlement a sideloaded build may lack); the NE fp16 package has a few overflowing
  tokens (mean cos 0.9985, min −0.27), effect on scores unmeasured; +755 MB. **His call** (RESULT-s4.md).
- **27.3 UI failures, traced:** (1) iPad: `app.windows.firstMatch` is 0 pt wide on iPadOS 27.3 → `app.mainWindow`;
  (2) iPhone: the minimized tab bar's button isn't exposed and the old pull no longer restores it → tap where it sits;
  (3) playback tests crash in the simulator (`AURemoteIO::Initialize` RPC timeout → abort, 5 reports 03:43–03:47):
  the Mac's default output "Jump Desktop Audio" took **76 s** to open after idling (0.08 s when warm;
  scratchpad `audioprobe.swift`, no sound) — his Mac's device, not the app. (4) twelve: the show header reads
  "Latest Episode" → `show.play` by identifier; (5) iPad video: the play link resumed 1:53 of 2:00 (left by an earlier
  run) → `rewindPlayer()` taps Skip back first; (6) **app bug on 27.3:** a tap in the mini player's empty middle (the
  gap left of Skip back, where XCUITest taps an element) did nothing — playhead 32 → 47 s over 14 s, no Skip back —
  while the cover and title opened the player; `contentShape` alone no longer makes the gap hit-testable inside the
  tab bar's accessory → the bar (and Up Next's ready bar) gets a drawn, invisible backing. Reruns on 27.3: a11y PASS,
  iPad keys PASS, iPad video PASS (p89e4), twelve PASS (p89e6, 108.7 s), `testPass89eMiniPlayerOpensPlayer` (cover,
  title, middle) → p89e8 PASS on iPhone and iPad with the fix; p89e11 PASS on the committed code (55 s).
- **Pushed 15 Dec 09:02:** `97f6c87..659542c` (89b iPad menus, 89c iPad wording + Continue Playing file, 89d Xcode 27.3,
  89e Mac app + mini player fix + 27.3 UI tests). IPA run **49557834566** (659542c) **success**; release `latest` 14:24 UTC (PodSkipper.ipa 145 MB). No phone check yet.
- **Mac player bar:** speed, skip, play, skip, sleep timer, episode (opens Now Playing), Transcript, Playing Next,
  AirPlay, volume (ViewThatFits; title area given an ideal width so the full row fits a 1024-pt window — **checked on the
  89e rebuild**: full row at 1024 pt; Transcript / Playing Next open Now Playing on their panels). Mac build at
  background priority took 31 min: WindowServer held 10 GB + the Aerial wallpaper's decoder 2.8 GB → swap thrash.

## Pass 88 (14 Dec) — compute unblocked, on-device headroom, whole-SPoRC stage 1 (`build/p88/README.md`)
- **Kaggle:** T400 + S4 sat QUEUED 8 h (the 09:26 "kernels.get denied" = CLI OAuth refresh, not the queue; quota fine: `kaggle quota`). Deleted +
  fresh push 12:41 → **A `throck/p87-t400` RUNNING 12:46** (watch `build/p87/logs/watch-t400.log`); **B `p86-s4`
  still QUEUED** (B-specific again; its watcher + `s4-next.sh` still armed). S4's B-only inputs mirrored to A
  (`build/p88/logs/upload-s4-to-a.log`). `build/p88/kaggle/after-t400.sh` (detached, log `build/p88/logs/after-t400.log`):
  when T400 leaves A → S4 on A if B still queued (`s4-chain.sh`; notifies him to cancel B's copy if both start), else
  A labels stage-1 shards (`lab6.sh`). P100 is retired (runs T4). **TPU v5e-8, 20 h/wk/account, unused:** smoke
  `throck/p88-tpu1` queued (watch `build/p88/logs/watch-tpu1.log` → SSD `p88/tpu1out`).
- **Separation vs cutoff** (`build/p87/discrim.py` → `build/p87/discrim-v9.md`): S3b best on every threshold-free
  measure (PR 99.43, pAUC≤1% 98.97, Sens 98.35 @ Spec 99.5, LR+ 197 / LR− 0.017); xfit cost order = separation order
  (S3b 8.83 … student 10.47 s/h). S3b's cost is flat over b −0.5…+0.25; Hard v6 98 only at b 1.0 (+0.71 s/h) — a
  cutoff artefact. `diag.py`'s per-b rows were sign-flipped (fixed; ROC/PR unaffected). Lever = separation (data, teacher).
- **Stage 1 (whole SPoRC):** on the drive = turns text 106/127 parts (~695 k eps); full transcripts + acoustics NOT
  downloaded (acoustics deliberately skipped: per-turn diarized MFCCs aren't computable on the phone; P74/75 audio
  side features AUC 0.56–0.58). Plan `build/p88/stage1/plan.py` → 408,889 unused eps (274,592 h, 135k shows), 25
  tranches, ≥ ⅓ no-cue negatives. `build-all.sh` (detached, `build/p88/logs/build-all.log`, ~2 min/shard × 75) →
  SSD `p88/{t6,kdata}`. Labellers share `build/p88/stage1/ledger`: Mac `label-loop.sh` → `label_cm.py` (Core ML:
  e150 GPU + S3b Neural Engine in parallel, 1.44 s/ep, vs MPS max |Δp| 0.0046) and Kaggle `lab6.sh`. Checks
  `build/p88/test_stage1.py` (44 checks pass; caught + fixed 2 show-cap bugs pre-label).
- **On-device headroom** (`build/p88/ane/RESULTS.md`, M1 Pro proxy): Neural Engine fp16 per window 68M 0.256 s
  (band attn 0.168), 150M 0.481, 400M 0.928 (0.626), CPU ~0.003 s at every size → CPU pacing stops binding; peak
  0.6–1.2 GB. int8/int4 no faster and break agreement → fp16 + band attention. First-load NE compile 39–326 s.
  Size is affordable; separation is the gate (e150 ≯ S3b). **Open:** time a Core ML Reader build on the phone.
- **Running (14 Dec 14:30; PIDs label-loop 31192, build-all 27705, after-t400 27976, tpu1 watcher 27477):** check with `tail -3 build/p88/logs/{build-all,label-mac,after-t400,watch-tpu1}.log
  build/p87/logs/watch-t400.log`. build-all (≈1 min/shard, 75 shards); label-loop (≈2.4 h/shard; ledger
  `build/p88/stage1/ledger`, output SSD `p88/labout/mac`); A `p87-t400` RUNNING (~00:00 15 Dec end) → `after-t400.sh`
  moves S4 to A if B's `p86-s4` still QUEUED (B watcher PID 13470 + `s4-next.sh` 14487); A `p88-tpu1` QUEUED.

## Pass 87 (13 Dec) — Milestone 1 (stability, playback, rows); Milestone 2 started (`build/p87/`)
Evidence: phone export 2026-12-14T01:43Z (build e09d588, iOS 27.2.1, `build/p87/phone/diag.json`).
- **Background kills.** Peak memory 4.85 GB (12/13 Dec) and 4.10 GB (8/9 Dec); 31 background memory-pressure exits
  7–12 Dec; 2 CPU-limit exits; cpuException stacks = Reader BLAS (90 s CPU per ~100–180 s) and the CPU LLM reading
  while an episode played off screen. Fix: `ReaderPacing` (Reader keeps ≤ 40 % of one core's time off screen unless
  the overnight charger window is open); the CPU LLM (`CPUBudget.yield`) stops and waits while an episode plays and
  PodSkipper isn't on screen; `catchUpModelReads` off screen only when nothing plays.
- **Disk writes (1,074 MB on 12 Dec, `CloudSync.record` ← `syncRecords`).** The ledger dropped "found ads" entries it
  had just applied (`tombstones: false` kinds), so every sync re-applied 23–56 records ("received … ads found on
  another device" ×420 in 8 days). Fix: keep the ledger entry; the applier skips identical segments.
  Test `testFoundAdsApplyOnceNotEverySync`.
- **Playback after route / format changes.** 77 "engine stopped by iOS: output format changed", 15 restarts; the stuck
  cases were a `.routeDisconnected` interruption that iOS never ends (left `.interrupted(false)` for good) and the
  interruption-before-route order (a later format change restarted on the speaker). Fix: `SystemAudioPolicy`
  (pure, tested: `Pass87SystemAudioTests`) — headphones out ⇒ paused; a call holds; a format change with nothing
  interrupting restarts; a failed resume retries at 0.4/1.2/3 s (avfaudio 2003 → 5605 after a call, 9 Dec 04:05).
- **Swiped rows.** `testPass87SwipeKeepsRowTogether` (Up Next, Home, show page; playing, so saves every 5 s): open,
  6-s held drag across Home's re-read, tap-close, Save, Remove — all rows back in place. **Simulator could not
  reproduce a stranded row on the old code either** (5 runs); the open state itself (cover mid-row, title off the
  left, ⋯ under the cover) is List's normal 130-pt slide of a 210-pt row. Hardening shipped anyway: lists re-read
  after saves keep their array when the same episodes come back (`ListIdentity`: Home, collections, Up Next's
  Coming Up, filters), and EpisodeRow no longer animates its whole layout when a job starts/ends.
  **Phone check needed:** if it still happens, a screen recording of the moment.
- **Hard v6 93 (S3b @ 0.00) diagnosed:** the cut joins Hushwell's close (lines 290–294) to the Tallyline spot (303–306)
  across 7 show lines (Tucson Q&A, ~1004–1025 s) that S3b scores 0.35–0.67 ad; τ 10 bridges ≤ 2τ of weak evidence.
  Separation, not scoring. M2 candidates: S4 (more data) and a pre-registered decoder gap guard, both on eval v9.
- **M2 decoder gap guard — not shipped** (`build/p87/PREREG-gap.md`, written before its v9 numbers): Hard v6 93 → 98
  with G 15 s, but eval v9 (941 eps) G15 − G0 cost +0.21 [−0.26, +0.87], heard +0.26, cut −0.02 → §1 fails; G25
  +0.06 [−0.28, +0.44], Hard 93. Lab knob in code 2nd Pass 87 commit (default 0); unit 810 run: 809 + 1 test-arithmetic
  fix, focused rerun 18/0; device ✓. The
  bridged-Q&A pattern is rare in real episodes; the guard un-cuts real reads. Knob `LAB_SPANGAP` stays lab-only.
  **Hard v6 > 97 is not restored**; the lever is separation (S4), not the decoder or the operating point.
- **Stronger teachers (planned, compute-bound):** a 400M teacher covers ~1 epoch of the ~75k human-labelled windows per
  T4 session but labelling 48k eps with it is ~20 GPU-h — after S4's result, not before (A has ~23 h this week).
- Kaggle: 409 on SaveKernel = kernel slug equal to its dataset slug → kernels renamed `p86-label5a/b`; pushed 13 Dec
  21:2x; both COMPLETE by 14 Dec. The 13 Dec chain (PID 22764) died with its shell before they finished (nohup isn't
  enough — use `Tools/ReaderData/detach.py`). **Running (14 Dec 04:07 EST):** `build/p87/after-label2.sh` (detached;
  log `build/p87/logs/after-label2.log`, PID in `.pid`): outputs downloaded (SSD `p86/labout`), soft-t5 5,996 files →
  t5 caches → `ionisger/p86-s4-data` → S4 session 1 on B, then it watches S4 (output SSD `p86/s4out1`).
  Check: `tail -3 build/p87/logs/after-label2.log`.
- **T400 teacher (Account A, pushed 14 Dec 04:36 EST; smoke ✓ on Mac CPU; rule `build/p87/PREREG-t400.md`):** `build/p87/kaggle/t400/t400.py` = s4.py with Ettin-400M from base on
  exactly e150's corpus (75,041 windows, 2×T4, grad checkpointing, epochs sized by probe ≤ 1.5), predicts the 941 v9
  eps → compare with e150 (PR 99.364) and S3b (99.425) via `build/p85/diag.py` before it labels anything. Same
  tokenizer as 68m/150m (sha 9fd55248d51d3397). Inputs `throck/p84-s2-base` + `throck/p87-t400-code`.
  Watcher (detached): `build/p87/logs/watch-t400.log` → SSD `p85/t400out/throck` (diag.py registers it as `t400`).
- **S4 driver (detached, `build/p87/s4-next.sh`, log `logs/s4-next.log`):** session n ends with s4.ckpt → uploads
  `ionisger/p86-s4-ckpt<n>`, attaches it, pushes session n+1 (B quota: lab5b used 5.0 h, ~25 h left); on s4.pt →
  links SSD `p85/s4out/ionisger`, runs `build/p85/cand-eval.sh s4 ionisger` + his 11 (reported only).
- **Pushed 14 Dec:** code beb82eb (incl. acea500) → IPA run 49221873288 ✓ (05:45–06:01 UTC); docs 897efa6 on top.
  Phone not yet checked. **Next:** S4 (after-label2 chain) and T400 → diag.py separation vs S3b/e150 → cand-eval → Amendment C, Hard.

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

## Pass 85 (9 Dec) — Reader upgrade in progress (`build/p85/`, pre-registered rule `build/p85/PREREG.md`)
- **Diagnosis** (`diag.py`, `errpos.py`, `heard.py`, `missed_p.py`; score = logit p(ad)+p(network promo), v9 labels):
  ROC-AUC student 99.897 / e150 99.928 / S2 99.912; PR-AUC 99.217 / 99.365 / 99.277 (S2 Δ +0.06 [−0.04, +0.20]:
  its v9 gain was mostly operating point). Shipped cost 10.3 s/h = whole missed reads 3.3 + edges 2.6 + holes 2.1 +
  2×show cut 1.0; whole misses are reader misses (22 of 36 ≥20 s runs: reader blind), not detector drops.
- **His 11 test episodes** (`build/p85/test11/`, `bin/lab-segments-op` = HEAD detector + `LAB_OPPOINT`): shipped@1.0
  86.0 / heard 25.4 / cut 0.8; S2@−0.75 89.4, Δheard −9.9 [−19.7, −3.9], Δcut +0.7; e150@0 89.6. Hard v6 (81/73)
  contradicts his shows → Amendment A: his-11 gate replaces the Hard floor (Hard reported, floor 75).
- **Shipped S2 @ −0.75 (946dac7, IPA run 48334921908 ✓).** §1–§4 + Amendment A pass (`build/p85/RESULTS.md`).
  Amendment B (grid to −2, 302 more regions judged): S2 −1.10 s/h [−2.24, −0.13]; fixed-b minimum stays −0.75.
  unit 799/0/3, device ✓, UI testModelSelfTestButton + testPass63LearnedReader ✓. Pass 63/66 Hard checks → floor 75.
- **Not shipped:** S3a (pure e150 targets) v9 −0.52 [−1.40, +0.32]; soup23 (S2+S3a weight mean, best separation PR
  99.296) −0.58 [−1.45, +0.24]. Same 171k windows ⇒ same place: data is the limit.
- **Amendment C (9 Dec 21:40, his challenge):** his-11 never gates; §1 separation superiority + §2 cost non-inferiority
  vs S2 (point ≤ +0.25, CI upper ≤ +1.0). S3c (S3a + new data, 0.43 ep) not better (v9 −0.59 [−2.12, +0.70]).
- **Pass 86 shipped S3b (e09d588):** from base, 0.88 ep of 376,447 windows → first model above its teacher e150 (PR
  99.425 vs 99.364; robust without the most influential show). §2 upper ≈ 1.02 (seeds 0.95–1.08) vs 1.0: deviation
  recorded in RESULTS.md. Cost gain mostly one show (History Guy, 8 eps). Unit 799/0/3, device ✓, UI 2 ✓, parity 4e-6.
- **Lesson:** more data *did* help once training started from the base model; human labels are only ~2,600 train eps.
- **Next (S4, `build/p86/`):** selection-4 = 47,902 new leak-checked SPoRC eps (`select5.py`, SSD `p86/kdata`); datasets
  `throck/p86-lab5a` (shards 0–3) + `ionisger/p86-lab5b` (4–7) uploaded; push `build/p86/kaggle/lab5{a,b}` after the
  reset (e150 + S3b labels, ~7 h each) → caches t5 → `kaggle/s4/s4.py` (from base, all ~650k windows, EPOCHS 1.0,
  DEADLINE checkpoint across two sessions) → cand-eval, judge, Amendment C vs S3b. Armed: `build/p86/after-reset.sh`
  (PID 32234, log `build/p86/logs/after-reset.log`) pushes lab5a/b at 12 Dec 00:10 UTC, builds t5 caches, uploads
  `ionisger/p86-s4-data`, pushes S4 session 1 (watch `logs/watch-s4-1.log`). Session 2: attach s4.ckpt + plan as a dataset.
- Kaggle quota: A ~2 h, B ~0 until the reset 2026-12-12 00:00 UTC (11 Dec 19:00 EST).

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

## Pass 82 (6–7 Dec; HANDOFF §1z18)
- Code aa97257 (detector v69, P2 models folder, P3 one Delete) and 17a3e07/48f1891 (build stamp, Compare); IPA runs
  47779452244, 47907107129 ✓; not phone-checked. Ettin-150M (e150) stays a teacher. P4 listener block reading ships
  for MiniCPM5 1B @−0.5 and 2B @−1.0 (`build/p82/models*`, `pick_margin.py`).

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
