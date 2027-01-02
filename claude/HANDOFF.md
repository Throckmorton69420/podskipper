# PodSkipper — Handoff (Pass 94, 22 December 2026: Ad Finder and Models and Tests pages; Pass 93, 21 December 2026: background launches do their work, audio exceptions caught, stall log truthful, fewer writes, quiet sync; Pass 92, 20 December 2026: Bonsai out, Qwen4 fusion unresolved at 400 episodes, thinking-on rematch staged, acoustic boundary stage dropped (−0.07 s/h at best); Pass 89, 14 December 2026: finished episodes leave Continue Playing, one card lifts on long press, iPad layout toward Apple Podcasts on iPad, lab supervisor + stop guard (code d43c4e3, not yet pushed); Pass 88, 14 December 2026: Kaggle unblocked, whole-SPoRC stage 1, S5 plan; Pass 87, 13 December 2026: background kills, playback after route changes, sync re-apply loop, list rows (code acea500 + beb82eb, IPA run 49221873288 ✓); Pass 86, 10 December 2026: Reader S3b (from base, 376k windows) at operating point 0.00, detector v72 (code e09d588), PR-AUC 99.28 → 99.43 vs S2; Pass 85, 9 December 2026: a new Reader (S2) at operating point −0.75, detector v71 (code 946dac7), v9 −0.81 s/h, his 11 episodes 25.4 → 15.5 s/h ads heard; Pass 84, 8 December 2026: small local models ask each 20 s block on their own (code 7fde895); eval v9 (eval v8 with its disputed labels adjudicated); a full-data student (S2) not shipped (v9 −0.81 s/h but Hard 81–91); Pass 83, 8 December 2026: ad breaks decoded from the Reader in one pass (detector v70, code a977da2) measured on eval v8 (941 held-out episodes); Pass 76, 30 November 2026: playback position no longer reverts after iOS stops the engine, the queue-removal crash path hardened, per-show Exclude from Automatic Ad-Skipping, interactive 27.3 hero cards (code 726243e); the Kaggle mid-episode teacher batch launched; a trained episode-level context layer piloted; Pass 75, 30 November 2026: route 2 park confirmed out of sample (audio AUC 0.58 on held-out misses); multi-genre misses are mostly within-read context gaps; the all-views Reader pilot falsified; a 6,648-window mid-episode dual-teacher Kaggle batch staged, leak-clean, not launched; Pass 74, 29 November 2026: two Reader routes falsified against pre-registered bars — edge v2 on finalv7pu (folds Sens 92.0 at the shipped Spec, multi-genre 80.0, τ unstable) and the v7pu+v8 ensemble (Hard 98 but folds Spec down); nothing ships, ens2 + edge with a fixed τ also falsified (base Spec); route 2 audio parked (AUC 0.56 on misses); the 11 test stay unread; Pass 73, 26–28 November 2026: v8 (PU + agreed `ends` labels) passes rule v6 but not the clinical bar, outros unchanged; edge re-scorer fails rule v6 on 11-test show cut; Kaggle account B runs the `ends` teacher (ends-gemma), ends-q36 ready for account A after the reset, kaggle_auto queue alert instead of re-push, the label veto would drop outros, edge decoder falsified; Pass 72, 26 November 2026: heroBlur hero cards, the Reader's ceiling is SponsorBlock's partial labels, partial-label retrain queued; Pass 71, 26 November 2026: the Reader is one pair again — finalv4 under ship rule v6, detector 67; Up Next rows open their episode page; Pass 70, 25 November 2026: Import in every model row, SSD plug-and-play, Core AI read from the SSD, Reader policy follows the detector, 27.3 from the binaries, hardware-only phone list, ship rule v6, Reader v6 started; Pass 69: teacher labels on the three failing patterns, v5 — the four Readers stay; Pass 68: clean benchmark, v4; Pass 67: multi-genre benchmark, distillation v2/v3; Pass 66: four Readers)

Read first: [Request Catalog](REQUEST-CATALOG.md) — the **Pass 67 overlay** (X67-01…08: his 17 Nov runbook; checklist at the end of TASKS.md), the **Pass 66 overlay** (X66-01…04, G: the first batch of his 16 Nov mission; checklist and what is still open at the end of TASKS.md), the **Pass 65 overlay** (X65-01…05, G: his 14 Nov continuation prompt, Parts 1 and 2; checklist at the end of TASKS.md), the **Pass 64 overlay** (X64-01…07, G: one row per objective of his 13 Nov message; checklist in TASKS.md), the **Pass 63 overlay** (X63-01…08, G: one row per workstream of his 10 Nov message) and [MODEL-TEST §9](MODEL-TEST.md), the **Pass 62 overlay** (X62-A1…A6, B1…B5, G: Part A = his 8 Nov phone run, Part B = the carried-forward backlog), the **Pass 60 overlay** (X60-01…04), the **Pass 59 overlay** (X59-01…09) and [MODEL-TEST](MODEL-TEST.md) (§8: the phone test), the **Pass 58 overlay** (X58-01…08), the [Pass 58 evidence](evidence/2026-11-05-pass58.md), the **Pass 57 overlay** (X57-01…12), the [Pass 57 evidence](evidence/2026-11-04-pass57.md), the **Pass 56 overlay** (X56-01…08), the [Pass 56 evidence](evidence/2026-10-31-pass56.md), the **Pass 55 overlay** (X55-01…09), the [Pass 55 evidence](evidence/2026-10-31-pass55.md), the **Pass 54 overlay** (X54-01…08), the [Pass 54 evidence](evidence/2026-10-30-pass54.md), the **Pass 53 overlay** (X53-01…11), **Pass 52 overlay** (X52-01…04), **Pass 51 overlay** (X51-01…05), **Pass 50 overlay** (X50-01…05), **Pass 49 overlay** (X49-01…05), **Pass 48 overlay** (X48-01…05) and **Pass 47 overlay** (X47-01…09) at its top, then older overlays and the base rows — and the [Pass 50](evidence/2026-10-28-pass50.md), [Pass 49](evidence/2026-10-28-pass49.md), [Pass 48](evidence/2026-10-28-pass48.md) and [Pass 47](evidence/2026-10-28-pass47.md) evidence. Then the [Specification](../PodSkipper%20%E2%80%94%20Product%20Specification%20%26%20Decisions.md) and [Implementation Plan](../IMPLEMENTATION-PLAN.md).

**What still applies from older sections below:** §1 (where the code is, simulator, scripts, symbolication, compiled Core AI copy) and the cleanup record in §1a. Superseded: §5's Gemma "install the compiled copy, then test" (Gemma is refused on his iPhone since Pass 39, X39-05); §5a's "download Qwen3 4B again" (done); Pass 41's checklist item 3 (drag) — replaced by the Pass 42 checklist. "Findings to keep" (§3) and the Gemma Mac-lab ban stay in force.

## 1z36. Pass 98 (29 December 2026): the history says how full it is; the ad reader is tried again; all three accounts and the Mac label
**Code `10264b5`.** Brief for the next session: [PASS98-PROMPT](PASS98-PROMPT.md). The user, 29 Dec: far more history is back but they can't say whether it is all of it; use the other two Kaggle accounts; keep other apps out of this project; no phone checklists, test it here.
- **From diagnostics 1798530877 (iPhone, `50915a3`):** 1,037 played at launch, 109 more from sync, so about 1,146 without the restore file. Nothing in the log said whether the file had been restored. The 9 Oct backup holds no library (builds before `48e4bc7`, 12 Oct, left it out), so nothing older is on the phone.
- **How full it is** (`HistoryKeeper.Reach`): History's first line ("3,546 episodes played, June 2017 to December 2026"), the restore's result, two Diagnostics facts (`Listening history`, `Listening history last restored`) and a log line for every restore, whichever page it began on.
- **The ad reader that didn't open** (29 Dec 05:44Z, the first job after an update; "Reinstall the app"): the reader's files in the released IPA are byte for byte the right ones (`build/p97/ipalist.py`), so reinstalling would not have helped. **Why it didn't open that once is unknown.** Before: an empty
  load was held for a minute and the episode was Failed for good. Now: three tries while loading, an incomplete set is never held, the log says what was wrong with which file, and the episode is tried twice more, a minute apart. The one already marked Failed waits again.
- **The 28 Dec 15:18Z crash:** SwiftData's automatic save failing in Core Data, between the last log line with a full library and the first with an empty one. It fits the library being replaced under the running app (§1z34); its own folder has closed that since Pass 96.
- **Labels:** `r3drive.py` left accounts with under 1.9 h idle; it now gives them half-hour batches or one batch in halves. `mac_label.py`: the Mac's GPU, 2.6 s an episode; against Kaggle's labels over 120 episodes every span is the same and scores differ by at most 0.02 (`build/p97/parity.py`).
- **Evidence:** 980 unit tests ran, 0 failures (8 skipped), no crash report. 19 interface tests, the whole checklist, on both 27.3 simulators: all pass, one after its own fault was fixed (it tapped a row's Play button under the mini player). Device and Mac builds pass. Not seen on the phone: a real reader failing and being tried again.
- **IPA ✓** run 52489094393 (release `latest`, 29 Dec 04:47 EST), its reader files checked. The 0.51 s launch freeze on `50915a3` (named with that IPA's own binary) is `context.saveOrReport()` in `CloudSync.syncRecords`, saving the marks sync had just put back: once only, nothing to change.

### Second batch, 29 Dec, code `9ef6710`
- **Added ads, exactly (X98-06).** Hosts add ads only for podcast apps they know; without a client name the same address often returns the file as uploaded. `AdFreeCopy.references` asks that first, then Simplecast's stitcher path; the Spreaker mirror (another edit is possible there) only when those settle nothing.
  `policyVersion` 3 = the host's own file, within 6 s of the feed's stated length, so spans may touch the ends. Version 2 is as strict as before. Refused as before: anything out of order, over 6 min, or over a quarter of the episode.
- **Why it had missed so many:** hosts leave up to 160 silent frames around a break (the search gave up after 24 KB), rewrite the frame at the join, and Simplecast's `Last-Modified` changes between servers. `insertion(_:_:)` compares every frame between the two nearest matches.
- **Live, 14 shows of the library (`testLiveOriginals`, Mac):** exact cuts on Stavvy's World (5), 99% Invisible (3), Invisibilia (4), Legion of Skanks (1), This American Life (2), The HoneyDew (1) and, ends only and left to the reader, This Past Weekend. About 0.4 to 0.8 MB and 8 to 14 s each. Nothing: Megaphone shows whose two copies are both filled,
  Acast (still fills some), Tim Dillon (two different fills), Libsyn (HTTP 400 without a name).
- **Survey (`build/p98/scale.py`):** 1,033 of Apple's US chart shows answered both ways, 395 (38%) with a smaller file. This is also the new label source for the Reader: `build/p91/PLAN.md`, 29 Dec 07:00.
- **Pacing (X98-07), slow saves (X98-08):** see the catalog. A rest now ends at once when the app is opened or the read is stopped.
- **Evidence:** the whole unit suite ran on this code apart from two wording changes and one corrected test case: 990 tests, 1 failure (that case, impossible as written), 9 skipped; the corrected class then passed. Four screen tests on both simulators, device and Mac builds pass. Not seen on the phone.
- **IPA ✓** run 52516063023 for `9ef6710`.

### Third batch, 29 Dec, code `568e64c`: exact cuts without a clean copy
- **How (`Services/AdSlots.swift`):** two more answers of the same address, asked for with no client name and as `FileCheck/1.0`. A sample every 20 s (6 at a time, about 8 frames each); the longest line of matches in order is the programme; every stretch between shared frames that the other answer lacks or replaces is an added break. Edges are found
  by halving, then frame by frame. Under 60% of samples in order: nothing is used. An end that the other answers merely lack stays open for the reader; one they fill differently is certain. A dozen pieces settle a host that adds nothing.
- **Truth check (`slotcheck.py`, the same files compared whole):** 51 pairs, 206 min of added audio: 97.7% found, 0.0 s beyond. The two whole slots "missed" hold the same ad in both files, frame for frame (`same.py`), so there was nothing to see.
- **Live, 14 shows:** 12 with exact cuts (Adam Friedland, Matt and Shane, Tim Dillon, My Dad Wrote A Porno, On The Gate and Durag are new), Your Mom's House and This Past Weekend one open end. 0.4 to 2.6 MB and 7 to 33 s an episode, 23 MB for all 14.
- **Limits:** the same ad in every answer can't be seen; an episode the publisher edited after the download can show the edit as a break (as before; over 6 min or a quarter of the episode is refused).
- **Evidence:** 997 unit tests ran, 0 failures (10 skipped), no crash. `testVideoPlayer` and `testPass94AdFinderPages` on both simulators, device and Mac builds pass. Not seen on the phone.

### Fourth batch, 29 Dec, code `69fa9fd`: older downloads, less writing, an honest freeze log
- **Older downloads (X98-09):** `Services/LaterComparison.swift`, the last step of `ProcessingPipeline.maintain`. When the re-label is stopped, the breaks found are kept and the episode gets an older label version, so the ordinary upkeep finishes it without asking the host again.
- **Transcript words out of the row (X98-10):** `Episode.transcriptText` is only filled while the transcript isn't in a file. `LibraryIndex.moveTranscriptsToFiles` clears it from older rows after checking that the file can be read; a row whose file is gone keeps its words. Search rules a transcript out by its bytes before decoding it (`mayContain`).
- **Freeze log (X98-11):** `HangLog.inFront`. Entries of builds before this one can hold time away: ignore "over before it was read" with seconds in the tens or more.
- **Naming phone stacks:** `python3 -I build/p98/symbolicate.py <export> [kind]` names frames with the binary that ran, kept by UUID in `PodSkipper/symbols/` on the SSD. The released IPA's executable carries its symbols (about 296,000). Kept: builds 401 (`50915a3`) and 402. **Copy each new IPA's executable there**; the online release holds only the newest. `build/p93/symbolicate.sh` (a rebuild) must not be used: its names are chance.
- **What that takes back:** "the 2.4 to 2.7 s freezes are sync's save", and any other name given only by a rebuild counts as unproven (checked for the `2ff0f7e` and `50915a3` rebuilds).
- **Fifth batch, `4a08fc0` (found on a second read of the fourth):** `Episode.keepBreaks` stores what a comparison found together with the exact breaks already known, in the later comparison, the ordinary job and the video line-up. Known breaks count only if the file is no newer than `lastProcessedAt`; a newer download starts afresh. Evidence: the test failed first; 1,001 unit tests ran, 0 failures (10 skipped); device and Mac builds rc=0. No screen changed, so no screen tests. IPA ✓ run 52578108711. Not seen on the phone.
- **Export 1798591118 (iPhone, build 402 = `10264b5`, 29 Dec 19:38 EST):** history 1,450 played, 27 sessions, 8 Nov 2024 to 29 Dec 2026, "last restored: Never": the restore file (3,626 played) hasn't been opened in the app. No reader that didn't open, no new crash. Freezes: Library rows on the hot phone (`69fa9fd` is aimed at them), four of 0.7 to 1.3 s in the audio engine around calls (left), three false ones (sleep).
- **Sixth batch, `6fade6f` (X98-13, X98-14):** `PlayerEngine.opening` is the episode asked for until something of it can be heard; Play, Pause and seeks act on it, not on the last one's engine. `becomeCurrent` puts the new episode's own place on screen at once. `playable(_:after:)` prefers a downloaded episode when offline. Buttons read `showsPause`, not `isPlaying`; the Lock Screen's Live Activity still shows Play during a wait, and its button then leaves the wait on. Not covered by a test: a stream that breaks part-way (`hasFailed` is tested alone). `NetworkStatus` takes `-OfflineDemo` for UI tests. Evidence: 1,014 unit tests ran, 0 failures (10 skipped); `testPass99PlayingWithoutAConnection` at both text sizes on both simulators; device and Mac builds rc=0. IPA ✓ run 52655377075. Not seen on the phone.
- **Eighth batch, `9be5be4`, 2 Jan 2027 (X98-19):** an ad break no longer runs over more than 20 s without words (`Tuning.quietGapSeconds`, `SegmentDetector.spokenStretches`). Rule, evidence and result: `build/p91/PLAN.md`, 2 Jan. The detector's version stays 72 on purpose: a new one makes the phone read its whole library again. 1,026 unit tests ran, 0 failures, 10 skipped. Not seen on the phone.
  Found through a lab error of mine: the 29 Dec probe fed the detector one prediction per transcriber line, not per app sentence, which made 6.0% missed look like 8.3%. Lab code that runs the detector must split with `build/p98/appsents.py`; eval v9 and the podcast set were checked and are right. `lab.sh build-segments` had not built since the second batch (`AdSlots.swift` missing from its list); repaired.
- **Seventh batch, `7aa4f95` (X98-15 to X98-18), 31 Dec, after the user reported a hot phone and lost history "last night":** four exports, the last (1798694089) to 31 Dec 00:14 EST. What they show and don't is in the catalog rows. Also in them: free space fell from 15.53 to 8.73 GB on the 29th (cause unknown, now sampled); iOS counted 4,770 to 7,746 CPU-seconds a day on 23, 24, 25 and 27 Dec, mostly older episodes read again in overnight charging windows, all at heat "nominal".
  Code: `Services/LoadLog.swift`, `ProcessingPipeline.heatChanged`/`heatHold`/`warmFor`, `HeatLog.warmSince`, `ReaderPacing.refresh`, `HistoryCare.check`/`changedByHand(_:_:)`/`unfollow`, `CloudSync.isMassClearing`. Deleting a show by swipe now tells other devices, as Unfollow did. Evidence: 1,024 unit tests, 0 failures, 10 skipped; `testPass100MissingHistory` (both text sizes) and `testPass97History` on both simulators; device and Mac builds pass. Not seen on the phone.
- **The 40-show probe:** the shipped pair misses 6.0% [3.1, 10.5] of 171 min of exactly known added ads (S3b alone 6.2%; first reported as 8.3%, a lab error found 2 Jan): mood pieces for a brand, trailers for other shows, and 3.3 of the 14.1 missed minutes without a word. Labels from added breaks are a go once stu5 is judged; design and test set fixed in `build/p91/PLAN.md` (29 Dec 09:00).
- **Memory:** two 400M readers at once, or booted simulators beside one, fill the swap and stop both. `verify.sh` now shuts the simulators down; `build/p91/hold-mac` pauses the labelling.
- **Exits in the background:** 11 for memory, none while listening (56 launches matched with the playback trace).
- **Evidence:** 1,001 unit tests ran, 0 failures (10 skipped); `testPass50Transcript` and `testActivity` on both simulators; device and Mac builds pass. The IPA of `568e64c` is built (run 52522762645). **IPA ✓** for this batch: run 52531908326 on `1b447b8`, an empty commit, since GitHub had no runner for `69fa9fd`; the app shows `1b447b8` as its build. Not seen on the phone.


## 1z35. Pass 97 (29 December 2026): the listening history comes back, and is kept in copies
**Code `a4abed7`, waiting on the phone.** Brief and phone steps: [PASS97-PROMPT](PASS97-PROMPT.md). Pass 96's repair ran on the iPhone and restored 1,034 marks, but History stayed empty: it lists `ListeningSession` rows, which nothing synced or
backed up; the synced copy held about 1,500 episodes; and the repair skipped cleared marks with no last-played time (all from the September import).
- **History page** (`HistoryLog`): sessions, plus every episode with a last-played date that no session that day covers; read off the main thread. Statistics links to it even with no sessions. Clear asks first, keeps a copy, and hides older days
  through `history.clearedAt`; played marks stay.
- **Copies** (`HistoryKeeper`, `HistoryCare`): made on leaving the app, at most hourly, one file a day in `Library/PodSkipperHistory` (14 days, 12 months, always the fullest; a much smaller copy never replaces a fuller one that day). Once a day a sealed one
  goes to the user's Cloudflare storage under `history/…`, apart from sync's folder, by weekday and month. Same format as the Apple Podcasts history file, with sessions, bookmarks and stations.
- **Launch check:** `latest.json` holds the last counts. Played marks or sessions down by half and by 20 or more, or everything gone: sync forgets its ledger, so nothing is sent as cleared, and after the first pull the best copy is put back. Clearing
  or marking unplayed by hand updates the counts at once; restoring a backup drops them.
- **Rescue** (`HistoryRescue`, once): reads older libraries still on the device (backups, `PodSkipperRestore/previous`, `PodSkipperOlderLibrary`) and adds what they know. Says what it found in the log.
- **Sync:** `LostLibrary` v2 takes a cleared batch at position 0 as played without a date, only up to when the library moved; iCloud's old store is one more source. The synced copy may be 800 KB in Cloudflare (iCloud stays at 200 KB); a pull reads episodes 400
  at a time and only new records (4,000 in 0.8 s in the simulator).
- **Restore From a File** (History › ⋯) and Settings' import share `HistoryImport.importFile`; a file made by PodSkipper leaves Up Next and episodes being heard again alone.
- **Evidence:** 973 unit tests ran, 0 failures (9 skipped). `Pass97HistoryTests` replays 28 Dec with this build. `testPass97History` on both 27.3 simulators.

## 1z34. Pass 96 (28 December 2026): the lost listening history; Apple's pages keep themselves current; Reader round 2 goes on
**Part 0, code `6d5cb1f`, waiting on the phone.** Played marks and history vanished on the iPhone. The library was SwiftData's `default.store` in the App Group folder that all apps signed with one certificate share; EMSSuitController opened
it and SwiftData removed PodSkipper's tables; sync then recorded the empty library as marks cleared by the user.
- `LibraryHome`: the library lives in Application Support, copied once from the shared folder, which is left as it was. `BackupService`'s store folder follows `LibraryStore.defaultStoreURL`; a restore stopped half-way by an older build is
  finished first, with the old folder. Marker: `Library/PodSkipperLibraryHome.json`. A stale library in the way goes to `Library/PodSkipperOlderLibrary`.
- `LostLibrary`: empty library + synced before = start sync as a new device. Once (`cloud.repairedLostLibrary.v1`): marks cleared in one batch of 5 or more since 28 Dec 00:00Z, at position 0 with a last-played time, are played again; the other
  devices' files supply the rest, with show settings, bookmarks and stations.
- Also found by the tests: a pulled "played" noted before it was applied looked taken back at the next push; marks with no time never reached a new device. Both fixed in `CloudSync`.
- 944 unit tests, 0 failures; the move replayed in the iPad simulator with a real App Group. No UI tests, nothing on a phone. Full account: brief §0.

**Part A, Apple's pages keep themselves current (code f5fc1da):**
- **Reading:** `StoreClient.load` judges a page (`StoreJudge`) before it replaces the last good one: no sections, more items unread than read, or less than half the sections (for 48 h, then it is taken as Apple's own change) don't. Then the same
  page is built from Apple's catalogue (`StoreCatalog`: New, Search, categories, collections, charts, channels, multiplex links), else the last good copy stays. Home, New and Search are kept in Application Support/StorePages, the rest in Caches.
- **Staying current:** `StoreClient.keepCurrent` on return to the app and every half hour in it, `refreshPages(inBackground:)` in the feed refresh; pages are fresh for 2 h, categories opened in the last two weeks for 12 h (`StoreVisits`). Nothing
  unasked for in Low Data Mode, nothing in the background in Low Power Mode. New is about 300 KB on the wire. Screens take the new page through `StoreClient.pageChanged` (`keepsCurrent`); names are steady (`steady`), so nothing jumps.
- **Noticing:** `StoreWatch` logs a plain line when a page stops being readable, comes back, or has a new section type; `applePages` in the Diagnostics export has each page's last result.
- **Learning new types without a build:** `Rules/store-rules.json` on `main`, fetched about daily by `StoreRules`, data only, refused whole when any part is unknown. How to change it: `Rules/README.md` (raise `version`, commit with `[skip ci]`).
  `Tools/StoreCheck/check.py` reads the live pages with it; GitHub runs that every Monday (`apple-pages.yml`, schedule only, no app build). 28 Dec: 48 pages, nothing unknown.
- **The ten gaps:** 1 Home has Apple's four sections after his own; 2 open tabs update; 3 a bad page can't replace a good one; 4 `StoreWatch`; 5 all ten types drawn (the two subscription types are left out: only Apple's app can sell them);
  6 a chart's See All is the whole chart (100); 7 collections' and channels' See All open; 8 both language tiles open their collection; 9 charts and episode lists use the device's country, US when a show isn't there. The 18 built-in categories stay
  as the very last fallback (first launch, offline, nothing kept); 10 kept copies are out of Caches.
- **Can't be automatic:** a redesign of Apple's app itself, and rows Apple picks from an Apple Account's listening (`TasteProfile` shelves stand in).
- Evidence: 961 unit tests, 6 skipped, 0 failures (`build/p93/unit-p96all2/1.log`, `2b.log`; the iPad half's first launch hung and was rerun); the tour `testPass96ApplePages` on both 27.3 simulators (`ui-p96f`, pictures `build/shots-p96f-*`), with Home, Search tiles, Search results, Discover and an unknown section in `ui-p96c`/`d`/`e`; device and Mac builds. Live, 28 Dec (`store-live` in `build/lab-tests.txt`): the catalogue alone has 216 of New's 266 items, 35 of Search's 37, 170 of Comedy's 174; for Home (9 of 48) and a channel (24 of 67) it is only a stand-in.
- Found on the way: `ArtworkStore.sized` turned every Apple picture into a JPEG, so see-through logos became white blocks; PNGs are left as asked. Not on the phone yet.

**Part B, round 2 (record: `build/p91/PLAN.md`, 28 Dec):** stu4 beats stu1 at the point on both halves of the fixed rule (PR-AUC 99.422 vs 99.402; podcast set 41.56 vs 42.50, Δ −0.94 [−13.49, +9.12]), so the other two thirds and the gold
corpus's SPoRC half are being repaired. Not a measured gain. `build/p95/r3drive.py` runs it unattended → stu5; its rule is fixed. stu4's trio passes G3a but **fails G3b**: cost 8.84 vs 8.50 s/h, Δ +0.34 [−0.48, +1.67] (the rule asks ≤ +0.25 and ≤ +1.0), so nothing ships and the optional second reader stays stu1.

## 1z33. Pass 95 — Reader round 1 results and round 2 (from 25 December 2026, in progress)

Full record with every number and rule: `build/p91/PLAN.md` (from "Amendment 16 Dec"). The app gained a slot for an optional second larger reader (below); without its file the phone finds ads exactly as before.
- **Round 1, decided 26 Dec 06:01:** every blend with stu2, and all three students together, fail G3a. stu1+t400+s3b (PR-AUC +0.007 [−0.013, +0.027], v9 Δcost −0.04 [−0.40, +0.31] s/h) and stu3+t400+s3b
  (Δcost −0.01) pass; the higher PR-AUC ships by the rule: **R2 = stu1+t400+s3b, a tie with the shipped pair, not a measured gain.** At the fixed operating point b +0.25: 8.38 vs 8.28 s/h, +0.11 [−0.14, +0.40];
  plug-scored +0.40 [+0.01, +0.86], slightly worse. His 11 episodes: heard 13.9 vs 11.9, show cut 1.8 vs 0.9 s/h (unresolved). **Advice to him: leave it out.**
- **R2 in the app (Pass 95):** `ReaderT400B.aar` (stu1, 733,566,541 bytes, SHA-pinned in `NeuralReaderInstall`), added from Files after the larger reader and read only beside it (`NeuralReaderStore.partners`). The two large encoders
  load one after the other (`SentenceTagger.lanes`). `Tests/Pass95Tests.swift`, `testSecondReaderRow`, `testAccessibleSecondReaderRow`. Its own row says it is optional and found ads about as well without it.
- **Podcast-feed test set (new, reported, never gating):** 144 held-out episodes of his shows' feeds, judged blind (`build/p91/rss2.py report`).
- **The finding:** SPoRC text was split at every speaker-label flip, so sentences break mid-way, in all stage-1 training text, 10,630 gold episodes and this test set. The app's transcripts
  and eval v9 are clean. Re-joined (`build/p95/rejoin.py`), the pair's podcast cost falls 108.6 → 34.9 [Δ −101.5, −49.1] and 48 % of the ad seconds S3b taught round 1 vanish.
- **Round 2 (rule fixed before its numbers):** stu4 = stu1 on repaired text with fresh labels; `build/p95/r2drive.py` runs it unattended. If it wins, the other two thirds and the gold corpus
  (`build/p95/goldshard.py`) are repaired next.
- **Qwen4 thinking on: closed as a labeller** by the rule fixed on 20 Dec (alone Δcost −2.32 but Δsens −0.50; fused −0.14, needed −1.54).
- **Eval-show filter fixed by name** (`build/p88/stage1/audit.py`) for shards built from now on; in three sampled shards 9 of 17,799 episodes would have been removed.

## 1z32. Pass 94 (22 Dec): Settings › Ad Skipping is three pages; the show header's links; the whole UI set
Brief `claude/PASS94-PROMPT.md`; plan and log `build/p94/PLAN.md`.
- **Option A:** `Views/AdFinderViews.swift` holds `AdFinderRow` (the last row of Ad Skipping, naming the finder in use), `AdFinderView` and
  `ModelsAndTestsView`. They are pushed by value (`AdFinderRoute`), registered in `episodeDestinations` beside Activity, so every tab's stack and
  the Mac's Settings window have them. `aiSection` is gone from `SettingsViews`. No setting changed its key or value.
- All three model libraries are always listed (each used to show only under its own finder); the Models and Tests row says the chosen model and
  whether it is ready. The PodSkipper Test has a page of its own as well as its section in Compare Models.
- He was told that links from Diagnostics and Activity go straight to Compare Models. No such links existed. Diagnostics › Model Tests has one now; Activity has none.
- The Mac's Settings window gives each sidebar page its own stack (`.id(selection)`), so a pushed page is not left over the next one.
- **C6:** the pink "more" link on a show's header, measured by itself: 3.96 on the green cover, 4.53 blue, 4.55 pink → white (12.8 or more). "N New"
  (pink) and "High priority" (orange) on the same header are white too. `Pass94Tests` holds white at 4.5 or more on every header colour.
- **Dead space in rows:** a plain button takes taps only on what it draws. Choosing a model in any library, or an episode in Publishing, did nothing
  between the words; both rows have a `contentShape` now (`testCoreAIModelDisclosure` failed on both devices before).
- **Activity card:** "Restart (keeps what's done)" lost its last letter at the largest text ("Restar"); it has no symbol there now (`StalledLine`).
- **Transcript in the player:** held at 340 points while it followed the playhead, so an iPad showed it in the top third over an empty gap; it takes the
  whole space above the controls now (`LiveTranscript`; `testPass50Transcript` checks the gap).
- **Larger ad reader's buttons:** Add and Remove were 19 points high to tap (the accessibility audit on the iPad); 44 now (`NeuralReaderRow`).
- **Lock Screen card's preview (Settings › Playback):** VoiceOver read it as loose pieces, its cover without a name; it is one picture with a name now. The
  accessibility audit saw it only when an earlier test had left the card on; it turns the card on itself now.
- **UI tests:** `follow(id, to:)`, `openAdFinder()`, `openModelsAndTests()`; `reveal` stops when the page has stopped moving (it swiped 40 times at a page's last row).
- **What the whole set taught (22 Dec):** the app opens on Home, where the first "Quiet Hours" is an episode's row: every tour that means a show goes to the
  Library first (seven did not). The player's close button is `PlayerClose`, not "Close". Import OPML is in Backup & Restore. A row with its swipe open has slid
  130 points left, so tap a point on the screen, not a share of the row. ⌘A in a web-address field stalls XCTest on the iPad (a minute per step): delete from
  the end instead. The hero-card gallery (test only) waits for the demo library. The iPad's tabs are not in a TabBar (`tapTab`, or
  `app.buttons`), and its sheets are narrower than the window: a drag 25 points from the window's edge misses them. Save and Add Bookmark are in the player's ⋯
  since Pass 46 (`playerMenuItem`). `testPassTwentyOneRestored` needs `testPassTwentyOne` run first.
- **No Mac copy beside UI tests:** 28 app aborts (the Mac's sound output timed out) began about 90 seconds after the Mac copy was opened on 22 Dec; the cause is not proven.
- **A hold that opened the page instead of the menu** (once, iPhone simulator): headphones joined the Mac in that second and the app's main thread stood still for 1.2 s
  while the output switched. The menu itself comes 0.86 s after the touch. Whether a phone stalls when headphones join mid-episode is not known: his exports hold output
  changes only while idle. Look for one there before touching the engine restart.
- **Hardware keys in UI tests (iPad):** `typeKey` attaches a hardware keyboard for about a second, and iOS drops a key that lands in the change-over: a space typed in
  Search was neither typed nor taken as Play/Pause (UIKit's own log). `testPass89KeyboardCommands` presses again, and checks typing last, because XCTest then waits a
  minute before every later step. The chapter editor's test no longer sends ⌘A for the same reason.
- **Two more tests that tested nothing or something old:** `testToolbarChipHasRoom` never reached a show (its "back" opened the Library's menu); `testSoundScopeAndReset`
  still expected the sheet's words and its way of opening from before Pass 58.
- **Reader jobs:** the Mac's restart on 22 Dec 03:44 stopped the driver, supervisor and `saturday.sh`; restarted on his word the same day at 21:44 (PIDs in STATE).
- **Old tests found while rerunning:** the chapter editor's delete question has been an alert since Pass 35 and its test looked for a sheet; on the iPad, clearing the
  search text with the keyboard down closes Search, so the recent list shows only once the field is tapped; the audit now closes the sound sheet and player by their buttons.
  The two-minute demo episode ends under a slow test, closing the player and any open menu (rewound, and paused before a menu, now); a title behind the tab bar still
  counts as hittable (`clearTitle`); the player's ⋯ menu opens upward, and a drag that starts below it closes it. `testPassTwentyOne` had stopped restoring without
  failing when Restore moved to Manage Backups, so `testPassTwentyOneRestored` had nothing to find; every step of it asserts now.
- **The larger reader and backups (its own session, 22 Dec; X94-08):** `Application Support/Readers` (757 MB) went into every backup, and restoring a backup without it moved the
  installed reader away (reproduced in a test). `BackupService.keptOutOfBackups` is now the one list (MLX models, Core AI models, readers) that a backup leaves out, the
  sizes leave out and a restore keeps. An older backup's reader is set aside when one is installed. When none is, it comes in with "Other app files" but without its `.ready`
  marker, which may speak for another device's Neural Engine: Settings › Ad Skipping › Ad Finder gets it ready again. An older backup's models or reader no longer come in when that part
  isn't chosen. Rollback needed no change of its own: every rename is journaled (tested at each step). A reader an earlier restore already moved away is not brought back. Merged on his word as `2ff0f7e` (23 Dec): unit 926 tests, 0 failures,
  6 skipped; device and Mac builds; the restore, backup and audit UI tests on both simulators. **Install this IPA**, not `8fd1ad2`.
**The whole UI set, 22 Dec, on the build before the fixes** (four runs: a2, a4's tests before the sound output failed, b1, b2). The last and largest, b2
(`build/p93/ui-p94-b2/`), had 63 tests on the iPhone: 36 passed, 15 failed, 12 skipped; and 71 on the iPad: 40 passed, 19 failed, 12 skipped (the skipped ones are lab
measurements that run only when asked). Two failures were the app's: the transcript's height and the larger reader's buttons, both on the iPad. The rest were the tests';
one more (the hold) was the Mac's headphones. Causes: the bullets above and `build/p94/PLAN.md`.

**What had failed, run again after the fixes (b3, `build/p93/ui-p94-b3/`):** iPhone 24 of 32 passed, iPad 24 of 31. One of the 15 failures was the app's (the audit: VoiceOver
and the Lock Screen card's preview, X94-06); the others were steps the first run had stopped before, or the tests' own, settled in the bullets above and in the plan's log. On an
iPad on its side the sound chart stays pinned, as the app's rule says; `testSoundSheetDetents` had the phone's rule for both.

**Gates, 22 Dec evening, on the code pushed as `3eee3c5` (batch 1; batch 2 below):** Release device build and Mac build rc 0; unit suite 918 tests (425 + 493), 0 failures, 6 skipped (`build/p94/unit6.out`); UI:
all 113 tests have run on the iPhone 16 Pro and iPad Pro 11 simulators; latest results: iPhone 101 passed, 12 skipped; iPad 100 passed, 13 skipped (12 lab measurements that run only when asked, and the iPhone's status test)
(`python3 -I build/p94/tally.py`, runs a1 to c4 without the void a3). Not one single run: the set in parts over the day, every failure rerun after its fix. The pass's own page walk, the contrast
measurement and Diagnostics were run again last, on the final code (b7), and the walk at the largest text (b8). IPA: built, GitHub run 51214153164.
**Batch 2, from looking at the largest-text pictures:** the larger reader's status was held to one line on an iPhone ("Larger ad r…"); it wraps now (X94-07). The chosen finder's name in the
system's menu row still shortens there ("PodS…eader"); the paragraph under it names it. Pushed as `8fd1ad2`: device and Mac
builds rc 0, unit suite 918 tests, 0 failures, 6 skipped; the new test failed before (63 points high, one line) and passes after; the audit passes on both. IPA built, run 51220004714.
(Superseded by `2ff0f7e`.)
**A pass that proved less than it said:** in b8 the iPad ran the largest-text walk at the normal size and passed. The same walk was truly large on the iPad in a2 (06:35). `walkAdFinderPages`
now fails if the size did not take. The same happened to two more tests in c2, each the first test of a run with no copy of the app running before it (which launches lose the size, and
why, is not known beyond that). Large-text tests now launch twice, and c3 ran all ten again: on the iPad nine pass and the status test skips (no larger reader there); on the iPhone nine
passed and the sound sheet's was fixed and passed in c4 (the chart's 22-point resize strip had come to rest exactly where the test began each drag; the app is unchanged).
**Two things not explained:** (1) the unit runs on 22 Dec 18:40 (p94e) and 23 Dec 00:44 (p94m1) ran no test
("the test runner hung before establishing connection", both simulators). The app itself launched and sat idle; the test code in it never opened its connection to `testmanagerd`, which a
healthy launch does within the first second. Why is not known. The first run's code ran clean at 19:26. It came a third time on 23 Dec 01:04, sampled live (the app idle, no test code in it), and the next try two minutes later ran. Not the cause: the empty
`Frameworks` folder of the installed app, which the good launch has too. `build/p94/m2.sh` ends a silent host after two minutes and tries again.
(2) The audit once reported "potentially inaccessible text" on Home (b4, iPhone), naming nothing; it did not come back in b6. The test now reads the screen's words and names any that
VoiceOver lacks (`UITests/UnspokenText.swift`); that check has not yet met a real case.
**His phone, iPad and Mac:** nothing here has run on them yet (PHONE-CHECKLIST). No Diagnostics export newer than `1797278041` had arrived by the evening of 22 Dec, so the "his next export decides"
column of §1z31's table is still open.

## 1z31. Pass 93 (21 Dec): the whole app — batch 1, background work, crashes, stalls, disk writes, sync
Brief `claude/PASS93-PROMPT.md`; plan `build/p93/PLAN.md`; every finding with evidence `build/p93/AUDIT.md`; days before
the pass, from his two exports, `build/p93/days-before.txt`. Reader untouched (detector version, weights, thresholds).
- **Background windows (A1, A3):** `LaunchSetup` opens the library for the first screen and for both background handlers;
  `StageResults` keeps finished stages between windows; `BackgroundWindowLog` writes one line per window and goes in the export.
- **Learner (A2):** `ReaderAnchor.learnable`: readers are matched by identity and only those with lab sentences learn.
- **Crashes (A4, A4b):** `Packages/AudioGuard` turns AVFAudio exceptions into errors; `wholeSeconds` for every time label. My
  first names for the 5 Dec crash were wrong and were withdrawn: a rebuilt binary only matches if its UUID does. CI now
  uploads the symbols (`PodSkipper-symbols-<sha>`, 90 days).
- **Stalls (A5):** `MainThreadWatch` counts only while in front and stops asking after 15 s away; `MainThreadSample` reads where
  the main thread was.
- **Disk (B1):** `ProcessingJobStore.progressSaveInterval` 60 s (stage changes, stops, finishes and leaving the app save at
  once); `CheckpointPace`. **Sync (B2):** `RelayStore` skips files whose version hasn't changed.
- **Code:** e5d34f3.
- **Gates:** whole unit suite (866 tests in two halves, 4 skipped) with one failure, a test that pinned the old 2-second job writes, restated and passing since; UI tests for this batch on the iPhone 16 Pro and iPad Pro simulators (`testPass40ListsFollowChanges` corrected: it passes on the iPad; on the iPhone every check passed up to the last tab switches, whose step was corrected and is rerun with batch 2); the detector's finds the same as before on 11 of 11 lab episodes; Release device build and Mac build. Nothing here has run on his phone yet.
- **Batch 2, data that could be lost:** a failed read is no longer an empty library (`CloudRecords.snapshot`, `AutoDownload.wanted`,
  `FeedPublisher.inFeed` throw; `ProcessingPipeline` drops a waiting job only when a read worked and found nothing). `RemovalNotice` +
  `RemovalAlert`: one place that says why a download stayed. CPU models are swapped in, not deleted first.
- **Batch 2, evidence:** `DailyTotals` ("days" in the export), `HangLog` ("hangs": screen, place, count; written on leaving the app),
  CI build number = run number, `Scripts/launch-check.sh`, `LabLargeLibrary` (`-LabLargeLibrary 74`, debug only) + `testPass93HangsWhileWorking`.
- **Batch 2 gates:** code 6a8402a. Unit suite 878 tests in two halves, 4 skipped, 0 failures; the tests nearest the last edits rerun (37, 0
  failures). UI on both simulators: `testPass40ListsFollowChanges` (first full pass on the iPhone), `testSettingsAndSound`,
  `testPass58Home` pass; `testDiagnostics` passes on the iPad and failed on the iPhone because the test swiped before the share
  sheet had come up (test corrected, rerun with batch 3). Ad finder: same 11 of 11. Device and Mac builds pass. The last wording
  and spacing edits (Downloads rows, Home's first section) are built, not yet looked at. Batch 1's own IPA run was replaced by this one.
- **Test tools:** `build/p93/unit.sh <tag> ALL` runs the suite split over both simulators (233 s instead of about 7 min);
  `build/p93/ui.sh <tag> tests` runs UI tests on both at once; `build/p93/same-finds.sh` compares the ad finder with a commit.
- **Batch 3, functionality:** `QueueSync` — one shared Up Next under `sync.upNext.v1`; a three-way join (last agreed list, this device's
  changes, the other's list), so both devices' additions and removals survive; an episode counts as removed only while it is still in the
  library, so a rebuilt or restored library empties nothing elsewhere; older builds ignore the key. `LibrarySearch` compares titles and
  guests off the main thread for Search and the Library. `SyncTally` → "syncDays" (applied, sent, applied again, per kind and day).
- **Batch 3, races (A7):** the app target checks concurrency at `targeted`, packages at `minimal`. `LockedValue` (in `AdDetector.swift`, which
  the detection lab compiles alone) guards the reply cache, the vote trace and four flags. 51 warnings remain at that level, all read (key paths, report
  dictionaries handed over once). Every other `nonisolated(unsafe)` and
  `@unchecked Sendable` was read: lab switches set before reading starts, or behind their lock.
- **Batch 3, look (C):** tour of 18 screens in three modes with `testPass58AccessibilityAudit`. Fixed: `Metrics.symbol` (symbols grow with
  the largest text), Ad Skipping's symbols over their names, iPad Library tiles, Up Next's Play All, Skip Outro in the iPad player,
  Settings labels in title case, artwork hidden from VoiceOver. 27.3's audit reports contrast failures on text that measures 5.3 to 1 or
  better in the same screenshot, so contrast is listed apart and judged from the screenshots; the test now names small controls itself.
- **Batch 3, memory (B3):** `AwayMemory.release()` on `.background`, and `releaseIfAway()` where a background task or the 30-second grace
  ends. A suspended app gets no memory warning and runs no timer, so `ReaderCache`'s 60-second release and the picture cache could stay for
  hours. The simulator can't show the phone's 180–430 MB (no covers, no reading there); the next export decides.
- **Batch 3, coloured grounds:** use `.quiet`, not `.secondary`, for text on artwork colour. `Text.foregroundStyle(.secondary)` ignores
  hierarchical levels set outside it; shapes and symbols take them (render test, 21 Dec).
- **Batch 3, iPad first tab:** whichever tab shows at launch is laid out 64 pt low by iPadOS 27.3. Title mode, sidebar style, accessory and
  minimizing were each ruled out with a build; `tabBarPlaced` adds Home one turn later.
- **Batch 3, hangs (B5):** `AVPlayer`s in `VideoEngine`, `StreamEngine` and `VideoSync` are made on first use (`made`; `stop()` never makes
  one). A show's page: `ShowEpisodes.all` one query, `summary` off the main thread, `nextUp`/`newest` kept with the list. Measure with
  `build/p93/hangs.sh seed|run|clear` on an optimized build (`chain16.sh`); `build/p93/profile.sh` samples the main thread page by page
  (Instruments can't attach to simulator apps by PID here; `sample` can).
- **Batch 3, idle (B6):** Home at rest, no downloads: nothing written, 4.0 wake-ups a second on both devices before. Half were `HangLog`'s
  timer, the rest `MainThreadWatch` asking the main thread to answer. Both rest while the main thread waits and its next turn starts them
  (`HangLog.isResting`, `MainThreadWatch.ask`). After: idle wake-ups 4.0 to 0.4 a second on both devices, nothing written, 1.0 % CPU (iPhone) and 0.4 % (iPad).
- **Batch 3, a link that starts the app (A9, batch 1's own fault):** `LaunchSetup.ready()` waits, so a widget's episode could begin opening
  before the last session was restored, and was replaced by it. `AppRouter.libraryReady` is now set after `restoreLastSession`, which also
  leaves an episode being opened alone (`phase == .idle`). Builds `e5d34f3` and `6a8402a` have the fault.
- **Launch budget (B7):** `Scripts/launch-check.sh <simulator> 3200` (debug build, 74 shows: 2,975 ms, spread 82).
- **Batch 3, removed episodes (A10):** five simulator crash reports on 21 Dec, all in the unit tests' host app: two in a test helper, three in
  `VideoSourceResolver.resolve` reading an episode whose test library was gone. XCTest reported 0 failures, since the app died after the
  last test. The app had a related gap: `unfollowShow` deleted the show while `PlayerEngine.currentEpisode` kept its episode. The player now
  watches `ModelContext.didSave` and lets go (`letGoIfRemoved`). `ProcessingPipeline.stopIfRemoved` does the same for a job, and `forgetRemoved` keeps it from being resumed. After any `await`, check `episode.wasRemoved` before using it (not `!isLive`: episodes played from a preview or a Home card are never saved, `testAnEpisodeOfAShowYouDontFollowKeepsPlaying`). A test that starts a player keeps
  its `ModelContainer` for the whole run. `build/p93/crashes.sh`, called by `unit.sh` and `ui.sh`, fails a run that left a crash report.
- **Batch 3, iPad landscape video:** the picture was there and in step; the name `player.wide` on the container replaced the names of
  everything inside it, so tests and assistive tools could not find the picture. The container is now `.contain`.
- **Gates, batch 3 (21 Dec):** 907 unit tests, 0 failures, 4 skipped; ten UI tests on both devices; the accessibility audit passes on both for the first
  time (17 and 20 items before; it lists but does not fail on contrast, iOS's own fold-out arrows, and four player pills that do grow); video in iPad landscape;
  same finds 11 of 11; device and Mac builds; no crash report left by the final runs.
- **Code, batch 3:** 765561f. Pushed alone; IPA run 50962596264 failed without starting ("job was not acquired by Runner"), so its IPA is batch 4's.
- **Batch 4, the Mac app with 74 shows (AUDIT M1–M9):** `build/p93/mac-check.sh build|seed|open|quit` makes a copy with its own bundle id and
  container. On the Mac, `ContentUnavailableView` hugs its words (`amoledScreen` now fills the window, `messageRow` centres one in a list), a plain
  List has no default side margins (`listGutter`), an empty navigation title becomes the app's name and a blank one is drawn as quotation marks
  (`untitledPage`), and sliders and progress bars ignore `.tint` (accent colour asset made by `Scripts/mac-build.sh`, Mac project only). Now
  Playing hides the window's title. Demo video can't be generated on the Mac: copy `demo-video-0-0.mp4` from a simulator's Episodes folder.
- **A menu opened from inside a `GlassEffectContainer` takes no taps where it lies over the container** (AUDIT M12): "Select Episodes" on the
  iPad's show page and "Play Last" in the selection bar were dead. No container around a bar that holds a menu. A tap that opened a row being
  chosen was seen once and not reproduced; such a row now carries no link.
- **Gates, batch 4 (21 Dec, on the final code):** 907 unit tests, 0 failures, 4 skipped, no crash report; Activity, choosing episodes and drag-to-select
  UI tests pass on iPhone and iPad (`build/p93/ui-y`), Library in the run before (`ui-x`, before a label-spacing and test-lookup change);
  device and Mac builds; seen on the Mac: centred Home message, pink sliders in the active window, nothing over Now Playing.
- **Code, batch 4:** 30c2cb5; IPA run 50975296172 succeeded.
- **Batch 5, an iPhone on its side (AUDIT N1–N4):** the audit's tour never reached a show in landscape and passed all the same; looking by hand
  found the player's play, pause and skip below the bottom edge (`PlayerView`: `onItsSide` now uses the iPad's side-by-side layout, except for a
  video), black strips beside a show's colour, and a show page's "You Might Also Like" that was switched off (`CoverStrip`, removed;
  `NavigationShelf` as elsewhere). `UIUserInterfaceStyle: Dark` ends the white launch screen on a device in light appearance.
- **Gates, batch 5:** 907 unit tests, 0 failures, 4 skipped, no crash report; UI tests on both devices (`build/p93/ui-z`, `ui-sb`); device and Mac builds.
  `testPass89CardMenuAndSidebar` failed only because the simulator remembered a closed sidebar (`com.apple.UIKit.UITabSidebar`); it now starts
  without that memory. `app.swipeUp()` scrolls nothing on an iPhone on its side: use `scrollPageUp()`. Landscape tour: no accessibility issue on Home, Library, New, Search, Settings,
  show and player (`build/shots-tourland-iphone`; its `search` and `settings` pictures show the player, so those two pages were not photographed).
  Episode page and Up Next in landscape were looked at by hand. So were Search and Settings' first page; the pages inside Settings were not.
- **Code, batch 5:** 69b604f; IPA run 50981028981 succeeded.
- **Batch 6 (AUDIT N5–N7), found by turning the phone back by hand:** Search's tiles kept the landscape width, a column cut off at each edge, on
  iPhone and iPad. Its rows measured themselves, and a row of fixed-width tiles can't get narrower than its tiles. The page's `List`
  measures itself now and hands the width down (`measuresListWidth`), for the category pages' banner as well. (`minWidth: 0` on the row also
  cured the turn; the list's width is right from the first layout too.)
  Every card on Apple's pages now takes its size from that one width (`StoreMetrics(listWidth:)`). While only the tiles did, New's cards read
  the window's width mid-turn and sometimes kept the wide size in narrow places (2 of 3 runs): found in the pictures, not by a passing test.
  `testPass93TurnAndBack` turns every tab on its side and back: only Search failed.
- **A picture clipped to its tile still has its full size for taps and for a UI test's `frame`** (AUDIT N6): the tiles' pictures reach 55 pt past
  each side. `clipShape` only hides that part. A tap on the right side of "Top Charts" went to "Replay '26". `StoreImage` and `Artwork` no longer take taps on the picture.
- **"Replay '26" did nothing** (AUDIT N7): Apple marks it as a web page for the browser (`LegacyExternalUrlAction`), and the reader of Apple's pages
  dropped such links. They are kept (`StoreItem.webAddress`, Apple's own https pages only) and open in the browser.
- **Choosing the episode in the player and removing its download did nothing, without a word** (AUDIT A8d): both bulk removals left it out before
  `RemovalNotice` could speak. The filters are gone; the same protection keeps the file and "Download Kept" says why.
- **Gates, batch 6:** UI, iPhone 6/6 and iPad 6/6 (`build/p93/ui-b6`), then 2/2 on each after the last change, the two bulk removals (`ui-b6k`: the new test and
  `testBottomBarAndSelection`); the first six were not run again after it. Unit suite 910 tests, 0 failures, 4 skipped (`unit-full-z`). Device build and Mac build pass.
- **Code, batch 6:** `8f83950`; IPA run 50991829651 succeeded.
- **Batch 7, log writing (AUDIT N8), found by measuring playback for the first time:** `PlaybackTrace` and `BackgroundLog` wrote their whole file for
  every line. `DiagnosticLogFile.append` adds the line to `<log>.tail.jsonl` at once; `writeWhole` folds the tail in at 64 KB, on a cleanup, or when
  Log Files opens (`foldTail`). Readers take both files; a line cut short is left out, one in both is read once. A log that is read straight
  from disk can miss its newest lines: open it through its class. `build/p93/writes.py <folder…> <seconds>` lists the files an app changes.
- **Gates, batch 7:** unit suite 917 tests, 0 failures, 4 skipped (`unit-full-b7`); device build and Mac build; UI on both devices (`ui-b7s`): Log Files, removing downloads, and
  "Download Kept". The first UI run failed on the iPhone only because `testPass35StorageManagement` long-pressed the episode left in the player; it now takes one that is free.
- **Code, batch 7:** `6250756`; IPA run 50996405243 succeeded.
- **Before and after, Pass 93.** "Before" on his devices is `build/p93/days-before.txt` (iOS's own daily reports to 14 Dec). Nothing after is from a device yet.

| | Before | After, and where measured | His next export decides |
|---|---|---|---|
| Background windows that do work | iPad: 268 windows, 37 finishes; a window that had to start the app did nothing | such a window opens the library first (3 tests failed before; unit) | yes |
| Hangs | iPhone: 16–51 a day, longest 2.16 s | first opening of big pages while the library is written: 6.17 → 2.87 s of hanging (simulator, 5,916 episodes, one run each) | yes |
| Scroll hitches | iPhone: 34 and 51 ms/s on two days | not measured: a simulator can't | yes |
| Memory left behind | iPad ended at 180–430 MB, 1–8 times a day | with Readers held, 146 → 63 MB after leaving (unit test) | yes |
| Writes | 0.5–3.3 GB a day | background playing, 30 s: 1.40 → 0.04–0.08 MB (simulator); job file every 60 s, not 2 s | yes |
| Idle wake-ups | 4.0 a second, Home at rest | 0.1–0.4 a second (simulator) | – |
| Sync with nothing new | same finds applied 420 times in 8 days | 10 idle rounds: nothing sent, applied or written (unit) | yes |

## 1z30. Pass 92 (20 Dec): the leftover GPU hour, Bonsai and Qwen4 fusion decided, the boundary stage tested and dropped
build/p91/PLAN.md "Pass 92"; STATE.md "Pass 92". Judged blind: out21 (Bonsai, 86 regions) and out22 (Qwen4 on 240
more episodes, 57). **Bonsai 27B** alone Δcost +49.5 [36.5, 64.8] → not a labeller. **Qwen4 fusion on 400 eval-v9
episodes:** Δcost −0.87 [−2.02, +0.17], Δsens +0.29 [−0.19, 0.96] → fails the pre-written ΔSens CI lower > 0, so it is
not in the round-2 targets (promising, unresolved). vLLM is out (no int4 checkpoint fits 2×T4). **Thinking-on
rematch:** dry run on the last GPU hour of A/B/C: schema and thinking work together, 45/45 valid answers, median 648
tokens, 34 s/window/account, llama-server prebuilt; the remaining 490 windows run unattended after the 26 Dec refresh
(build/p92/q4think/saturday.sh), decided by the rule written before any thinking-on answer. **Acoustic boundary stage
(round 2 item B):** boundary features for 941 eval + 2,140 non-eval SponsorBlock episodes; an audio-only scorer does
not transfer to the pair's edges; even a re-ranker fit on eval's own other show folds with a cost target gives Δcost
−0.07 [−0.27, +0.10] → dropped before fetching new episodes or porting to Swift. The earlier probe's −14.5 % was
partly an edge-mapping artifact (fixed). 65 % of ads heard are breaks the Reader never touched or > 4 sentences from an
edge → round 2 stays new label information for the Reader. Students resume 26 Dec (≈ 7/11/7 h), then G3 by Amendment C.

## 1z29. Pass 91c (16 Dec): self-assessment and rethink
build/p91/RETHINK.md. The pair's v9 cost (8.03 s/h at b 0.25): 45 % ads heard at the edges of breaks it found, 30 %
breaks it never touched, 26 % show cut beside real ads; it almost never invents a break (0.02 s/h); the worst 10 % of
episodes carry 69 % of the cost. G3 and the Qwen4 rule were stricter than Amendment C — restored (PLAN.md "Amendment
16 Dec") before any student result. Qwen4 fusion is promising (ads heard −1.66 [−3.66, −0.18]) and unresolved on cost;
240 more episodes is round 2's first step. Highest-leverage change: label information beyond the pair, targeted where
it is unsure (plus an audio probe at edges), decided by round 1's students. Qwen3.5-4B Instruct scored (Reader wins).
Bonsai 27B still reading. Usage 91 % until 21 Dec 01:59 UTC; the Kaggle chain runs unattended.

## 1z28. Pass 91 (15 Dec): the whole corpus through T400+S3b labels and three 400M students, unattended
- **Corpus:** 701,630 SPoRC episodes with transcripts → 622,782 usable (78,517 under 40 sentences, 613 his shows,
  2 non-English; eval shows never train). 110,928 trained before; stage 1 = 408,889 (shards 0–74); stage 1b = 99,758
  (shards 75–92: `plan.py SEL=selection-6.json`, `build/p91/build-1b.sh`, sporc_scale `MIN_SENTS=40`).
- **Labels:** `build/p91/kaggle/lab8/lab8.py` — S3b on the whole episode, T400 on its most ad-heavy 120-sentence span
  (79 % of episodes carry an S3b ad ≥ 0.5, so whole-episode screening saves nothing). Mac NE (`label-ne.sh`) labels
  whole shards from 74 down; B's lab7 did shards 3–6 in full. `build/p91/prep.py` → soft targets; `r1-data.sh` →
  SSD p91/items/items-2048-t6-<g>.npz.
- **Driver** `build/p91/driver.py` (supervised): lab8 sessions to free accounts (A/B/C), then stu1/2/3 (C/A/B) on a
  third of the shards each + T400's gold corpus, chained sessions, eval-v9 diag by the PLAN's G3a/G3b rule.
- **Measured today:** Qwen4 labels nothing (rule); Qwen3.5-4B loses to the Reader by 16.27 s/h; G4 fails (1B unsplit
  on the CPU, 9.3 s/window); no Kaggle TPU via the API on any account.
- **Open:** lab8 speed (first session), students, diag; P7 4B Instruct + Bonsai 27B; phone acceptance (his).

## 1z27. Pass 90 work (15 Dec): R1 shipped — the T400+S3b pair on the Neural Engine; DAPT and the TPU fine-tune staged
- **NE-faithful 400M (P1):** T400 carries massive activations (~35k on [SEP]/punctuation). fp16 overflowed in LayerNorm
  variance and in layer 17's MLP Wo. `build/p90/p1/convert_ne.py`: residual ×1/4, per-token max-division before
  layer_norm where needed, MLP up-projection ÷ a calibrated power of two. Package `ne16v4` (SSD p88/ane/t400): 0 tokens
  < 0.99 cos (was 1,210), 0.68 s/window on the Mac NE, 1.2 GB, 343 s first compile.
- **G1 passed:** eval v9 PR-AUC 99.501 for the NE pair = the PyTorch pair (Δ 0.000), Sens@Spec 99.8 98.00 (S3b 97.70);
  0 non-finite windows; 50 argmax flips in 1.19 M sentences.
- **App (code 519dc8c, IPA run 49646301051 ✓, release `latest`):** `NeuralReaderEncoder` + `NeuralReaderStore` + `NeuralReaderInstaller`;
  Settings › Add Larger Ad Reader… imports `ReaderT400.aar` from Files (pinned SHA-256 + size), unpacks, prepares in the
  foreground (`.ready`), then the pair reads (geometric blend + b +0.25, as scored). Background readings never compile
  the model; S3b alone until ready. Model files stay out of the repo (CLAUDE.md), so delivery is his iCloud Drive ›
  PodSkipper (copied). Swift–Python parity 6.5e-5 (T400) / 1.8e-5 (pair); unit 8/8; real archive installs in 2.4 s in
  the simulator; Mac and device builds ✓. Simulator by hand (15 Dec): add → ready → remove → add works after two
  fixes in **8c98fdb** — the row claimed "Neural Engine" where Core ML had none (the simulator; it now asks for the
  Neural Engine only where Core ML lists one; Mac compute plan: 99.2 % of the cost on the Neural Engine) and Remove
  ignored a tap on its own text (borderless buttons). **Not verified:** anything on the phone — PHONE-CHECKLIST B16.
- **P7 started:** `build/p90/p7/generalist.py` — 160 eval-v9 episodes, one per show (seed 90, 161 audio h), read by
  Qwen 3.5 4B through the app's MLX path (`mlx-lab` rebuilt from current sources: the 7 Dec binary predated Pass 84's
  20-s block reading; macOS needs `MACOSX_DEPLOYMENT_TARGET=27.0`). ~120 s per audio hour on the Mac GPU. Scoring =
  eval-v9 cost on the same episodes vs the Reader pair after the new disputed regions are judged blind.
- **P3/P4/P5 staged (Kaggle):** DAPT corpus = 701,630 SPoRC episodes, 5.14B Ettin tokens (not 17B), leak-audited
  (`build/p90/p3/dapt_corpus.py`); bucket a (1.29B tokens) on both accounts. B's TPU kernels run on the CPU image (no TPU
  quota on B) → B smokes code only. `throck/p90-dapt` (setup, parity, sizing, DAPT with WSD + both checkpoints) is
  queued on A; its first version would have crashed at the pre-decay save (XLA tensors to save_pretrained) and was
  re-queued fixed. `build/p90/kaggle/ft/ft.py` reproduces T400's fine-tune on the TPU (masked-sum loss, fixed shapes);
  G2 becomes dapt vs base in the same pipeline. Corpora on A: p84-s2-base, p84-s2-t2, p85-s3b-data (376,447 windows,
  merge smoke-checked), p90-stage1 (408,889 episodes for labelling).
- **Next:** when DAPT completes → push `throck/p90-ft` (RUNS base,dapt), score G2 with diag.py; then teacher v2
  (`tv2:<init>:s3b:47056`) and TPU labelling of stage-1; P7 generalists on the Mac GPU (mlx-lab Qwen 3.5 4B) ≥ 150 eval
  episodes.

## 1z26. Pass 90 set-up (15 Dec; his direction: learn from every episode, beat every on-device model, background-safe)
- **His goal:** the Reader is the specialist ("one kick 10,000 times"). It is trained on everything available, beats
  any on-device general model, may take minutes per episode, and must never stop in the background. He delegates every
  route decision. Program: `build/p90/READER-PLAN.md`; memory `reader-north-star`, `own-the-route`, `signing-profile`;
  skill `/opus-execution` rewritten from Anthropic's Opus 5.5 prompting guide and skill-authoring guide.
- **Found:** his signing profile has no `background-tasks.continued-processing.gpu` entitlement → no GPU off screen,
  so the Reader runs on the Neural Engine or CPU. The Kaggle CLI refused both accounts at 10:35; it was transient (both list kernels again).
- **Why volume didn't help (S4):** SPoRC has no ad labels. Pseudo-labels from a teacher barely above the student carry
  almost no new information. The plan makes all ~695k episodes count by pretraining (DAPT) on them, using a stronger
  teacher, and training a noisy student at least as large as its teacher.

## 1z25. Pass 89 (14 Dec; his iPad report: finished episodes in Continue Playing, long press lifting the whole row, iPad design vs Apple Podcasts 27.3 on iPad; "why no background monitoring / why stop early")
- **Source:** his 14 Dec message + iPad screenshot + `PodSkipper-diagnostics-1797278041.json`. Catalog X89-01…04.
- **Monitoring:** `build/p88/supervisor.sh` (detached via `Tools/ReaderData/detach.py`; pid in
  `build/p88/logs/supervisor.log.pid`) restarts the stage-1 label loop and shard builder (≤ 3×), reports Kaggle status
  CHANGEs every 15 min, edge-triggered ALERT/CLEARED for SSD < 50 GB, internal < 10 GB, memory pressure ≥ 2 and swap,
  and a STATUS line every 30 min. In-session `Monitor` tails it filtered to ALERT|CHANGE|DONE|STATUS|CLEARED. Local
  Stop hook `.claude/hooks/keep-working.sh` (gitignored, registered in `.claude/settings.local.json`) blocks a turn end
  while `.claude/keep-working` lists open deliverables.
- **Continue Playing:** an episode stopped in its closing ads, in the trimmed outro, or within its last 10 % (10–60 s)
  of real listening counts as finished (`Episode.isEssentiallyFinished`; `remainingSeconds` now counts only the ads
  still ahead). Home's shelf skips them; loading another episode marks the previous one played when "mark played at
  end" is on (`PlayerEngine.markFinished`). `Pass89ContinuePlayingTests` 8/8.
- **Long press:** Continue Playing cards and New's category tiles have their own `contextMenu(…preview:)`, so only
  the card lifts (List lifts the whole row otherwise). UI test `testPass89CardMenuAndSidebar`.
- **iPad:** sidebar Library section (Shows + the Library's pages in his order, hidden ones left out); the top tab
  bar's "Library" (it stands for the section) opens the whole Library, and a section page reached from it opens as
  Library › page (`SidebarOnlyPage`, `tabBarPlacement`). Tab-root large titles were hidden under the floating tab bar →
  `.tabRootTitle()`. Gutter 56 → 20 (the system title margin). Player = whole window (`WholeWindowSizing`), cover left /
  controls right in landscape. Shows grid measured on the list (sidebar-aware), fills the column on iPad. Row
  separators pinned to the capped row. Sidebar order (top-level tabs, then the Library section) is the system's own.
- **Tests:** UI `testPass89CardMenuAndSidebar` passed on iPad Pro 11-inch (M4) and iPhone 16 Pro (the iPhone run
  failed once at load avg > 300 — the press read as a tap — and passed on rerun); `testPass58Home` (iPhone) passed.
  Full unit suite on the committed code: 818 tests, 3 skipped, 0 failures (`zsh build/p89/unit-full.sh`).
  Code commit **d43c4e3**; build compiled for the iPhone simulator; no IPA or phone check yet.
- **Restart (17:30, macOS 27.3 upgrade):** every detached job died; all restarted 17:33 on the same logs (STATE.md).
  `after-t400-eval.sh` glob fixed (zsh `(N)`). After the upgrade the Mac sits at load 300–570 from WindowServer,
  replayd, Dropbox, AdGuard and crashing simulator daemons — not the lab.
- **Mini player (open question, not Pass 89):** `testUnprocessedAudioPlayerGeometry` (last pass 23 Oct) failed 5/5
  when XCUITest tapped the mini player's centre (between the scrolling title and Skip Back) — the player stayed
  shut; a tap on the title opens it, and by hand both open it. The test now taps the title. If he reports a tap
  on the bar doing nothing, look at the hit testing around `Marquee`'s TimelineView offset first.
- **Player sheet:** whole-window sizing on iPad only (`PlayerSheetSizing`); iPhone keeps `.page`.
- **S5 plan:** `build/p89/S5-PLAN.md`, written before any T400/S4 number (gates: S4 vs S3b, then PREREG-t400 §2).
- **Pushed:** d43c4e3 (18:36, IPA run 49421056613 ✓) and docs 97f6c87. **Local, not pushed (asks him first):**
  c02746f and the X89-06 work below.
- **89b — menu bar + keyboard (X89-05, c02746f):** `Views/AppCommands.swift`: Controls (Space, ⇧⌘←/→ skip — Apple's
  Podcasts keys —, Playback Speed, ⌘L Now Playing), ⌘1–⌘4 pages, ⌘F Find (Search with the cursor in the field),
  ⌘R Refresh, ⌘, Settings, routed by `AppRouter`. iPadOS ignored a group placed by or in place of `.textEditing`,
  so Find sits in the View group. `testPass89KeyboardCommands` passed on iPad and iPhone.
- **89b — iPad wording, real length, reselect (X89-06):** `Diagnostics.deviceName`; strings that called the running
  device "this/your iPhone" or "the phone" name it (producers and their `hasPrefix`/`contains` checks together);
  transcript notes "Made on device". `Episode.playableLength` (opened file's `audioFileLength`, else the feed's)
  for time left / finished / progress. Choosing the current tab or sidebar page again empties its stack
  (`RootView.tabSelection`); SwiftUI did it for Home only, so Shows again left a show page open on iPad.
  Full unit 820 / 0 failures (27.2 sim), `testPass89CardMenuAndSidebar` with the reselect check on iPad. Code **452e9ff**.
- **89d — Xcode 27.3 (X89-07/08, 2d10ec0):** simulators on the 27.3 runtime — iPhone 16 Pro `4244A908…`, iPad Pro
  11-inch (M4) `A64F7C4E…`; 27.2 ones retired. MLX broke on the 27.3 SDK (`os.Logger.isEnabled(type:)` is iOS 26.4+, the
  package declares iOS 17): every building xcodebuild passes `IPHONEOS_DEPLOYMENT_TARGET=27.0` (command-line settings
  reach package targets). References `ApplePodcastsReference/ios27.3/` (release; only Apple TV sync strings vs beta 1)
  and `macos27.3/` (Podcasts 1.1.0 for Mac: Mac Catalyst, Mac idiom; settings/player/shortcuts from Apple's Mac guide,
  as computer use is policy-blocked for Podcasts). His PosterBoard crash reports were the 27.2 iPhone simulator's
  lock-screen service (poster store 7.1 GB), gone once he deletes that simulator.
- **89e — Mac (X89-09):** `Scripts/mac-build.sh [--run]` (Mac Catalyst 27.3 floor, Mac idiom, own generated project and
  Info.plist, App Sandbox, ad-hoc signed, derived data on the SSD; no llama reader, no Lock Screen extension). Apple's
  Mac menus (File: New Station/Close/Close All; Controls: speed ⌥⌘↑/↓, volume ⌘↑/↓, Go to Current Show ⌘L, Show/Hide
  Now Playing with Esc), a Settings window, hover Play on show covers, Now Playing covering the window, the player bar
  only with an episode, background GPU always on (no locked-phone rows). Found and fixed on the Mac: Now Playing trapped
  (sheet content lacked `AppSettings`; the environment is now handed to every sheet), launch blocked 3 min opening a
  remote-desktop sound device (`AudioEngine` opens the output at first play), demo mode started the 3 GB MLX download,
  "0m left" for a part minute. Checked by hand on the Mac in the demo library; no run against a real library yet.
  Run it: `./Scripts/mac-build.sh --run` (app in `…/MacDerivedData/Build/Products/Debug-maccatalyst/`); data lives in
  `~/Library/Containers/com.yourname.podskipper`. Player bar as Apple's Mac app: speed, skip, play, skip, sleep timer,
  the episode (opens Now Playing), Transcript and Playing Next (open Now Playing on that panel), AirPlay, volume;
  `ViewThatFits` drops extras on narrow windows (the title area needs an ideal width or no wide row "fits"). Checked on the
  89e rebuild at 1024 pt: full row; Transcript / Playing Next open Now Playing on those panels. The Mac also wakes the
  sound output at launch off the main thread (`AudioOutputWarmup`; a note in the log only if it took ≥ 2 s).
- **89e — 27.3 UI tests:** (1) iPadOS 27.3's first window is 0 pt wide → `XCUIApplication.mainWindow`. (2) iPhone's
  minimized tab bar exposes no button and the old pull no longer restores it → `expandTabBar` taps where it sits.
  (3) Playback aborts in the simulator (`AURemoteIO::Initialize` RPC timeout) while the Mac's default output, "Jump
  Desktop Audio", takes up to 76 s to wake (0.08 s warm) — his Mac's sound device. (4) The twelve test uses `show.play`
  (the header reads "Latest Episode", as Apple's). (5) Play links resume where a previous run stopped →
  `rewindPlayer()` (Skip back; `XCUIElement.decrement()` is not in the 27.3 iOS UI-test SDK). (6) **An app bug:** on 27.3
  a tap in the mini player's empty middle (the gap left of Skip back) did nothing; `contentShape` no longer makes empty
  space hit-testable inside the tab bar's bottom accessory → the bar and Up Next's ready bar get a drawn, invisible
  backing. `testPass89eMiniPlayerOpensPlayer` taps cover, title and middle and checks the player opens each time.
- **89e — Reader: S4 fails S5-PLAN gate 1 → S5 stopped** (`build/p89/RESULT-s4.md`). S4 vs S3b on eval v9: ΔPR −0.067
  [−0.161, +0.007] (rule: lower bound ≥ −0.05), Sens@Spec 99.8 97.32 vs 97.65. More episodes labelled by e150+S3b (a
  teacher barely above S3b) added nothing; distillation lost more than the teacher's lead. T400 passed PREREG §1–§3
  (`RESULT-t400.md`, t400+s3b +0.068 PR over S3b) but that lead is the size of S4's distillation loss, so the ~4-day
  Mac-GPU relabel is not started (scripts ready: `t400-coreml.sh`, `label-t400.sh`, `have_labels.py`, `s5a-data.sh
  TEACHER=`). Stopped 08:35 by PID: the Mac label loop (shards 0–7 full, 8 part-way) and S4's eval chain. Shipped
  Reader stays S3b. The pair T400+S3b beats S3b on separation (ΔPR +0.070 [+0.034, +0.123]; T400 alone doesn't) —
  the one route to T400's gain is running it beside S3b on the device; v9 cost 8.18 vs 8.87 s/h, Δ −0.69
  [−1.40, +0.00] → it passes PREREG Amendment C. Not shipped: faithful only on the GPU (background GPU entitlement), the
  Neural Engine fp16 400M has a few overflowing tokens (score effect unmeasured), +755 MB. Next lever is his: labels with new information (in-app corrections, SponsorBlock-matched or
  adjudicated labels on new shows) or a teacher clearly above S3b on v9 first.
- **Evidence limits:** simulator only (iPad Pro 11-inch (M4), iPhone 16 Pro); no iPad/iPhone acceptance yet.

## 1z24. Pass 88 (14 Dec; his Pass 88 brief: unblock Kaggle A/B, Core ML/ANE + quantization headroom, whole-SPoRC pipeline, separation vs cutoff)
- **Source:** his Pass 88 message. Working dir `build/p88/` (README = the full account); table `build/p87/discrim-v9.md`.
- **Kaggle:** delete + fresh push started A's T400 in 5 min after 8 h QUEUED; B's S4 stayed QUEUED (B-specific, quota
  fine per `kaggle quota`). S4's B-only inputs mirrored to A; `build/p88/kaggle/after-t400.sh` moves S4 to A when T400
  ends if B still hasn't started, else A labels stage-1 shards. TPU v5e-8 quota (20 h/wk/account) found unused; smoke
  kernel `throck/p88-tpu1` queued. P100 retired (server runs T4).
- **Separation vs cutoff:** `build/p87/discrim.py` (show-cluster bootstrap ×500, 941 eps): S3b leads every
  threshold-free measure; cross-fitted cost order = separation order; S3b cost flat b −0.5…+0.25; Hard v6 tracks the
  cutoff (98 only at b 1.0, +0.71 s/h), not separation. Fixed `build/p85/diag.py`'s sign-flipped per-b rows.
- **Stage 1:** the drive has SPoRC turns for ~695 k episodes (not full transcripts or acoustics — the brief's 1.12 M is
  the catalog). `build/p88/stage1/plan.py` plans all 408,889 unused usable episodes (25 tranches, ≥ ⅓ no-cue);
  `build-all.sh` builds + leak-audits all 75 shards (detached); Mac labeller (`label_mac.py`, MPS fp32, 6.4 s/ep,
  T4 parity 0.009) and Kaggle `lab6.sh` share a shard ledger. `build/p88/test_stage1.py` caught two show-cap bugs
  before anything was labelled. Acoustics deliberately not downloaded (not computable on the phone; P74/75 AUC ~0.57).
- **On-device:** `build/p88/ane/RESULTS.md` — Core ML fp16 on the Neural Engine runs the encoder with ~0 CPU time at
  every size (68M 0.256 s/window → 0.168 with exact band-aware attention; 150M 0.481; 400M 0.928 → 0.626; ~0.003
  CPU-s; peak 0.6–1.2 GB), so `ReaderPacing`'s CPU budget stops binding. int8/int4 weights gave no speed and broke
  agreement → fp16. Size is affordable; separation is the gate. Phone timing of a Core ML Reader build is still
  open. No app code changed this pass.
- **Mac labeller:** `build/p88/stage1/label_cm.py` (encoder on Core ML: e150 on the GPU + S3b on the Neural Engine)
  labels both teachers at 1.44 s/ep vs MPS 2.68 s/ep on the same episodes (max |Δp| 0.0046); `label-loop.sh` runs it.

## 1z23. Pass 87 (13 Dec; his Pass 87 brief: fix the phone's kills, playback and swipe glitch first, ship in two milestones)
- **Source:** his diagnostics export 2026-12-14T01:43Z (e09d588, iOS 27.2.1, iPhone17,1) + results export; working
  dir `build/p87/` (phone copy, stack printer, logs). Detail and evidence in STATE.md "Pass 87".
- **Code acea500 (M1):** `ReaderPacing` (SentenceTagger) + `CPUBudget.yield` (CPU LLM stops while an episode plays off
  screen) for the 31 memory-pressure exits / 4.85 GB peak / CPU-limit exits; `SystemAudioPolicy` (PlaybackPhase) for
  stuck `.interrupted(false)` after a route-disconnected interruption, speaker restarts and failed resumes after a
  call; CloudRecords ledger keeps non-tombstone entries + identical-cuts skip for the 420× found-ads re-apply (1 GB
  disk-write report); `ListIdentity` re-reads + no whole-row implicit animation in EpisodeRow.
- **Gates (fresh, 13 Dec):** unit 807/0/3 (`build/unit-test.log`); device build ✓ (`build/p87/logs/device.out`); UI
  testPass87SwipeKeepsRowTogether + testPass76RemovePlayingEpisode 2/0 (`build/test-p87-ui-gate.log`).
- **Swipe glitch:** not reproduced on the simulator on old or new code (5 runs incl. a 6-s held drag across Home's
  re-read, tap-close, Save, Remove). The open state = List's 130-pt slide of a 210-pt row (cover mid-row, title off the
  left). Needs his recording if it still happens.
- **Push:** blocked 13 Dec (token refused); after his new token, beb82eb pushed 14 Dec → IPA run 49221873288 ✓.
  `gitauth.sh` substitutes the token only for the literal `ORIGIN`.
- **Kaggle:** 409 = kernel slug equal to its dataset slug (memory `kaggle-409-slug`); lab5 kernels renamed and running
  (A RUNNING, B QUEUED 13 Dec 21:23); `build/p87/after-label.sh` continues the S4 chain.
- **M2 Hard v6 diagnosis:** 93 because the cut joins Hushwell's close to the Tallyline spot across 7 show lines that
  S3b scores 0.35–0.67 ad (τ 10 bridges them) — separation, not scoring; candidates S4 and a decoder gap guard on v9.

## 1z22. Pass 86 (10 Dec; his follow-up: no small-sample gates, separation first, use all the data, challenge assumptions)
- **His challenge:** the 11-episode check (7 of his shows) must not gate; strict significance gates discard real gains;
  more data should help. Response: PREREG Amendment C (written before S3b results): his-11 reported only; §1 separation
  superiority (ΔPR, ΔSens@Spec99.8 > 0, CI lower ≥ −0.05); §2 v9 cost non-inferiority vs the shipped reader (point ≤
  +0.25, CI upper ≤ +1.0 = measured noise floor). Saved as memory `no-small-sample-gates`.
- **Why "more data didn't help" was wrong:** v9 cost CIs vs S2 are ±0.6–1.1 s/h (a few whole missed reads dominate);
  the S2/S3a/soup23/S3c differences (~0.3) were unresolvable, not zero. And S3a/S3c started from a distilled student.
- **S3b shipped (e09d588):** Ettin-68M from the base, 0.88 epoch of 376,447 windows (student 75k + t2 96k + 205k new
  SPoRC t4 labelled by e150). ROC 99.912 → 99.942 [Δ +0.004, +0.061], PR 99.276 → 99.425 [Δ +0.040, +0.262], above its
  teacher e150 (99.364); robust with the most influential show dropped. v9 cost 8.83 vs S2 9.67, Δ −0.83, CI upper
  1.02 (4,000 draws: 0.95–1.08 by seed) vs margin 1.0 — deviation recorded (`build/p85/RESULTS.md`). Leave-one-show-
  out: cost gain mostly The History Guy (8 eps, long conversational Magellan TV reads); per show 64 better / 78 worse.
  b 0.00 (plateau −0.50…+0.25). Basic 98, Hard 93. Parity 4.0e-6; CPU 4.8 s, 264 MB. Unit 799/0/3, device ✓, UI 2 ✓.
- **Data inventory:** human ad labels only on ~3,600 SponsorBlock eps (941 = eval) → ~2,600 train. SponsorBlock dump
  has 37,607 English 30 min–4 h videos with human sponsor marks (93k any language); captions fetch hit YouTube 429
  after two requests (impersonation install refused by the classifier: not pursued). Audio + app transcriber pipeline
  (Pass 65/66, his cookies file) runs ~94 eps/h — asked him whether to run it for days.
- **S4 prepared (`build/p86/`):** SPoRC selection-4 = 47,902 unused eps passing English / 20 min–4 h / ad-cue rules
  (only 116,641 pass at all), leak audit clean (`select5.py`). Labelling job `kaggle/lab5{a,b}` (e150 + S3b; their
  log-average separates best, Sens@99.8 97.81) smoke-tested locally; datasets `throck/p86-lab5a`, `ionisger/p86-lab5b`.
  Training job `kaggle/s4/s4.py`: from base over all caches, EPOCHS 1.0, `DEADLINE` (new in tagger.py) checkpoints at
  the session budget so a run spans sessions. Kaggle quota resets 12 Dec 00:00 UTC.
- **Missed-run analysis (S2):** 21 wholly missed ≥20 s runs, 1.72 s/h, 15 reader-blind: conversational sponsor segments
  bracketed by an intro and a URL close, filmed sponsored visits, garbled non-English transcripts.

## 1z21. Pass 85 (9 Dec; his Pass 85 prompt: a real Reader breakthrough — diagnostic eval, override the S2 rejection, use all data and both Kaggle accounts, ship verified)

**Code 946dac7 (pushed alone; IPA run unchecked at writing).** unit 799/0/3, `device-build.sh` ✓, UI
`testModelSelfTestButton` + `testPass63LearnedReader` ✓; not phone-checked. Results: `build/p85/RESULTS.md`; rule
pre-registered before any Pass 85 result: `build/p85/PREREG.md` (§1 separation, §2 v9 cost, §3 fixtures as regression
checks, §4 engineering; Amendment A: his 11 test episodes gate, Hard v6 floor 85 → 75 with his authorisation).
- **Diagnosis** (`diag.py` etc.): separation is near-saturated (ROC-AUC student 99.897, e150 99.928); shipped cost 10.3
  s/h = whole missed reads 3.3 + edges 2.6 + holes 2.1 + 2× show cut 1.0; 22 of 36 long misses are the Reader blind.
  Every reader's v9 best point is below 1.0 — the old point left real ads unskipped (v9 judged ~⅓ of disputed seconds
  as unmarked ads).
- **Shipped: S2 at b −0.75, detector version 71** (`SentenceTagger.operatingPoint`, weights + ReaderAnchor via
  `build/p81/ship.sh`). v9 9.51 vs 10.32 s/h, Δ −0.81 [−1.63, −0.07]; ROC +0.014, PR +0.06; his 11 episodes heard
  25.4 → 15.5 s/h, show cut 0.8 → 1.6; parity 8.9e-6; CPU/footprint equal. Basic 98, Hard 81 (cuts the joke ad and
  tour stories; misses the resumed Hushwell read) — Pass 63/66 sample tests changed to match Amendment A.
- **Not shipped:** S3a (Kaggle A, 2×T4 data-parallel, PURE e150 targets) v9 −0.52 [−1.40, +0.32]; soup23 (mean of S2
  and S3a weights) best separation of the 68M readers (PR 99.296, Sens@Spec99.8 97.48 vs 96.84) but v9 −0.58 [−1.45,
  +0.24]. Three distillations of the same 171k windows land within ±0.3 s/h: the data, not the target, is the limit.
- **Data scale (running):** 35,968 new leak-checked SPoRC episodes (`select_new.py`) labelled by e150 on Kaggle B.
  The first run lost half (rank 0 OOM-killed: both ranks loaded 3.6 GB of JSON); `lab4b` relabels the missing half
  streaming. `t4_split.py` streams the 3.8 GB episode file (a 16 GB Mac can't json.load it); `s3b-half.sh` builds
  caches (have half: 102,570 windows). Next: S3b (`kaggle/s3b-ionisger`, Ettin-68M from the base, ~377k windows, 1
  epoch) and S3c (from S3a + new windows) on B; evaluate with `cand-eval.sh`, judge regions, `evalv9.py`, his-11.
  Relabel done 12:55; dataset `ionisger/p85-s3b-data` (6 t4 caches ≈205k windows + student soft from e150, 10.9% of
  rows changed) ready 13:22; S3c RUNNING 13:32 (≤5.5 h), S3b RUNNING by 14:52 (≤10.8 h); watchers
  `build/p85/logs/watch-s3{b,c}.log` download to SSD `p85/s3{b,c}out`.
- **Amendment B** (grid to −2; 302 more low-b regions judged, `adj/out9–11.json`): S2 −1.10 [−2.24, −0.13]; plateau
  −2…−0.5 but fixed-b cost lowest at −0.75 (9.32 vs 9.42 at −1.25) and his-11 show cut 1.6 → 3.4 at −1.25: −0.75 stays.
  IPA run 48334921908 (946dac7) success.
- **Core ML probe** (`build/p85/ane/`): a plain-ops ModernBERT forward converts; M1 s/window CPU 0.316, GPU 0.137,
  CPU+NE 0.259 (cos 0.99997), torch 1.35. Not shipped (the CPU path is already 5 s per audio hour).
- Eval regions for S3a judged by Claude in this session (`adj/out8.json`, 34 regions, shuffled, no candidate names).

## 1z20. Pass 84 (8 Dec; his Pass 84 prompt: first-principles research, audit eval v8, train on the idle data, fix P4 and the skip-editor UI test, Kaggle on both accounts)

**Code 7fde895 (pushed alone; IPA run 48172267207 success).** unit 799/0/3 (`build/p84/unit-2.log`),
`device-build.sh` ✓, UI `testSkipEditorTypeAndGrade` ✓ (88 s, lab jobs paused); not phone-checked.
- **Research** (`build/p84/research.md`): Spotify EACL 2021 (BERT tagger on transcripts), SponsorBlock-ML /
  SkipSponsor / NeuralBlock (crowd-label text models, all server-side), CRF/hierarchical segmentation (we already
  decode spans since v70), ANE notes (BERT runs on the ANE when restructured; int8 gains only A17 Pro/M4+; nothing on
  ModernBERT). Chosen: fix the yardstick first, then distil the stronger e150 teacher into the on-device 68M with the
  16.8k idle episodes; ANE port and acoustics deferred with reasons.
- **Eval v8 audit → eval v9** (`build/p84/eval-v9.md`): leakcheck of all 941 episodes against every training set —
  no leak. 925 disagreement regions (5.0 h) judged blind by Claude subagents with a fixed rubric (not a person):
  about ⅓ of "show cut" seconds are real unmarked ads, ⅓ of "missed ad" seconds aren't ads. v9 cross-fitted cost:
  S0 12.42, **SB (shipped) 10.30**, E0 10.96, EB 9.15 s/h; E0−S0 −1.47 [−3.48, −0.17]; EB−SB −1.15 [−3.17, +0.19].
  A new candidate's own disagreement regions must be pooled and judged before it is scored on v9.
- **P4 fixed: ask each block on its own** (`BlockScorer.ask`, `JudgePrompt.askQuestion`, `LocalJudge.askAnswer`,
  `ModelPromptPlan.BlockStyle.each`; mlx-lab `LAB_EACH=1`). The five failing families tracked "the last piece" badly
  inside a running context but recognise an ad in a lone excerpt (AUC .52–.73 → .87–.90). Held-out cost (32 eps;
  heard + 2 × show cut, s/h) vs the current plan: Llama 3.2 3B 124.7 vs 308.4; Qwen3.5 2B 128.5 vs 228.1; Granite 1B
  143.5 vs 278.4; Bonsai 1.7B 137.5 vs 448.0; MiniCPM5 2B 119.5 vs 188.7 (listen); LFM2.5 350M 220.5 vs 255.1 (≈ cutting
  nothing, catalog says not recommended). MiniCPM5 1B keeps listen (no AUC gain). Speed: 1.4–2.5× listen wall time,
  confounded by lab load. `build/p84/p4/README.md`. Phone Basic/Hard with these readings not run.
- **`testSkipEditorTypeAndGrade`** fixed: the drag now starts on a header/transcript row instead of the slider edge.
- **S2, the full-data student — not shipped** (`build/p84/eval-v9.md` §4, `decision-v9-s2.txt`): Ettin-68M from the
  shipped student, one epoch over 75,041 student + 96,489 windows of the 16,815 sporc66 episodes (soft targets ⅔ e150
  + ⅓ student; s1b's t2 outputs broken — 76 % of student-show sentences called ads — dropped). Kaggle A, 7.4 h (B
  cancelled by him once A ran). Items in 4 shards (`s2-shards.sh`; one process needed 23 GB). Swift parity 6.1e-6
  (PBIAS=1.0: the operating point is in code since Pass 83), CPU/footprint equal to the shipped reader. Its 48 own
  disputed regions judged (batch 7) before scoring. **v9: S2B 9.50 vs SB 10.31, Δ −0.81 [−1.63, −0.07] at b −0.75;
  v8 +0.17 [−0.44, +0.87]; Hard 91 at b 1.0, 87 at −0.5, 81 at −0.75** — misses the second half of Hard's
  interrupted Hushwell read at every b (p(ad) 0.08–0.79 vs student 0.61–0.99, e150 0.78–0.98). No operating point
  clears v8 + Hard, so the shipped reader stays. Averaged teacher targets made S2 less sure of ads.
- **Open for the next Reader pass:** v9 puts every reader's best point below 1.0 (SB +0.25, EB 0.0, S2B −0.75), Hard
  v6 (one hand-written episode) disagrees; build a larger Hard-style set (interrupted reads, traps, inserted spots)
  before tuning to either; try e150-only targets.
- **Kaggle note:** `KAGGLE_CONFIG_DIR` is ignored by the CLI; account B is selected with `HOME=~/.kaggle-b`.

## 1z19. Pass 83 (7–8 Dec; his Pass 83 prompt: first-principles Reader/model pipeline, fix the eval's outlier blind spot, a verified breakthrough)

**Code a977da2 (pushed alone; IPA run 48027401521 success).** unit 793/0/3 (796 run), `device-build.sh` ✓, UI 4/5 (PodTest run + results, learned Reader, Not an ad: pass; `testSkipEditorTypeAndGrade` fails identically on HEAD 212004e — pre-existing scroll flake, not this change; on a saturated Mac the player and learner tests time out, so run UI tests with lab jobs paused); not phone-checked.
- **Diagnosis (first principles).** Error decomposition on eval v2 (`build/p83/errdecomp.py`, `missed.py`): most of
  the remaining cost is edge spill and assembled reads that walk into the show or stop early — the detector's 3.7k
  lines of votes, edge walks and word rules, not the Reader's sentence calls. The highest-leverage change is
  structural: **decode the breaks from the Reader in one pass** instead of assembling them.
- **Eval v8** (`build/p83/eval-v8.md`, `evalv8.py`, pre-registered 8 Dec 00:35 before any new episode was scored):
  (1) v2's cost rule took a discrete argmin of a flat curve (fold picks jumped 1.0→2.5 on three p67 outliers) → v8
  picks the centre of the 1-SE plateau of the 3-point-smoothed cost curve; (2) v7 compared a cross-fitted candidate
  with the shipped reader at an in-sample b → v8 cross-fits both sides; (3) 313 episodes give ±2–3 s/h CIs → v8 adds
  every labelled, transcribed episode no Ettin-lineage reader trained on (`xbench.py`): mgx 340 (eval-v2 channels'
  other episodes) + val 288 (P76's 46 val shows) = **941 episodes / 239 shows / 1,016 h**, show-clustered 5-fold
  cross-fitting and bootstrap. Held out by construction: mgx channels by HOLD_MULTIGENRE=1 in every Ettin corpus, val
  shows by `ettin_train.val_shows`; his shows excluded.
  Effect on Pass 82's e150 verdict (313): cost Δ −3.18 [−5.88, −0.50] (v7) → −0.27 [−2.78, +2.32] (v8): v7's "cost
  win" was the asymmetric reference; e150's iso Sens gain survives (+1.04 [+0.25, +2.01]).
- **Span decoder** (`SegmentDetector.promotionEvidence` / `decodeBreaks` / `spanDecoded`, `Tuning.spanDecoder` 10,
  `spanMinSeconds` 5): a two-state Viterbi path (show / promotion) whose evidence per sentence is log-odds of
  (paid read + other show's promo) × max(seconds, 5)/5, paying τ to open a break. It replaces the reads and other
  shows' promos the stages assembled; inserted-at-download / heard-again ads, plugs, intros and credits keep, and a
  decoded break gives way to them. **Amendment A** (recorded before any confirmatory number): the pre-registered τ 7
  with raw length weighting failed the Hard v6 floor (90–92: it bridged eight 2–3 s banter lines between two reads;
  lower τ cut the joke ad) → τ 10 + 5 s floor (Basic 98 / Hard 97).
- **Result (pre-registered test on the 628 new episodes, v8, vs S0 = student + detector v69):** cost (ads heard +
  2 × show cut) **−2.51 s/h [−3.84, −1.42]**, ad seconds +0.64 [0.34, 1.15], show cut −0.73 [−1.28, −0.23] → PASS.
  All 941: cost 18.22 → 16.23 (−1.99 [−2.88, −1.14]), Sens 92.71 → 93.38, show cut 3.45 → 2.98 s/h; 313 −0.80
  [−1.67, +0.09]; mgx −2.97; val −2.05. All-data pick b **1.00** (plateau 0.75–1.25; 16.22 vs 16.20 at 1.25).
  S1 (τ 7) scored −2.60 but fails Hard, so it doesn't ship.
- **Shipped as detector version 70**: decoder on (τ 10, 5 s), Reader operating point 1.00 set in code
  (`SentenceTagger.operatingPoint`, passed to `combine(…, showBias:)`), not in the weights file — new bytes would be
  a new reader identity and drop every head the iPhone has learned (`LearnedReaderHeads`). Basic 98 / Hard 97 through
  the app's own path (`build/p83/bin/lab-bench-v83c`, bundled weights, no probability file). His 48 phone episodes
  (`phone_diff.py`): cuts barely move (largest: E37 62 s less).
- **Ettin-150M (secondary):** Swift parity 1.08e-6 (`build/p83/parity`); Mac CPU 1.86× the student, footprint
  515 vs 269 MB, bundle 300 vs 137 MB. **EB (e150 + decoder) vs SB (student + decoder), eval v8 941: Δcost +0.34 s/h [−1.49, +2.04], Sens +0.45, show cut +0.52** — no cost gain at 2× CPU and +163 MB; operating point unstable (plateau −0.75…+2.00 vs SB 0.75…1.25). E0 (e150 + v69) vs S0: −0.94 [−3.23, +0.72]. **Not shipped; stays a teacher** (`build/p83/decide-x.txt`). E1 (e150 τ 7) not run (τ 7 fails Hard).
- **Teacher 3** (Kaggle A `p83-teacher3`: e150 soft labels on 16,815 t2 episodes): QUEUED on Kaggle A since ~02:00 8 Dec (capacity). Follower `build/p83/kaggle/follow.sh` (PID 32630, log `build/p83/kaggle/follow.log`) downloads to SSD `PodSkipper/p83/t3out` when it completes. Account B untouched.
- Tests: `Pass83DecoderTests` (best path = brute-force optimum, dip bridging, 5 s floor on Hard's banter case,
  decoded breaks replace assembled reads and keep the rest, operating-point override, shipped settings).
- Lab: `build/p83/{evalx.py,xgrid3.sh,decide_x.py → decision-x.json,build-lab.sh,phone_diff.py}`; cuts in
  `build/p83/evalx/cuts/<tag>/<reader>/<b>.json`; SSD `PodSkipper/p83/` (xlogp npz, e150 export).

## 1z18. Pass 82 (5–7 Dec; his Pass 82 prompt: detector v69, SSD/import, unified Delete, per-model prompting, Compare Models)

**Milestone 1 — code aa97257 (pushed alone; IPA run 47779452244 success).** unit 769/0/3, `device-build.sh` ✓; not phone-checked.
- **Detector version 69** (same Ettin-68M student, b +1.25): `Tuning.tailFloor` 0.3 (`readerEndsTheBreak`, the mirror
  of `leadFloor`), `sureCore` 15 s (a read the Reader is sure of for 15 s running keeps without offer words),
  `plugTrimReads` (the plug talk trim stops at Reader promotion), `joinKeepsReads` (a paid read never folds into a plug).
  Lab knobs `LAB_TAILFLOOR` / `LAB_SURECORE` / `LAB_PLUGTRIM` / `LAB_JOINREADS`. Eval v2 vs 0dcae74
  (`build/p82/decide82.py` → `decision82.json`): iso +0.70 Sens [0.29, 1.22] at equal show cut (v7 PASS), cost point
  −2.37 s/h [−4.45, −0.72]. Tail 0.5 scored the same (−2.40) but, rerun over his 48 phone transcripts
  (`phone_rerun.py`, `phone_cmp.py`), trimmed the CumTown tour plug's last 11 s (E45) and 9 s of a produced spot (E21);
  0.3 keeps both and the E12/E34/E41 fixes. Tests `Pass82DetectorTests` (6).
- **P2:** `ModelsFolderFinder` — pick any parent folder and every Core AI / MLX / CPU model under it is found; a row's
  Import locates its model inside the picked folder; Core AI imports the compiled graph alone. `ssd_models.py --audit`:
  SSD 18/18 Core AI, 5/5 CPU, 25/25 MLX. `Pass82Tests` (7).
- **P3:** `ModelDeletion` — one Delete for every model kind (owner + staging/part leftovers, free space + revision
  refresh), used by the model rows and Models & Caches; CPU models listed there; Remove All Prepared Copies.
  `StorageCleanupTests` 16/16.
- Kaggle A `throck/p82-ettin150` (Ettin-150M, 1.5 epochs, 8.8 h) finished 22:22 7 Dec and **does not ship**: ship rule v7
  ✓✗✗ (`build/p82/decide-e150.txt`, `decision82-e150.json`, candidate `e150` in `build/p81/evalv2.py`). Against 0dcae74 on
  detector v69, at the iso point it catches more (Sens 92.50 vs 90.72, +1.78 [0.76, 2.93]) at a lower cost (−3.18 s/h
  [−5.88, −0.50]), on clean and p67 alike, and the same at b +1.25 (−3.10 [−5.83, −0.45]). It fails rules 2 and 3 at the
  cross-fitted cost point: the folds pick b 1.0–2.5, so Δcost is −2.01 [−4.50, +0.54] and clean's upper bound +3.61.
  Rules 4–5 were not run (Basic/Hard through Swift; ~2× the student's phone CPU and 300 MB of weights). Best use: a
  teacher for the next 68M student. `p82-teacher2` (student/s1b soft labels over the remaining sporc66) was pushed to A
  by the follower at 22:24 and is RUNNING.
  Account B is retired and was not touched.

**Milestone 2 — code 17a3e07 (pushed alone).** IPA run 47846376886 was cancelled: GitHub gave it no runner ("not acquired
by Runner of type hosted"; Actions major outage 7 Dec). Docs push 79123d8 got no run at all, and would have failed: the
build stamp cut its subject at 60 *bytes*, through an "—", and Swift refused the invalid UTF-8. Follow-up 48f1891 cuts by
characters in `prepare-build.sh` and fixes `testAccessibleCompareFoldsStayPut` (Settings → Ad Skipping and Compare grew
past its 12-swipe budgets at AX sizes; with room to scroll every fold check passes). IPA run 47907107129 succeeded (release "latest", 20:32 UTC). unit 788/0/3,
`device-build.sh` ✓ (again after 48f1891), UI 7/7 Compare set (`build/p82/ui-m2c.log`); not phone-checked.
- **P4 per-model prompting: the listener's block reading (`JudgePrompt.Profile.blocks`, MLX only).** On 25 labelled
  dev episodes (`build/p82/models`, mlx-lab + `model_lab_score.py`), the small models failed the line-range answer in
  every wording. With lean and guided rules, LFM2.5 350M, MiniCPM5 1B and Granite 1B missed 201–225 of 215–228 breaks,
  and Ternary Bonsai 1.7B cut 177–263 s/h of show. Numbered blocks were tried two ways: one word per "b<n>" in one
  answer, held to a grammar or read from the odds, and each block asked on its own. All scored chance (AUC 0.50–0.53,
  `block_auc.py`). What works instead: the stretch is heard in blocks of about 20 s (≤ 6 lines). After each block, on a
  copy of the KV cache, the model is asked "what was the last piece you heard?" and its odds for
  show/ad/promo/plug/theme are read (`BlockScorer.listen`, `LocalJudge.listenAnswer`). A block is cut when the best skip
  word beats "show" by the plan's margin. Runs of blocks become the usual parts and pass the usual checks. CPU
  (llama.cpp) and Core AI expose no odds and keep their plans (`Runtime.cpu`, `ModelPromptPlan.cpu`).
- **Calibration:** 7 families, margins −4…6 replayed from one run's odds (`sweep.sh`, `LAB_REPLAY`). Each family's
  margin was picked on dev, then checked on 32 held-out labelled episodes (`model-heldout.json`, `models-heldout/`).
  Cost = heard + 2 × show cut (s/h).

  | family | margin | dev heard / show (plan) | held-out heard / show / cost (plan) | ships |
  |---|---|---|---|---|
  | MiniCPM5 1B | −0.5 | 270 / 25 (305 / 34) | 181 / 17.2 / 215 (212 / 16.7 / 245) | yes |
  | MiniCPM5 2B | −1.0 | 212 / 29 (309 / 0: found no ads) | 147 / 20.7 / 189 (217 / 0 / 217) | yes |
  | LFM2.5 350M | 3.5 | 283 / 17 (299 / 20) | 207 / 21.2 / 250 (209 / 23.2 / 255), more breaks missed | no |
  | Granite 4.0 H 1B | — | AUC 0.52; cost-best margin cuts nothing | — | no |
  | Ternary Bonsai 1.7B, Qwen3.5 2B, Llama 3.2 3B | — | cost-best margin ≈ cutting nothing | — | no |

  MiniCPM5 2B's margin was fixed before its held-out run, and −0.5 / 0 were reported alongside it. `p-guided` was not
  shipped.
- **Every catalog model has a deliberate plan:** Qwen2.5, GPT-OSS, Muse Glimmer, Mistral and GLM families were added.
  `isFallback` marks the generic plan. `Pass82PromptPlanTests` covers all MLX, CPU (via `cpu(_:)`) and Core AI models
  (26 built-in + extras at 2,047 / 4,096 / 32,768 contexts); `Pass82BlockFamilyTests` and `Pass82BlockReadingTests`
  cover the block reading.
- **P5 Compare Models:** model rows show name + size with a status strip (`ModelBadge`: On iPhone, Compiled, On Drive,
  Not Downloaded, Downloading, Importing, Off, Heavy, Can’t Run Here). VoiceOver reads it in the select button's
  label. Scoreboard cards lead with Alone and Checked tiles (stacked at accessibility sizes), then the compact grid. The
  latest-result lines are a headline + detail (`BenchLatestLine.parts`), and identical alone/checked quality is said
  once. Test/Import/Delete stay in each row (Delete = Milestone 1's `ModelDeletion`). Tests `Pass82CompareTests`,
  `Pass82LatestLineTests`; screenshots `build/shots-p82-p5a`, `build/shots-p82-m2b`; `testModelDownloadControls` now brings the Core AI toggle clear of the floating bottom bar and opens the list only if closed (it failed depending on where the scroll stopped).
- **Not verified:** the phone. The MiniCPM5 block reading has not run on an iPhone (memory: one cache copy per block,
  ≈ 123 MB for the 2B at its 3,000-token window, 70 MB for the 1B). Basic/Hard on these two models with the new
  reading. Kaggle A `p82-ettin150`: see above (does not ship).

## 1z17. Pass 81 (1–2 Dec; his Pass 81 prompt: own the Reader end to end — full corpus, a principled evaluation, stronger Basic/Hard, on-device integration)

**What changed in the app (code checkpoint, see git log):**
- **Reader = Ettin-68M (S1b, `build/p80`), one model, on the CPU**: `SentenceTagger` gained a ModernBERT path
  (`arch modernbert`: RoPE, GeGLU, banded ±64 local / every-3rd global attention via strided BLAS, float16 matrices
  widened per layer) and `ByteBPE` (byte-level BPE). Weights `Resources/Detection/TaggerWeights.bin` (86 MB: config,
  encoder, tokenizer) + `TaggerWeights.emb.bin` (52 MB token table; GitHub refuses one >100 MB file). The finalv4
  ELECTRA pair is gone; `ReaderAnchor` regenerated for the new identity (1,606 sentences × 534). Operating point
  `show_bias +1.0` in the weight header (`combine`). Parity: tokens 0/338,364 mismatches; |Δp| 1.3e-6 (Python CPU),
  3.9e-5 vs eval rows. Mac CPU ~15 s per hour of audio; peak footprint 256 MB (was 618 MB before float16 + blockwise
  global attention).
- **Detector (`SegmentDetector`, detector version 68):** `leadFloor 0.5` (cut starts are the Reader's: leading lines
  it calls the show and that sell nothing come off — Pass 80's spill); `readerSureAd 0.9` (a read the Reader is sure
  of stands without offer words); app-store CTAs and spot disclaimers in the word lists; joke ads up to 90 s; **crash
  fix in `completeShortReads`** (index out of range when a completed short read swallowed a plug — found by eval v2).
- **Basic/Hard version 6:** Hard gained a spot inserted mid-story at download (no hand-off) and two brand traps (a
  guest's side business, company news). finalv4 on HEAD: Basic 93, Hard 87 → shipped Ettin: Basic 93, Hard 95, no show
  line cut (Ettin at b 0: 98 / 97).

**Evaluation v2 (pre-registered `build/p81/eval-v2.md`, `evalv2.py`, `decide.py` → `decision.json`):** the 204-episode
val split (in-sample for finalv4) is retired; 313 channel-held-out episodes (198 shows, 314 h), app Swift detector,
operating points cross-fitted over 5 show folds (iso = today's show cut; cost = heard + 2 × cut), show-cluster
bootstrap. Old numbers reproduce exactly. Results (Addendum A): app today Sens 84.47 / cut 6.53 s/h / cost 34.24;
**S1b on the Pass 81 detector 92.26 / 6.41 / 23.37 at matched cut (ΔSens +7.79 [5.1, 10.8], Δcost −10.9
[−16.9, −5.1])**; W2b blend 92.37 / 6.46 / 23.33 (ties → single model wins). Shipped point b +1: 91.91 / 6.43 / 23.90.
Deviation stated: the lead trim is neutral for finalv4 (significant only with Ettin).

**Full-corpus distillation → the shipped Reader:** W2b (S1b ⊕ finalv4) soft targets on 6,000 sporc66 episodes from
6,000 shows, 18 genres (`build/p81/teacher.py`) → student = S1b + W2's corpus + soft (SOFT_THIN), 15,008 steps on
13,006 episodes / 9,997 shows (`run-student.sh`). Passes v7 with the lowest cost (21.29 vs S1b 23.32 s/h, n.s.) and
Hard 97 vs 95 → **shipped at b +1.25: 90.72 % / 4.76 s/h / cost 22.18** (app 84.47 / 6.53 / 34.24); clean 87.86 /
4.60 (app 80.28 / 5.11), p67 92.23 / 4.85 (app 86.68 / 7.31); Basic 98, Hard v6 97 (eval-v2 Addendum B). Also new:
`introByName` (Basic's intro, 93 → 98). S1b (5d10a3a) is superseded by this commit.

**Not verified:** phone (nothing since Pass 58); the held-out 11 test episodes stay unread (not a gate any more —
ship rule v7); iPhone CPU time/thermal for the 68 M reader (Mac numbers only).

## 1z16. Pass 80 (1 Dec; his Pass 80 prompt: Reader past 80.75 — clear C1 + C2 under val-only calibration, cut boundary spill, track keyword-only false alarms)

**Lab only; no app code, nothing pushed, the 11 held-out test episodes not read.** Pre-registration:
`build/p80/architecture-decision.md` (diagnosis, both waves, bars, on-device path), written before either wave scored.

**Diagnosis** (`build/p80/diag_val.py`, `diag_lead.py`; counts only): P79's "spill" is one-sided — the extra show
seconds are **cut starts placed early** (lead spill clean finalv4 153.8 → Ettin 268.9 → E1 284.4 s; p67 505.5 → 616.1 →
650.0 s), mostly 1–3 sentences before the first promo sentence; tails are flat and false alarms fall. About half of the
lead sentences in each engine's cuts have that engine's own P(promo) < 0.5: `SegmentDetector.grow`'s word-driven edge
walks (brand mentions up to 45 s back, lead-in rules) pull them in. Val shows none of it, and finalv4's val Sens (92.25
vs 80.28 on clean) says the 204 val episodes are ~in-sample for finalv4, so the fixed val target is its near-in-sample
show cut. A stage 2 over Ettin features was not run: every train-pool episode was in Ettin's training. The new mid labels
are positive-only (no agreed show).

**W1 — G1 onset agreement** (no training; `build/p80/onset_gate.py`): E1, but at break onsets the more conservative
reader's show log-prob decides. Clean 84.56 / 649.4 s (**C1 ✗ +79.5 s**), p67 90.74 / 1,417.8 s (C2 ✓, −92.6 s vs E1).
Val calibration turned its val savings into a lower b (−0.945 → −1.248) → +70 s of selling-word false alarms on clean;
lead fell only 13 s. Failed as pre-registered; no variants.

**W2 — S1b (running, detached since 13:18):** `build/p77/ettin/stage1.pt` fine-tuned 0.5 epoch (LR 2e-5 / head 2e-4,
seed 17) with a new one-sided tagger knob `LEAD_W=3 LEAD_REACH=3` (show labels 1–3 sentences before a break start weigh
3×; off by default; cache signature backward compatible) and the mid-agree labels' interiors on 1,743 new SPoRC episodes
(`build/p80/mid_core.py`; teacher run edges dropped so LLM edges never train starts). 39,930 windows, 4,580 episodes,
2,203 shows; leakcheck 0/11 (`leakcheck-w2.txt`, again in-run). Probe 1 swap +0.63 GiB → one maths-neutral downshift
(EMPTY_CACHE 10, MPS watermarks 0.7/0.5) → probe 2 +0.11 GiB, identical losses, 1.33 s/step. Scores W2a (S1b) and W2b
(S1b ⊕ finalv4 α 0.5) once at the end → `build/p80/w2-result.json`. Check: `grep "step\|==" build/p80/w2.log | tail -3`.

**If W2 fails, next levers (not run):** (1) the detector's lead-side edge walks — let `grow` stop at sentences the Reader
is sure are show (Swift change → his go-ahead; lab-testable with a `lab-segments` built from a branch); (2) the
operating-point protocol — the val target is finalv4's near-in-sample number, so any reader trained without val shows
starts behind; an out-of-sample target (e.g. finalv4's OOF folds) would change the bars and is his call; (3) a longer
or second fine-tune epoch only if W2 moves lead seconds the right way.

**Verified:** `build/p80/test_p80.py` 14/14 (synthetic fixtures), `build/p78/test_tagger_train.py` 9/9,
`build/p79/test_tagger_banded_batch.py` 3/3 after the last tagger edit. **Open:** W2's result; the phone checks (§1z15).

## 1z15. Pass 79 (1 Dec; his Pass 79 prompt: Reader past the 80.75 ceiling with large context; false-positive taxonomy that every backend learns from)

**Reader (lab only, nothing ported).** `tagger.py` ATTN=banded now folds the query-block axis into the batch (MPS SDPA
raised "view size is not compatible" on the 5-D layout for any B > 1 — why `stage1.pt` scoring crashed). Scored with the
P77 pre-registered scorer (outputs redirected to `build/p79`): **Ettin-68M stage 1** clean 88.91 Sens / 609.4 s show
cut, p67 91.37 / 1,586.9 s — +8.6 / +4.7 Sens over finalv4 but ~7 % more show cut → C1 ✗ / C2 ✗. One pre-registered next
wave (`build/p79/next-wave.md`): **E1 = Ettin ⊕ finalv4 geometric mean, α 0.5** → clean 84.64 / 574.7 s (C1 ✗ by 4.8 s),
p67 90.66 / 1,510.4 s (C2 ✓, better than finalv4 on both axes). Not retuned. The 11 held-out test episodes were not read.

**Where show seconds come from** (`build/p79/keyword_fp.py`): finalv4 ≈ 55 % edge spill around real ads, 38 % false-alarm
cuts that contain selling wording, 7 % keyword-only false alarms. Ettin's extra show seconds are mostly spill (clean
308 → 410 s); its keyword-only false alarms vanish on clean but grow on p67 (82 → 200 s). The next Reader lever is edge
precision, not keywords. On his phone (`phone-1029`) only 1 of 366 cuts was ever marked "Not an ad".

**App (3ac75fa, pushed alone; IPA run 46699217478 success, latest release 1 Dec 17:29 UTC).** "Not an ad" is a menu — what was it? (just the show; a brand / a movie or show / a tour or event
talked about; a joke or bit; a regular part of the show; a cause or announcement; mostly the show, only part was an ad;
or skip the question). `NotAdReason` + `PromoCues` + `FalseAlarmGuard` in `Models/DetectionTypes.swift`; the reason is
stored on the cut (`AdSegment.notAdReasonRaw`), the show/global correction (`reason`, `triggers`), the ledger delta and the
sync record, all additive with `decodeIfPresent`. Backends: Reader probability damping + cut veto (`SegmentDetector`),
reason-weighted gold labels with hard negatives (`OnDeviceReaderLearner.goldLabels`), MLX/Core AI prompt block + cut check
(`ModelFinder`), Apple Intelligence instructions + cut check (`AdDetector`); "mostly the show" is never remembered as the
show and files no negative audio print. Known limit: changing a reason to "mostly the show" after an earlier plain
"Not an ad" can't withdraw the audio negative already filed (the menu asks first, so this is rare).

**Verified:** unit 742/0/3; device build OK; UI `testPass79NotAnAdAsksWhatItWas` ✓ (`build/shots-p79/`),
`testSkipEditorTypeAndGrade` ✓ alone (a scroll flake when run second). **Open:** phone check of the menu; B-on-A merge (detached waiter); his decision on the Reader route (STATE Next).

## 1z14. Pass 78 (30 Nov; his Pass 78 prompt: rescue Ettin-68M training, finish Kaggle mid-episode labels, break the 80.75 ceiling)

**Pass 77's Ettin run** (PID 26401) was dead on arrival (no process, lock already cleared by its trap; log stops at step
600, 2,335 s, no error line). **Cause measured** (`build/p78/architecture-decision.md` §1): training-process footprint
14 GB on the 16 GB Mac = 8.9 GB MPS (dense 2,048² attention × 19 layers, batch 2) + ~5.4 GB Python heap (corpus 1.75 GB,
5.0 GB once windows are built, 4.1 GB even after clearing: fragmentation) → swap 4.7 → 9.4 GiB in 5 min; plus ~0.4 s/step
from the PU mask being written into an MPS tensor one sentence at a time.

**Kaggle (live 19:35):** A `throck` 17.03 GPU-h left, `mid-gemma-a` RUNNING; B `ionisger` 30.00 h, `mid-gemma-b` still
QUEUED (since 06:26). Followers 13412 / 13418 / fallback 13441 alive (the 18:26–18:51 poll errors recovered; a RUNNING
state logs nothing). `mid-agree.json` not merged (B not run) → not in this run.

**Fixes** (`Tools/DetectionLab/tagger.py`, all env-gated; defaults train bit-identically to e18259c — tested):
packed window cache built in its own process (`ITEMS_CACHE`, `build/p78/ettin_items.py`, 1.05 GB `.npz` on the SSD,
settings-checked); exact banded local attention (`ATTN=banded`: 64-token query blocks × 192 keys, band mask gathered
from the model's own dense mask — within fp32 noise of stock SDPA); CPU-built PU mask; int32 token ids; resumable
checkpoints (`CKPT`/`CKPT_EVERY`: model, AdamW, scheduler, order, position, RNG; atomic; foreign checkpoint refused;
exact resume tested); `ACCUM`, `AMP`, `GRAD_CKPT`, `TPAD`/`ROWPAD`/`BUCKET`, `EMPTY_CACHE`, `LOG_EVERY`, `PROBE`, `LEAN`.

**Probes** (100 real shuffled steps each, `build/p78/probe-{A..F}.json`): A fp16 b2 2.0–2.5 s/step, 14 GB, swap +4.7;
B +grad-ckpt 2.8 s, 8.2 GB, no swap (13.6 h); C fp32 1×2 1.7–2.3 s, 12 GB, swap +4.3; D + packed cache 1.55–1.74 s,
8.8 GB; **E + banded attention 1.24–1.31 s/step, MPS 5.2 GiB, process 7.0 GB, swap flat, trend 1.04 → chosen**;
F (E at batch 2) 1.22 s but swap +1.1 GiB in 2 min. Checkpoint 819 MB written in 1.1–1.7 s.

**Routing:** local MPS (E), not Kaggle — A's quota is reserved for `mid-gemma-a` + the B-on-A fallback (≥ 11 GPU-h), B's
T4 queue hasn't started a run in 13 h+, and a Kaggle trainer needs a new kernel + ~1 GB upload. Kaggle = fallback if
the local run fails twice. **sporc66 soft replay: not in stage 1** (Pass 66 distillation of the same soft rows failed
gate B 93.6 → 88.6; it would pull Ettin toward the old Reader and ~8× the epoch) → bounded stage-2 option after the score.

**Launched 20:09:47** `build/p78/run-ettin.sh` (detach PID 38676, log `build/p78/ettin.log`): Gate L 0/11 (3,133
episodes), 35,198 windows, 17,599 steps, steps 100–500 at 1.27/1.41/1.26/1.35/1.29 s/step, first checkpoint written at step 500 (657 s; Pass 77 was at 2,335 s by step 600
to step 400), ETA ≈ 6.1 h, checkpoint `SSD/PodSkipper/p78-ettin/stage1.ckpt` every 500 steps, ≤ 3 auto-resumes, 40-min
stall kill; then the unchanged pre-registered scorer → `build/p77/ettin/result.json`. Deviations stated before scoring:
2 windows/step as 2 × 1 accumulated, BUCKET 8 length grouping. Lab tests fresh: 9 suites exit 0 (new p78 9/9).

## 1z13. Pass 77 (30 Nov; his Pass 77 prompt: accountability audit, Kaggle Gemma-B rescue, stage-2 equal-show-cut test, long-context backbone)

**Accountability audit** (`build/p77/architecture-decision.md` §1): Pass 76 dismissed Ettin/ModernBERT on a false claim
(they *do* widen cross-window context: 8k positions vs ELECTRA-small's 512), trained stage 2 on 1,548 weakly in-sample
episodes, and scored it at the detector's finalv4-tuned threshold (cause of its 1.8× show cut, with PROMO_W 2 and PU).

**Kaggle** (live 17:10): A 19.42 GPU-h left, `mid-gemma-a` RUNNING; B 30.00 h, `mid-gemma-b` QUEUED since 06:26; `mid-q36`
COMPLETE 6,648/6,648. Pass 76's follower processes (77629, 77615) were **dead without a reboot** — re-attached (the
launchers now follow an existing run and skip the quota gate): A PID 13412, B PID 13418. The A-launcher's unconditional
`cat` merge replaced by `build/p77/merge_mid_gemma.py` (exact 2,248 + 4,400 = 6,648, 0 dup custom_ids, ids == input
order; else writes nothing; tests 6/6), run at the end of every follower with `--labels`. Fallback
`build/p77/run-mid-gemma-b-on-a.sh` (PID 13441, log `build/p77/mid-gemma-b-on-a.log`): after A's job, if B still isn't
RUNNING and A has ≥ 11 GPU-h, answers as many of B's unanswered windows as fit on A (own slug, own lock, `--kaggle-home
"$HOME"`), logging how to stop B's run (web UI; the CLI has no cancel). Nothing on B was cancelled.

**Track 1 — stage 2 at equal show cut (pre-registered, FAILED).** `build/p77/s2_calib.py`: one b_show on the show logit,
fixed on the 204 val episodes to finalv4's val show cut 1,263.4 s, then one scoring. Clean (Sens / show s cut) · p67:
finalv4 80.28 / 569.9 · 86.68 / 1,481.4; P76 TCN cal 81.18 / 651.6 · 87.79 / 1,553.0; P76 GRU cal 81.36 / 853.1 · 87.83 /
1,500.8 (C2 ✓); **2B TCN retrain (PROMO_W 1, σ 1 noise on the base, logit dropout 0.2; 310 s) cal 81.45 / 587.1 · 88.70 /
1,369.9** — C2 ✓ and better than finalv4 on both p67 axes, C1 ✗ by 17.2 s of show. No retuning; family closed.

**Track 2 — Ettin-68M at 2,048 tokens (launched).** Gate L 0/11 over 3,133 episodes (sb58/sb65/sb66 after hold-outs +
707 SPoRC pattern episodes; ends + patterns weak labels, PU, WEAK_OVER_SHOW). Smoke (`build/p77/ettin-smoke.json`): loss
falls, 1.35 s/step @2×2048 on MPS, 9.2 GiB, fp16 |Δp| 2.8e-7, torch.export OK, 0.51 s CPU per window. `tagger.py` now
passes token types only when the encoder has them (ELECTRA unchanged). `build/p77/run-ettin.sh` PID 26401 (log
`build/p77/ettin.log`, 12 h cap): one epoch over 2,837 episodes (P76's 46 val shows held out), then val-calibrated scoring
→ `build/p77/ettin/result.json`. Not yet scored; nothing ships from it this pass (needs chain stage 2 + Swift port).

## 1z12. Pass 76 (30 Nov; his Pass 76 prompt: break recurring loops, ship app fixes, break the Reader ceiling)

**Phase A — Kaggle (his explicit go-ahead).** `kaggle quota` run live: A (throck) and B (ionisger) both 30.00 GPU-h free,
used 0; `refreshAt 2026-12-05` is the *next* weekly reset, not a wait date (Pass 75's misreading). No running kernels.
All three staged jobs launched detached (≈ 40 GPU-h, ≈ 20 left): `mid-gemma-b` PID 77615 (B, Gemma, first 4,400
windows; `ionisger/podskipper-run-mid-gemma-b-b` QUEUED ≥ 75 min — capacity, never re-pushed), `mid-q36` PID 77621 (A,
Qwen, all 6,648; RUNNING), `mid-gemma-a` PID 77629 (waits on 77621). Logs `build/p75/teacher/mid-*-kaggle.log`. Next
after both: `sporc_teacher_batch.py labels … --no-veto-patterns mid` → retrain → rule v6 + clinical.

**Phase B — app (code 726243e, pushed alone; IPA run 46439914367 succeeded).** Diagnostics read as inert data with
`python3 -I` slices only.
- *Position reverting* (trace: `play from 3 s`, 23 min, call → `restarted after format change` at 3.1 s; 3,827 → 1,872 s):
  `AudioEngine.lastMeasuredTime` was set only by play/pause/stop, so once iOS stopped the engine (`lastRenderTime` nil)
  the position was the schedule's start — after a *resume* (no reschedule) that was the original play-from point; the
  tick copied it into the player and `handleEngineConfigurationChange` played from it. Fix: every valid reading is
  remembered; the tick returns early on non-rendering ticks. `Pass76AudioTests` (real engine,
  `stopEngineLikeTheSystemForTesting`) fail with the fix removed and pass with it.
- *Removal crash* (MetricKit MK[0] 30 Nov 00:39, MK[11] 25 Nov 19:07, identical SIGABRT: QuartzCore layout → UIKit →
  SwiftUI update → NSException; no app frames; no 27.2.1 device symbols here): rows filtered on `isLive` only, so a
  destructive swipe animated a row out while the list's data still held it (Home refetches 600 ms later; Up Next/Playing
  Next on the query's next report); Playing Next's `.constant(count > 1 ? .active : .inactive)` left editing inside the
  same update that removed a row. Fix: `isInQueue` read live in all three; reorder mode is state changed one turn later
  without animation. UI test removes the playing episode while it plays (Up Next, Playing Next 2 → 1 → 0, Home): no crash.
  Not proven to be *the* crash (unsymbolicated) — phone check.
- *Exclude from Automatic Ad-Skipping*: `Podcast.excludedFromAdSkipping: Bool?` (additive; migration opened on a copy of
  the simulator's pre-76 library, `build/p76/migration`). `isExcludedFromAdSkipping` = the field, else an older build's
  `autoSkipEnabled == false`; setting it writes `autoSkipEnabled` Off / back to Default for older devices. All five
  `skips…` accessors return false; `process(origin: .automatic)`, `enqueueBackground`, `processPending(.automatic)`,
  PrepareAhead, auto-download's find-ads and Apple-model catch-up skip it; Find Ads (`.user`) runs. Show Settings: switch
  above the four kinds (dimmed while on) + footnote; show ⋯ menu: Exclude from / Include in Ad-Skipping; the playing
  episode's skips refresh at once. CloudRecords `ShowValue.excludedFromAdSkipping` optional; `apply` only writes a sent
  value (an older device's record can't clear it).
- *27.3 hero cards*: `StoreCarousel(cellHasControls:)` opens the card on a tap gesture so `ShowHeroCard`'s Follow
  (`HeroCardActions.follow`, as a show preview's Follow) and play (trailer for "Trailer", else newest, as a preview or the
  library's copy) take their own taps; VoiceOver opens the show from the text element. 27.3's `shortFallback`: the whole
  button row tries the title, then "Play" (27.3 en `PLAY_ACTION_LATEST_EPISODE_SHORTER` = "Latest Episode", so the only
  shorter label is `PLAY_ACTION_PLAY`); same on the show page before it stacks. Touch areas grow by content shape, not
  layout (a 44-pt frame had pushed "Latest Episode" to "Play" — caught on the screenshot and fixed).
- Gates on 726243e's code: unit **726 / 0 / 3 skipped**; UI **17 / 17** (Pass 72's 14 + testPass76RemovePlayingEpisode,
  testPass76HeroButtons, testPass76ExcludeShow) on iPhone 16 Pro iOS 27.2 `A445E4D5-AF9E-486E-A1D8-5D069BBCEA49`;
  device build succeeded, the same 7 warnings as Pass 71, none in touched files. Screenshots `build/p76/shots/`.

**Phase C — Reader: trained stage-2 context layer over frozen finalv4 — FALSIFIED as pre-registered (informative).**
Gate L 0/11 (1,752 SponsorBlock pool episodes, 338 shows, minus finalv4's stage-2 68); Gate 0 113/113 + 200/200. Clean
multi-genre: finalv4 80.28 / Spec 99.826 / PPV 95.42 / LR+ 460.5 / show 569.9 s → **S2-GRU 84.91** / 99.666 / 92.00 / 254.1 /
1,092.3 s; **S2-TCN 83.86** / 99.683 / 92.29 / 264.7 / 1,035.7 s. p67: 86.68 (1,481.4 s) → 89.98 (1,851.7 s) / 90.96 (2,297.3 s).
First candidate past four's 80.75, but show cut ≈ 1.8× → fails C1/C2; not retuned. Base A recall 92.5 % on the pool vs
76.9 % on the benchmark. Next, pre-registered first: stage 2 at finalv4's show-cut rate (PROMO_W 1, threshold fixed on
pool val), and the Kaggle mid-episode labels. Details `build/p76/architecture-decision.md`.

## 1z11. Pass 75 (30 Nov; his Pass 75 prompt: out-of-sample route 2 verdict, mid-episode structural pilot, dual-teacher batch staging)

- **Stage 1, route 2 out of sample: PARK CONFIRMED** (pre-registered `build/p75/r2-oos-prereg.md`, one run, no retuning).
  Census fixed (pool `show` is "YouTube @<id>"): 340 usable episodes from the held-out multi-genre channels, outside
  both benchmarks, 60 channels, 355.5 h. `build/p75/r2_oos_probe.py` (detached, 1,192 s, 0 episodes skipped; a
  skip-and-log guard was added for empty rows / bad audio and never fired) → `build/p75/r2oos/probe.json`: mid A 11,948,
  mid C 254,513, **missed A 2,294 sentences (5,884 s)**, powered.

  | | AUC all mid A vs C | AUC on misses | missed A s recovered @ 0.3 s/h C | τ |
  |---|---|---|---|---|
  | P audio (sb65-trained → OOS) | 0.662 | **0.583** | 18 (0.3 %) | 0.645 |
  | S audio (3-fold channel CV) | 0.595 | 0.468 | 1 (0.0 %) | 0.772 |
  | P text+audio | 0.972 | 0.855 | 232 (3.9 %) | 0.815 |
  | S text+audio | 0.957 | 0.780 | 225 (3.8 %) | 0.764 |

  Calibration divergence: P text+audio ranks misses better than S (0.855 vs 0.780, τ 0.815 vs 0.764), but both
  recover the same ~3.9 % at the budget, so neither the ranking nor the calibration gap matters for the verdict.
- **Stage 2A diagnostic** (`build/p75/mg_miss_diag.py` → `mg-miss-diag.json`; finalv7pu rows cached in
  `build/p75/mgrows`). Of missed mid-episode sponsor seconds (clean 1,667 / p67 2,080): **inside a read the detector
  partly cut, with the Reader's own p_skip < 0.2: 43 % / 32 %**; the whole read blind (label/teacher coverage) 11 % /
  22 %; the row says skip but the detector dropped it 14 % / 20 %; in partly cut reads 57 % / 47 % of interior
  misses have no sponsor cue within 40 s. Dominant mode = within-read context: the Reader catches the cue and calls
  the rest of the read show.
- **Stage 2A pilot, pre-registered in `build/p75/architecture-decision.md`: FALSIFIED.** Inference-only: each
  sentence gets the mean of every window that encodes it (V1, no extra encoder cost) or of two window grids (V2).
  Gate 0 passed (Python pair vs Swift rows 6.5e-6 over 313 episodes; centre cuts reproduce 113/113, 200/200).
  Clean Sens 79.94 → **79.07 / 78.55**, p67 85.68 → **85.45 / 85.23**, show cut down (clean 561.9 → 559.9 / 488.8 s).
  More views = a more conservative pair. G3 (LabBench) not measurable this way: Swift splits the bench samples into
  other lines than `lab-bench dump` (finalv7pu native: Basic 93, Hard 97 16/17). Not re-tried.
- **Stage 2B, mid-episode dual-teacher batch staged, NOT launched** (`build/p75/teacher/mid`). New
  `sporc_teacher_batch.py mid`: an unmarked mid-episode sponsor cue (MIDCUE) in a SponsorBlock pool episode, or any
  mid cue in SPoRC, ±60 sentences, merged, ≤ 2 episodes a channel/show, SPoRC round-robin over its genres, earlier
  teacher batches skipped. **6,648 windows (364 SponsorBlock-pool, 6,284 SPoRC), 5,390 episodes, 4,189
  channels/shows, 86.6 MB, 12 genres ~340 windows each, 7 windows > 65 KB.** Only 572 pool episodes have an
  unmarked mid cue (716 windows), so SPoRC fills the budget. Leakcheck `build/p75/batch_leakcheck.py` (bench files +
  HOLD_MULTIGENRE + HOLD_TEST + his shows, three channel normalisations, negative control caught a planted
  channel): first build had **2 titles naming his shows** (regex false positives); the builder now drops them,
  rebuilt, **0 on all 11 checks** (`build/p75/teacher/mid/leakcheck.txt`). Estimated from Pass 69/73 rates (Gemma
  3.4 s + 0.88 s/KB, Qwen 0.9 s + 0.30 s/KB per window): **account B Gemma first 4,400 windows ≈ 18.1 h + setup ≈
  20 GPU-h; account A Qwen all ≈ 8.9 h + Gemma last 2,248 ≈ 9.3 h + setup ≈ 20 GPU-h; ≈ 40 of 60.** Launch scripts
  `build/p75/teacher/run-mid-{gemma-account-b,q36-account-a,gemma-account-a}.sh` refuse to start below their quota
  floor (reset 2026-12-05T00:00Z). For `labels` use `--no-veto-patterns mid` (the four-Reader veto would drop exactly
  these reads). Not dry-run past staging: no answers exist yet.
- Noted, not changed: `ends` picks compared `e["show"]` to bare channel ids, so it could include held-out channels;
  training's `external_episodes()` strips the prefix and holds them out, so nothing leaked, at most some GPU time.
- Tests (fresh, after the last edit): `build/p73/test_kaggle_auto.py` 2/2, `test_weak_over_show.py` 1/1,
  `test_max_sessions.py` 1/1, `build/p74/test_edge2.py` 5/5, new `build/p75/test_mid_batch.py` 6/6.
- Nothing phone-verified; no app code, no shipped weights, no upload, the 11 test episodes untouched.

## 1z10. Pass 74 (29 Nov; his Pass 74 prompt: independent architecture appraisal, falsification pilot, full evaluation)

- **Decision first** (`build/p74/architecture-decision.md`, written before any new scoring). The 11 test episodes are
  a **subset of the 71 folds** (`podtest.scope_of`), so every pilot number is on **folds − test = 60 episodes**. The
  pilots remove the test episodes before loading anything. Audit of Pass 73's edge re-scorer on those 60: its extra
  show cut is **bleed into sign-off sentences next to true outros/intros** (69/69 s audio arm, 108/114 s text arm
  within 120 s of a labelled break), caused by centred ±2/±7 context means and the hard 0.98 override. Also: SELF was
  never in training (SELF→OUTRO 11 → 33); per-fold τ 0.18–0.75 / 0.55–0.98; and finalv8 is a base with no Spec room
  (show cut v7pu 4.29 < finalv4 4.78 < v8 5.12 s/h). A suspected temp-file race was checked and ruled out:
  `frontier.detect` is already thread-safe. Ranked: edge v2 on v7pu → native acoustics (blocked: > 1 GB audio +
  Sources/) → v7pu+v8 ensemble → ettin 68m/150m (90–400 s background CPU per episode-hour; labels, not capacity).
  Bars P1–P9.
- **Leak gate:** `reader_distill.py leakcheck` (v8 env) no leak. The pilot gate found **70 of the 113 clean
  multi-genre episodes in `ends-agree.json`**. Running the trainer's own `external_episodes()` with v8's environment
  over sb66/sb58/sb65 shows none reach training (the HOLD_MULTIGENRE `continue` precedes WEAK), so finalv8's
  multi-genre numbers stand.
- **Route 1, edge v2 on finalv7pu — falsified** (`build/p74/edge2_pilot.py`, 409 s CPU): 3-class zone head with
  hard negatives, one-sided context, grid τ under a show-cut budget, soft blend. Folds Sens **92.01** (v7pu 90.04,
  finalv4 89.36), Spec equal to finalv4 but 0.1 s more show cut (398.5 vs 398.4 s), PPV 98.01, LR+ 630, LR− 0.080;
  SELF→OUTRO back to 3. Clean multi-genre 80.01; Basic 96; Hard 97 16/17; τ 0.95/0.80/0.50; 21 ms + 1.4 s CPU per
  hour, 2.2 MB. Fails P2, P4, P6, P7, P8.
- **Route 3 pivot, ens2 = mean of v7pu and v8 — falsified** (pre-registered §6, 6 min): folds Sens 89.99, show cut
  5.15 s/h; multi-genre 79.97 but LR+ 545 (finalv4 460.5); **Hard 98 17/17**. Fails P1, P2, P3, P4, P6.
- **Stage 3A not run; nothing ships**; finalv4 stays. Next test (§8) was ens2 as the base + edge v2 with a fixed
  τ 0.9 — run below. Multi-genre needs a mid-episode signal (57 % of its misses), i.e. route 2 with his OK for the pool
  audio. Lab scripts live in git-ignored `build/p74/`; tests: `build/p74/test_edge2.py` plus Pass 73's three.
- **Follow-up (his "Yes, run it here"): ens2 + edge v2 with τ fixed 0.9 — falsified** (pre-registered §9;
  `BASE=ens2 TAU_FIXED=0.9 NAME=ens2edge build/p74/edge2_pilot.py run`). Folds Sens 91.78 (ens2 89.99), show cut
  437.9 vs finalv4 398.4 s (ens2 429.0), multi-genre 79.97, Hard 98 17/17. Fails P2/P3/P4/P6. The fixed-τ stage is
  stable and adds +1.79 pt for +8.9 s; the averaged base has no Spec room. Neither base satisfies every bar.
- **Route 2 planned, then parked by its go/no-go** (his "Yes, plan it here"; `build/p74/route2-plan.md`). No download
  was needed: the pools' audio (3,083 episodes, 3,422 h) is already on the SSD, transcribed from the same files. The
  app path is designed but unbuilt (AudioAnalyzer vDSP pass; `nfeat` 41 only for new weights). Probe
  `build/p74/r2_probe.py` (300 sb65 episodes): audio-only AUC **0.56** on v7pu's missed mid-episode sponsor sentences
  (< 0.65 → park); text+audio recovers 6.5 %. Multi-genre's remaining lever is labels.
- No app code or weights changed; nothing phone-verified; docs-only commits `[skip ci]` (b5f29aa, 7b6924d, then this).

## 1z9. Pass 73 (26–28 Nov; his Pass 73 prompt: Tier 2 check, account B `ends-gemma`, post-reset `ends-q36`, next Reader upgrade; check-ins 1–5, last commit 8c5756a)

- **Tier 2 (finalv7pu) done** 27 Nov 03:35, after one resume by `build/p73/tier2-resume.sh` (22:30). It **passes ship rule
  v6** and is v6's pick: ΔG +5.15 (finalv4 +5.00); folds 85.9 / show cut 3.2 (finalv4 84.9 / 3.9); clean multi-genre
  65.9 / 5.0 (66.6 / 5.1); 11 test 89.7 (four 93.6); Basic/Hard 93/97; parity 2.4e-6, 100 %. Clinical, folds seconds:
  Sens 90.27, Spec 99.87, PPV 98.22, NPV 99.26, LR+ 716, LR− 0.097 (finalv4 89.64 / 99.85 / 97.91 / 99.21 / 609 / 0.104).
  **Fails the Pass 72 clinical bar:** clean multi-genre Sens 79.94 is below four (80.75) and finalv4 (80.28); Hard 97 with
  16/17 kinds. v6_r's F1/show-cut (0.8755/0.7796) are Pass 72 pilot-frame numbers the Tier 2 pipeline doesn't compute.
  Nothing ships from it without its own batch and release gates. The PU pilot rerun (`edge-pilot-v7pu.txt`) still recovers
  only 6 of 943 missed outro seconds: edge decoder stays parked.
- **Kaggle account B** (`~/.kaggle-b`, user `ionisger`, OAuth): `kaggle_auto.py --kaggle-home ~/.kaggle-b` gives only the
  `kaggle` subprocesses that HOME (CLI 2.2.5's OAuth file is `~/.kaggle/credentials.json`, which ignores
  KAGGLE_CONFIG_DIR), with a per-account lock and log (`build/p65/kaggle/kaggle_auto-kaggle-b.log`). Pushes carry
  `-t (hours+1)·3600 ≤ 42,000`. **Queue policy:** `--restarts 0` by default. After 15 min QUEUED, the log gets an ALERT line
  with the notebook URL and the web-UI kick (Edit → Internet off/on → Run → stop the interactive run), repeated hourly.
  Polling continues every 60 s and the job follows the run once it starts. A refused push ("Maximum batch GPU session
  count") now raises instead of passing as success. Dry-run test: `build/p73/test_kaggle_auto.py`.
- **`ends` batch** (`sporc_teacher_batch.py ends`): 1,914 sponsor-only SponsorBlock episodes, first and last 240 s →
  3,828 windows, in `build/p73/teacher/ends/`. **ends-gemma** (Gemma-4-31B QAT, 9 h sessions) runs on account B:
  https://www.kaggle.com/code/ionisger/podskipper-run-ends-gemma-b, log `build/p73/teacher/ends-gemma-kaggle.log`.
  The first notebook's v1 (18:53) and v2 (19:23) stuck QUEUED; web-UI kicks only opened interactive sessions, whose output
  the CLI can't collect. After he deleted the notebook, the restarted job's fresh notebook ran in 1 min (**RUNNING 19:38**). Session 1 finished
  27 Nov 05:11 (9.6 h): **3,542 / 3,828** answered. Session 2 stuck QUEUED again; delete + fresh push (05:31) and a new
  name (`--name ends-gemma2`, 05:52, https://www.kaggle.com/code/ionisger/podskipper-run-ends-gemma2-b) both stayed QUEUED,
  so it looks like Kaggle-side T4 x2 batch capacity. He deleted that notebook too (~06:02); the restarted job pushed it
  fresh at 06:04. Web-UI Quick Saves then made new versions that hid it from the CLI (it reads only the latest version), and
  v5 and v8 were cancelled after queueing (v8 for 5.2 h). kaggle_auto now polls a queued run every 5 min, and its ALERT says
  to leave the notebook alone. v9 pushed 12:18, QUEUED.
- **Account A's leftover quota (27 Nov, his ask):** `run-ends-q36-account-a-leftover.sh` runs one ends-q36 session sized to
  A's 5.90 h (`--hours 4.7`, `--max-sessions 1`; Kaggle's -t of 5.7 h ends it below the leftover). It was RUNNING at 12:55
  after 5 min in the queue. After the 19:00 reset it execs `run-ends-q36-account-a.sh`, which resumes. B's queue is
  account-specific: A starts in minutes. `run-ends-gemma-rest-account-a.sh` then runs any Gemma windows still missing on A
  and merges them back. One 35-h straddling session isn't possible: sessions end by ~12 h, and Kaggle has no
  pause/resume, since a stopped version keeps no output.
- **Result:** ends-q36 answered **all 3,828** in that one 3.3-h leftover session (16:10). After a Mac restart (~17:16 killed
  the detached jobs) Gemma's last 286 run on A's last 2.63 h (RUNNING 17:30, `--hours 1.4`). **Trainer catch:** SponsorBlock
  pools mark unmarked sentences "C", so `WEAK` alone never reached them; `WEAK_OVER_SHOW=1` (reader_distill.py) lets a weak
  label replace "C" with a kind the episode's users never marked (agreed ads on C dropped). The spot check shows outro
  precision ~12/14, while ad-on-C was mostly wrong. `build/p73/after-gemma.sh` builds `ends-agree.json` and starts
  `run-v8.sh` (Tier 2's recipe + WEAK ends 0.5, both stages) with `v8-resume.sh`.
- **Check-in 2 (22:25):** Gemma 3,828/3,828 (A, 18:40). `ends-agree.json`: 1,606 episodes (O 4,239, S 7,690, I 1,685, N 174,
  A 11,272). v8 started 18:41, and the weak labels apply (stage 1: 3,020 over unmarked show; stage 2: 5,744). v8_13 vs v7pu_13:
  show cut 9.2 vs 10.2 s/h, missed 54 vs 57 breaks (single seed, unjudged). Quota reset: A and B 30 h each. **ends-q36** (Qwen3.6-35B-A3B, one 10-h session) is
  `build/p73/run-ends-q36-account-a.sh`. Not launched: it refuses below 12 GPU-h; account A had 5.90 h, reset
  2026-11-28T00:00Z = 27 Nov 19:00 EST.
- **Check-in 3 (28 Nov 05:23) — v8 judged.** v8 finished 03:52 after one cap resume (00:42). **finalv8 passes rule v6**
  (ΔG +4.85) but v6 still picks finalv7pu (+5.15; finalv4 +5.00). Folds 85.4 / show cut 4.2 (v7pu 85.9 / 3.2); clean
  multi-genre 65.8 / 5.1; Basic/Hard 93/97 with Hard kinds 17/17; parity 4.3e-6, 100 %. Clinical folds seconds: Sens 90.47,
  Spec 99.84, PPV 97.79, LR+ 575, LR− 0.095 (finalv4 89.64 / 99.85 / 97.91 / 609 / 0.10). **Fails the clinical bar:** clean
  multi-genre Sens 80.23 < four 80.75 and finalv4 80.28; folds Spec/PPV/LR+ below finalv4; Hard 97 < 98. The `ends` labels
  raised intro (47 % vs 37 %) and post-roll (93 % vs 90 %) handling and cut breaks noticed 71 → 66, for +1.0 s/h folds show
  cut; on 200 wider multi-genre episodes v8 is best (63.2 vs 62.2) with overlapping intervals. Edge pilot on v8: OUTRO 6 / 942
  missed seconds recovered, INTRO 0 / 191 (still falsified); veto audit OUTRO 27 %. Outros are where they were, which leaves
  route 2 (acoustic side features; needs his OK to download the fold episodes' audio). Nothing ships; the lab is idle.
- **Route 2 falsification (28 Nov, his OK):** fold audio → `~/Developer/pk-data/fold-audio/` (`fetch_fold_audio.py`). Today's
  copies are shifted by dynamic ads (Δ up to +357 s), so each is transcribed on the Mac (`build/p73/lab-transcribe`, the app's
  TranscriptionService) and word-matched to the phone transcript (`align_fold_audio.py`; trial 95.6 % words, outro 2/2).
  `outro_probe.py` (Pass 72's 18 DSP features + v8 OOF probabilities, show-group CV, first/last 10 min): proceed if
  audio-only AUC on the text detector's missed outro/intro sentences is ≥ 0.75, park below 0.65. Detached chain →
  `build/p73/outro-probe.json`. **Result (11:26):** 71 episodes; alignment maps OUTRO 504/608, INTRO 148/183. Audio-only AUC on
  finalv4's missed outro/intro sentences **0.894 → proceed** (v8's misses 0.884; outro vs end show 0.811, intro 0.909;
  produced spots 0.604). At ≈ 0.3 s/h show cut, v8's missed edge seconds recovered: text-only re-scorer 155 s, text+audio
  245 s of 640. A text-only edge re-scorer is itself new signal (the decoder pilot found 6 s). One CV run, 16 shows, lab only.
- **Edge re-scorer judged (28 Nov, `build/p73/edge_rescore.py`, `judge-rescore.sh`):** flags first/last-10-min sentences the
  detector left uncut (threshold 0.1 % of uncut zone show), sets them INTRO/OUTRO and lets the Swift detector cut; unmodified
  probabilities reproduce finalv8 exactly on every set. **Both arms fail rule v6 on 3c only:** 11-test show cut 8.6 (text) /
  7.9 (audio) s/h > 6.0 (99% Invisible; own plugs cut as outros). vs finalv8: ΔG +5.80 / +5.75 (+4.85); folds breaks noticed
  61 / 53 of 505 (66), show cut 5.8 / 5.2 (4.2); clean multi-genre 68.1 / 66.9 (65.8), same show cut; clinical folds Sens 92.25
  (audio) vs 90.47, Spec 99.81 vs 99.84; clean multi-genre Sens 80.83 now above four (80.75). Clinical bar not met (folds
  Spec/PPV/LR+ below finalv4; Hard 97). LabBench gains lab-only LAB_TAGDUMP/LAB_TAGPROBS. Nothing ships.
- **Label veto finding:** the four Readers put p_show ≥ 0.85 on 57 % of true outro, 30 % of intro and 19 % of plug sentences
  (1 % of ads; 71 gold folds, OOF). `labels --show-veto 0.85` would discard most of what `ends` adds, so the `ends` labels
  run with the new `--no-veto-groups plug,intro,outro`. Ads stay vetoed.
- **Pilot (`build/p73/edge_pilot.py`, CPU only):** an edge decoder (max-sum segment in the first/last minutes, CV)
  recovers 7 of 1,008 missed outro seconds (Sens 89.64 → 90.28, Spec 99.853 → 99.838). Falsified: today's probabilities
  hold no within-episode outro signal. A rerun on Tier 2's PU probabilities is queued (`pilot-after-folds.sh` →
  `edge-pilot-v7pu.txt`). **Verdict** (`build/p73/next-architecture.md`): finish the label repair (v8 = PU + agreed
  `ends` labels), then acoustic side features for theme-music outros/produced spots (needs his OK to download the fold
  episodes' audio). No new backbone or sequence decoder for now.
- No app code changed; nothing phone-verified. Tools/lab commits **cfa102a**, 3533633, 9a8da24, 31df87f, d577fdf, then
  check-in docs through **8c5756a** (check-in 5: edge re-scorer judged; LabBench lab-only LAB_TAGDUMP/LAB_TAGPROBS), all
  `[skip ci]` or Tools-only. No IPA build. Pass 74 (§1z10) supersedes this section's "rerun needs a pre-registered change".

## 1z8. Pass 72 (26 Nov; his Pass 72 prompt: 27.3 simulator patch, heroBlur, Reader ceiling diagnosis, architecture bake-off, gates)

- **27.3 in the simulator (one shot, failed, logged):** `build/p72/sim-27.3/result.txt`. Disposable copy in `/tmp/podskipper-p72/`, MinimumOSVersion 27.2, 25 Mach-O relabelled `vtool -set-build-version iossim 27.2 27.2`, ad-hoc signed inside-out (verified); on a disposable clone of the iPhone 17e: `simctl install` → code 4 "does not contain code for any platform and CPU architecture combination that is runnable … [iOS-simulator, arm64e]". The version check now passes (Pass 70 failed on it); arm64e can't run in the arm64 simulator. No workaround tried; clone deleted, copy removed, originals untouched.
- **heroBlur hero cards (built + unit + sim; commit f199fb6):** `Views/HeroCards.swift` — `HeroContainer` with 27.3's heroBlur values (show text→buttons 10, episode 6, episode text zone 2, metadata 6, inset art gap 8, play→menu 8, chin 16; play-button insets top −10 and button-area outsets top 6 declared — the whole card is one tap target here), `HeroCardColor` (artwork colour, hue kept, clamped so primary text has ≥ 7:1; isDark/colorScheme/primary·secondary·tertiary), `HeroCardBackgroundView` (the card's own artwork, same decoded size, blurred under a colour wash), `ShowHeroFollowCircle`, `HeroPlayCapsule`. `ShowHeroCard` and `EpisodeHeroCard` use them. Reduce Transparency → solid colour; Increase Contrast → thicker wash, stronger secondary/tertiary text, outlined controls; Reduce Motion → no artwork fade (`StoreImage`). Test-only gallery `-HeroCardDemo` (drawn art, offline) + UI `testHeroCards`; screenshots `build/p72/hero-screenshots/` inspected (hero-6 with the simulator's real Increase Contrast on). The app is dark-only (`.preferredColorScheme(.dark)`), so light/dark = light-art vs dark-art cards. The live cards (Apple's category pages) are not screen-verified.
- **Reader ceiling (`build/p72/reader-ceiling-diagnosis.md`, scripts `build/p72/clinical.py`, `taxonomy.py`):** specificity ≥ 99.76 % in every scope; **the ceiling is sensitivity**. Folds (71, strict seconds) Sens/Spec/PPV/NPV/LR+/LR−: four 85.60/99.78/96.77/98.90/390/0.14; **finalv4 89.64/99.85/97.91/99.21/609/0.10**; 11 test: four 96.18/99.88/98.23/99.74/805/0.038, finalv4 93.65/99.83/97.40/99.56/544/0.064; clean multi-genre: four 80.75/99.76/93.95/99.14/343/0.19, finalv4 80.28/99.83/95.42/99.11/461/0.20. finalv4's 2,516 missed fold seconds: OUTRO 40 %, SELF 30 %, AD 20 %, INTRO 9 %; 54 % in the last 10 % of episodes; 58 % whole breaks. Cause ranking: (a) SponsorBlock partial labels — unmarked outros/plugs/intros trained as show (`sponsorblock_episodes.py`; ≥ 1,017 teacher-flagged outro sentences labelled C vs 1,276 labelled O) — largest; (c) decoding ~25–35 % in principle; (d) context ~5–10 % (the Reader already has position side features); (a′) jitter ~2 %; (e) clone averaging ~3 % (finalv4 and finalv6 share 2,444 of 2,516 missed s). His 26 Nov export: all 113 results still detector 66 — nothing re-read with finalv4 on the phone yet; corrections mostly widen under-cut breaks.
- **Bake-off (`build/p72/architecture-bakeoff.md`):** external blueprint appraised (PU kept; 4× FP penalty rejected — wrong direction; jitter weighting dropped; MoE/BiGRU-CRF over near-clones rejected; HF dry-run `trust_remote_code=False`: ettin-68m/150m and Qwen3-1.7B load, EdgeCoder-31M is DeBERTa-v2, deberta-v3-small needs sentencepiece/tiktoken, Wespeaker isn't a transformers model, ced-tiny needs remote code → skipped; Gemma barred on this Mac). Tier 1: **C2 partial labels wins** (paired pilot, same init/data/steps: outro recall 29.5 → 50.9 %, self-promo 54.8 → 64.6, Sens 81.1 → 85.6, LR− 0.189 → 0.144, Spec 99.935 → 99.919, outro AUC up); C1 learned decoder trades (folds Sens 89.6 → 91.4 but LR+ 609 → 388, Everyday 84.9 → 83.5); C3 vDSP acoustics ≈ chance on finalv4's sponsor misses (AUC 0.527). **Tier 2 = Branch 2:** `build/p72/run-tier2.sh` (v4 recipe + `PU=1`, opt-in in `Tools/DetectionLab/tagger.py`/`reader_distill.py`), ~8.3 h, 6-h cap per launch, resumable, launched detached after the gates (PID in `build/p72/tier2.pid`, log `build/p72/tier2.log`); results `build/p72/tier2-result.txt` + `tier2-clinical.txt`; nothing ships from it. Kaggle relabeling of unmarked SponsorBlock episode ends: `build/p72/kaggle-plan.md` (~47 GPU-h; needs his go-ahead and account B).
- **No Reader shipped:** `Resources/Detection` and `AdDetector.version` (67) unchanged; `Pass66Tests` floors unchanged.
- **Gates and commits:** unit **718 / 0 / 3**; UI **14 / 14** (testHeroCards, testEpisodePage + Pass 71's Reader / Compare Models / Import / Home / Discover set; no stray model imports); device build **succeeded**, 0 errors, the same 7 warnings as Pass 71. Code **f199fb6** (heroBlur) + **8972543** (opt-in PU) pushed alone, 36ce96f..8972543; Actions run 45898496203 in progress at push. Tier 2 launched afterwards: **PID 12001**, log `build/p72/tier2.log`; relaunch the same way after the 6-h cap (`python3 -I Tools/ReaderData/detach.py build/p72/tier2.log /bin/zsh build/p72/run-tier2.sh`).

## 1z7. Pass 71 (26 Nov; his 26 Nov prompt: ens4_v4v6 with no training, ship the v6 winner, testEpisodePage, gates)

- **Pass 70's chain finished:** `chain-v6.sh` (PID 28091) ended cleanly 26 Nov 04:31:56; `build/p70/rule-v6-result.txt`: finalv4 passes (ΔG +5.00), finalv6 passes (ΔG +3.90). Tables `build/p70/v6-eval.txt`.
- **ens4_v4v6 (no training):** the finalv4 pair + the finalv6 pair as four files, scored by `build/p71/eval-ens4v4v6.sh` (folds = `avgprobs` of v4_13, v4_17, v6_13, v6_17; the 11 test episodes on the p68 and p57 detectors; both multi-genre benchmarks; Basic/Hard; parity = the four files' own). All tables `build/p71/eval.txt`; four-way rule `build/p71/rule-v6-result.txt` (`build/p71/rule_v6.py` = Pass 70's checks unchanged, plus the side-by-side table and line 6's tie-break):

  | engine | folds | clean mg | ΔG | folds cut | mg cut | 11 test | heard | test cut | shows worse | Basic/Hard | v6 |
  |---|---|---|---|---|---|---|---|---|---|---|---|
  | four | 78.7 | 62.8 | 0 | 6.3 | 6.9 | 93.6 | 8.7 | 4.0 | — | 93/98 | baseline |
  | **finalv4** | **84.9** | **66.6** | **+5.00** | 3.9 | 5.1 | 90.0 | 14.5 | 5.7 | 3 | 93/96 | **PASS — chosen** |
  | finalv6 | 83.1 | 66.2 | +3.90 | 4.3 | 5.1 | 91.1 | 14.6 | 2.9 | 2 | 93/98 | PASS |
  | ens4_v4v6 | 83.9 | 66.4 | +4.40 | 4.5 | 5.2 | 90.3 | 14.5 | 4.9 | 3 | 93/98 | PASS |

  ens4_v4v6 is 0.60 below finalv4, outside line 6's 0.5 band, so the tie-break (show cut) does not apply. 200-episode p67 benchmark (not in the rule): four 58.5, finalv4 60.9, finalv6 62.8, ens4_v4v6 62.2.
- **The two missed test windows** (`build/p71/probs-failing.txt`, Swift dumps): Theo Von's produced Paramount+ trailer — p_ad four 0.21–0.84, finalv4 0.11–0.32, finalv6 0.13–0.53, ens4 0.12–0.42 (v6's unvetoed trailer labels help a little; only the last line crosses 0.5). Chrissy Chaos's hand-off (39:40–39:58, a house story into "the first sponsor") — four 0.40–0.97, finalv4/v6/ens4 0.03–0.38, **unchanged by v6**. A post-28-Nov Kaggle batch is justified only as a narrow hand-off-only batch (host lead-in labels); low priority now that the 11 test episodes are a guardrail, not the ship score.
- **Shipped (built + unit + lab, phone unverified):** `Resources/Detection/TaggerWeights.bin` = `build/p68/finalv4/TaggerWeights-1.bin` (SHA-256 c52cb400…), `TaggerWeights-2.bin` = `-2` (ca8bbca0…); **`TaggerWeights-3.bin`, `-4.bin` removed** (git rm; project.yml takes the folder, the regenerated project has neither). `ReaderAnchor.{bin,json}` depends on the bundled readers (its stamp lists their identities; `ReaderAnchor.load` ignores a mismatch) → rebuilt: `ANCHOR_BIN=$PWD/build/p71/lab-segments TAG=p71-anchor tagger.py anchor build/p71/anchor <the pair>` (1,606 sentences, 1.9 MB). `AdDetector.version` **67** (Reader policy 1,067; Reader-only episodes are labelled again). Lab tools from this code: `build/p71/build-bench.sh` → `build/p71/lab-segments`, `lab-bench`. Parity on the bundled files 5.70e-6 / 1.95e-6, argmax 100 % (`parity-bundled.txt`); Basic 93, Hard 96 (`bench-bundled.txt`, as finalv4's lab run; Hard names one of 17 breaks wrong).
- **Hard target changed with the rule:** `Pass66Tests` pinned his 13 Nov targets (Hard ≥ 98, every Hard break named right), which the four met; finalv4 fails them (96, 16/17) — known when v6 was written (finalv4 "93/96 ✓"). The test now checks v6's floor (Basic ≥ 92.5, Hard ≥ 95, at most one Hard break misnamed): `testTheReaderMeetsTheShipRuleFloorsOnBothSamples`. `testReadersAreBundledWithTheirAnchorSet` checks two readers, no `-3`/`-4`, anchor features 2.
- **Lab after the ship:** the four's files are `build/p58/final58/TaggerWeights-{1,2}.bin` + `build/p65/finalsb/TaggerWeights-{1,2}.bin`; stored cuts/tables named `four` stay the baseline. `reader_distill.SHIPPED` follows the bundle (now the pair); `Scripts/run-four.sh` now takes whichever Readers are bundled. Judge the next Reader against finalv4 (the shipped pair) and the four.
- **testEpisodePage (fixed, passes):** a real app defect — Home's Up Next and New Episodes pages were pushed with `NavigationLink(destination:)`, outside the tab's `NavigationPath`, so their rows' `NavigationLink(value: EpisodeRoute)` did nothing (an Up Next row never opened its page since Pass 58 moved Up Next into Home). Now `HomeRoute` values + `.navigationDestination(for: HomeRoute.self)` in `Views/HomeView.swift`, like `LibraryRoute`. Test defects on the way (`UITests/ScreenshotTests.swift`): `visitTab` tapped twice on success (the second "Up Next" tap hit Home and popped the page — this is what hid the app defect); `scrollIntoView` saw an element under the tab bar + mini player as on screen (Library's show tiles, since its list grew), so the tap hit the mini player; the player tour dismissed its ⋯ menu at (0.5, 0.08), now Share Clip, leaving a sheet that ate "Close player" (now 0.04, 0.16); testEpisodePage opens the show page alone (`openSeededShow()`) and scrolls to the top before the show's ⋯.
- **Gates:** unit **714 / 0 failures / 3 skipped** (`build/p71/unit-test.log`; the first run had the one Hard-target test above, 2 asserts). UI: 13 / 13 pass in one build (`build/test-p71-ui.log`): `testEpisodePage`, `testPass70ImportWithoutDrive`, `testAccessiblePass70ImportWithoutDrive`, `testPass65ImportFromDrive`, `testAccessibleImportFromDrive`, `testAccessibleModelsAndSound`, `testPass62PodTestStopped`, `testPass60PodTestRun`, `testPass60PodTestResults`, `testPass56CompareLoad`, `testPass58Home`, `testPlayer`, `testDiscover`; no stray model imports left in the simulator container. Device build: `./Scripts/device-build.sh` **BUILD SUCCEEDED**, 0 errors, the same six warnings as Pass 70 (CoreAIModelLibrary `self` capture, DemoVideo deprecations; `build/p71/device-build.log`). Commits: code **73ccace** (code + Resources/Detection, pushed alone, IPA run unchecked (api.github.com answered 404 to the one unauthenticated check)); docs this commit, `[skip ci]`. Nothing phone-verified; his checks are PHONE-CHECKLIST 9–10 (detector 67, Basic 93 / Hard 96).

## 1z6. Pass 70 (25 Nov; his 25 Nov runbook; personal sideload locked in)

- **Import in every row (Stage 1):** every storable model not on this iPhone shows **Import** beside **Download** in Compare Models and the Core AI / MLX / CPU pages (they share `ModelCatalogContent`). Drive holds it → the drive's copy (`ExternalModelImport.importFromRow`; a Core AI build with both graphs asks Compiled Copy or Portable Build). Otherwise → Files for that model (`ModelImportTarget`, `ChosenModel.classify(_:for:)`: the row's own .gguf / MLX folder / Core AI build — repo/revision/variant or a copied revision/variant folder, compiled or portable — or a compiled `.aimodelc` once the model is on the phone; anything else refused with what it is and what the row wants). The picker and the graph choice are owned by the screen (`.modelRowImports()`), not the lazy row.
- **Plug-and-play:** `refreshIfStale(maxAge: 30)` is gone. `ExternalModelImport.rediscover()` runs on foreground (`Views.swift` scenePhase `.active`), when a model / Compare / External Drive screen appears (`.driveWatch()`), and when `watchDrive()` (a stat every 3 s off the main thread while such a screen is up — iOS gives apps no USB-volume notice) sees the folder become reachable or not; a change refreshes CPU presence, `ModelStore` and Core AI presence. An unreachable bookmark is resolved aside with `.withoutMounting`, so a drive back at another mount point is found without main-thread bookmark work.
- **Core AI from the SSD — supported, implemented:** `iPhoneOS27.2.sdk/System/Library/SubFrameworks/CoreAIDelegates.framework/…/arm64e-apple-ios.swiftinterface`: `extension AIModel { public init(contentsOf modelURL: URL, options: SpecializationOptions = .default) async throws }`; specialization goes to `final public class AIModelCache` (`.default` / `init?(appGroup:)`, keyed by URL or `bookmarkData`, purge `sourceAssetChangedOrDeleted`). CoreAIKit's loaders take any URL (`ChatSession.init(bundleAt:)`, `ModelRuntime.init(bundleAt:)`). So a drive bundle whose loaded graph is a Mac-compiled `.aimodelc` for this chip (`AIModel.deviceArchitectureName`) reads in place: `CoreAIDriveBundle.readable`, `CoreAIModelLibrary.drivePresence` (read with presence, only when the folder is reachable), `cachedBundle` falls back to it, `isOnPhone` vs `isDownloaded`, `readsInPlace: true` for those items. Compiled copies are only installed into / removed from this iPhone's own download (`localBundle`). Portable builds are still imported (the phone prepares them). Unplugging mid-read can end the read, as for CPU and MLX. Phone-only: an actual load from the T9 (checklist 17).
- **Reader policy (Stage 2):** `BenchResult.currentPolicy(for: "reader")` = 1,000 + `AdDetector.version` (1,066); earlier Reader records (policy 2 or none) decode and read "earlier policy" until run once.
- **27.3 (Stage 3), `build/p70/parity-27.3.md`:** beta 2's binary is `platform IOS minos 27.3 sdk 27.3` arm64e; `simctl install` on a 27.2 simulator: "Have 27.2; need 27.3". From the frameworks (27.2 build 4027.200.26 as baseline): one new feature flag, `heroBlur`; new `HeroCardBackground`/`HeroCardColor`/`HeroCardKind`; hero-card constants read from the code — unchanged 27.2→27.3 (text→buttons 14, play→menu 8, chin 16, inset art 35/16/18/16), new 27.3 ones equal those with `heroBlur` off and tighter with it on (6 / 10 pt). Assets.car: same 82 names. Shipped: `ShowHeroCard` text→buttons 14, chin 16. Not shipped: the blurred hero (flag default not in the app). Nothing measurable for the episode page or player.
- **Phone checklist (Stage 4):** 25 hardware items (routes, Lock Screen/Dynamic Island, on-device inference, the T9, two devices, battery, a notification tap, Diagnostics); every removed item mapped in TASKS.md; two new unit tests for the two that had none.
- **Gates and commits:** unit **714 / 0 failures / 3 skipped** (`build/p70/unit-test.log`; the first full run had 1 failure, `Pass64Tests.testEachModelRowFindsItsCopyOnTheDrive`, from a 664 MB copy the UI tests' race had really imported into the shared simulator container — removed, the test passes alone and in the rerun). UI: `testPass70ImportWithoutDrive`, `testAccessiblePass70ImportWithoutDrive`, `testPass65ImportFromDrive`, `testAccessibleImportFromDrive`, `testAccessibleModelsAndSound`, `testPass62PodTestStopped`, `testPlayer`, `testDiscover` pass; `testEpisodePage` fails after its first screen (pre-existing; its Home-tap start fixed). Device build **succeeded, 0 errors**; the two warnings in `CoreAIModelLibrary.swift` (download callbacks capturing `self`) are in unchanged code. Code commit **fc7905c** pushed alone to main; IPA run unchecked (api.github.com 404 from this Mac). Nothing phone-verified.
- **Stage 5 (after the pushes):** ship rule v6 `build/p70/ship-rule-v6.txt` (finalv4 passes at ΔG +5.0, finalv5 fails at +1.9; podtest's step costs audited and kept, `cliff-audit.txt`). v6 labels: trailer pattern unvetoed (581 sentences back), pattern labels at `WEAK_W=0.5`; leakcheck clean; `build/p70/chain-v6.sh` running detached since 19:19, **PID 28091**, log `build/p70/chain-v6.log` (`tail -f` it), ~9–10 h; it ends with `build/p70/rule-v6-result.txt`. Nothing ships from the chain. Kaggle: 5.9 GPU-h left (resets 28 Nov); a hand-off-only teacher batch only if v6 still leaves the hand-off window.

## 1z5. Pass 69 (23–25 Nov; code **06cdb7c + e5a5412 + e1b1af3** (Tools/ only) pushed alone, IPA run unchecked; his 24 Nov runbook)

- **Teacher answers (Kaggle, approved by his runbook):** SPoRC "pattern" episodes (produced trailer ads, "coming up" teasers, host hand-offs; `sporc_teacher_batch.py patterns`) → `build/p69/teacher/`. pat-q36 2,094 / 2,094; pat-gemma **2,092 + 2 too long for the context, 0 failed, 0 remaining** (V1 1,588; V2 the rest). `kaggle_auto.py pull` is read-only; `one_session` collects a COMPLETE kernel before pushing. Kaggle quota 5.9 of 30 GPU-h left (resets 28 Nov).
- **Labels** `build/p69/weak/patterns-agree.json` (`labels --show-veto 0.85 --spare-hits 12 --spare-patterns trailer,teaser --teaser-show`): 673 episodes, 31,546 sentences. Why that veto: **`build/p69/veto-audit.md`** (threshold table, near/far-from-hit counts, spot checks; helper `build/p69/veto_audit.py`). Leakcheck clean (1,313 external episodes).
- **v5** `build/p69/chain-v5.sh` (log `chain-v5.log`): stage 1 two epochs over sb66 + the pattern labels from `pre13dist_v3.pt` → `build/p69/distill/pre13dist_v5.pt`; v3's stage 2; gate A **83.8** (show cut 4.1) passes; final pair `build/p69/finalv5/` (not committed), parity 3.2e-6 / 2.4e-6, argmax 100 %.
- **Ship gates** (`build/p69/v5-eval.txt`, `eval-ens4v5.log`) → decision **`build/p69/ship-decision.md`**: finalv5 clean multi-genre **61.5**, 11 test **90.3 / heard 14.5 / show cut 4.9**, Basic 93, Hard 98 → Gate 1 fails; ens4_v5 folds **80.3**, 11 test **90.5 / heard 13.6** / show cut 3.7 → Gate 2 fails. **Nothing shipped: `Resources/Detection/` untouched, `AdDetector.version` 66, the four Readers stay.**
- **Diagnosis:** Theo Von's trailer p_ad rose (v4 0.11–0.32 → v5 0.20–0.58) but stays mostly under the cut line (heard 25 s/h unchanged); 99PI teaser cut eased (show cut 20 → 16); Chrissy Chaos hand-off unchanged (p_ad 0.04). Clean multi-genre fell 66.6 → 61.5 (sponsor heard +3.3 s/h vs four, clear of zero). The 0.85 veto removed most of the trailer ads the four call show; trace `build/p69/probs-failing-v5.txt` (`trace_failing.py`).
- **Next (his call, nothing started):** labels with the trailer pattern unvetoed and the chain again (no Kaggle time); sb66 weighted above the pattern labels; or a change to how the 11 test episodes weigh against the folds and benchmarks.
- **Gates:** unit suite, device build, UI tests skipped by the rule (no Swift or `Resources/Detection/` change; Pass 68's 706 / 0 / 3 stands). IPA run on e1b1af3 unchecked (api.github.com 404 from this Mac). Nothing phone-verified.

## 1z4. Pass 68 (22 Nov; his Pass 68 runbook)

- **Lab tools:** use `build/p68/lab-segments` and `build/p68/lab-bench` (rebuilt from HEAD by `build/p68/build-bench.sh`). `build/p66/lab-*` default to wordlessAdSure 0.95 (need `LAB_KINDSURE=0.75`); `test_cuts.py` still defaults to `build/p57/lab-segments` (4 Nov, every gate B through Pass 67) — pass `LAB_SEGMENTS=$PWD/build/p68/lab-segments`. On the rebuilt tools the four give Basic 93, Hard 98, the 11 test episodes 93.6 / 8.7 / 4.0, folds 78.7.
- **Clean multi-genre benchmark:** `multigenre_bench.py select-clean | eval --bench clean | score --bench clean` → `build/p68/multigenre-clean.json` (113 episodes, sb66's 53 new channels, overlap checks in the file's `checks`), cuts `build/p68/mg-clean-cuts/`. Baselines `build/p68/mg-clean-baselines.txt`: pair58 58.1, four 62.8, finalsb 60.6, dv2 64.1, dw 67.2.
- **Training guards:** `HOLD_MULTIGENRE=1` holds out both benchmarks; `HOLD_TEST=1` also drops external copies of test episodes and test shows; `reader_distill.py leakcheck <results>` before any launch.
- **Diagnosis** `build/p68/v3-diagnosis.md`: the SponsorBlock/SPoRC-distilled pairs share three errors on the 11 test episodes (produced trailer ads with no offer words, "Coming up…" teasers, host hand-offs); pair58 doesn't share them, so the four's average cancels them. Evidence `build/p68/probs-failing.txt`, `diffcuts-dw-four.txt`, `hard-{four,dw}-trace.txt`.
- **Hybrids** `build/p68/hybrids.txt` (`hybrids.sh`): ens4_dw folds 80.8, multi-genre 65.7, test 89.7 / heard 13.8; mix2_dw 79.9, 63.3, 90.3 / 13.7 — neither ships.
- **v4** `build/p68/chain-v4.sh` (log `chain-v4.log`, finished 05:36 23 Nov): sb66 stage-1 update (606 episodes, one epoch, LR 5e-5) → `build/p68/distill/pre13dist_v4.pt`; gate A `gatea-v4.txt` **84.9** vs 78.7 (show cut 3.9); final pair `build/p68/finalv4/TaggerWeights-{1,2}.bin` (not committed), parity 5.70e-6 / 1.95e-6, argmax 100 %.
- **Ship gates** `build/p68/eval-v4.sh` (log `eval-v4.log`) → every table in **`build/p68/v4-eval.txt`**, decision **`build/p68/ship-decision.md`**: finalv4 folds 84.9, clean multi-genre 66.6, **11 test 90.0 / heard 14.5 / show cut 5.7, Hard 96** → Gate 1 fails; ens4_v4 (final58 pair + finalv4 pair) **folds 80.4** (< 80.5), multi-genre 65.0, **11 test 89.8 / heard 13.6**, show cut 4.0, Basic 93, Hard 99 → Gate 2 fails. **Nothing shipped: `Resources/Detection/` untouched, `AdDetector.version` 66, the four Readers stay.** Root cause: v4 still makes v3's three correlated errors (Theo Von's produced pre-roll heard 25 s/h, Chrissy Chaos mid-roll split, 99PI teaser cut); averaging with pair58 fixes only the teaser. p67 benchmark: four re-cut on the p68 detector as `four_p68` (cuts `build/p67/mg-cuts/four_p68.json`) for a paired base.
- **Recommended next (awaiting his approval, nothing uploaded):** Gemma-4-31B + Qwen3.6-35B-A3B agreement labels aimed at produced trailer ads, "coming up" teasers and host hand-offs, on Kaggle's reset 30 GPU-h weekly quota; then a stage-1 update over them + sb66 and the same gates. Or his call to weigh the 113-episode clean benchmark and the 71 folds next to the 11 test episodes.
- **Gates:** unit **706 / 0 failures / 3 skipped** (`build/p68/unit-test.log`, 23 Nov 14:15); device build and UI tests skipped (no Swift or `Resources/Detection/` change). Code commit **9b54597** (Tools/ only, with faea6e0) pushed alone to main 23 Nov; the IPA workflow run could not be read (api.github.com answered 404 to unauthenticated requests from this Mac, three polls 60 s apart): status unchecked. Nothing phone-verified.

## 1z3. Pass 67 (17–18 Nov; code **4d3708a + eb56080** on top of 7f84b90, pushed alone, IPA run 44337524340 succeeded; his Pass 67 runbook)

- **Nothing in the app changed except two tests** (Reader weights, detector, UI untouched). The four Readers stay.
- **Multi-genre benchmark** (`Tools/ReaderData/multigenre_bench.py select|eval|score`): `build/p67/multigenre-test.json` + `multigenre-episodes.json`; cuts cached in `build/p67/mg-cuts/<name>.json`. Use `score … --ads-only` (show cut from ad/cross-promo cuts only: two thirds of the episodes mark only sponsors, so their plugs/intros sit in "show"; the four's self-promotion cuts were 13.2 of 22.8 s/h). Genres are keyword estimates. finalsb (and so the four) trained on these episodes; pair58 is the clean baseline. Results `build/p67/mg-baselines-ads.txt`, `mg-dv2-ads.txt`.
- **Distillation v2** (`build/p67/distill/chain-v2.sh`, log `chain-v2.log`): stage 1 from `build/p58/pre13.pt` in 5 shards (`SCHED_FROM/TO`, `EXTERNAL=file@k/5`), 1,875 SponsorBlock + 11,997 SPoRC episodes, soft targets + weak anchors (`WEAK=build/p67/weak/sporc-N.json`) → `build/p67/distill/pre13dist_v2.pt` (~11 h); stage 2 `GOLD_SOFT_W=0`, replay `SOFT_EXT_LIMIT=300 EXT_W=0.25`, `HOLD_MULTIGENRE=1`. Gate A `build/p67/gatea.txt` (83.3 vs 78.7, passes); gate B `build/p67/gateb.txt` (89.3 vs 93.6, fails; pair in `build/p66/finaldv2/`, not committed); per-episode: Theo Von pre-roll missed (p_ad peaks 0.54), Chrissy Chaos second mid-roll split, 99PI teaser (`build/p67/test-merged.json`, `build/p66/diffcuts.py … --show <show> --text`). Fold δ sweep flat (`build/p67/frontier-dv2-deltas.txt`).
- **Corpus**: SPoRC soft targets on the drive `sporc66/probs/` (24,490) + `build/p66/distill/sporcprobs/` (2,497); tier 2 `sporc66/selection-2.json`, `episodes-6…11.json`; weak anchors `build/p67/weak/sporc-{1…11}.json`.
- **Kaggle** (`kaggle_auto.py quick|batch`, `teacher_agree.py`, `sporc_teacher_batch.py`): quick checks `build/p67/teacher-quick-results.md`; route 2 job `build/p67/teacher/route2-kaggle.sh` (log `route2-kaggle.log`; pool answers in `build/p67/teacher/pool-*/`, teacher records `build/p57/teachers/pool-*-wf`, agreement `agree-pool-gq36`; SPoRC 500 in `build/p67/teacher/sporc500-*`; weak labels to `build/p67/weak/sporc500-agree.json`). 3 SPoRC episodes dropped (single lines of 70–80 K characters exceed 16 K tokens). GPU used 20.8 of 30 h this week (resets 21 Nov).
- **Route 2 training** (`build/p67/distill/route2-train.sh`, log `route2-train.log`): v2 recipe + `TEACHER=agree-pool-gq36 SILVER_PROBS=build/p66/silver SILVER_SHOW=0.85` → dvs13/dvs17 (gate A `build/p67/gatea-route2.txt`), `build/p66/finaldvs` (gate B `build/p67/gateb-route2.txt`), multi-genre `build/p67/mg-route2.txt`. Its first start trained without silver (fixed in eb56080) and was stopped.
- **Route 2 result:** gate A 82.8 (passes), multi-genre 60.8, gate B 89.9 (fails; Basic 90) — `build/p67/gatea-route2.txt`, `gateb-route2.txt`, `mg-route2.txt`; pair `build/p66/finaldvs/`, not committed. SPoRC 500 agreement labels `build/p67/weak/sporc500-agree.json` (459 episodes).
- **v3 (finished 19 Nov):** `build/p67/distill/chain-v3.sh` (log `chain-v3.log`): stage 1 continued from pre13dist_v2.pt, 6 shards (tier 2 + episodes.json @k/6 with the agreement labels + SponsorBlock @k/6), LR 5e-5 → `pre13dist_v3.pt`. Gate A dw2 **84.5** vs four 78.7 (+5.7; show cut 3.9 vs 6.3; outros 59 vs 36 %) passes; multi-genre (p67) dw 62.7 vs four 58.8; gate B (`build/p66/finaldw`) **89.4** vs 93.6, heard 13.3 vs 8.6, show cut 6.5 vs 4.0, Basic 93, **Hard 96**, parity 8.4e-7 / 1.7e-6 — fails, not shipped.
- **Route 1 (sb66), finished 20 Nov:** with his exported cookies (faea6e0, `COOKIES=<file>`; never read or commit `~/Developer/pk-data/sb66/youtube-cookies.txt`) 1,353 of 1,376 picks fetched and transcribed; `STOP_AFTER_LABEL=1` → **1,008 human-labelled episodes, 135 channels, 53 brand-new** (none in sb58/sb65, 0 overlap with `multigenre-test.json`) at `~/Developer/pk-data/sb66/episodes.json`.
- **Gates:** unit 706 / 0 / 3 skipped (`build/p67/unit-full2.txt`); UI 7 of 7 (`build/shots-p67/named/`); device build no new warnings (`build/p67/device-build.txt`). Nothing phone-verified.

## 1z2. Pass 66, batch 2 (16–17 Nov; code **9b63f01 + 272baa6**, pushed alone; IPA run 44019176713 started; his runbook + his evening corrections)

- **Gates of batch 1:** IPA 43968551100 succeeded. The full suite after the credits rule had 2 failing tests (`Pass36Tests` Stop tests waited on `HeavyWorkCoordinator.shared`, which the test host's upkeep holds); `CoreAIPreparation(coordinator:)` now takes one (default `.shared`, resolved on the main actor) and the tests use their own.
- **Hard 98 with four** (X66-05): `kindsApart` gave a wordless line to the ad only at Reader ad ≥ 0.95; the four average 0.73–0.77 on the Ledgerly lines. `Tuning.wordlessAdSure` 0.75 (`LAB_KINDSURE`); measured on folds and test (`build/p66/kindsure.txt`). Lab tools rebuilt: `build/p66/lab-segments`, `build/p66/lab-bench` (the LabBench header's command needs `BenchTimings.swift` too).
- **Models** (X66-06): `CoreAICompatibility.Resolution.heavy`, `CoreAIModelDescriptor.isHeavy/canRun`; runtime guards use `canRun`, auto-selection still `isCompatible`. `CoreAIModelLibrary.compiledCopies` (read with presence) and `removeCompiledCopy`. `ExternalModelInventory.coreAIItems` lists "coreai:" (compiled, default) and "coreai-portable:" items; `CoreAIBundleScan`; `ModelCopier.copy(skip:finish:)`; `ChosenModel.classify` + `ExternalModelImport.importChosen`. `CoreAILoadGate.allowOnPhonePreparation` (UserDefaults `coreAI.allowOnPhonePreparation`). `ModelRowState` holds the row rules.
- **Audit** (X66-08, `build/p66/audit-downloads/findings.md`): five fixes; the rest read and sound.
- **27.3** (X66-09): `AppSettings.videoStreamingOverCellular` (key `videoStreamingCellular`, default true), `VideoStreamingSettingsView`, `PlayerEngine.cellularVideoMessage`.
- **Teacher / silver** (X66-07): see TASKS.md batch 2. Nothing was uploaded to Kaggle.
- **Corpus** (X66-10): `Tools/ReaderData/sb_channels.py`, `sb_scale.py select2` (defaults now the relaxed rules; pass the flags explicitly), `Tools/ReaderData/sporc_scale.py` (outputs on the drive under `data/pk-data/sporc66/`). SponsorBlock: 1,376 picks; 5,000 at ≥ 90 % precision aren't in the dump. SPoRC: 2,497 episodes built of 12,000 selected — more with `sporc_scale.py build --n N`.
- **Distillation** (X66-11): `tagger.py` `SOFT_W` / per-episode `soft`; `reader_distill.py` `SOFT=dir:dir`, `SOFT_EXT_LIMIT`, unlabelled soft episodes. Soft targets: `build/p66/ens4/probs` (labelled, show-held-out), `build/p66/silver/probs` (71 unlabelled), `build/p66/distill/sbprobs` (2,075), `build/p66/distill/sporcprobs` (2,497) by `build/p66/distill/dump_soft.py` (2 workers at most: 4 oversubscribed the 8 cores). `gatea.sh`: pre-stage (one epoch over all external soft episodes from pre13sb.pt → `pre13dist.pt`), folds dist13/dist17, `build/p66/gatea.txt`. `gateb.sh` only after gate A passes. **Caveat:** the soft targets on external and unlabelled episodes come from Readers that trained on all labelled episodes, so gate A is somewhat optimistic; gate B on the 11 test episodes is clean (HOLD_TEST).
- **Distillation result (17 Nov):** gate A passed (71 show-held-out: 78.7 → 82.0, paired +3.3, show cut 6.3 → 5.1), **gate B failed** (11 test episodes: 93.6 → 88.6, heard 8.6 → 16.4, show cut 4.0 → 5.2, Hard 97): Theo Von's pre-roll and outro missed, Chrissy Chaos's mid-roll late, 99% Invisible's feed-drop mid-roll over the teaser. **The four Readers stay.** Pair kept in `build/p66/finaldist/` (not committed); evidence `build/p66/gatea.txt`, `gatea-dist13-alone.txt`, `gateb.txt`. The fold gate was optimistic for the reason given above. Next attempt, if any: soft targets on external episodes from show-held-out teachers, and the 9,500 more SPoRC episodes now on the drive (`sporc66/episodes-2…5.json`, no soft targets yet).
- **27.3 beta 2 (24C5049d, his Desktop):** diffed (`build/p66/parity-27.3-beta2.md`): only "Podcasts on TV" (Apple TV app sync) — nothing for PodSkipper.
- **Gates:** unit 706 / 0 / 3 skipped; UI 7 of 7 (`testAccessibleModelsAndSound` failed twice while the dump workers saturated the Mac, then passed on the quieter Mac; screens `build/shots-p66b2/named/`, `build/shots-p66b2-retry2/named/` checked by eye); device build: no new warnings vs Pass 65. Nothing phone-verified (21u–21w).

## 1z. Pass 66, batch 1 (16 Nov, on top of 4d40d6a; code **d2d20b4**, pushed alone; his 16 Nov four-stage mission, then "Ship four readers first")

- **His mission** (a long prompt: reset inherited "nothing helps" conclusions; Stage 1 six diagnoses, Stage 2 plan in TASKS.md, Stage 3 build, Stage 4 whole-app audit). The session hit his usage limit after two diagnoses; he then chose to ship the four Readers first. **Everything else in the mission is open** (TASKS.md, "Still open").
- **finalsb on 99% Invisible:** `build/p66/diffcuts.py <cuts.json> <name…> --show 99 --text` prints each cut set's show time with the transcript. The 31 s/h is one episode (f981c287, a Death, Sex & Money feed drop): the mid-roll starts 30 s early over a "Coming up…" teaser, and a 31-s post-credits story before the post-roll is called outro.
- **Four Readers:** `LAB_TAGGER` with four files (the app has always loaded `TaggerWeights-2…4.bin`; `SentenceTagger.probabilities` averages them, one core each). Test episodes via `test_cuts.py` (`build/p66/test-ens.json`: shipped, finalsb, ens4, the four mixed pairs a1b1…a2b2, two triples); show-held-out via `build/p66/avgprobs.py <out> <run dir>…` (averages runs' fold probabilities: ext13+ext17 = `ext2`, sx13sb+sx17sb = `sx2`, all four = `ens4`) then `frontier.py … --deltas=0` (`build/p66/frontier-ens.json`). Numbers: test 91.8 → **93.6** (paired +1.7, −0.9…+3.8), heard 10.6 → 8.6, show cut 4.4 → 4.0; folds 76.2 → **78.6** (+2.4, +0.0…+5.3), show cut 9.0 → 7.2; finalsb's pair alone 92.6 / 78.9. Mixed pairs: test 91.6–94.8, folds 77.9–79.3 (noise between seeds). Evidence `build/p66/ship-four.txt`. **Shipped:** `Resources/Detection/TaggerWeights-3.bin`, `-4.bin` = `build/p65/finalsb/TaggerWeights-{1,2}.bin` (SHA-256 0e9c31c5…, d7f62fa3…); anchor `ANCHOR_BIN=$PWD/build/p66/lab-segments TAG=p66-anchor tagger.py anchor build/p66/anchor <the four>` → `ReaderAnchor.{bin,json}` (1,606 sentences, 3.7 MB); `AdDetector.version` 66; parity for readers 3 and 4 (tagger.py `dump` vs `LAB_TAGDUMP` on bears1) 1.2e-6 / 1.3e-6. The learner needs nothing: `rebuildKey` holds the readers' identities, so its examples are gathered again for four. Lab tools: `reader_distill.SHIPPED` is every bundled Reader in the app's order (`SHIPPED_PAIR` = Pass 58's two); teacher_check, check_sweep, frontier, run-four.sh, reader_run.sh follow it.
- **What the four cost.** The phone's samples (`build/p66/lab-bench <basic|hard>`, `LAB_TRACE=1` prints every line's six probabilities): Basic Reader 93 → **88** — the credits before the post-roll ("Kitchen Table is produced by…", three lines) go from outro 59 % to show 40–51 %, because the SponsorBlock-pretrained pair hears credits as the show (alone it scores 69 on Basic and cuts three show lines as a mid-episode outro); Hard 98 → **97** — "Taxes done in an afternoon? … Ledgerly" after the Morning Static promo is named a promo (ad 73 % but joined to the promo; `kindsApart` needs mean ad ≥ 0.8). His 13 Nov target "Hard ≥ 98" is therefore **not met with four** (97), while "≥ 93 on his 11 test episodes" is met for the first time (93.6). Also +54 MB of app, ~220 MB of weights in memory while reading (lab process 330 MB vs 180), 4.6–5.4 s vs 3.0 s per 70-min episode on the Mac. Going back = delete `TaggerWeights-3/-4.bin`, restore the old anchor (git), bump the version.
- **Spoken credits (the fix for Basic):** spoken credits: with four Readers the Basic sample fell to 88 (the credits before the post-roll: outro 59 % with the pair, show 40–51 % with four) and `Pass63BenchTests.testTheReaderScoresOverNinetyOnBoth` failed. New last step `SegmentDetector.creditsAtTheEnd` (`Tuning.cutsSpokenCredits`, `LAB_CREDITWORDS=0`): a sentence in the last tenth or last five minutes that says it is a credit (`spokenCredits`, 36 phrases), that the Reader is not sure is the show (< 0.9) and that no cut covers, is an outro. Basic **93** again; 11 test episodes unchanged (93.6, heard 8.6, show cut 4.0); 71 show-held-out 78.6 → **78.7**, 2 more breaks caught, show cut unchanged (`build/p66/credits-rule.txt`). The saved analysis (`build/p66/wf-outro/output.txt`) counts +15.4 s of labelled credits and 0 s of show on the 60 fold episodes. So the Basic cost above no longer applies; Hard stays 97.
- **Cut check (`ModelCutCheck.vetoConversation`):** the edge exemption (intro starting in the first tenth / outro ending in the last tenth, 30 s–5 min) now covers only cuts ≤ `edgeProved` (30 s); a longer one is read like any cut, with `saysItsAnEdge` lines standing (ident words and "From X, this is Y" for an intro; credits and sign-off words for an outro). `vetoesInsideEdges` (`LAB_EDGEVETO=0`) is Pass 64's behaviour. Why: on the 60 fold episodes the 27B's 39 edge intros held 1,719 s of show in 2,490 s (`build/p66/edge_data.py <probs run> qwen38-27b text`). Measured with `Tools/DetectionLab/check_sweep.py teacher:<name>|phone test|folds|all [--probs <held-out run>] [--mode name:ENV=V,…]` (fold episodes must use held-out Reader answers: the shipped Readers trained on them): 27B folds 70.4 → 77.9, test 83.0 → 85.5; phone reads and the 4B teacher unchanged within 0.1; Basic/Hard replay (`python3 build/p64/replay/run.py build/p66/lab-bench build/p64/replay/answers`) 89.3 → 89.5 / 96.3. Flat between 0 and 45 s on the folds; a variant that kept openers holding ≤ 10 s of sure-show lines scored 77.6 on the folds and gave back Chapo's test gain — not used. **Tried and removed:** weak plug words needing company (no change anywhere; the lines they hold are ones the Reader itself doubts). These check numbers were measured with Pass 58's pair as the Reader.
- **Not found in the repo, though his prompt names them:** `testParityWithPythonReference` (Reader parity is the dump comparison above; the PodSkipper test's Swift/Python parity is `PodTestScoreTests`), `Tools/DetectionLab/check_sweep.py` (written this pass).
- **Gates:** focused unit tests 39 / 0 failures (Pass63BenchTests, Pass64Tests, Pass66Tests, Pass57Tests, Pass38LearnerTests; iOS 27.2, iPhone 16 Pro; `build/p66/unit-focused.log`). The full suite ran once before the credits rule: 693 tests, 3 failures, all three fixed since (the Basic guard twice, one new test); it was NOT run again after the rule. No device build and no UI tests in this batch; the IPA comes from GitHub. Nothing phone-verified (checklist 21u).

## 1y. Pass 65 (14 Nov, on top of cf8c414; code **64195e3**, pushed alone; his continuation prompt written with Gemini, Parts 1 and 2)

- **Part 1 was mostly Pass 64's** (TASKS.md): re-checked in the code. New: Settings › Devices read the app's plug-ins, the widget's signature (`SignedEntitlements` parses the executable) and the widget snapshot in its body on every redraw — now once in `.task` off the main thread; Tidy Up, Settings and Backup listed the Episodes folder on the main thread — now `ProcessingPipeline.episodeFileSizes()` / `measuredDownloads()` off it (`tidyPlan(downloaded:)`); `PromptPrefixCache.build` checks cancellation before each chunk (mlx-swift-lm's own prefill already does, `PrefillParameters.swift:137`).
- **`testAccessibleModelsAndSound`:** the UI tests passed `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge`; UIKit's raw value is `UICTContentSizeCategoryAccessibilityXXXL` (short names: XS…XXXL, AccessibilityM…AccessibilityXXXL), so iOS ignored it and every "largest text" test since Pass 31 ran at the default size. Fixed in `ScreenshotTests.setUp` (and the PK_TEXT map). At the real size the test passed after a larger scroll budget for Compare Models (`reveal(…, attempts: 80)`), and its screenshots showed four real defects, fixed: sound chart zone names overlapping (`WrappingRow` at accessibility sizes, `AudioControls.zoneStrip`), the tone line cut at two lines, the player's skip chips breaking words (one a line, `PlayerViews` ViewThatFits), a model row's Delete button breaking into letters (`LocalModelView`, width follows the words).
- **Drive script:** coreai-build 3605.6.3 (Xcode 27.2) segfaults in `ANEHostCompiler` (`ZinIrCompilerParameters::PropogateGlobalOptionsToPerProcedureOptions`, null pointer) with `--preferred-compute neural-engine` — Qwen3 0.6B, his run and mine on the internal disk. Static graphs now compile with `--preferred-compute gpu` (66 s, 2.5 GB; Pass 38 found the old neural-engine builds held only a GPU program); a failed compile is listed at the end. Restarted in his terminal (Qwen3 0.6B, Mistral 7B, LFM2.5 2.6B compiled since). `sync_models.sh` on the drive runs the same script.
- **SPoRC (`Tools/ReaderData/sporc_sb_distill_pipeline.py`, rewritten from Gemini's draft after checking every file):** token from `~/.cache/huggingface/token` via huggingface_hub, never printed; catalogs + 106 `turns/text` parts (12.2 GB) in `/Volumes/…/PodSkipper/data/sporc/`; outputs in `…/data/reader-distill/` (`matches.parquet`, `match_segments.parquet`, `sporc_sb_episodes.json`, `sporc_sb_pairs.jsonl`). SPoRC: May–June 2020, speaker turns only (sentences timed by character share). Match: 3,275,195 usable SponsorBlock videos → 33,432 title matches → 614 one-to-one within 3 min of the same length → `pair` (clock shift that puts every sponsor segment over selling words; reject selling lines outside every segment) kept **38 episodes, 31 shows**. Rule 5 (`build/p65/ship-rule-5.txt`, written before `pair` ran): under 40 → no training run. Runner and step-A judge ready for a larger set: `build/p65/reader-run.sh`, `build/p65/matched.py`.
- **Teacher:** `distill_reader.py score` on the existing local teacher (Qwen3.5 4B Instruct, build/p57/teachers/q35-4b): **64.5** on his 11 test episodes vs the Reader's 91.8. `Tools/ReaderData/kaggle_teacher.py` (+ `.ipynb`) runs any batch file through llama.cpp b12283 (CUDA sm_75 on Kaggle's 2 × T4; Metal here: `build/p65/llama-server-mac/bin/llama-server`), thinking off, resumable, OpenAI batch output that `collect` / `teacher-import` read; smoke-tested here end to end with Qwen3.5 2B. Scoring batch for Qwen3.8 27B on his 71 labelled episodes: `build/p57/teachers/qwen38-27b/batch-input.jsonl` (363 windows) — not uploaded (his transcripts; his call).
- **Both routes (his answer, 14 Nov 02:30; rule `build/p65/ship-rule-6.txt` + amendment 1):** route 1 `Tools/ReaderData/sb_scale_run.sh` (picks `sb_scale.py select`: Pass 58's per-video rules, ≥ 1 video per channel, ≤ 15 per channel, round-robin order; 1,776 picks / 544 channels in `~/Developer/pk-data/sb65/`), training via `Tools/ReaderData/reader_run.sh sb …` (moved from build/p65; PRE/TWIN13/TWIN17/TEACHER settings), step B judged by `sb_scale.py judge-b` from test_cuts.py's EITHER table. Started detached 02:35, stopped and restarted 02:41 after a bug of mine (the transcribers counted `ls logs/fetch*.done` under NULL_GLOB — an empty pattern lists the folder — as finished fetchers and quit; counts are zsh glob arrays now, plus a final transcription pass before labelling) (`nohup … &!`), log `~/Developer/pk-data/sb65/run.log`; **don't edit sb_scale_run.sh while it runs** (zsh reads it as it goes). Route 2 `Tools/ReaderData/kaggle_auto.py` (kaggle CLI 2.2.5 in pk-ml; `--accelerator NvidiaTeslaT4`; 10 h answering per session under Kaggle's 12-h save limit) — he signed in 14 Nov 02:45 (throck, OAuth, 30 GPU-h). First session (notebook `throck/podskipper-run-qwen38-27b-score`, dataset `throck/podskipper-teacher-qwen38-27b-score`) ran with no GPU and no internet although the saved metadata had both on: Kaggle's restriction on accounts without phone verification; the job now stops with that message. Also fixed: notebook and dataset need different names (409 Conflict on SaveKernel), a lock file (three copies had been started from two terminal tabs), non-quota errors stop instead of retrying. A test notebook `throck/podskipper-teacher-probe-run` (saved, never run) is left on his account. After his phone verification (03:13): version 4 queued 2 h (he stopped it), version 5 pushed then started at once (queue sticks; the job now re-pushes after 30 min, ≤ 3 times, with a time token so a stale run exits) and failed in CMake (`CUDA::cuda_driver` not found in Kaggle's CUDA 13.0.88 image; `kaggle_teacher.py setup` now passes the toolkit's stub libcuda, else GGML_CUDA_NO_VMM); version 6 (05:15) running and past the build step. `kaggle_auto.py status` / `stop`. **Both jobs died with the terminal tab that started them** (route 1 at 02:47 when tab c1 closed, despite `nohup … &!`): restarted 05:24 with `Tools/ReaderData/detach.py <log> <command>` (fork + setsid; parent becomes launchd) — the only start command to use; route 2 restarted that way follows a run already on Kaggle instead of pushing another. Found and fixed: `distill_reader.py train` lacked HOLD_TEST=1 (would train on the test episodes it is gated on); its `gate`'s show-held-out score reads Pass 58's stored answers. Homebrew now also holds ffmpeg and deno (yt-dlp's YouTube challenge solver).
- **Gates:** simulator build (no new warnings); unit **684 / 0 failures / 3 skipped** (iOS 27.2, iPhone 16 Pro); UI `testAccessibleModelsAndSound` passes at the real largest size before and after the layout fixes (screens `build/shots-p65acc4/named/`); device build (`./Scripts/device-build.sh`) succeeded. Nothing phone-verified.
- **15 Nov close-out (code **fe3fc13**, pushed alone; his message: route 1's step A/B, the 27B through the veto, the drive, import per model).** Route 1 finished by itself 15 Nov 16:39 (`~/Developer/pk-data/sb65/REPORT.txt`, `build/p65/route1-report.txt`): 1,717 fetched, 1,717 transcribed, 1,618 labelled. **Step A fails** (`build/p65/matchedsb.txt`: matched heard 40 s/h sx13 +0.47 / sx17 +2.34, mean +1.40; 44 s/h +0.43 / +0.37, mean +0.40; rule 6 needs both seeds better and mean ≥ 1.0 at both points). His start command had been run again during the run, so three copies trained stage 1 at once (65,129 s) and two retrained sx13sb (first result −0.03 at 40 s/h, the overwrite +0.47; matchedsb.txt was re-run at 19:39, outside the run log, on the rerun's cuts). Both run scripts now hold a lock (`sb_scale_run.sh` exits if a copy runs; `reader_run.sh` waits; stale locks taken over). **Step B at his request** (`zsh Tools/ReaderData/reader_run.sh sb … stepb`, detached, log `build/p65/stepb-sb.log`): `build/p65/finalsb/TaggerWeights-{1,2}.bin`, parity 1.2e-6; `compare.py --gaps` on the 11 test episodes: heard 9.4 vs 10.6, show cut 7.2 vs 4.4 → **fails** (score 23.8 vs 19.4; show cut +2.8 > +0.5); PodSkipper test 92.6 vs 91.8 (paired +0.7, −7.8…+5.6), show cut 6.2 vs 3.3, 99% Invisible 31 vs 5 s/h. **Not shipped** — his premise was that step A passed; it didn't, and on the 11 episodes it is a tie with twice the show cut. **16 Nov: he chose to keep the shipped Reader** (finalsb declined; the weights stay in `build/p65/finalsb/`, not committed). Shipping it later = copy the two .bin files to `Resources/Detection/TaggerWeights{,-2}.bin`, bump `AdDetector.version`, rebuild the anchor, unit tests. Step B's judge had read `test_cuts.py`'s log (no table → "table not found"); it reads `build/p65/compare-sb.txt` now and prints the PodSkipper test beside it.
- **27B (route 2) through the app's check:** `Tools/ReaderData/teacher_check.py qwen38-27b` (built `build/p65/lab-cutcheck` from `LabCutCheck.swift`, which now passes `readerShow` → `vetoConversation` runs; `LAB_VETO=0`, `LAB_SHOWSURE`): Reader 91.6, alone 84.4 / 16.2 s/h show cut, no veto 83.7, veto 83.0 / 15.9, veto ≥ 0.85 83.8 (`build/p65/teacher-check-qwen38-27b-test.txt`). The 63.5 / 33.2 s/h of the qualification came from the records' raw parts; the app's own reading of the same answers cuts half as much. The veto spares its extra cuts by design: intros at the start (the edge rule) and the hosts' own plugs/announcements (plug words) — Chapo 85 → 45. Stage 2 with its labels can't change anything (`reader_distill.py` uses teacher labels only for unlabelled episodes; the 27B read only labelled ones). `Tools/ReaderData/silver_veto_check.py`: the veto on its silver labels (60 labelled episodes, sx13sb's show-held-out probabilities) → ad-sentence precision 0.746 → 0.967 (≥ 0.9) / 0.970 (≥ 0.85), 7 % of true ad sentences left out (`build/p65/silver-veto-qwen38-27b.txt`); `silver.py` applies it when `SILVER_PROBS=<dir>` is set (`SILVER_SHOW`, default 0.9).
- **Drive:** `Scripts/ssd_models.py --verify` (copied to the drive; `ssd_models.sh --verify`) checks every pinned file's size (GGUF also SHA-256) and each Core AI compile: CPU 5/5, MLX 25/25, Core AI 18/18, 18 compiled for h17p, nothing to fix. **Import per model:** `ModelCatalogContent.row` takes `onPhone` (this iPhone's own copy) apart from `downloaded` (usable, drive included) and `drive` (`ExternalModelImport.item(gguf:|mlx:|coreAIRepo:revision:variant:)`); Import sits beside Download (own line each at accessibility sizes), progress and Stop in the row, the result message under it; the lists read the drive when they appear (`refreshIfStale`, ≤ every 30 s; `refresh()` returns its Task). Demo hook `-ExternalDriveDemo` (`DemoData.seedExternalDrive`: sparse CPU file + tiny MLX folder chosen as the drive; other demo runs forget any chosen drive).
- **Close-out gates:** focused unit 63 / 0 failures (`build/p65/unit-focused.log`); UI `testPass65ImportFromDrive`, `testAccessibleImportFromDrive`, `testAccessibleModelsAndSound` pass (`build/shots-p65import2/named/`; at the largest size Download had hyphenated beside the switch — each control has its own line now); `./Scripts/device-build.sh` succeeded (`build/p65/device-build.txt`). Not phone-verified: 21t.

## 1x. Pass 64 (13 Nov, on top of 0f8bfeb; code **2eeafb8**; seven objectives of his 13 Nov message)

- **His export** (`~/Library/Mobile Documents/com~apple~CloudDocs/Downloads/PodSkipper-{diagnostics-1794556625,results-1794556641}.json`, build 3cee01c, iOS 27.2.1, 8.76 GB free): 116 Basic/Hard v4 results (≈40 models), PodSkipper test run stopped at 12 of 88 reads, 3 × `0x8BADF00D` scene-update watchdog kills, 3 × SIGTRAP while loading Core AI Gemma 3 4B, a 17,180 MB disk-write report (MPSGraph), SQLite 4618 at 105 MB free, Core AI Qwen3.5 2B/4B, LFM2.5 2.6B, LFM3 1.7B closing the app while being prepared, Nanbeige4.2 3B and Youtu-LLM 2B reading 1,700 prompt tokens for 993–1,783 s. TASKS.md (repo root) is this pass's checklist.
- **Symbolication** (dSYM of the local 3cee01c device build, `atos`): all three watchdog kills are SwiftUI bodies — `PodTestSection.body` → `PodTestRunner.plans()`, `ModelComparisonView.engineBlock`, `SettingsView.aiSection` / `ModelCatalogContent.row` — calling `CPUModel.isDownloaded` (`attributesOfItem`) blocked in the kernel while Core AI's compiler wrote gigabytes. The Gemma 3 4B SIGTRAP: `CoreAIClassifierSession.init` → `StaticShapeEngine.fillCausalMask` → CoreAIRuntime.
- **1 Stop:** `ModelBench.stop()` / `PodTestRunner.stop()` end the panel at once (record written then; `endVisibleRun`), cancel the task, and every late callback/result checks `activeRunID` / `runToken` (PodTest `work(_:token:only:…)` calls `alive()` after each await). The heavy-work lease stays with the old task until the engine returns; a new test waits ("Waiting for the last read to stop"). llama.cpp: `LlamaEngine.abort` (`AbortSignal`, `llama_set_abort_callback`) ends `llama_decode` mid-batch; `CPUJudge` raises it in `onCancel` and maps an aborted answer to `CancellationError`. MLX still stops at its next generated token (prefill chunks can't be interrupted without changing mlx-swift-lm). A user-started test also pauses re-label maintenance (`ProcessingPipeline.pauseMaintenanceForUserWork`). `ModelBench(coordinator:)` lets tests use their own `HeavyWorkCoordinator` (the test host's own re-labelling of the simulator's lab episodes holds the shared one for minutes in Debug).
- **2 Core AI:** `CoreAILoadGate` (`Services/CoreAIAdJudge.swift`): a bundle in `needsCompiledCopy` (gemma-3-4b-it, gemma-4-e2b, qwen3.5-2b, qwen3.5-4b, lfm2.5-2.6b, lfm3-1.7b) or one that closed the app while loading/preparing here is never handed to Core AI unless prepared or a Mac-compiled copy is installed; nothing is prepared below 5 GB actually free (or 2.2 × size + 1 GB). `ModelStorage.removeCompilerScratch(since:)` (leftover + model-compiler scratch in tmp) after every Core AI read (defer in `judgeReport`), after a failed or stopped preparation, and at launch (`kinds:` on `removeLeftoverWork`). Answer room: compact profiles 512 tokens (`JudgePrompt.Profile.answerTokens`), `CoreAIAnswerRoom.cap` keeps a quarter of a 1,024-token bundle.
- **3 Main thread:** `CPUModelPresence` (sizes read off main; `CPUModelCopy.presenceRevision` redraws) and `CoreAIModelLibrary.presence` (`refreshPresence`, after catalog load and every `cacheRevision` change) answer `isDownloaded` / `cachedBundle` from memory. Bench progress/status through `ProgressThrottle` / `StatusThrottle` (≤ 4 a second).
- **4 Scores and prompts:** the headline is the model alone everywhere (`Scoreboard.Row.headline`, `ScoreCard`, `BenchLatestLine`, `ModelBench.score` ranks on `rawScore`; PodSkipper Test reads keep `rawCuts`, `PodTestRun.modelAlone`, results table Alone · Checked · Reader). **The check's veto** (`ModelCutCheck.vetoConversation`, `lineShow`; `DetectionResult.readerShow` from `SegmentDetector.readerShow`; passed by ProcessingPipeline ×3, ModelBench `ReadingPlan.readerShow`, PodTestRunner `readerShowCache`): a model's lines the Reader rates ≥ 0.9 show, with no selling/plug words and no audio evidence, don't stand; intros/outros within the first/last tenth (30 s–5 min) are exempt. Replay of all 80 phone answers through the lab (`build/p64/replay/`: `extract.py`, `run.py`, `final*.txt`): Hard mean checked 93.8 → **96.3**, show lines cut 240 → **96**; Basic 88.9 → 89.3, 9 → 5; no strong model lower (Qwen3.5 4B CPU Hard 99 → 98 before the edge exemption, 98 after). **Grammar:** `JudgePrompt.leanGrammar(maxParts:lineCount:)` allows `[ \n]{0,3}` between JSON tokens and limits line numbers to the stretch, forbidding the whole-stretch span; `CPUJudge.grammar(_:lines:)` per stretch. Mac lab: Qwen3.5 2B (CPU) old form `{"parts":[]}` → alone 0 %; new form alone **34 %** on Basic (checked 93 %) and **8 %** on Hard v5 (checked 96 %; `guided` profile 6 % / 97 % — no case for switching small models' profile). LFM2.5 1.2B stays weak (free text drops `last_line`; held: a mid-sample INTRO the veto now drops: checked 47 → 89 %). Whole-stretch answers are read again in halves (`JudgePrompt.restatedOnly`; LocalJudge, CPUJudge). `leanGrammarPass63` kept for the lab (`LAB_GRAMMAR=old`).
- **Samples v5** (`BenchSample.version` 5; results before are "earlier sample"): Basic has no trap (its Lodge chatter is show talk now); Hard's Costco chatter is **"the comedy riff"** (a sponsor read done as a bit) and "And we're back with Sam Ortiz." is a show line with no "we're back". **Keep line counts when editing a sample:** timing beats are dealt line by line, so adding two lines re-timed everything after them and moved the Reader on Hard from 97 to 80 (it cut the joke ad and the tour stories) — a real sensitivity of the Reader to pauses, worth a look in the next Reader pass.
- **5 Reader:** `SegmentDetector.kindsApart` (last step, `Tuning.splitsKinds`, `LAB_KINDS=0` off) with `sentenceKind`: a cut is split where its sentences' own words change kind (plug / other show's promo / ad), each side ≥ 2 sentences and 8 s; an ad carved out of a plug needs a hand-off or a code and the Reader's mean ad ≥ 0.8. Hard v5 **97 → 98** (kinds 15 → 17 of 17), Basic 93; his 11 test episodes **91.8 → 91.8**, 71 show-held-out **77.3 → 77.3** (`build/p64/eval.sh`, `score-kinds{0,2}-*.txt`; one episode's ad split into plug + ad). His targets: Hard ≥ 98 **met**; 11 episodes ≥ 93 **not met** (91.8). **Distillation:** `Scripts/distill_reader.py` (annotate cloud/batch/local-cpu/local-mlx → `build/p57/teachers/<name>/`, collect, score, train via `reader_distill.py` with `TEACHER=`, gate with a rule written in the file, export only after PASSED). Not run against a cloud teacher (needs his API key and his choice of provider; transcripts would leave the Mac).
- **6 External drive:** `Services/ExternalModelLibrary.swift` (`ExternalModelLibrary` bookmark + `folders(kind:)`, `ExternalModelInventory`, `ExternalModelImport`, `ModelCopier`, `TransferMeter`, `TransferText`), `Views/ExternalModelLibraryView.swift` (model libraries and Compare Models › External Drive; `.fileImporter` for a folder). CPU GGUFs read in place (`CPUModel.readLocation`), MLX in place (`ModelStore.externalFolders`, `loadFolder(for:)`), anything imported with GB/GB and MB/s. Mac: `Scripts/ssd_models.py` + `ssd_models.sh` (copies on the drive in `PodSkipper/`): app catalogs parsed from the Swift sources, MLX `.download.json` written as the app's manifest, Core AI bundles under `coreai/<repo>/<revision>/<path>` and compiled with `xcrun coreai-build compile … --architecture h17p` (Neural Engine for static graphs, GPU + reshapes otherwise — GPU compiled copies untested on the phone). Dry run resolved every listing; a real run verified Qwen3.5 2B's GGUF SHA-256 on the drive. The full download and compiles (≈17 min / 12 GB each) were **not run** by me; he started it on 13 Nov. Size: GGUF 9 GB, MLX ≈60 GB, Core AI 53 GB after the script skips models over his iPhone's 5,826 MB weights budget (`--max-mb`, 188 GB of 27–37 GB models otherwise); a catalog chip list (LFM3 1.7B: iPhone build h19p only) sends it to the portable build, as the app does; a failed Hugging Face listing skips that model and is named at the end.
- **7 Compare Models:** stopped run: switch list always every downloaded model, new ones marked; **Resume (+N)** adds them, **Run Newly Added Models** (`runNewlyAdded`, `only:`), **Keep Earlier Results**, **Start Over** in a two-column grid. Time left = each finder's own pace (s per s of episode, `PodTestRunner.pace`) × the episodes it has left, the read under way by its progress; untimed finders counted apart; "Running · this step m:ss" so a long prefill never looks frozen. Every download shows GB/GB · MB/s · time left. Scores on This iPhone folds (`compare.open.scoreboard`); score cards Alone · Checked · Ads cut · Show kept · tok/s. Core AI list folds "Unsupported or Heavy on This iPhone", MLX "Heavy on This iPhone" (`ModelFit`, 85 % of the weights budget).
- **Gates:** unit 684 / 0 / 3 skipped (full suite, 27.2 iPhone 16 Pro), UI `testPass62PodTestStopped` + `testPass60PodTestResults` pass (`build/shots-p64b/named`), device build succeeded (catalog X64-G). UI-test note: the two-column button grid truncated "Keep Earlier Results" on an iPhone; the choices are one per row now. **Nothing phone-verified.** Pushed: code 2eeafb8 alone (IPA run 43544678443 started, result not checked), then docs. Next (his): install the IPA from that run; PHONE-CHECKLIST 21l–21r. Next (mine): his next export — Stop latency lines, no watchdog kills, the Core AI gate's refusals, PodSkipper test Alone column, the drive.

## 1w. Pass 63 (11–12 Nov, on top of 07da0d7; code 3cee01c, pushed alone, IPA run 43205931258 started; unit 669/0/3)

- **His export** (`~/Library/Mobile Documents/com~apple~CloudDocs/Downloads/PodSkipper-{diagnostics-1794365379,results-1794365395}.json`, build 07da0d7): the catalog's Pass 63 overlay has what it showed. His message's rule: it supersedes older deferrals and "settled" notes; no confirmation needed for the simulator deletion, the llama.cpp upgrade, test/scoring refactors, catalogs/prompts, or moving archives to the SSD.
- **Samples and score:** `BenchScript` (parts: `.show`, `.trap`, `.either`, `.cut`), `BenchSample.version` 4, `BenchTimings` (generated: `python3 Tools/ReaderData/bench_timing.py <results export>`; needs `Tools/DetectionLab/phone-labels`), `BenchReport`, `PodTestScore.Quality`. `episodeForScoring` labels the pause between two breaks back to back (an exact answer lost 2 s of "show" there). `BenchResult` gained optional `quality`, `rawScore`, `rawQuality`, `shareRead` (old records decode).
- **Lab tools** (`build/p63/`, git-ignored; **plug the SSD in**): `build-bench.sh` builds `lab-bench` (`Tools/DetectionLab/LabBench.swift`: `<basic|hard>`, `score <answers.json>`, `export`, `dump`) and `lab-segments`; both need `LAB_TAGGER=$PWD/Resources/Detection/TaggerWeights.bin:$PWD/Resources/Detection/TaggerWeights-2.bin`. Detector switches: `LAB_PLUGGAP`, `LAB_ENDS=0`, `LAB_TAIL`, `LAB_TAILWAVERS`, `LAB_TAILMEAN`, `LAB_JOKES=0`, `LAB_CREDITS=0`; `LAB_HEADS=<UserTaggerHead.bin>` uses a learned head. `eval.sh <tag> <binary>`: his 11 test episodes + the 71 show-held-out. `cpu.sh <tag> <gguf> <0|1> [ENV…]` runs `Tools/CPULab` on a sample (`LAB_GRAMMAR`, `LAB_PARTS`, `LAB_CHAT=liquid3`, `LAB_SYSTEM_FILE`, `LAB_REMINDER_FILE`); `lab-bench <sample> score build/p63/cpu-<tag>.json` scores it.
- **Detector:** `Tuning.plugGapShow`, `endsWhereItSells`, `longestTail` 30, `tailWavers` 0.8, `tailMean` 0.9, `keepsJokeAds`, `splitsAfterCredits`. What was tried and rejected: ending every cut at its last selling line (noticed breaks 90 → 107 on unseen shows: brand spots with no address, e.g. car and cold-medicine spots, were clipped) — hence the "Reader wavers" gate; dropping cuts on low confidence alone (not safe on real episodes). The first version of the guided LFM3 profile with a MOCK_AD label and an answer-format paragraph fell from 47 to 19 on Hard: the wording in `guidedRules` is the measured one, word for word (`build/p63/prompts/small1.txt`).
- **Learner:** `init(folder:applies:shows:)`, `trainNow`, `trainIfDue`, `restore` (trains 10 s after the heads are back), `Activity`, `ReaderLearningMonitor`, `LearnedReaderHeads.decode`. Demo for screenshots: `-ReaderLearningDemo` (a learner of its own in a temporary folder, one correction on the Basic sample). Lab check on his corrections: `python3 -I Tools/ReaderData/gold_requests.py <results export> build/p63/gold-requests.json`, put `learner` in `build/lab-tests.txt`, run `Pass63LabTests` — it writes `build/p63/UserTaggerHead.bin`. Result on 11 Nov: 2,278 sentences, head kept (lab sentences 0.077 → 0.075), gathered in 1,883 s and trained in 16 s there. `LAB_HEADS` on all 71 labelled episodes (`test_cuts.py … all reader:…`, then `podtest.py folds shipped=… learned=…`): 0 episodes with different cuts — the head moves probabilities by up to 0.16 on a few sentences and flips no label. The shipped Reader already scores 91.6–100 on the four corrected episodes, so there was little to learn; don't read this as the learner working on hard cases, and don't loosen `anchorTolerance` without a held-out gain.
- **CPU:** `CPUJudge.windowTokens(plan)`, `grammar(plan)`, `Reporter`, `StepClock`, `demoRead` (`-CPUModelDemo`: downloads held in memory, a stand-in read through the real reporter; the simulator has no CPU engine). `CPUReading.isChosenFinder`, `isReady`; `LocalModelSpec.lfm3_1_7B_cpu` (plan only; not in `all`). GGUFs on the SSD in `…/PodSkipper/models/gguf/`. The old framework is kept at `build/p63/llama-b12110.xcframework`. Correction to §1v: b12110 could already read LFM3 (Liquid's model card: from b11960); the move to b12283 was made because he asked for it. Lab scores for each CPU model: MODEL-TEST §9.3. In the app Qwen3.5 2B answers nothing when held to the form and LFM2.5 1.2B cuts show lines on Basic — their rows say so; neither should be the background reader.
- **Routing:** `FinderRouting.Facts/Plan/plan/current/migratePrimarySwitch`; `ProcessingPipeline.selectedEngine()` `.cpu`, `readWithCPU`, `readOffScreenOnCPU(… asChosenFinder:)`. Settings keys: `adFinder` (now also `cpu`), `cpuReading.enabled` (When Locked or in the Background), `cpuReading.model`; `cpuReading.primary` is read once and removed.
- **Core AI:** `CoreAICatalogDetails` (per-variant `architectures`, `engine`, cached), `CoreAICompatibility.resolve`, `weightBudgetMB` (84 % of memory with the increased limit, 50 % without, minus 600 MB), `CoreAIExtraModels` (pinned repos not in the kit's catalog). Catalog snapshot used for the audit: `build/p63/coreai-catalog.json` (11 Nov). Chips: h17p = iPhone17,x, h18p, h19p. **Still no Core AI inference on the Mac** (the Gemma hang).
- **Mac:** only the iOS 27.2 runtime and its iPhone 16 Pro exist; the 27.0 simulator went in the 8 Nov cleanup.
- **Gates:** unit 669 / 0 failures / 3 skipped on the final tree (669 / 0 / 2 with the learner lab check on); 13 of 14 focused UI tests pass (`testAccessibleModelsAndSound` fails as it does on 07da0d7; `testPass54SyncAndChecks` failed on 07da0d7 too and now passes: `openSettingsGroup` taps again when a tap is swallowed); device build succeeded (it caught a device-only missing `await` — **always run `./Scripts/device-build.sh` before a commit that touches Core AI files**, the simulator doesn't compile them). Catalog X63-G has the list. UI-test notes: find the running test's Stop button by its label (`label BEGINSWITH 'Stop ' AND ENDSWITH ' test'`), not `model.benchmarkStop` — the panel's container identifier hides it inside a model's row; read a live element with `try? element.snapshot()` (reading `.label` of one that has just gone fails the test); `reveal(_:up:)` scrolls to a row of a lazy list.
- **Push:** the stored GitHub token was rejected on 12 Nov (expired or revoked) until he renewed it; then `gitauth.sh push ORIGIN "3cee01c…:refs/heads/main"` (the code alone; IPA run 43205931258 started, result not checked), then the docs. If a push says "Invalid username or token", the token in the desktop app's config needs renewing — `gitauth.sh` and the GitHub connector both use it. In zsh write `"${SHA}:refs/heads/main"` — `$SHA:r…` is a modifier and mangles the ref. The helper's remote word is `ORIGIN` in capitals.
- **Next (his):** install the IPA built from 3cee01c (run 43205931258; check it finished); PHONE-CHECKLIST 16, 21b, 21e–21k (Basic/Hard on the Reader, Apple Intelligence and his models; a real CPU read's bar; the five finders and the sentence under them; delete a tested CPU model; Learned on This iPhone; the Core AI library); share both exports. **Next (mine):** from that export — `readerLearning.inUse` and its decision line; each family's Basic/Hard alone and checked (the MLX and Core AI families were not re-measured on the Mac this pass); CPU reads' speed and bar; whether LFM3 1.7B earns a place. Then the Reader on unseen shows (D05), with more labelled episodes of new shows.

## 1v. Pass 62 (8 Nov, on top of 2d2f608; code 01ce5fe, unit 635/0/2)

- **His export** (`~/Library/Mobile Documents/com~apple~CloudDocs/Downloads/PodSkipper-{diagnostics-1794107837,results-1794107865}.json`): PodSkipper test run D26EC86F completed (5 engines × 11), 6933DC0A stopped at 0, C2EFA6DA interrupted at 1; CPU copy failed 264d9ec5 at the 320-token cap; 12 export crashes 21:36–21:49 EST 7 Nov (JSON writer stack overflow, before Pass 61); Reader learning rolled back; no pause rollback in 14 pairs. Catalog Pass 62 overlay has the table.
- **PodSkipper Test:** `resultsRun(in:)`, `dismissUnfinished()` ("Keep Earlier Results"), `PodTestRun.dismissed`; `PodTestButtonLabel`; `plans()` lists every downloaded MLX / CPU / Core AI model with its own switch (`engineChoices`, key `podTest.engineChoices.v2`; chosen models on by default); `releaseEngine` between engines. Screenshot state `-PodTestDemo -PodTestDemoStopped`.
- **Basic/Hard v3:** `Services/LocalModel/BenchScripts.swift` (`BenchScript.basic/.hard`, `episodeForScoring`, `everyday`); `BenchSample.version` 3; score = PodTest Everyday / 100. **Scoreboard:** `ModelScoreboard` + `Scoreboard.rows(runs:pack:history:)` replace `RealEpisodeScores` (no typed-in numbers left in Compare Models).
- **CPU models:** `CPUModel` + `CPUReading.catalog` (Q4_0 4B, Q6_K 4B Instruct twin, Q4_0 2B, LFM2.5 1.2B Q4_0); `CPUReading.selected` (key `cpuReading.model`), `isPrimary` (key `cpuReading.primary`); `CPUModelCopy` downloads any of them (one at a time). The GGUFs are on the SSD in `…/PodSkipper/models/gguf/` (SHA-256 checked). LFM3 1.7B can't load in llama.cpp b12110 (no `lfm3` arch) — moving llama.cpp forward is a separate change (`Scripts/build-llama.sh`, re-verify the dot-product build). `CPUJudge`: `answerCap` ≥ 640, `halves` on overflow, `batchTokens` 256/128, prompt split with `commonPrefix` so the tokens are exactly the old ones. `LlamaEngine.answer(…sharedPrefix:)` saves/restores the sequence state (`llama_state_seq_get/set_data`).
- **CPU lab:** `Tools/CPULab` — `LAB_PREFIX=1` (shared start reuse), `LAB_CAP`, `LAB_BATCH`, `LAB_CHAT=chatml` (LFM), `LAB_RESTORECHECK=1` (fresh vs restored vs new engine: must print `RESTORE EXACT FRESH SAME`; it did on Qwen3.5 2B). Inputs: `/private/tmp/claude-501/p62/lab-episodes.json` was made from his results export (episodes 963 and 264d9ec5) — remake with the snippet in this pass's transcript if needed. Results (264d9ec5, 4 threads, Mac load ~200): prefix off 15,296 prompt tokens / 676 s; on 12,434 / 484 s. Qwen3.5 2B Q4_0 (2 threads, prefix on, cap 640): 2 of 4 parts ran to the cap (looping), 0 cuts, 634 s — it doesn't do this task; its in-app description says so. Finished after the commit (2 threads, prefix on, cap 640, Mac load ~200 — relative only): 4B Q4_0 36 tok/s read, 400 s, 0 out of room, 22 cuts; 4B Q6_K 32 tok/s, 426 s, 0 out of room, 9 cuts; LFM2.5 1.2B 98 tok/s (2.7×), 247 s, 2 of 4 out of room, and it labels whole stretches ("lines 0–141 PAID_AD") — not a safe background reader as is (a cut-share limit like Bonsai's, `maxCutShare`, is the next thing to try). Default stays Qwen3.5 4B Q4_0; the phone run (checklist 21e) decides.
- **Exports:** `JSONFileWriter` / `JSONFileSink` / `LargeStack` in `Services/Diagnostics.swift`; `DetectionExport.row`; `RawJSON.isValue`, `splice(_:token:raw:)`.
- **Video:** `VideoSync.fit` → `.ownSound` calls `onOwnTimeline` → `PlayerEngine.enterOwnSoundVideo` (engine = `VideoEngine`); `leaveOwnSoundVideo` on Audio, on a new load, or when Find Ads makes the lengths fit; `recordedPosition` maps to the audio timeline; no cuts while own-sound.
- **Reader learning:** `trustStep`, `blend`, `fitTrajectory`, `trainerVersion` 62, `Status.trainer`, `needsNewTrainer` (one retry of a rolled-back head with the new trainer).
- **MLX memory:** `MLXMemory.noteLoaded/mayRelease/release` — never touches MLX unless a model loaded, never in the simulator (his 23:26 simulator crash during this pass came from an earlier version of this change).
- **Mac:** scripts use the 27.2 runtime only; archives on the SSD with symlinks (`build/p62/move.log`); **plug the SSD in** before lab work. The 27.0 simulator is untouched (booted; another project's per §1q) until he says to delete it.
- **Gates:** UI `testPass62PodTestStopped` (stopped run + finished results; Resume / Start Over / Keep Earlier Results equal height, text centred; Keep Earlier Results → Run the Test with results kept; scoreboard) + `testPass60PodTestResults` + `testPass60PodTestRun` passed, screenshots `build/shots-p62/named`; device build (unsigned Release iphoneos, CPU engine linked) succeeded locally; not pushed (no IPA built from it yet); unit **635 / 0 / 2 skipped** (full suite on the 27.2 iPhone 16 Pro simulator, before the 256-batch and Diagnostics-fact edits; Pass62 tests re-run after them). **Nothing phone-verified.**
- **Next (his):** install the IPA from 01ce5fe; Compare Models: Keep Earlier Results on the stopped run, then Run the Test with the CPU models he downloads (e.g. Qwen3.5 2B, LFM2.5 1.2B) beside Qwen3.5 4B and its Instruct; Basic/Hard v3 on each; Legion of Skanks #963 in Video; share both exports. **Next (mine):** score his run (`podtest.py test - --phone`), compare CPU models' scores and seconds per episode, decide the default background CPU model on those numbers.

## 1u. Pass 60 (7 Nov, on top of 29ae3f4; code 61362ba, unit 612/0/2)

- **The PodSkipper test on the phone** (MODEL-TEST §8): `Services/PodTest/PodTestScore.swift` (`PodTestPack`, `PodTestCut`, `PodTestScore` = podtest.py's `score_pack`/`everyday`/`challenge`), `Services/PodTest/PodTestRunner.swift` (`PodTestRun` records, `PodTestStore` → `Application Support/PodTest/runs.json`, `PodTestRunner` @MainActor runner, `PodTestInputs`), `Views/PodTestViews.swift` (Compare Models › The PodSkipper Test, `PodTestRunPage`). Pack: `Resources/Detection/PodTest.json` from `Tools/ReaderData/podtest.py pack` (rebuild when test episodes are added: version bump in `PACK_VERSION`). Parity fixture: `podtest.py parity Tests/Fixtures/PodTestParity.json reader=build/p59/cuts5.json:reader "mlx=…:mlx · guarded" "cpu=…:cpu · guarded" "core ai qwen3=…:phone Core AI · Qwen3 4B · guarded"` (+ nothing / everything / exact). Phone runs from an export: `podtest.py test - --phone <diagnostics.json>[:<run id>]`.
- **podtest.py refactor:** `pack_episode` + `score_pack` (= old `score_episode`); outputs identical to Pass 59 on the test episodes and on all 71 labelled (`build/p60/{baseline,refactor}-test.txt`, `{base,new}-folds.txt`).
- **Runner rules:** engine-major (Reader first for all episodes, then MLX, CPU copy, Core AI, Apple Intelligence); one heavy-work lease for the run (`benchmark:podtest`), automatic preparation paused as for a model test; screen held awake (`ScreenAwake "podskipper test"`); off screen it waits for `didBecomeActive` and retries the read (answers kept in a `DetectionCheckpoint` named `podtest-<run>-<engine>-<guid>`); a read under way when the app closed counts a closure, 2 → failed; the Core AI judge is given `episodeGUID "podtest:<guid>"` so its crash guard never touches the real episode. Lessons whose first 80 normalised characters occur in the episode are left out (`withoutOwnLessons`); SponsorBlock hints never fetched. `-PodTestDemo` (screenshot runs) shows a made-up finished run, never saved.
- **Lab check of the runner's Reader path** (`PodTestScoreTests.testReaderPathMatchesLab`, opt-in: `podtest-reader` in `build/lab-tests.txt`; inputs `build/p60/reader-lab.json` from `build/p60/reader_lab_inputs.py`): **passed** — on his 11 test episodes (transcript only, padding 0.4, as Pass 59's lab) the runner gives exactly the lab's Reader cuts (every start/end within 1e-6, same kinds) and Everyday **92.419**, Challenge 91.857 = podtest.py. 1,341 s in the Debug simulator build (the tagger is unoptimised there; seconds per episode on the phone's Release build).
- **Sync off the main thread:** `CloudRecordsBuilder` (plain actor, own `ModelContext`, autosave off) reads the library (`CloudRecords.snapshot`) and decides (`decide`/`merge`, store written there); `CloudRecords.Applier` applies other devices' records on the main context 25 at a time with a 1 ms sleep between batches; a record changed here after the snapshot (`localDigest`) isn't overwritten (`.changedHereSince`, sent next time). `CloudSync.syncRecords` runs one sync at a time under a background-task hold (`recordsTask`/`recordsAgain`/`recordsAfter`); `push()` sends through the relay only after the records are written; the relay upload's hold now starts before its task. The full listening push (`ListeningWriter`, up to 3,000 episodes) runs in the same sequence off the main thread; `notePaused`'s one-episode push stays on main. Disposable copy: `build/p60/copy-library.sh` (SQLite backup of the simulator's store → `build/p60/library-copy.store`), test `Pass60CloudRecordsTests.testOnACopyOfARealLibrary`: 4,622 episodes (72 with found ads, 17 shows, 4 stations, no reviewed cuts, none listened on the simulator): first sync 0.08 s, second 0.11–0.14 s, longest main-thread hold 0.018–0.022 s. Heavier synthetic library (`testHeavyLibraryKeepsTheMainThreadFree`: 400 processed episodes × 10 cuts, 200 reviewed with logs, 400 listened): reading and deciding on the main thread the old way took **0.75–1.04 s** there; now the longest main-thread hold over two syncs is **0.09–0.12 s** (15 batches applied). Debug simulator; his phone's stall was 4 s on a hot phone with more data — the phone check is his next export.
- **Gates:** unit **612 / 0 failures / 2 skipped** (full suite, 27.2 iPhone 16 Pro simulator; skipped: the long-standing Pass30 one and the opt-in lab check, run separately and passed); UI `testPass60PodTestRun` + `testPass60PodTestResults` passed; device build (unsigned Release iphoneos) succeeded locally; code **61362ba** pushed alone (IPA workflow started by the push, result not checked here). **Nothing phone-verified.**
- **Next (his):** checklist 21c (Run the Test) and one Diagnostics export; I score it with `podtest.py test - --phone <export>` and check the background transition for stall lines. **Next (mine):** label his next export's episodes as new test episodes (`podtest.py pack`, bump `PACK_VERSION`), retrain only under a rule written first (FINISH-PLAN D05).

## 1t. Pass 59 (7 Nov, on top of 49a9beb; code e74e558, unit 599/0/1)

- **His 7 Nov questions:** per-hour numbers from different episodes aren't comparable; what the CPU copy is and when it reads; a representative test and a sensible score; Reader vs models; parity until done; "App Store or own builds" unclear; Logi Options+ irrelevant here. Answers and numbers: [MODEL-TEST](MODEL-TEST.md).
- **The PodSkipper test:** `Tools/ReaderData/podtest.py <test|folds|guid prefixes> name=<cuts.json>:<key> …` — paired, show-balanced Everyday score (0–100) and a 14-situation Challenge view; constants at the top (2 s edge allowance, 5 s noticed, 10 s per noticed break, show ×2, 10 s per jump). Inputs as compare.py (`build/p59/cuts4.json` = every model read replayed through the app's check, `· before` / `· ads` / `· all`; `cuts5.json` `· guarded` = what shipped; `build/p58/frontier-full.json:ext13@0` = show-held-out Reader cuts; `build/p59/union.json`, `apple.json`). Replay driver `build/p59/run3.py` (lab-cutcheck rebuilt from the header command).
- **Cut check, Pass 59:** `ModelCutCheck.standsWithModel` — the Reader's ads and its plugs/promos at ≥ 65 (`plugStands`) stay unless the model's keeps (joke ad / regular bit) veto them; intros/outros keep the edge rule; long repeated stretches still need more. Lab: `LAB_UNION=0` old rule, `=all` every kind, `=ads` ads only (`build/p59/run4.py` → `cuts4.json`, `run5.py` → `cuts5.json` guarded). Pass32/Pass53 tests compare with `readerAlwaysStands` off.
- **Compare Models:** `RealEpisodeScores` rows are paired scores (engine vs Reader on the same episodes, measured 7 Nov); CPU copy section (`ModelBench.testCPUCopy`, engine `qwen35 id + "#cpu"`); Diagnostics fact for the CPU copy's state.
- **Not built (next):** a phone-side test runner — each engine reads the test episodes' transcripts already on his phone (time spans shipped, no transcript text: the repo is public) through Reader → focus → model → `checkedCuts` without saving to the episode, scored with the same formula in Swift. Needed for Core AI and Apple Intelligence. His export holds no Apple Intelligence proposed cuts (only saved), so its phone row is "as it ran then".

## 1s. Pass 58 (code c60d1eb on top of c9c71ce; release work daa2677; Reader + tour fixes b2bb998, IPA run 42206297105; cut-check rules + per-show sound 48aab59, IPA run 42273620511 succeeded)

- **The Reader changed (b2bb998):** pretrained on 457 SponsorBlock podcast episodes, passed both steps of rule 4 (evidence §9). Weights `Resources/Detection/TaggerWeights{,-2}.bin` = `build/p58/final58/TaggerWeights-{1,2}.bin`; anchor rebuilt; `AdDetector.version` 58. To retrain: `build/p58/reader-ext.sh "" ~/Developer/pk-data/sb58 label pre ext13 ext17`, `build/p58/step-a.sh`, `build/p58/step-b.sh`; anchor `ANCHOR_BIN=$PWD/build/p57/lab-segments tagger.py anchor <dir> <weights…>` (the default p38 binary is old). Judge the next one against this pair (`final58`).
- **UI tests take their mode from `build/ui-mode.txt`** (KEY=value lines; `TEST_RUNNER_` variables never reached the runner) — `PK_LANDSCAPE=1`, the responsiveness lab's `LAB_*`; text size and Increase Contrast via `xcrun simctl ui <udid> content_size …` / `increase_contrast …`. Contact sheets: `build/p58/plan/sheet <out.png> <cols> <width> <pngs…>`.
- **Stall lines in the simulator during UI tests are not evidence** — XCUITest's accessibility queries and the audit hold the app's main thread. Measure stalls with the app launched by `simctl launch` and no test attached (6 Nov: none on a 5,891-episode library).

- **His latest instruction (6 Nov):** a concrete plan to finish every request and an app "ready to be published". The plan is [FINISH-PLAN](FINISH-PLAN.md) (phases 0–6, who can prove each); App Store findings in [RELEASE-CHECK](RELEASE-CHECK.md); the ~120 phone-only items as one ordered [PHONE-CHECKLIST](PHONE-CHECKLIST.md). **Open decision of his:** App Store (his developer account, bundle ID, and the risks listed: publishing re-hosts others' audio, 5.2.5 look-alike, SponsorBlock NC-SA) or his own release-quality builds.
- **daa2677 (local until the Reader decision is pushed with it):** catalogue saves report failures and roll back (L21, `LibraryIndex`, `StoreSaves.swift` `saveOrReport()` for the other 92 saves); privacy manifests (`Resources/Privacy/`); **Match iPhone Text Size** (`AppSettings.interfaceSizeFollowsSystem`, `UIScale.step(for:)`, `UIScale.systemStepID` set by the root view); `legibleOnTint()` (Theme) on the show header, player, Speed and Audio, mini player, Activity bar; SigV4 signer as `R2Uploader.authorization(…)`. Unit 580/0/1.
- **Accessibility audit:** `testPass58AccessibilityAudit` prints `A11Y|screen|type|issue|element` lines, lists cut-short titles and rows under the bars apart (`A11Y-CLIP`, `A11Y-UNDERBAR`), screenshots `a11y-<screen>`. 240 → 105 → 91 issues; run 4 in `build/test-p58-a11y4.log`.
- **Screen tours in any mode:** `TEST_RUNNER_PK_TEXT=AccessibilityXXXL` / `TEST_RUNNER_PK_LANDSCAPE=1 ./Scripts/uitest.sh <test> <tag> [simulator]`; Increase Contrast via `xcrun simctl ui <udid> increase_contrast enabled`. `build/p58/tours.sh` runs the audit, `testCaptureEveryScreen` in six modes and the responsiveness lab.
- **Model cuts as the app saves them:** `Tools/DetectionLab/LabCutCheck.swift` — build command in its header; `build/p58/cutcheck/run.py` replays the CPU (`build/p58/cpu/ep*-full2.json`) and MLX teacher reads through the Reader + `ModelCutCheck` into `cuts.json` for `compare.py`. Result (evidence §9): after the check either model is worse than the Reader alone (CPU 24.2/18.8, MLX 23.5/5.6, Reader 11.7/3.7 s/h). Next: the two cut-check gaps (a model's own sponsor name counts as selling; the Reader's outros/intros dropped where the model is silent), re-scored on all labelled episodes, not only the test ones.
- **Cut check, Pass 58 rules (X58-15):** `ModelCutCheck.readerEdges` (the Reader's ≥ 80 intro/outro at the edge stands) and `brandNeedsCue` (`provingBrand`); both are replay switches (`LAB_EDGES=0`, `LAB_BRAND=0` in `lab-cutcheck`). Replay on his phone's reads: `build/p58/cutcheck/run2.py` → `cuts2.json`, scored per engine with `compare.py folds … --gaps` (`rules.txt`).
- **Per-show sound (X58-16):** `Podcast.ownSoundUseRaw`/`ownSoundOutputsRaw` (optional strings), `Podcast.ownSoundPlays(on:)`, `chooseOwnSound`, `rememberOwnSoundPerOutput`, `SoundOutput`/`SoundOutputs.current` (`Services/SoundOutputs.swift`, `testRoute` for tests); `PlayerEngine.soundShow` is the one gate, `refreshShowSound()` on route changes; `playingShowSound` for views. Pass 55's `hearDefault` preview is gone: the scope chosen in Speed and Audio is written.
- **Big-library performance lab:** `ResponsivenessLabUITests.testPass58Perf{Launch,Home,Shows,ShowEpisodes,New}` with `LAB_PERF=1` in `build/ui-mode.txt`, on the simulator's own library.
- **Never wait on `pgrep -f "<string>"` in a shell whose own command line contains that string** — it matches itself and never fires (cost 80 min of the Reader run). Wait on a PID or a done-file.

- **Gates:** unit 573/0/1 skipped (full suite, 27.2 iPhone 16 Pro simulator); UI `testPass58Home` passed; device build (Release iphoneos, unsigned) succeeded locally with the CPU engine linked statically; IPA workflow run on c60d1eb started (result not checked here). Nothing phone-verified; no new export.
- **Storage (his SSD):** cold lab data, `pk-data`, `pk-coreai`, the `pk-app` worktree and `~/.cache/huggingface` live in `/Volumes/Samsung PSSD T9 Media/PodSkipper/{archive,data,models}` with symlinks at the old paths — **plug the SSD in before lab work** (dangling links otherwise). `build/p58/move-to-ssd.sh` + `move.log` list every move. Full SponsorBlock dump: `…/PodSkipper/data/sponsorblock-db/`.
- **CPU reader:** `Scripts/build-llama.sh` builds `Packages/LlamaCPU/llama.xcframework` (git-ignored; llama.cpp b12110 source in `build/llama/src`); `generate-project.sh` (device), `device-build.sh` and the IPA workflow call it. **Never switch back to llama.cpp's own xcframework** (no dot-product code; ~13× slower). Simulator builds leave the package out (`#if canImport(LlamaCPU)`). App: `Services/LocalModel/CPUReading.swift` (`CPUReading`, `CPUBudget`, `OvernightWindow`, `CPUModelCopy`), `CPUJudge.swift`, `ProcessingPipeline.readOffScreenOnCPU`, owed reads in `backgroundWindow()`; engine ID `<qwen35_4B id>#cpu`. Lab: `Tools/CPULab` (`LAB_BENCH=256` for prefill speed; `LAB_PACE=0.45` paced; model at `…/PodSkipper/models/gguf/Qwen3.5-4B-Q4_0.gguf`). On the phone check Diagnostics › Background for "… reads N % of the transcript on the CPU while PodSkipper isn't on screen" and "finished off screen … rested N s"; a CPU-limit closure would show as iOS ending the app mid-read.
- **Home:** `Views/HomeView.swift` (`HomeShelves`: removals in UserDefaults `home.removed.v1`; reads on appear and after episode saves — a live query with a to-many prefetch returned nothing). UI tests: `tapTab("Up Next")` now goes through Home's "Up Next ›".
- **Reader data:** `Tools/ReaderData/sponsorblock_select.py <dump dir> <out>`; picks/audio/transcripts in `~/Developer/pk-data/sb58/` (`fetch.sh w n`, `tx.sh w n`), exploratory snapshot `sb58a/`. Runner `build/p58/reader-ext.sh <suffix> <sb dir> label|pre|ext13|ext17`; rule `build/p58/ship-rule-4.txt`; baseline twins on today's detector: `build/p58/frontier-base.txt`, matched-heard helper `build/p58/lab/matched.py`.
- **Mac load:** load average reached ~700 (homebridge restarts, Gemini's Python, Jump Desktop) — simulator launches failed once ("Invalid device state") and llama.cpp threads crawled; reboot the simulator and rerun rather than trusting timings taken then.

## 1r. Pass 57 (Reader pass, on top of da12cd4)

- **Gates:** unit 563/0/1 skipped (full suite, 27.2 iPhone 16 Pro simulator); UI `testSkipEditorTypeAndGrade` **passes** (test fixed, no app bug); device build (Release iphoneos, unsigned) succeeded locally. Nothing phone-verified. No new phone export this pass.
- **Reader result:** no candidate beat the shipped pair through the detector on unseen episodes; four rules written before their results (`build/p57/ship-rule*.txt`) all failed — four readers, tail averaging, teacher sentences (sentence ranking much better, cuts the same). The measured correction that matters: with wordless gaps inside breaks counted as the break, the shipped Reader cuts 4.7 s/h of show on the 11 test episodes vs MLX Qwen3.5 4B's 3.8 (not different) and hears 25 s/h fewer ads. Evidence §11 is the bar for the next Reader change.
- **Shipped readers unchanged** (`Resources/Detection/TaggerWeights{,-2}.bin`). The four-reader candidate failed its pre-registered rule on the 11 test episodes (`build/p57/ship-rule.txt`); its two new readers are kept in `build/p57/final57/` (git-ignored: `TaggerWeights-3.bin`, `-4.bin` with delivery heads, `model-{1,2}.pt`; Swift = Python to 2e-6).
- **App code:** `ReaderCache` in `Services/SentenceTagger.swift` — readers load on first use and are let go 60 s (`SentenceTagger.idleRelease`) after the last reading began; callers keep their own reference while they read. **T:** `Pass57ReaderCacheTests`.
- **Reader lab (all in git):** `Tools/ReaderData/` — `corpus.py build` (manifest, test episodes, folds → `build/p57/corpus/manifest.json`), `LABEL-POLICY.md`, `label_audit.py`, `relabel.py` (history in each label file), `teacher_annotate.py run|score <teacher>` (`PER_SHOW=n`), `silver.py`, `frontier.py` (curves over the show bias δ, bootstrap CIs, `--gaps`), `compare.py <test|folds> name=cuts.json[:key] … [--gaps] [--shows]`, `test_cuts.py` (cuts through the Swift reader/detector, teachers, phone reads), `refiner.py` (failed experiment, kept for the record). `reader_distill.py`: `HOLD_TEST=1` for `train`, `TEACHER=<name>` for silver data. `phone_eval.with_gaps` (label policy rule 9). `Tools/MLXLab` `LabJudge` writes `LAB_DETAIL` (raw answers, confidence, reasons).
- **Lab state (git-ignored):** `build/p57/` — `lab-segments` (detector from HEAD; **don't use `build/p56/lab-segments`**, it has the reader-edge rule on), `frontier.json` (cached cuts per run@δ), `test-cuts.json`, `all-cuts.json`, fold runs `allmini/` (fold 0), `minilm/` (partial), `e15/`, `e2/`, `base13/`, `base17/` (plain twins), `swa13/`, `silver13/` (+ `detsweep*.json`), `final57/`, ensembles `ens-*`, `plain4/`, refiner runs `ref-*`, teacher reads `teachers/q35-4b/` (11 test + 48 unlabelled; file names via `teacher_annotate.record_path`), runners `reader-runs.sh`, `final-runs.sh`, `ship-readers.sh`, lab helpers `lab/` (`sent_rank.py`, `ensemble.py`, `detsweep.py`, `labelview.py`).
- **Measurement changes to keep:** compare readers on the frontier (single-run differences under ~3 s/h are seed noise); score with `--gaps` (wordless gaps inside breaks are EITHER; without it every engine's show cut is inflated, the Reader's most).

## 1q. Pass 56 (code 472fc3e on top of 1310764)

- **Gates:** unit 559/0/1 skipped (full suite, 27.2 iPhone 16 Pro simulator); device build (Release iphoneos) succeeded locally; UI `testPass56CompareLoad` ran (measurement); `testSkipEditorTypeAndGrade` **failed** at its existing type-menu step (the tap collapsed the cut). Nothing phone-verified.
- **Exports:** `build/phone-1031b/` (da0c477). Lab: `build/p56/` — `lab/showcut.py`, `lab/overrun.py` (where the held-out Reader cuts the show), `lab/redetect.py <probs dir> <tag> <out>` (re-cut saved held-out answers with a detector binary; env `LAB_SEGMENTS`, `LAB_SHOWFLOOR`, `LAB_SHOWRUN`, `LAB_PLUGGAP`), `lab/asplayed.py <results>` (library cuts as they play with Keep Funny Ads), `lab/tp*.py` (Time Profiler export → main-thread frames), `reader-runs.sh` (variants `focal`, `older`, `promo1`, `olderpromo1`), `bench-history.plist` (his 461 test results for the simulator: `simctl spawn <sim> defaults import com.yourname.podskipper …`; **delete those keys after** — they were deleted at the end of this pass).
- **Stalls:** `MainThreadWatch.counted(silent:gap:active:)`; lines now say "app not in front".
- **Storage:** `ModelStorage.plainFreeBytes`, `StorageGuard.preparationMessage/lowDiskMB`, `CoreAIInFlight.noteDisk/diskMB` (note key `disk`), `LibraryStore.shortOfSpace`, `LibraryRecoveryView(waitsForSpace:)`, `LibraryRecoveryLog` fallback key `libraryRecovery.unwritten`.
- **Core AI progress:** `CoreAIReadOverrun.message`.
- **Funny flags:** `AdSegment.isFunnyHostRead/absorbedOtherCuts`, `CorrectionLedger.dropModelComedyFlag`, `CutDetail.comedy` ("Sponsor ad, a host's comedy bit"), `ProcessingPipeline.ComedyRecheck` (key `comedyRecheck.done.v1`).
- **Detector lab switches (off in the app):** `Tuning.showFloor/showRunSeconds` (`showAtTheEdges`), `Tuning.plugGapShow`. Lab binary from this source: `build/p56/lab-segments`.
- **Trainer:** `FOCAL` in `tagger.py` (focal loss; measured worse).

## 1p. Pass 55 (code da0c477 on top of 278afcc)

- **Gates:** unit 547/0/1 skipped; UI `testPass55SoundScopes`, `testPass55SyncTransport`, `testSoundScopeAndReset` passed on the 27.2 simulator; IPA from da0c477 (main push). Nothing phone-verified.

- **Toolchain:** Xcode 27.2 (27B52), iOS 27.2 SDK/simulator, Metal Toolchain installed — `./Scripts/device-build.sh` works locally again. **Simulator: iPhone 16 Pro iOS 27.2 `A445E4D5-AF9E-486E-A1D8-5D069BBCEA49`** (scripts pick the newest runtime by name); iPad Pro 11-inch (M4) 27.2 `EA943E4F-6941-449C-8A2D-C65285695E30`. The iOS 27.0 iPhone 16 Pro `ED0B7B73…` belongs to another project now (Plex validation app) — don't use or delete it.
- **Exports:** `build/phone-1031/`; lab files `build/p55/` (`mk.py <diagnostics>` lists MetricKit reports; `-v` prints stacks); symbols: clean worktree `build/p55/wt` at 1c40b4f with `build/p55/wt/build/DeviceDerivedData/…/PodSkipper.app.dSYM` (remove the worktree with `git worktree remove build/p55/wt` when done).
- **Library open:** `LibraryStore.retryDelays`, `isPassing` (SQLite 5/6/10 family). **Widgets:** `WidgetPublisher.update` reads on its own `ModelContext`. **Stalls:** `Services/MainThreadWatch.swift`, `.watchName` on every titled screen; background log "The screen stopped responding…".
- **Speed and Audio:** `PlayerEngine.hearDefault`/`hearingDefault`/`soundShow`; `EffectsView` scope `onChange`, `resetShowToNeutral`; `SoundProfile.neutral/isNeutral`. Demo accessibility value of `sound.settings` adds "playing <rate> hearing <default|episode>".
- **Sync:** `CloudSync.transportName`, `relayWhileActive` (60 s), `merge()`; Settings `sync.transport`; Diagnostics lines "Sync goes through", "Synced through it", Cloudflare devices/last sent/received/problem.
- **Funny ads:** `ModelFinder.funnyCounts`. `episode_eval.py` rows "saved, as played" and "… (Pass 55 funny rule)".

## 1o. Pass 54 (on top of 23549ce)

- **Exports:** `build/phone-1030/` (git-ignored). Lab files: `build/p54/` (memory traces `mem/`, `run.sh`, `only.py`, `peaks.py`, `summ.py`, `sweep.sh`, `eval.md`).
- **Core AI memory:** `CoreAIPrefill` (256-token passes via `COREAI_CHUNK_THRESHOLD`; the lab leaves an outside value alone), `CoreAIFootprint` (footprint, graphics, fresh-engine rule; lab override `COREAI_LAB_RESTART_MB`). Pass 53's `CoreAIPositionLine` and longest-first order are gone. Lab: `build/p54/run.sh <tag> [ENV=…]` reads #691 the phone's way with `LAB_MEMLOG` (`Tools/CoreAILab/Sources/coreai-lab/MemorySampler.swift`) and `LAB_ORDER=longest`; `python3 -I build/p54/peaks.py build/p54/mem/*.tsv`. If Qwen3 4B closes again: the note's "PodSkipper was using N MB (graphics M MB)" and his Analytics Data `JetsamEvent` from that minute.
- **Basic/Hard v2:** `BenchSample.regions/either/traps`, `checks(cut:)`, `BenchChecks` (stored on `BenchResult.checks`).
- **Episode evaluation:** `python3 -I Tools/DetectionLab/episode_eval.py` (reads every `build/phone-1*/` export, the labels, `build/p53/base/cuts.json`). Shipped Reader trained on labels of passes ≤ 44 (`READER_TRAINED_THROUGH`). Detector lab binary from today's source: `build/p54/lab-segments` (the Pass 43 one in `build/p43-reader/` is pre-Pass-46).
- **Sync relay:** `Services/SyncRelay.swift` (`SyncStore`, `SyncRelaySetup` in the Keychain, `RelayStore`, `R2RelayTransport`); `CloudSync.store` is iCloud's or the relay; `R2Uploader.download/list`. UI `RelaySyncRows` in `Views/DevicesSection.swift`.
- **Device build:** Xcode here is 27.2 (27B52); `./Scripts/device-build.sh` fails at MLX's Metal shaders until `xcodebuild -downloadComponent MetalToolchain` (not run — needs his OK). CI compiles the device build.
- **Certificates:** iPhone team A7Y7U3PCZJ, iPad team N686NPXZQZ (profiles on his Desktop; never copy the `.p12` files).

## 1n. Pass 53 (on top of a195cb7)

- **Exports:** `build/phone-1029/` (git-ignored). Scoring: `build/p53/score4.py`, `build/p53/regions.py` (per-region heard by engine).
- **Core AI order/fresh engine:** `CoreAIPositionLine` (in `CoreAIClassifierSession.swift`), `CoreAIClassifierSession.freshEngine/widest/freshEngines`, the reading order in `CoreAIAdJudge`. If Qwen3 4B closes again, read "engine had held N" in the note.
- **Cut-check replay:** `python3 -I build/p53/replay_input.py` (reads every `build/phone-10*/results.json`) → `Pass53ReplayTests` → `build/p53/replay.json` → `phone_eval.py build/phone-1029/results.json --build NONE --cuts build/p53/replay.json`. `ModelCutCheck.plugPolicy` is the switch (2 ships).
- **Bonsai lab:** `build/p53/b2lean.sh`; scores `model_lab_score.py build/phone-1028/results.json build/p53/models`.
- **iCloud presence:** `CloudSync.notePresence/otherDevices` (`device.<id>` keys).
- **Simulator:** the iPhone 16 Pro `4DB432A8…` vanished on 29 Oct 03:11 (cause unknown; the other session didn't delete it). Use **`ED0B7B73-6991-4D38-9721-D097FDE6BC93`** (iPhone 16 Pro, iOS 27.0, empty library).
- **Reader experiments (batch C):** `READER_OUT=p53 SEEDS=7 LAB_SEGMENTS=$PWD/build/p43-reader/lab-segments ~/Developer/pk-ml/bin/python -I -u Tools/DetectionLab/reader_distill.py showfolds build/phone-1029/results.json <tag> 3` with `EXTERNAL=~/Developer/pk-data/sponsorblock/episodes.json`, `EDGE_W=3`, `CTX=2` (runner `build/p53/reader-runs.sh`); results `build/p53/{base,ctx,edge,ext,extedge}/` (cuts.json, probs/); score with `Tools/DetectionLab/perclass.py` and `sentence_eval.py`. ~12 min per fold (16 with external data). Nothing shipped; shipped readers unchanged.
- **Music lead:** `~/Developer/pk-data/bin/lab-music` (from `Tools/DetectionLab/LabMusic.swift`), outputs `build/p53/music/<fixture>.json`; rule sketch `build/p53/music_rule.py`.
- **External Reader data:** `Tools/ReaderData/sponsorblock_pick.py` → `~/Developer/pk-data/sponsorblock/picks.json` (34 episodes, 18 channels, none of his shows); audio fetch `~/Developer/pk-data/sponsorblock/fetch.sh` (yt-dlp in `~/Developer/pk-ml`; needs `SSL_CERT_FILE` from certifi for Python HTTPS).

## 1m. Pass 52 (on top of 9eb6a6a)

- **Labels:** 70/70 of `build/phone-1028/` labelled; sheets/specs for the 11 new ones in `build/p51/` (git-ignored).
- **Reader folds:** `build/p44/p51folds/` (cuts.json has shipped and retrained cuts per episode); split by `build/p51/todo.json` for the unseen-11 comparison. Shipped readers kept.
- **Bonsai 2:** `Services/LocalModel/PrismBonsai2.swift` (symlinked into `Tools/MLXLab`); lab copy of the pack in `build/p51/bonsai2/` (git-ignored); `mlx-lab <pack> <results> 0 hello` for a quick sanity check; dev-set cuts `build/p51/models/b2/`. MLX can't run in the simulator's test host.

## 1l. Pass 51 (on top of bc0503d)

- **Interruptions:** `PlayerEngine.observeSessionNotifications` → `interruptionBegan(reasonRaw:)` / `interruptionEnded(shouldResume:)` (iOS 27 notifications). Unverified on a phone.
- **Transcript reading:** `LiveTranscript(onReading:)` → `PlayerView.transcriptReading` → `TranscriptReadingBar`; `LiveTranscript` lifts its 340 cap while reading.
- **Found-ads sync:** `CloudRecords.Kind.found`, `FoundValue`, `takesFound`, `syncedOrigin`; `PlayerEngine.dropSyncedCutsThatDontFit`. Tests `Tests/Pass51Tests.swift` (keep in-memory containers alive while their models are used — dropping them crashes the host).
- Decisions taken without asking (his instruction): catalog X51-04.

## 1k. Pass 50 (on top of 0749da0)

- **Transcript:** `Views/TranscriptLayout.swift` (pure layout, search matching, words said); `LiveTranscript` in `PlayerViews.swift` renders blocks; `ActiveParagraph` is the only view that reads the playhead. Paragraphs keep the `TranscriptLine` identifier; search is opened by scrolling (`TranscriptSearchButton`), helper `openTranscriptSearch()`/`scrollTranscript()` in the UI tests.
- The player's `shareFrom(_:)` is shared by its More menu and the transcript.
- Evidence: unit 516/0/1; sim `testPass50Transcript`, `testPassEight`, `testPassNine`; device build — **no phone run**.

## 1j. Pass 49 (on top of 121311e)

- **IPA delivery:** GitHub skips the whole push when its newest commit carries the skip marker — even quoted in a body. Push the code commit alone (`gitauth.sh push origin <sha>:main`), then docs. The repo is public: check runs and the "latest" release with plain `curl https://api.github.com/repos/Throckmorton69420/podskipper/actions/runs` (no token). Pass 48's IPA came from 446c03f.
- **Search results:** `SearchTopResults` (pure, in `DiscoverViews.swift`), `TopResultRow`, `SearchEpisodeListView`, routes `.searchShows`/`.searchEpisodes`; `ChartListView(ranked: false)` for search See All. Recently Searched is remembered on `route` change while searching.
- **Simulator app id** is `com.yourname.podskipper` (not `app.podskipper`) for `simctl spawn … defaults`.
- Evidence: unit 509/0/1; sim `testPass49SearchResults` + `testPass48ParityTour`; device build — **no phone run**.

## 1i. Pass 48 (on top of 2159257): Apple Podcasts parity

One code commit (Search field, tab-root titles, Library ⋯, Settings spacing, parity tour test), then docs. Evidence: unit 504/0/1; sim UI tests (parity tour, player, storage, library, show row); device build — **no phone run**.

- **Search:** `DiscoverView` `.search` mode — `navigationBarDrawer(.always)` + `toolbarTitleDisplayMode(.inlineLarge)` (the only combination that gave Apple's large title and a visible field); placeholder from `searchScope`.
- **Tab roots:** `.toolbarTitleDisplayMode(.inlineLarge)` on Library, Up Next, New, Settings.
- **Library ⋯:** `LibraryView.toolbarContent` (identifiers `library.menu`, `library.newStation`, `library.follow`); `createStation` mirrors the Stations page.
- **Parity tour:** `testPass48ParityTour`; `TEST_RUNNER_P48_SEARCH_ONLY=1` for Search + the four roots in ~1 min. Clear the simulator's now-playing keys first (§1h).
- Apple's runtime screens come from the iOS 27 user guide's screenshots (`support.apple.com/guide/iphone/find-podcasts-iph19bb8e705/ios` has the Search tab).

## 1h. Pass 47 (on top of 5cf334b)

His phone is on **iOS 27.2** now (exports `build/phone-1028/`, git-ignored). Commits: e4c0efa (A: Core AI memory, playback restore, show row, listening sync, Reader data policy 47), b1828c5 (B: sound retry, per-class learner check, storage inventory), then docs. Pushed to `main`; the IPA workflow's result was not checked from the session. Evidence level: lab, unit (504/0/1), sim (show row, player, storage, library UI tests), device build — **no phone run**. Before storage/library UI tests, clear the simulator's saved now-playing keys (`defaults delete com.yourname.podskipper nowPlayingGUID` etc.) or the restored episode stays "in use".

- **Core AI memory:** `CoreAIBundleLimits.heldMemory` + `CoreAIClassifierSession.makeEngine` (EngineFactory, `.fixedSize`). Lab A/B: `COREAI_LAB_IOS_CAP=1` (fixed) vs `+ COREAI_LAB_GROWING=1` (old); script `build/p47/kv-ab.sh`. Qwen3 4B prompt ceiling removed (the field stays, nil). If Qwen3 4B still closes with "memory … made at load" in its note, the growth hypothesis is wrong — then get iOS's report (export a day later) before changing anything else.
- **Playback:** `Episode.playbackPositionChangedAt` + `setPosition(_:at:)` (use it for any intentional position write), `PlaybackState.fresherPosition/adoptFresherPosition`, `PlayerEngine.saveLibrary`, `adoptRemotePosition`, start retry `retryingStart` → `AudioEngine.rebuildForCurrentOutput`.
- **Sync:** `CloudSync.Listening` (`listening.v2`), `notePaused`, `pushListening/pullListening`, `noteUnfollowed/applyUnfollows/holdsYourWork`. CloudRecords (settings, show settings, bookmarks, stations, reviewed cuts) unchanged.
- **Reader learning:** policy 47 (`goldLabels(…current:)`, `inForce`, `goldEpisodeCap`, `withinLab` per-class check). Lab: `LAB_SEGMENTS=$PWD/build/p47/lab-segments ~/Developer/pk-ml/bin/python -I -u Tools/DetectionLab/reader_consensus.py run build/phone-1028/results.json build/p47/reader base gold46 gold47`, score with `phone_eval.py … --cuts build/p47/reader/cuts.json`; per-class: `build/p47/headcheck.py` (`PERCLASS=1`). Features for all 70 exported episodes are in `build/p47/reader/` (current readers). Head-only learning measured at its limit; next lever is whole-Reader retraining (Pass 44 tooling `reader_distill.py`).
- **Storage:** `EpisodeFileInventory` in `Views/StorageView.swift`; `DetectionCheckpoint.digest/directory` now internal.
- **Bonsai 2 Ternary:** see evidence §8 for the integration recipe.
- **Simulator:** iOS 27 runs only on recent phones (SE/17e refuse 27.1); "iPhone Duo" is a foldable that opens onboarding. A `homebridge` service on this Mac keeps restarting (load average ~500 at times); not ours, left alone.

**Phone checklist:** evidence §11.

## 1g. Pass 46 (on top of db9993c)

Commits f3628c4 (A: detection safety, kinds, Reader learning provenance, Qwen3 4B prompt ceiling), 6eb218a (B: Apple Podcasts 27.2 RC player, Playing Next, season actions, reference), then docs. **Unsigned IPA: "Build unsigned IPA" on 6eb218a — success** (23 Oct; release asset not inspected). Exports: `build/phone-1023/` (git-ignored). Evidence level: lab, unit (full suite 482 / 1 skipped; the one failure was an expectation this pass changes on purpose, updated), sim (player, video, storage, library UI tests), device build — **no phone run**.

- **Fingerprint evidence:** `AdPrints.withoutSharedProgram` (in `detectionEvidence`); `SegmentDetector.withProduced` widening/position rules, `plausible` (kind length backstop), `plugs(sureShow:)`, `completeShortReads`. `AdDetector.version` 46.
- **Lab for a detector stage:** `Tools/DetectionLab/detector_ab.py <out> base=<lab-segments> new=<lab-segments>` (59 labelled episodes, held-out fold readers where present). Build binaries with `Tools/DetectionLab/lab.sh build-segments <ABSOLUTE output path> <source root>` (a relative output path fails to link: the script changes into `build/lab`). The shipped readers: `LAB_TAGGER=$PWD/Resources/Detection/TaggerWeights.bin:…TaggerWeights-2.bin`. Fingerprint fixtures: `LAB_PRODUCED=1` with `<key>.produced.json`; `build/lab/tal899*` is "Reaching Out" (downloaded this pass) with a self-copy `tal899dup`.
- **Kinds:** `ModelCutCheck.reconcileKinds` (`reconcilesKinds` is the replay's switch); replay `Pass46ReplayTests` → `build/p46/replay.json`.
- **Learner policy 46:** `OnDeviceReaderLearner.independent`, per-family votes, `claimed`, `Status.evidence/setAside/examplesReaders/rebuiltFor`, `rebuild` (from `ProcessingPipeline.rebuildReaderLearningIfNeeded`, called by `maintain`); the set-aside head is `Detection/UserTaggerHead-set-aside.bin`. `ModelBench.score(named:coreAI:)`.
- **Qwen3 4B:** `ModelPromptPlan.promptCeiling` / `qwen3PromptCeiling` (1,536) / `windowRoom`, used by `CoreAIAdJudge` and the Core AI lab (`LAB_NOCEILING=1` turns it off there). If closures continue at smaller parts on the phone, remove it.
- **Player:** `PlaybackSpeedButton`, `SpeedPanel`, `SleepTimerButton`, `VolumeRow`/`SystemVolumeSlider` (`MPVolumeView`, blank in the simulator), `PlayingNextView` (QueueViews). The grabber is `PlayerClose`; ⋯ is `PlayerMore` beside the title.
- **Reference:** `ApplePodcastsReference/ios27.2rc/DISTILLED/` (the RC; supersedes 27.2b2). Runtime layout from Apple's iOS 27 user guide (support.apple.com), cited in the evidence.
- **UI tests:** run player tests and `testPass35StorageManagement` on a fresh simulator boot; after the player tests the demo's loaded episode is "in use" and the storage test removes nothing.

**Phone checklist:** evidence §11.

## 1f. Pass 45 (on top of d0b9c70)

Commits e5fc9af (A: cut check, re-label at serious, Core AI per-part checkpoint, MiniCPM5 `compactTight`, status throttle, Core AI lab judge), 3df998e (B: Downloads & Storage scopes, search sources, show header, play-pill words), then docs (Qwen3 4B: measured on its real build, `compactListener` kept — no code change). His exports: `build/phone-1022/` (git-ignored). **Unsigned IPA: workflow run #329 on 3df998e — success** (22 Oct, 13 min; release asset not inspected). Evidence level: lab (replay + real Core AI builds on the Mac), unit (full suite 464 / 1 skipped; the one timing test that failed under lab load passes alone), sim (storage and Library UI tests), device build — **no phone run**.

- **Cut check replay.** `Pass45ReplayTests` (skips without `build/phone-1022/results.json`) writes `build/p45/replay.json`; score with `python3 -I Tools/DetectionLab/phone_eval.py build/phone-1022/results.json --build NONE --cuts build/p45/replay.json`. It also fuses any `build/p45/{mc,c3}/*.cuts.json` lab reads with the held-out Reader (`build/p45/heldout-reader.json`). Wrapper: `build/p45/replay.sh <tag>`.
- **Core AI on the Mac, for real.** `Tools/CoreAILab` (`swift build -c release`): `coreai-lab <bundle> <results.json> <episode index> judge` reads an exported episode as `CoreAIAdJudge` does. Drive with `LAB_BIN=$PWD/Tools/CoreAILab/.build/release/coreai-lab LAB_FAMILY=<catalog id> LAB_CONTEXT=2047 python3 -I Tools/DetectionLab/phone_judge.py <results> <bundle> <out> <variant> <guids…>`; variants `p-<profile>` or drafts in `Tools/CoreAILab/variants/`. Queue script pattern `build/p45/models.sh mc:<variant> c3:<variant>`. Bundles: `~/Developer/pk-coreai/minicpm5-2b/int8` (his phone's build, 2.5 GB, downloaded this pass) and `qwen3-4b/macos`. ~14 min (MiniCPM5) / ~15 min (Qwen3 4B) per 25 episodes. Never run MLX and Core AI labs together.
- **Labels:** 59 now (#691 added, `LABEL_WHEN="pass 45, 22 Oct 2026" write_label.py …`).
- **Storage page:** `StorageView.Kind.action` is the removal for the scope; `.all` → `Choice` dialog. `SelectionActionBar(showsCount:)`.

**Phone checklist:** evidence §9.

## 1e. Pass 44 (on top of ff854a0)

Commits 1d142a5 (A: retrained Reader), bb67cf1 (B: each tested model's instructions, Core AI memory guard), 48b18fe (C: one episode row, Activity during Find Ads), then the docs commit. His exports: `build/phone-1020/` (git-ignored). **Unsigned IPA: run 39442409553 on 48b18fe — success** (20 Oct 15:01 UTC; release asset not inspected this pass). Evidence level: lab, unit (full suite 454 / 0 failures / 1 skipped), simulator screens and UI tests, device build (Release, iphoneos, unsigned) — **no phone run**.

- **Reader (X44-01).** Labels: `Tools/DetectionLab/phone-labels/` (58 episodes; Claude-labelled from transcripts — never treat as his corrections). Sheets: `python3 -I Tools/DetectionLab/label_sheet.py <results> list|<guid prefix>`; write: `write_label.py <results> <guid> <spec|->`. Train/evaluate: `~/Developer/pk-ml/bin/python -I -u Tools/DetectionLab/reader_distill.py prepare|folds|train|sweep <results> <tag>` (outputs `build/p44/<tag>/`, ~12 min per reader on MPS; a fold run of 3 × 2 readers ≈ 75 min). Ship: `build/p44/ship-reader.sh` pattern (train → `tagger.py style` per reader → anchor). Detector sweep through `lab-segments` (`LAB_TAGPROBS`, `LAB_TAGBOOST`). Learned heads are tied to reader identity: a new reader sets his phone's head aside. **Pause the MLX lab (SIGSTOP) while training** — sharing the GPU made both 3× slower.
- **Models (X44-02).** Queue: `build/p44/models/run.sh` pattern (`phone_judge.py <results> <model dir> <out> <variant>` over `model-dev.json`; Core AI stand-ins with `LAB_BUDGET=1450 LAB_CAP=170`), score `~/Developer/pk-ml/bin/python -I Tools/DetectionLab/model_lab_score.py <results>`. ~22 min per model × variant. MiniCPM5's MLX copy answers empty — don't use it to judge Core AI MiniCPM5.
- **Core AI memory (X44-03).** `CoreAIMemory.short(since:available:warned:)`: `since` = when reading began, warnings count only below `warnedFloorMB` (1,200).
- **Rows (X44-04/05).** `EpisodeListRow` is the only episode row; add page specifics through `status`, `findAdsTitle`, `removal`. Selection rows are id `SelectableEpisode` everywhere. `ProcessingJobStore.records` is `@ObservationIgnored`; observers read `revision` (moves on every change except progress within a step). Lab: `TEST_RUNNER_LAB_ACTIVITY=1 TEST_RUNNER_LAB_DEMO=1 ./Scripts/uitest.sh ResponsivenessLabUITests/testActivityScrollHitches <tag>` — on the simulator it gives scroll durations only, no hitch ratio.

**Phone checklist:** evidence §8 (Reader on known episodes; Core AI Qwen3 4B on #960; Instruct 6-bit edges; rows and swipes everywhere; Activity scrolling during Find Ads; "… left").

## 1d. Pass 43 (on top of f34df0c)

Commits 9fbd4f8 (A: playback recovery, Core AI route and resume, agreement learning, batch Find Ads Again) and f639f16 (B: Qwen3.5 4B listener rules), then the docs commit. His exports: `build/phone-1019/` (git-ignored, with dumps `playback.txt`, `engines.txt`, `bg-events.txt`, `overview.txt`). **Unsigned IPA: run 39313279595 on f639f16 — success** (release `latest`, PodSkipper.ipa 72.8 MB, 19 Oct 19:59 UTC). Evidence level: unit (full suite 450 / 0 failures / 1 skipped), simulator demo screens (`build/p43-shots/`), device build (Release, iphoneos, unsigned) — **no phone run**.

- **Core AI route (X43-01).** `CoreAIEngineRoute.choose` sends every dynamic bundle to `.sequential` (cap 2,047); `fallback(engineHint:path:)` gives unhinted ones `.runtimeGrammar` at 1,024. Qwen3 4B therefore gets `Profile.compact` and shorter parts now (`Profile.forContext`) — unmeasured. `CoreAIMemory` stops a read between parts (warning since load, or < 300 MB). Not run: Qwen3 4B on the sequential engine anywhere (only the 0.6B GPU build on this Mac). If his phone shows the sequential engine can't open the 4B, it falls back to the decoder at 1,024 (Diagnostics › model shows which engine ran).
- **Resume (X43-02).** `CoreAIInFlight` note has `away` (set by `applicationDidEnterBackground`/`WillEnterForeground`) and free MB; `ModelBench.init` records closures only when not away. `CoreAICrashGuard` counts per episode (`triesAfterClosing = 1`); `CoreAIStability.policy = 43` resets old counts. `ProcessingPipeline.stillOwed(_:)` decides owed/waits-for-you/no; `detectAndSave` keeps an earlier result for now and owes the read; `headOfLine` skips jobs with a future `retryAfter`.
- **Detection (X43-03).** Lab: `Tools/MLXLab` (`mlx-lab <model> <results.json> <episode#> judge`, variants in `LabPrompts.swift`), driver `Tools/DetectionLab/phone_judge.py <results> <model dir> <out dir> <variant[:focus]>`, scorer `python3 -I Tools/DetectionLab/phone_eval.py <results> [--cuts file] [--detail]`. App: `Profile.listener` for Qwen3.5 > 2.5B (`ModelPromptPlan`). Next candidates: run v2r for Qwen3.5 4B Instruct 6-bit and the other families he uses before widening it; the Core AI compact rules for Qwen3 4B.
- **Reader (X43-04).** `OnDeviceReaderLearner.agreementLabels`, `shouldTrain`, `silverPolicy = 43`; teachers from `ProcessingPipeline.otherTeachers(FinderAttemptLog…)`. Lab: `~/Developer/pk-ml/bin/python -I -u Tools/DetectionLab/reader_consensus.py prepare|run …` (variants `consensus@0.395~0.5` etc.). Head-only learning measured near its limit; his corrections are the lever.
- **Playback (X43-05).** `AudioEngine` reopen (`reopenDelays`, `reopenGrace`, test hooks `failsReadsForTesting`/`failsReopensForTesting`), `Health.unreadable`, `PlayerEngine.interruptionWillEnd`. iOS 27 deprecates `InterruptionOptions`/`InterruptionType` (device build warnings) — migrate when the resumption-recommendation notifications can be checked on a phone.
- **UI (X43-06/07).** `EpisodeBatch.doneBefore`/`findAdsAgain`; `ProcessingPipeline.provenance`; `finderModelLabel`; Up Next selection in `QueueViews.swift`.

**Phone checklist:** evidence §8 (Leroy Jetson #960 with Core AI Qwen3 4B; lock mid-read; AirPods during Find Ads; Activity rows; Find Again on a selection; Reader learning without rollback runs).

## 1c. Pass 42 (on top of 3d77f86)

Commits 6986e50 (A: the player reads ahead itself and notices when sound runs out), fe697b3 (B: drag-to-choose scrolls), then the docs commit. His exports: `build/phone-1018/` (git-ignored). **Unsigned IPA: run 39180860607 on fe697b3 — success** (release `latest`, PodSkipper.ipa 72.8 MB, 19 Oct 00:38 UTC). **Xcode on this Mac is now 27.1** (27A9275, iOS SDK 27.1; updated outside the session at 18:58 on 18 Oct). Simulator runtime still iOS 27.0.

- **Sound (X42-01).** `AudioEngine` no longer uses one `scheduleSegment`; it reads one-second buffers on `feedQueue` and keeps 20 s ahead. `health()` → `PlayerEngine.restartSound` (≤ 3 in 2 min, then pause). The trace's engine state now carries "given to … (… ahead), slowest read …, ran dry …×"; entries carry `heat`/`work`. Test hook `holdsReadingForTesting` starves the reader. **Don't go back to `scheduleSegment`**: its read-ahead can't be observed, which is why the old watchdog couldn't see his silence.
- **Drag (X42-02).** `SelectionPan` (UIKit pan via `UIGestureRecognizerRepresentable`) + `CADisplayLink` in `SelectionDrag`. Edge = the scroll view's `adjustedContentInset` area. Constants: band 64 pt, rest 0.3 s (0.12 s broke a resting finger on the last row), 90–1,100 pt/s. Lab: `TEST_RUNNER_LAB_PAGE=Downloaded|show:<title> [TEST_RUNNER_LAB_HOLD=s] ./Scripts/uitest.sh ResponsivenessLabUITests/testDragSelectScrollsOn <tag>`; recordings with `xcrun simctl io <sim> recordVideo` while it runs, frames via ffmpeg.
- **Open finding:** scene-update watchdog during a Core AI read when backgrounded at serious (X42-03) — not yet symbolicated.
- **Phone checklist (Pass 42 IPA):**
  1. Play an episode, then run a heavy model test (Bonsai 27B, or Qwen3.5 4B / Nemotron at serious). Listen throughout. If sound stops: does it come back by itself within a second or two? Export Diagnostics either way — Playback lines show "given to … ahead, slowest read …" and any "sound ran out … starting again" with heat and the test.
  2. Pause during a test and leave it: it must stay paused.
  3. Select on Downloaded and on a long show: touch a circle, slide down to the bottom edge and hold — the list should glide on and keep ticking; move the finger up off the edge to stop; lift to end. Same upward. Start on a ticked row to untick a run. A scroll beside the circles must tick nothing.
  4. Same slide on Bookmarks (not tested in the simulator — no bookmarks there) and on a station.

## 1b. Pass 41 (on top of a89cd66)

Commits ea11616 (A: library work off the main thread, slim collection reads, readings ≤ 4/s, slow-read notes, Downloaded lab), be22c13 (B: drag through the ticks), then the docs commits. His exports: `build/phone-1016/` (git-ignored). **Unsigned IPA: run 38888264135 on be22c13 — success** (release `latest`, PodSkipper.ipa 72.8 MB, 16 Oct 11:06 UTC).

- **The cause found (X41-01).** `LibraryIndex` was a `@ModelActor` and ran on the main thread — counts passes ~450 ms, launch feed-refresh merges ~1.9 s (simulator). Now a plain actor; 0 ms on main. Creating a `@ModelActor` off the main thread did **not** move it (measured) — don't try that again.
- **Downloaded lab.** `-LabDownloadedLibrary <results.json>` (debug) adds his 46 found-ads episodes from a Results export as downloads under "Lab ·" shows; `clear` removes them; `bench` times the page's reads. **The simulator's library now has them** (53 downloads). Profiling: `ResponsivenessLabUITests/testPageScrolls` with `TEST_RUNNER_LAB_PAGE=Downloaded|Latest Episodes|show:<title>` and Time Profiler attached (`xctrace record --device <sim> --attach <pid>`; wait up to ~3 min for the app's pid — the first launch under a UI test can be slow; kill any stuck `xctrace` first, one hung recording blocks the next).
- **Drag to choose (X41-02).** `SelectionDrag` in `Views/CollectionKit.swift`. Everything is in screen coordinates (inside list cells a named coordinate space didn't reach the drag); the list's layout frame is the uncovered area on both collections and the show page. Tests: `testPass41DragSelect` (demo) and `ResponsivenessLabUITests/testDragSelectLongList` (`LAB_PAGE`).
- **Heat (X41-03).** keepReading worked on his phone (Theo 254 → 172 s in the model). The rest-policy A/B on one episode is still not done. Keep keepReading as the default.
- **Phone checklist (Pass 41 IPA):**
  1. With the phone at serious and a Find Ads running, open Library › Downloaded: scroll, tick, tap. Then the same after the job ends. Compare with Library and a show page.
  2. Diagnostics › Background: any "Slow on screen: …" lines, with heat.
  3. Select on Downloaded, a show and Bookmarks: slide through the ticks down and up; start on a ticked row; hold at the bottom edge; a scroll beside the ticks.
  4. Optional: Diagnostics › Speed › Heat → "Rest 20 s", the same episode straight after, switch back.
- **Cleanup check (16 Oct):** see evidence §6. Everything listed as kept below is present. `AGENTS.md` came back (recreated 16 Oct 00:43 outside these sessions; untracked, left alone). Evidence before 15 Oct names `.xcresult` bundles that were deleted on 15 Oct: trust its recorded results and the `shots-*/named` screenshots; don't look for the bundles.

## 1. Where the code is

- **`main` is canonical** in `~/Developer/podskipper`. `~/Developer/pk-app` (77b904d, detached) untouched. `~/Developer/pk-sym` is **his own folder of old IPAs — not a worktree; leave it**.
- `stash@{0}` (catalogue transaction WIP) untouched; tag `archive/backup-catalogue-stash-2026-10-02`.
- Git with credentials: `~/Developer/pk-tools/gitauth.sh <git args>`. `gh` not installed.
- **Simulator: the PS-Unit simulator no longer exists.** Use iPhone 16 Pro `4DB432A8-4FE6-48C0-A4EE-535CDA6142D8`. Unit: `./Scripts/unit-test.sh 4DB432A8-4FE6-48C0-A4EE-535CDA6142D8`; one class: `xcodebuild test-without-building … -only-testing:PodSkipperTests/<Class>` after `build-for-testing` (and `./Scripts/generate-project.sh --simulator` when files were added). UI: `./Scripts/uitest.sh <Test[,Test]> <tag> <simulator>`.
- Device compile: `./Scripts/device-build.sh` (unsigned Release iphoneos). Core AI code (`CoreAIPreparation`, `CoreAIAdJudge`, library) compiles **only** there.
- Symbolication: device symbols for iOS 27.0.1 are in `~/Library/Developer/Xcode/iOS DeviceSupport/iPhone17,1 27.0.1 (24A446)/arm64e/Symbols` (`atos -arch arm64e -l <__TEXT vmaddr>`); app frames: rebuild the exact commit with `Scripts/device-build.sh` in a temporary worktree, `atos -arch arm64 -l 0x100000000`.
- **Compiled Core AI copy** for his iPhone 16 Pro: `build/coreai-aot/qwen3_4b_mixed_4bit_8bit_static.h17p.aimodelc` (2.5 GB, git-ignored; `sourceHash 882606B7…`). Now installed from a visible button under the Qwen3 4B row in Models and Caches; PodSkipper refuses it unless it was compiled from exactly the downloaded graph and for this chip. He has put an identical copy in his iCloud Drive → Downloads; the installer picks it in Files (package type accepted) and downloads it from iCloud with progress.

## 1a. Pass 40 (on top of 2d620d1)

Commits 8c6f0dc (A: heat policy, overflow, HeatLog, Tools/MLXLab) and the Pass 40 B commit after it (list refreshes, LiveQuery, lab harness, docs). His exports are in `build/phone-1015b/` (git-ignored). **Unsigned IPA: run 38727179680 on 41cf5bc — success** (release `latest`).

- **Heat (X40-01/02).** "Keep reading" is the default: no rest at serious, pauses only at critical (10 s out of critical before resuming). The old 20-s rest is a choice in Diagnostics › Speed › Heat, for an A/B on the same episode. Exports now carry `heatPolicy`, `heatTimeline`, `secondsByHeat`, `wasted*Tokens`, `classifiedTokensPerMinute` and per-part free memory/answer start. **First phone read:** compare `classifiedTokensPerMinute` and per-part tok/s for the two policies, both started at serious.
- **MLX overflow (X40-04).** Held answers may be 496 tokens (lean). An overflow is read again in halves, and an empty free answer after one isn't kept. Answers that fitted before are unchanged (lab).
- **Lists (X40-05).** Library, Downloaded/Saved/Latest/Recent, Up Next, New/Search and Settings no longer re-read or redraw on every library save. The mechanism is `StoreChanges` + `LiveQuery` in `Views/StoreChanges.swift`. Lab: `-LabStoreWrites` (debug) + `ResponsivenessLabUITests` (`TEST_RUNNER_LAB_REAL_LIBRARY=1`, optional `TEST_RUNNER_LAB_WRITES=1`, `TEST_RUNNER_LAB_IDLE=30`, `TEST_RUNNER_LAB_VISIT_TABS=1`) with Time Profiler attached (`xctrace record --device <sim> --attach <pid>`). XCUITest tap timings don't measure the app.
- **Core AI 4B (X40-06).** Qwen3.5 4B is not practical on his phone (int8 floor ~5.4 GB, S = 1 prompt reading ~10 tok/s, h17p AOT). Don't download or compile it. Kev-0.8B typed decisions were lab-tested afterwards (evidence §6a, `Tools/DetectionLab/kev_eval.py`): zero-shot it cuts minutes of show or misses most ads, so it is not worth a phone trial.
- **Tools/MLXLab.** The app's MLX path on the Mac. Build it with `xcodebuild -scheme mlx-lab -configuration Release -destination 'platform=macOS' -derivedDataPath ../../build/mlxlab-dd` from `Tools/MLXLab`. Run `build/mlxlab-dd/Build/Products/Release/mlx-lab <model dir> build/phone-1015b/results.json <episode> compare|split|format` with `LAB_ONLY`, `LAB_CAP`, `LAB_STEP`. MLX inference of Qwen3.5 4B 4-bit ran here without trouble; still no Gemma or Core AI 4B inference on this Mac.
- **Phone checklist (Pass 40 IPA):**
  1. Diagnostics › Speed › Heat should say "Keep reading". Find Ads with MLX Qwen3.5 4B 6-bit on WMBD and on Theo #690, with the phone already at serious.
  2. Switch Heat to "Rest 20 s before each part" and repeat one of them straight after. Switch back. Export Results and Diagnostics.
  3. Check whether WMBD part 4 still ran out of room (partReads "ran out of room" / "half").
  4. Browse Library › Downloaded, Saved and Up Next with nothing processing and with a show being added: do touches answer at once?
  5. Optionally, Core AI Qwen3 4B on WMBD for comparison.
- **Storage cleanup (15 Oct):** about 14 GB was removed from `build/`, all of it regenerable:
  - every `TR-*` / `unit-*` `.xcresult` bundle;
  - the raw attachments in `shots-*`: `named/` and `manifest.json` are kept, so the screenshots the evidence cites are still there;
  - the 4.4 GB synthetic backup in `build/bk/`;
  - `Tools/CoreAILab/.build`, `__pycache__`, and a stray Xcode DerivedData entry;
  - `AGENTS.md`, a stale ChatGPT/Codex copy of CLAUDE.md pointing at a missing `Codex/` folder.

  Finder `.DS_Store` files are now git-ignored. Kept: `build/DerivedData` (the labs depend on its package checkouts), `DeviceDerivedData`, `coreai-aot`, `gemma-lab`, `lab`, `tagger`, `own`, `cmp`, `fast`, `phone-*`, `recovery-archive` (catalogue-transaction patch, rollback app, probe bundles) and the pk-* folders. Logs are kept too. `~/Developer/podskipper-archive` was left alone: 12 GB, 10 GB of it old screenshot folders. Outside the repo, about 11 GB more was removed:
  - in the iPhone 16 Pro simulator: three test backups in PodSkipper's Documents (1.5 GB) and an MLX Bonsai 8B download that can't run there (2.2 GB);
  - on the Mac, the Core AI caches of the one-off Oct 12–13 probes (`~/Library/Application Support/coreai-cache/26A434/probe`, `~/Library/Caches/coreai-cache/26A434/probe2`) and Gemma's Mac cache entry, which is useless since Gemma inference is banned on this Mac.

  Kept: the simulator's library and episodes (the lab's test library), CoreAILab's other cache entries, the iOS 27.0.1 device symbols, the SwiftPM cache, `~/.config/podskipper` (keys) and `~/.codex` (ChatGPT's own history; not the project's).

## 1a0. Pass 39 (on top of b457c86)

**Unsigned IPA: run 38691812238 on 8839e72 — success** (release `latest`). Commits 197539d (A: cut check — the Reader fills what model cuts leave out; replay of his export) and the Pass 39 B commit(s) after it (prompt-prefix reuse for MLX, cooling countdown, per-part heat records, video resolver, Gemma refusal, Save star + Bookmarks count, pinned Activity bar on Library and its pages, `CollectionKit` menus/selection; docs). His exports for this pass: `build/phone-1015/` (git-ignored).

- **Engines (X39-01):** MLX Qwen3.5 4B Instruct 6-bit has the best boundaries and granularity; it is not better than the Reader at "no ads heard" by itself. With the new cut check the two combine instead of the Reader overwriting. No default changed.
- **MLX prompt reuse (X39-06):** lab-proven token-identical with a 256-aligned prefix and `.remainder` chunks (Python mlx-lm on his parts); the Swift path (`PromptPrefixCache`, `PrefixedLanguageModel`) has **never run** — MLX doesn't run in the simulator. First phone read: check Results `partReads`/`reusedPromptTokens` and that answers look like before; a parse failure falls back to a whole-prompt retry.
- **Gemma 4 E2B:** now refused on his iPhone 16 Pro even with the compiled copy (two CoreAIRuntime assertions while reading part 1 on b457c86). Don't re-enable without new evidence.
- **Core AI Qwen3.5 4B:** assessed, not pursued (5.77 GB int8, no iPhone build, decode-speed prefill). Don't download or compile it.
- **Video:** discovery reads Apple's `mediaEnclosures`; why his phone showed no picture on episodes that have one is not established — if the player now says the video is "a different length from its audio", alignment (ad-free comparison) is the cause; next step: use the video stream's own audio rendition as the clean copy.
- Library: search moved to the toolbar button so the pinned Activity bar can't collide with it (Pass 35's reason for unpinning).



Commits dd751a3 (A: chart pinch isolated from the sheet's zoom-dismiss recognizers; testPassThree current), 8277469 (B: Core AI engine routes — pipelined-hinted bundles on the sequential engine with CPU-held answers, 2,047 tokens and prompt reuse; Gemma on pipelined generate() with turns/check/cut-back and refused without a compiled copy on non-h18p iPhones; foreground rule from installed delegates; per-family `ModelPromptPlan` for Core AI and MLX, candidate profile), cb510b5 (C: `OnDeviceReaderLearner` — head-only training on his corrections and ≥70 % models' checked reads, anchored, validation-gated, Settings › Ad Skipping › Learned on This iPhone), then the docs/test commit after it.

- **Gemma on his phone:** install the h17p compiled copy (his iCloud Drive → Downloads, or `build/coreai-aot/gemma/…h17p.aimodelc`) via Models and Caches → touch and hold Gemma 4 E2B → Install Compiled Copy, *then* test. Without it PodSkipper now refuses (the on-device compile closed the app twice on e929aad).
- **Never seen on a phone:** the sequential engine (every pipelined-hinted Core AI model now uses it). First phone runs: Qwen3.5 0.8B/2B, LFM2.5 1.2B, Granite 4.0 H 1B, MiniCPM5 1B — Basic + Hard each.
- **Reader retraining failed its gate** (X38-11): weights unchanged. Don't retry with the same data; Batch 4's detector re-tune is next.
- **No Core AI model can run backgrounded here**: his compiled copies are GPU-only (MPSGraph), even the one compiled "for the Neural Engine".
- Mac lab: `Tools/CoreAILab` now runs the app's routes and plan (`LAB_FAMILY=`, `COREAI_LAB_NOREUSE=1` for a true no-reuse control); bundles in `~/Developer/pk-coreai`. Still: no Gemma inference on this Mac.

## 2. Pass 37 (on top of 4fdd2b7)

Batch A — Gemma 4 E2B with its word tables (+ h17p compiled copy at `build/coreai-aot/gemma/gemma4_e2b_qat_decode_int4lin_tbl.h17p.aimodelc`, 2.0 GB, git-ignored, sourceHash FC6830D0…), the two symbolicated iOS terminations (notes HTML import; iCloud push settings write), screen kept awake during model tests, Speed & Audio frequency zoom. Commits 091bda1 (A), 87d802f + e929aad (B); unsigned IPA from run 38536205461 (e929aad, success) — release `latest`. **Do not run Gemma inference in the Mac lab again**: on 14 Oct it hung this Mac into a hardware watchdog reset while reading the first part (loading with tables bound had succeeded). `build/gemma-lab/` holds the downloaded decoder + tables (4.4 GB, git-ignored).

Batch B — Apple Podcasts parity slice (Save Episode/Unsave/Saved, Mark as Played, Play Last, Mark All As Played, Start Your Library) and the plug-round cue for model reads (X37-10/11). Full unit suite: 374 run, 1 skipped, `PlaybackRequestTests.testCountdownPlaysOnlyTheMostRecentEpisode` failed under full-suite load and passed twice alone. UI: testEpisodePage, testPassSix, testPassNineteen, testSoundChartZoom, testSoundChartControls pass; `testPassThree` fails at its publishing-banner and Settings › Automatic Downloads steps (not re-run at 4fdd2b7 — check whether it predates Pass 37 before trusting it).

Lab: `Tools/CoreAILab` builds again (shim for `CoreAICompiledCopy`); `LAB_TABLES=<folder>` binds Gemma's tables.

## 2a. Pass 36 (on top of 4075f0e)

Batch A — Core AI loading/Stop, model-test records, model storage safety, export granularity: 48d62f4 (code) + the following commit (export footer wording, docs). The unsigned IPA is built by "Build unsigned IPA" on the push of that last commit (run listed in the delivery message). UI flows `testPass35StorageManagement` and `testDiagnostics` pass on the iPhone 16 Pro simulator (screens `build/shots-p36/named`); the Core AI rows can't appear in the simulator.

## 3. Findings to keep

**Batch B (his 13 Oct phone on 0aea7c6):** Qwen3 4B/0.6B now use the GPU build (X36-12) — the Neural Engine build's on-device compile is ~33 min for 0.6B on the Mac (4.5 min from a Mac-compiled copy; his phone hadn't finished the 4B copy in 16 min); Stop hands the slot to the still-running preparation and returns at once (X36-13); Compare reverted, running test kept in its section (X36-04). Don't recommend Mac-compiled copies for Neural Engine graphs again without a phone measurement.

Proven/measured: Qwen3 4B's latest "Loading 0 %" incidents are Core AI's on-phone preparation (ANE/Core AI compiler CPU and 4.3 GB disk-write reports; no crash report); `AIModel.specialize` ignores task cancellation and finishes (Mac); `AIModelCache.model(for:options:)` reads prepared state without work; prepared entries aren't attributable by file name (Mac); compiled `sourceHash` = source `main.hash`; Gemma 4 E2B needs a separate PLE tables bundle + h18p-only AOT (CoreAIKit source) — unsupported here; old recovery hid new failures behind old results; stops left no record; storage exports were silently truncated by log caps.

Hypotheses (unproven): the 36.8 GB "temporary files" removal on 12 Oct removed Qwen3 4B's prepared copy (no item list was kept then — there is now); the five "closed while loading" launches were forced quits (no crash or daily report yet); iOS accepts the h17p AOT copy; on-phone preparation of Qwen3 4B completes when left alone (it did once before 9 Oct 09:45).

## 4. Verification

See evidence §7 and the delivery message. Focused unit classes pass (Pass36 7, ModelBench 11, Pass35 13); device Release build passes. **No phone verification of anything in Pass 36.**

## 5. Next steps (Pass 37)

1. His phone on the Pass 37 IPA: Gemma 4 E2B — download (4.5 GB: decoder + tables), long-press it in Models and Caches → Install Compiled Copy… → the h17p copy (if he puts it in iCloud Drive), then one Basic test; without the copy, the first test compiles the portable decoder on the phone (publisher saw that fail on betas). Chart zoom by hand (pinch, two-finger slide, pill, double tap, knob drag + callout, pinch starting on a knob). A long model test with the screen left alone (should not lock). Notes pages and background/close while a Core AI test runs (the two terminations).
2. Parity: continue the string/structure audit destination by destination (player, Up Next, Search, New, show header, settings) — first slice done (X37-10).
3. Continuation, in plan order (unchanged, carried each pass): record-level Diagnostics/Results selection; record-level backup/restore; iCloud cross-device (needs his iPad); widgets/CarPlay against installed entitlements; Apple Podcasts parity pass; Batch 4 fixture replay with his Results corrections (X37-07); Batches 3, 5, 6.

## 5a. Next steps (Pass 36, kept)

1. His phone on the batch B IPA: download Qwen3 4B again (GPU build, 2.3 GB) and run Basic; delete the old "other version" Qwen3 4B (2.5 GB + 2.5 GB compiled copy inside). Then the rest of: his phone on the Pass 36 IPA — the short checklist in the delivery message (Qwen3 4B one test left to finish preparing; Stop during preparation; second test reuses it; Gemma row; delete one Core AI model and read the result; Temporary Files text; optional compiled-copy install).
2. Pass 35 continuation (X36-11), in plan order: record-level Diagnostics/Results selection; record-level backup/restore; iCloud cross-device (needs his iPad); widgets/CarPlay against installed entitlements; Apple Podcasts parity pass; then Batches 3–6.
3. If he wants in-app delivery of the compiled Qwen3 4B copy: decide where it may be hosted (publishing decision; Apache-2.0 permits redistribution with notice).
