# PodSkipper — finish plan (written 6 November 2026, 03:20)

One plan for everything you have asked for, from the [Request Catalog](REQUEST-CATALOG.md): 181 base requests and 270 later requests over 58 passes. The goal is a **release-quality app**, not a list of passes. Each phase says what "done" means and who can prove it: things I can prove on the Mac (code, tests, simulator), and things only your iPhone/iPad can prove.

Where things stand today, honestly:

- **Not built / still broken (14):** U17 icon review, L21 catalogue saves (failures still ignored in `LibraryIndex.swift`), A23 sound settings with video, D05 quality goals (no engine meets ≤ 10 s/h ads heard and ≤ 5 s/h show cut), D06/D14 checks on your episodes, P09 full-library performance, A17/B12/C01 (depend on the signed app you install), M19 Nemotron, plus release requirements nobody had listed: **no privacy manifest** and **no accessibility audit**.
- **Built, simulator-checked, waiting on your phone (~120):** most of the player, Activity, models, Library, video, backup and publishing requests. The code exists and passes tests; only a phone run can close them.
- **Settled (26):** decided, declined or superseded; nothing to do.

## Status (updated 22 Dec, Pass 94)

| Phase | State |
|---|---|
| Pass 98, eighth batch (2 Jan) | **pushed (`9be5be4`), not seen on the phone:** an ad break ends at 20 s without words, so two breaks far apart in a show whose words weren't understood are both cut instead of neither (X98-19). 1,026 tests, 0 failures. |
| Pass 98, seventh batch (31 Dec) | **pushed (`7aa4f95`), not seen on the phone:** why the phone got hot (`build/p100/HEAT.md`: not the Reader; automatic episodes begun back to back on a warm phone, and spells with only playback the log can't explain), automatic work waits on a warm phone, a log of how busy PodSkipper and the phone are, history falls logged and put back, the restore one tap from Statistics. 1,024 tests, 0 failures. |
| Pass 98, second to fourth batch (29 Dec) | **pushed (`9ef6710`, `568e64c`, `69fa9fd`), not seen on the phone:** older downloads compared once more, less writing to storage, a freeze log that leaves out time away; ads added on download found exactly, on 12 of 14 library shows, with or without a clean copy, a CPU budget that counts what was used on screen, slow saves named in the log. HANDOFF §1z36 |
| Pass 98 (29 Dec) | **pushed:** the history says how full it is, the ad reader is tried again, every checklist item tested here, all three Kaggle accounts and the Mac labelling (`10264b5`). [PASS98-PROMPT](PASS98-PROMPT.md), HANDOFF §1z36 |
| Pass 97 (29 Dec) | **pushed, waiting on the phone:** the full listening history from a restore file, a History page that lists it, daily copies and a check at each launch (`a4abed7`). [PASS97-PROMPT](PASS97-PROMPT.md), HANDOFF §1z35 |
| Pass 96 (asked 28 Dec) | **Part 0 pushed, waiting on the phone:** the library moved out of the folder other apps share, played marks repaired (`6d5cb1f`). **Part A pushed (`f5fc1da`), waiting on the phone:** Apple's pages, Home included, stay current and survive format changes by themselves. **Part B decided:** stu4's trio fails G3b and doesn't ship; round 2's second step (stu5) runs unattended. Brief [PASS96-PROMPT](PASS96-PROMPT.md), HANDOFF §1z34 |
| Pass 95 (from 25 Dec) | **running:** Reader round 1 decided (a stu1 trio ties the shipped pair and ships as an optional second reader; Qwen4 closed as a labeller) and round 2 (training text repaired, stu4 unattended). HANDOFF §1z33, `build/p91/PLAN.md` |
| Pass 94 (22 Dec) | **pushed, waiting on his phone pass:** Ad Skipping in three pages, readable show headers, the iPad transcript's height, and the whole UI set run on both simulators with every failure settled. HANDOFF §1z32, `build/p94/PLAN.md` |
| Pass 93 (21 Dec) | **pushed, waiting on his phone pass:** the whole app: background work, stalls, crashes, disk, sync, 27.3 look, backup, Diagnostics. Findings and evidence `build/p93/AUDIT.md`; HANDOFF §1z31. Batches 1–7 pushed; left: his phone pass ([PHONE-CHECKLIST](PHONE-CHECKLIST.md)) . His answer on the Settings proposal became Pass 94 |
| Passes 90–92 (15–20 Dec) | **Reader: T400 + S3b pair shipped** (519dc8c, 8c98fdb), added from Files, on the Neural Engine; the phone half is checklist B16. Corpus labels and three students run on Kaggle from 26 Dec; Bonsai and the boundary stage dropped, Qwen4 fusion unresolved (§1z26–§1z30) |
| Pass 89 (14 Dec) | **built (simulator):** finished episodes leave Continue Playing, long press lifts the right part of a row, iPad layout against Apple Podcasts 27.3 (§1z25) |
| Pass 88 (14 Dec) | **measured (Mac lab):** Neural Engine headroom, whole-corpus plan, separation against cutoff (§1z24) |
| Pass 87 (13 Dec) | **shipped in the build** (acea500), waiting on the phone: paced reading for the memory and CPU kills, audio-route fixes, found ads apply once per sync (§1z23) |
| Passes 83–86 (7–10 Dec) | **Reader S3b shipped** (e09d588): separation up on 941 held-out episodes; small-sample gates retired, Amendment C (§1z19–§1z22) |
| Pass 82 (5–7 Dec) | **shipped in the build** (aa97257): detector v69, models folder finder, one Delete, Compare Models (§1z18) |
| Pass 81 (1–2 Dec) | **shipped in the build:** Reader is one Ettin-68M model; evaluation v2 (§1z17) |
| Passes 71–80 (26 Nov–1 Dec) | Reader research and app fixes (§1z7–§1z16) |
| Pass 70 (25 Nov) | **built (simulator):** Import in every model row, drive models found at once, personal sideload decided (§1z6) |
| 0 Reader | **shipped** (b2bb998) — passed both steps; his 11 test episodes: ads heard 13.4 → 10.6, show cut 4.7 → 4.4 s/h. Goal ≤ 10 heard: not yet met (10.6–11.7 depending on how saved) |
| 0b Model reads | **cut check fixed** (X58-15): every engine hears fewer ads, none cuts more show; still, the Reader alone hears fewer ads than any model on the same episodes — keep the Reader as the finder |
| 0f Pass 64 (13 Nov) | **built (simulator + device build + Mac lab):** his 3cee01c run, seven objectives (TASKS.md) — Stop ends at once (run tokens, llama.cpp abort), Core AI load gate and compiler-scratch purge, no disk access in Compare Models' bodies (the three watchdog kills), the model alone as the headline, the check's conversation veto (Hard show lines cut 240 → 96 on his 80 answers), grammar fix (Qwen3.5 2B CPU alone 0 → 34 %), Core AI answers 512, samples v5, Reader 98 on Hard (11 test episodes still 91.8, goal 93 not met), distillation script, external drive (app + Mac script), Compare Models queue/time left/telemetry/folds. Catalog X64 rows; phone checks 21l–21r |
| 0g Pass 65 (14 Nov) | **built (simulator + Mac lab):** his Gemini-drafted continuation — Part 1 re-checked (two more main-thread disk reads moved off it), the large-text UI test fixed (it had run at the default size since Pass 31) and four large-text layouts fixed, the drive script's Core AI compiles for the GPU (Apple's Neural Engine compiler crashes); SPoRC + SponsorBlock pipeline audited and run: **38 verified episodes**, too few to train on under the rule written first; a 4B teacher scores 64.5 vs the Reader's 91.8; Kaggle 27B teacher runner ready. Catalog X65 rows |
| 0i Pass 66 batch 1 (16 Nov) | **shipped in the build (unit tests + Mac lab), not on the phone yet:** four Readers read together — his 11 test episodes 91.8 → 93.6 on the PodSkipper test, ads heard 10.6 → 8.6, show cut 4.4 → 4.0 s/h; show-held-out 76.2 → 78.6. Spoken credits at the end are cut by their words (Basic stays 93). Cost: Hard 98 → 97; +54 MB. The cut check reads long openers/sign-offs line by line (27B answers on fold episodes 70.4 → 77.9). The rest of his 16 Nov mission is open (TASKS.md). Catalog X66 rows |
| 0k Pass 67 (17–18 Nov) | **measured (Mac lab + Kaggle), app unchanged:** a 200-episode, 16-genre held-out SponsorBlock benchmark; distillation v2 with Pass 66's two recipe bugs fixed and 12,000 SPoRC episodes — gate A passes (folds 83.3 vs 78.7), ties the four on the benchmark (60.1 vs 58.8), **fails gate B** (test 89.3 vs 93.6: the same three episodes as Pass 66) — the four stay; 26,987 SPoRC episodes with soft targets; teacher quick checks on Kaggle (gemma-4-31B 92.5 through the check, best; none beats the Reader) and a Gemma + Qwen3.6 agreement teacher over his 71 unlabelled episodes; route 2 training running; route 1 (sb66) blocked by YouTube's bot check. Catalog X67 rows |
| 0l Pass 68 (22–23 Nov) | **measured (Mac lab), app unchanged:** code 9b54597 (Tools/ only) pushed alone, IPA run unchecked; a clean 113-episode multi-genre benchmark none of the Readers trained on; why every distilled pair fails his 11 test episodes (three correlated errors); zero-training mixes; v4 (sb66 human labels in stage 1) — folds **84.9** vs 78.7 and clean multi-genre **66.6** vs 62.8, but the 11 test episodes **90.0** vs 93.6 (heard 14.5, Hard 96); the four + v4 mix 89.8 (folds 80.4). **Both ship gates fail; the four Readers stay** (`build/p68/ship-decision.md`). Next step (Kaggle agreement labels on the three patterns) waits for his go-ahead. Catalog X68 rows |
| 0j Pass 66 batch 2 (16–17 Nov) | **built (unit + UI + device build + Mac lab):** Hard 98 with four Readers; every model downloadable and importable (heavy, compiled and portable Core AI builds, a single chosen file); five audit fixes; 27.3 Video Streaming Options; teacher quick mode and why-first prompt (no upload); 1,376 SponsorBlock picks and a 2,497-episode SPoRC corpus on the drive; distilling the four into a pair passed gate A (folds 82.0 vs 78.7) and **failed gate B** (test 88.6 vs 93.6; Theo Von's pre-roll missed) — the four stay. 27.3 beta 2 diffed: nothing new for PodSkipper. Catalog X66-05…12 |
| 0h Pass 65 close-out (15 Nov) | **measured + built (Mac lab, simulator):** route 1 finished (1,618 new labelled episodes): step A fails at 44 s/h, step B (run at his request) fails — PodSkipper test 92.6 vs 91.8 is a tie and show cut doubles, so the shipped Reader stays; the 27B through the app's check and veto scores 83.0 vs 91.6 (veto fixes its silver labels, not its cuts); drive verified complete (5 CPU, 25 MLX, 18 Core AI compiled); Import beside Download in every model row. Catalog X65-08…10 |
| 0e Pass 63 (11 Nov) | **built (simulator + Mac lab):** his 07da0d7 run, eight workstreams — the Reader 91 on Basic and 97 on Hard (was 80 and 0) and a little less show cut on shows it hasn't seen (7.7 from 8.8 s/h); learning starts at launch and seconds after a correction, with Update Learned Reader; Basic/Hard version 4 with real timing and a four-part score (ads cut, show kept, edges, kinds; the model alone and with PodSkipper's check); no family can answer with the whole sample; CPU models listed before download and after delete, a fifth choice in Find Ads With, "When Locked or in the Background", one sentence saying who reads when; CPU progress from the first batch, time left from this run's speed; llama.cpp b12283 and Liquid LFM3 1.7B (CPU); Core AI's catalog resolved per chip and size, space checked before preparing, leftovers removed. Catalog X63 rows, [MODEL-TEST §9](MODEL-TEST.md) |
| 0d Pass 62 (8 Nov) | **built (simulator):** his 2d2f608 run — the finished test's table no longer hidden by a stopped run (Keep Earlier Results), centred buttons; Basic/Hard v3 (representative, PodSkipper-Test scoring) and a live scoreboard instead of typed-in Mac numbers; any downloaded MLX/CPU/Core AI model in one test run; four CPU models (Qwen3.5 4B Q4/Q6 Instruct twin, 2B, LFM2.5 1.2B; LFM3 not loadable in llama.cpp b12110), 640-token answers with halving, exact prefix-state reuse; exports streamed to disk; video with different breaks plays with its own sound; Reader learning steps within the lab limits; CPU model for Apple Intelligence off screen. Catalog X62 rows |
| 0c Model test (7 Nov) | **built (lab):** the PodSkipper test ([MODEL-TEST](MODEL-TEST.md)) — one 0–100 score on the same episodes for every engine, plus a Challenge view by situation; Compare Models' unfair table replaced; the CPU copy is an engine there; the Reader's ads and sure plugs now stay when a model reads (0 to +2.8 points for every engine, no more show cut). **Pass 60: built on the phone** — Compare Models › The PodSkipper Test › Run the Test (MODEL-TEST §8); Swift score = lab score (unit test). **Open:** his run on the phone (checklist 21c), then the export scored on the Mac |
| 1 Defects | **done** — L21, 92 silent saves, A23; plus his 6 Nov Speed and Audio report (X58-16: the choice stays; per-speaker) |
| 2 Release requirements | privacy manifests, purpose string, words, icon **done**; accessibility: audit completes every screen, the one fixed-background failure fixed, the rest is text under floating glass (as Apple's); performance on his library size **measured** (opens in < 0.2 s, first screen ≤ 1 s, idle 4 % CPU, ≤ 207 MB); App Store call **his** |
| 3 Every screen | **done on the simulator** (six modes, 7 defects fixed). 27.3: episode hero header, transcript highlighting rework, video toggle logic — internal changes with no screens or public description; need screenshots of Apple's app on 27.3 |
| 4 Data end to end | existing tests cover backup/restore failure points, publishing queue and feed, signing |
| 5 Phone pass | PHONE-CHECKLIST, current through 21u (Pass 66) |
| 6 Delivery | each batch: code push alone (IPA), then docs. Pass 63: 3cee01c pushed alone on 12 Nov after he renewed the GitHub token; IPA run 43205931258 started (result not checked) |

### Every open item and who closes it

> 29 Dec 2026: rows that say "you" are historical. The user doesn't test from lists; Claude closes each row here or from the phone's diagnostics export ([PHONE-CHECKLIST](PHONE-CHECKLIST.md)).

| Item | Who | What closes it |
|---|---|---|
| Reader ≥ 93 on his 11 test episodes; Hard ≥ 98 (his 13 Nov targets) | **built (Pass 66)** → **you**; Pass 68 candidates failed to beat it (X68-06) | Four Readers together: **93.6** on the 11 test episodes (the pair 91.8; paired +1.7, −0.9…+3.8 — the interval still includes no gain on 11 episodes; +2.4, +0.0…+5.3 on the 71 show-held-out). Hard is **98** with four since batch 2 (X66-05), Basic 93. Phone: checklist 21u |
| Models on the external drive | **built + drive verified** → you | `ssd_models.py --verify` 15 Nov: CPU 5/5, MLX 25/25, Core AI 18/18 compiled for h17p; Import beside Download in every model row (X65-10). Phone: checklist 21o–21p, 21t |
| `testAccessibleModelsAndSound` | **done (Pass 65)** | the tests' large-text launch value wasn't one UIKit knows, so they ran at the default size; fixed, passes at the real size, and the four layouts it then showed broken are fixed (X65-02). Phone: try the largest text size once (checklist 21s) |
| ~120 built features never seen on his phone | **you** | PHONE-CHECKLIST, then one Diagnostics export |
| Reader learning rolled back, then never tried again (his 8 and 10 Nov exports) | **built (Pass 62, 63)** → you | `trustStep` keeps the largest step within the lab limits; Pass 63 found the retry was unreachable and only ran in idle upkeep — now it runs at launch and seconds after a correction, and Update Learned Reader runs it by hand. Lab check on his 29 corrections: a head is kept (`inUse true`), and it changes no cut on any of his 71 labelled episodes — no gain and no harm yet, because the shipped Reader already gets the corrected episodes right. Closes with his next export's `readerLearning.inUse` (checklist 21j) |
| iOS 27.0 simulator | **done** | already gone since the 8 Nov Mac cleanup; only the 27.2 runtime and its iPhone 16 Pro remain (X63-08) |
| Every model family on the new Basic/Hard | **you** → me | the CPU models were measured on the Mac (MODEL-TEST §9.3); the MLX and Core AI families and Apple Intelligence only run on the phone — checklist 21f, then the export |
| A real CPU read's progress bar and time left | **you** | built and unit-tested from the engine's reports; seen moving in the simulator only through a stand-in read (checklist 21b) |
| Core AI: LFM3 1.7B portable build, Mistral 7B's Mac build, preparation with little space | **you** | resolved from the catalog and unit-tested; never loaded on a device (checklist 21k, 22) |
| D05 quality goal (≤ 10 s/h ads heard, ≤ 5 s/h show cut) | **met in the lab on his 11 test episodes (Pass 66)** → you; unseen shows open | Four Readers: heard **8.6**, show cut **4.0** s/h on the 11 test episodes (the pair 10.6 / 4.4). On shows the Reader has not seen (show-held-out, 71 episodes) still about 37 s/h heard, show cut 7.2 (the pair 38.1 / 9.0). History: SPoRC gave 38 episodes (not trained); route 1's 1,618 SponsorBlock episodes failed steps A and B alone (finalsb) and are now two of the four Readers; the 27B teacher doesn't qualify (with the Pass 66 check 85.5 vs the Reader's 91.6 on the test episodes) and has read none of his unlabelled episodes (Kaggle GPU hours: his call). Open: silver labels on the unlabelled pool, a wider corpus, the four as one pair |
| D06/D14 checks on his own episodes | you → me | his next export (the Reader judged on episodes he hasn't labelled) |
| Accessibility: 100 audit flags | me | checked by eye: text under the floating tab bar/mini player and on the mini player's glass (as Apple's); the one failure on a fixed background fixed. The audit no longer names elements on this simulator — re-check when Xcode does |
| P09 big-library speed | you (phone) | simulator measured (X58-17): no problem found; phone checks 4 and 38 for hitches and heat |
| 27.3 episode header ("hero" cards), video switch | you (screenshots) | screens of Apple Podcasts on a device running iOS 27.3 (his phone is on 27.2; the iPad's version isn't recorded). 27.3's transcript rework aligns words to their timings; PodSkipper's transcripts already carry a timing for every word (0 mismatches in 74,656 lines), so it highlights word by word already |
| Sync on the main thread | **built (Pass 60)** → you | his 7 Nov export: three 4-s main-thread stalls at 17:58–17:59 UTC on 6 Nov, right after "Cloudflare sync: sent 39". Now `CloudRecordsBuilder` (plain actor, own context) reads the library and decides what to send and apply off the main thread; other devices' records are applied on main 25 at a time with a run-loop turn between; an edit made during the sync is kept; the push holds a background task until the records are written, then the relay sends. Tests: the old sync tests unchanged and passing, new off-main/batch/edit tests, and two syncs on a disposable copy of the simulator's library (HANDOFF §1u). Phone: no "stalled" lines at the background transition in his next export (checklist 38–40). Pass 62: the full listening push already runs off main since Pass 60 (`ListeningWriter`); only `notePaused`'s one-episode push stays on main — measure the transition in the next export |
| PodSkipper test on the phone | **built (Pass 60)** → you | Compare Models › The PodSkipper Test › Run the Test (checklist 21c), then one export; I score it with `podtest.py test - --phone <export>` |
| M19 Nemotron, Core AI Qwen closures | you | Core AI's own loader errors on Nemotron and its GPU crashes on Qwen3 4B (X33-05, X34-02: Apple's MPSGraph issue upstream); mitigations built; phone check 22 says whether they still happen |
| A17/B12/C01 (Lock Screen tap, CarPlay, widgets in a signed app) | you | depend on how the app is signed (CarPlay needs Apple's approval) |
| Where it's published | **decided 25 Nov (his Pass 70 runbook): personal sideload** | every feature stays in the app — CarPlay and entitlement-gated capabilities included — with no gating or deferral for App Store rules; the App Store is a separate future decision |

### Pass 70 (25 Nov)

- Personal sideload locked in (above). Phone list trimmed to hardware only: [PHONE-CHECKLIST](PHONE-CHECKLIST.md) has 25 items; every removed item is mapped to its test in TASKS.md (Pass 70, "Phone checklist audit").
- 27.3 parity from the binaries (no 27.3 device needed for what is measurable): `build/p70/parity27.3/` — see HANDOFF §1z6.

### Mac-verified vs phone-only (end of Pass 68)

- **Mac-verified (lab, unit tests, simulator):** the four Readers' numbers (11 test 93.6 / heard 8.7 / show cut 4.0, folds 78.7, clean multi-genre 62.8, Basic 93, Hard 98 on HEAD's detector); every Pass 64–68 candidate measured and rejected by the gates; unit suite **706 / 0 failures / 3 skipped** (`build/p68/unit-test.log`, 23 Nov 14:15). Pass 68 changed no Swift and no bundled asset, so no new simulator or device-build evidence was needed.
- **Phone-only, open (his):** the ~120 built-but-unseen checks in [PHONE-CHECKLIST](PHONE-CHECKLIST.md) (through 21w, plus one Diagnostics export); screenshots of Apple Podcasts on iOS 27.3 for the episode hero header and video toggle; App Store vs personal sideload (below).
- **Waiting for his approval:** the next Reader step — Gemma-4-31B + Qwen3.6-35B-A3B agreement labels on Kaggle's reset 30 GPU-h quota aimed at the three failing patterns (recommended), or re-weighting the gates. Nothing is uploaded until he says so.

## Phase 0 — the Reader (Pass 90 program, 15 Dec 2026)

- His goal: the Reader learns from every usable episode, beats every on-device model on eval v9, keeps running in the
  background (Neural Engine/CPU; no background GPU in his profile), minutes per episode acceptable. Route decisions are
  mine. The program, gates and order: [`build/p90/READER-PLAN.md`](../build/p90/READER-PLAN.md). First ship: R1 = the
  T400+S3b pair on the Neural Engine (passes Amendment C), then DAPT + noisy-student rounds over all ~695k episodes.
- **15 Dec, R1 shipped (code 519dc8c):** G1 passed — the Neural Engine T400 (`ne16v4`) with S3b scores PR-AUC 99.501 on
  eval v9, identical to the PyTorch pair (Δ 0.000), Sens@Spec 99.8 98.00 vs S3b's 97.70; 0 non-finite windows, 50 argmax
  flips in 1.19 M sentences. Delivery: `ReaderT400.aar` in his iCloud Drive › PodSkipper, added from Settings (pinned
  SHA-256). His step: PHONE-CHECKLIST B16 (install, add, background timing). Next: DAPT on A's TPU (queued), then G2
  (`ft.py` base vs dapt), teacher v2 on S3b's 376k windows, TPU labelling of the 408,889 stage-1 episodes.
- Superseded: the Pass 58 schedule that stood here (its ship rule and outcomes are in HANDOFF).
- **Licensing, before anything is published:** SponsorBlock's data is CC BY-NC-SA (non-commercial, share-alike) and the audio came from YouTube. A Reader trained on it is fine for your own builds; an App Store release needs your call (free app with attribution, or ship the Reader trained only on your episodes).

## Phase 1 — defects in code (Mac)

1. **L21:** catalogue saves stop ignoring failures (`LibraryIndex.swift` ×5, `EpisodeCatalogue.swift`): a failed save is reported, the "filled up to" marker advances only after a save that worked, matches by episode ID instead of title, and your listening edits survive. Tests that inject save failures.
2. Every other `try?` on a save across the app is checked the same way.
3. **A23:** speed, speech and EQ apply to video's sound too, or the limit is shown plainly where they can't (test on the simulator's video path).

Done = unit tests that fail before the fix and pass after; full suite green.

## Phase 2 — what a published app needs (Mac)

1. **Privacy manifest** (`PrivacyInfo.xcprivacy` for the app, widget and Now Playing extension): the reasons PodSkipper uses UserDefaults, file dates, disk space, and the data it collects (none leaves the device except your own sync/publishing).
2. **Accessibility:** Xcode's accessibility audit run on every screen in UI tests (labels, contrast, hit areas, Dynamic Type clipping), then fixes until clean.
3. **Words:** every user-facing string read once for jargon and for a plain explanation (U16, the "no implementation jargon" rule).
4. **Icon:** light, dark and tinted icons exist; reviewed on the Home Screen in each mode (U17).
5. **Performance on a big library (P09, Mac part):** launch time, scrolling and memory on a simulator library the size of yours, measured with Instruments; anything over Apple's hang threshold gets fixed.
6. **App Store rules check:** entitlements that need Apple's approval (CarPlay audio, background GPU, more memory), downloaded models, the Apple Podcasts look-alike design, sign-in-free sync. Output: what passes, what needs changing, what needs an Apple request.

## Phase 3 — every screen, every way (simulator)

The full tour from the plan's Batch 5 gate: Home, New, Search (categories, shelves, See All, results, previews, people), shows, episodes, Library (all lists, Stations), Up Next, the player (timeline, transcript, Speed & Audio, bookmarks, clips, video), the correction editor, Activity, Settings and every subpage, Compare models, both model libraries, Diagnostics.

- iPhone and iPad; portrait and landscape; largest text size; dark mode; Reduce Motion; Increase Contrast.
- Screenshots of every screen, compared against Apple Podcasts where it has the same screen; every broken, clipped, misaligned or dead-end screen fixed.
- Apple Podcasts 27.3 items not yet matched (episode header, transcript alignment, video switch): matched from the 27.3 strings and layout files where possible. Apple's 27.3 app only runs on a device, so screens you photograph from it would settle these exactly.

Done = a screenshot set of every screen in every mode with no defects left open.

## Phase 4 — your data, end to end (Mac, disposable copies)

Backup → delete app data → restore; restore of an old, corrupt, interrupted or iCloud-placeholder backup; storage cleanup; OPML import/export with a real file; Apple history import; publishing a corrected feed (queue, reorder, cancel, offline, relaunch, retry, one feed per show) against a local test server. Each flow becomes a repeatable test.

## Phase 5 — one phone pass (you)

One checklist, in order, about 40 checks, each saying what to do and what you should see — replacing the ~120 separate "phone acceptance open" items. It covers: the CPU reader while the screen is locked and overnight on a charger, Home, the player with AirPods/Bose/CarPlay/calls/Lock Screen, Find Ads on each engine, Activity and notifications, video, backup/restore, publishing, and iPhone↔iPad sync. It ends with one Diagnostics export that I analyse, so you don't send repeated small tests.

## Phase 6 — delivery

Code commit alone (builds the unsigned IPA on GitHub), then the docs commit; catalog and handoff updated with what each phase proved and what stays open.

## Order and timing

Phase 0 runs on its own until ~05:30. Phases 1 and 2 start now, alongside it. Phase 3 follows (the longest). Phase 4 after. Phase 5 is written as soon as phases 1–4 have changed what you'd test, then waits for you. Each phase ends with a commit, so nothing done is lost if a session ends.

## Decisions only you can make

1. **Published where? — Decided 25 Nov 2026 (his Pass 70 runbook): personal sideload is locked in.** GitHub builds the unsigned IPA; he signs and installs it himself. Every feature stays built in, CarPlay and entitlement-gated capabilities included, and no work is gated or deferred on App Store rules. Publishing on the App Store is a separate, future decision; the notes below stay for that day.
   - **Your own builds** (what happens now): GitHub builds an unsigned IPA, he signs and installs it himself with Feather. Nothing is reviewed by Apple; only his devices run it. Nothing else to decide.
   - **The App Store** (anyone can download it): needs a paid Apple Developer account in his name, his own bundle ID, App Review — which may object to an app made to look like Apple Podcasts (guideline 5.2.5) and to a feature that re-hosts other people's audio (publishing) — Apple's approval for Background GPU, CarPlay audio and more memory, and a Reader not trained on SponsorBlock's non-commercial data. See RELEASE-CHECK.
   Everything in phases 1–4 is the same either way.
