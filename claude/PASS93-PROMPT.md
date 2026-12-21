# PodSkipper Pass 93: make the app itself far better while the Reader waits for Kaggle

Written 21 Dec 2026 for Opus 5.6 at effort `high`, in the Claude Mac app. Started with `/opus-execution`, whose rules
apply except where this file is stricter. Work in the repo folder itself, not a worktree: `build/` and
`.claude/keep-working` are not in git, so a worktree would lack the scripts, logs and list below.

## The goal

I'm handing you this goal to own. Make PodSkipper a much better app: more reliable, faster, lighter on the battery,
closer to Apple Podcasts 27.3 in look and behaviour, and more complete. This is a whole-app pass, not a Reader pass.
"100x better" is the ambition; the proof is a measured before and after for every change.

Every route decision is yours (order, tools, depth of each fix). Decide, write one line of why in `build/p93/PLAN.md`,
and act. Bring me only what only I can supply; the list is near the end.

Repo: `/Users/shashankpandya/Developer/podskipper`, branch `main`. Check `get_usage` first and pace by it.

## Read first

1. `CLAUDE.md`, then the top of `STATE.md` (open objectives, Pass 93 prep, Pass 92).
2. `claude/HANDOFF.md` §1z23, §1z25 and §1z27: Passes 87, 89 and 90, the last app work.
3. `claude/FINISH-PLAN.md` ("Every open item and who closes it"), `claude/PHONE-CHECKLIST.md`, and the overlays at the
   top of `claude/REQUEST-CATALOG.md`.
4. From the memory index: ui-test-sheet-quirks, sim-container-shared, modelactor-main-thread,
   swiftdata-query-prefetch, destination-push-value-links, test-host-heavy-slot, mac-catalyst-lessons,
   xcode273-mlx-availability, crash-symbolication, skip-ci-push-order, github-run-status, long-jobs-detach.
5. `ApplePodcastsReference/ios27.3/` and `macos27.3/` for look and behaviour.

## Leave the Reader program alone

It runs unattended beside you. All three Kaggle accounts are out of GPU hours (0.15–0.19 h left each) until
**Sat 26 Dec 00:00 UTC**, when its jobs resume by themselves.

- This overrides `/opus-execution`'s standing permission to use Kaggle and to keep every account busy.
- Never stop, pause, restart or edit these: `build/p91/driver.py`, `build/p90/supervisor.sh`,
  `build/p92/q4think/saturday.sh`. Don't use the Kaggle accounts.
- Don't touch `build/p90/`, `build/p91/`, `build/p92/`, `Tools/ReaderData/` (running `detach.py` is fine), the SSD's
  `p90`–`p92` folders, or the weights in `Resources/Detection/`.
- Don't change what the detector finds: no `AdDetector.version` bump, thresholds, decoder changes or new weights. The
  Reader program measures detection on its own evaluation, and a change here would invalidate its comparisons. The
  learner bug below (A2) is app code and is yours.
- `.claude/keep-working` lists the Reader's open items for the Stop hook. Add your own section above that block, leave
  the block word for word, and remove only your section when you finish.
- A Reader session may also commit docs after 26 Dec. Run `git pull --rebase` before each push.

## What a survey on 21 Dec found

I checked these against the code at `025c783` (last app code: `8c98fdb`, 15 Dec) and my two newest Diagnostics exports:
iPhone (build `e09d588`, to 13 Dec) and iPad (build `beb82eb`, to 14 Dec). Line numbers may drift. Confirm each before
fixing it. **Both exports are older than the build I would install now**, and the iPhone one predates Pass 87's fixes
for background kills, CPU and sync.

### A. Reliability: start here

**A1. Most background launches do no work.** This is probably the biggest win in the app.
- Evidence (iPad log, 22 Nov–14 Dec): iOS opened 268 processing windows. In 124 of them it had to launch the app first,
  and in 112 of those nothing started (no re-labelling recorded either). Where the log shows the order, 109 of 115 windows that opened before set-up did
  nothing, while 8 of 9 that opened after set-up started work.
- Likely cause: `PodSkipperApp.init` registers the background handlers (`Views/Views.swift:25`), but the pipeline only
  gets its library in the first screen's `.task` (`Views/Views.swift:131`). If the window opens first, `modelContext` is
  nil, so `resumeUnfinished`, `refreshFeeds`, `processPending` and `maintain` in `ProcessingPipeline.swift` all return
  at once, and the task is reported to iOS as a success.
- The feed-refresh task has the same flaw. `refreshAllFeeds` also stamps "last refreshed" (line 3610) when nothing was
  fetched, so the next check can be skipped as fresh.
- Direction: one set-up routine, run once, that both the first screen and the background handlers wait for. It must
  handle a library that fails to open and a window that expires during set-up. No test covers this path today. Write
  one that fails first.

**A2. The on-device learner loses its safety check when the larger reader is installed.**
- `SentenceTagger.weightURLs` adds the downloaded reader, but `ReaderAnchor.json` names only the built-in one.
  `ReaderAnchor.load` (`OnDeviceReaderLearner.swift:1310`) requires an exact match, so it returns nothing. The replayed
  lab sentences, the weight limits and the drift check then all switch off, and learning runs unchecked.
- It would start on my phone when I add the larger reader (checklist B16). Fix it per reader, with tests.
- It also causes the only two unit failures at HEAD, `Pass38LearnerTests.testAnchorSetMatchesTheShippedReaders` and
  `Pass66Tests.testReadersAreBundledWithTheirAnchorSet`, because a `ReaderT400` is left in the shared simulator
  container. Make the tests independent of what is installed there.

**A3. Work windows are short and progress is slow.** When iPad work was stopped part-way, it was stopped a median of
5 minutes in. 128 windows ended with a part-way stop; 36 finished an episode. Some episodes took 4–9 windows. Measure
how much of each window goes on start-up and repeated work, keep all finished progress, and put the work closest to
completion first. Also log one plain line saying what each window did or why it did nothing: of 70 iPhone windows that
opened with the app already running, 33 show no work at all and 18 did re-labelling the log never mentions.

**A4. An uncaught audio exception closed the app** (iPhone, 5 Dec, build `0dcae74`, SIGABRT). An exception came out of
AVFAudio, called by PodSkipper on a background queue. It was a day of Core AI model tests with storage nearly full.
Symbolicate it, check whether Pass 87's audio changes cover it, and guard the engine calls that can throw: the app has
no Objective-C exception handling at all. Also symbolicate the iPad's SIGTRAP of 18 Nov.

**A5. The stall log is mostly false.** 160 lines on the iPad say the screen "stopped responding" for up to about
30 minutes while the app was not in front; that looks like time iOS had it suspended. A likely cause is that
`MainThreadWatch.start()` treats a background launch as active. The noise hides real stalls: 4–30 s on Compare Models
in the foreground on the iPhone, and two notes that the app closed during a stall on Home. Fix the log, then the stalls.

**A6. Background App Refresh is off on both devices**, and only Diagnostics says so. Add a short, dismissible notice
with a Settings link where it matters.

**A7. Swift concurrency checking is `minimal`** in Swift 5 mode, with 56 `nonisolated(unsafe)`, 35
`@unchecked Sendable` and 98 `Task.detached`. Move the app target to targeted, then complete checking, and fix the real
races you find. Leave packages alone.

**A8. Silent failures.** App code has 776 `try?`. Library saves were already fixed, so audit only those that can lose
user data, hide a failed delete or migration, or leave a model half-installed. Also turn the 16 `try! Regex` into
compiled-once patterns. In detector files, prove the output is identical.

### B. Performance and battery

**B1. Disk writes:** 0.8–3.3 GB a day on the iPhone, and up to 2 GB a day on the iPad with zero foreground time. Two
1 GB write reports (Pass 87 traced the iPhone's to sync re-applying found ads). One 17 GB report came from Apple's
Core AI compiler preparing a model. Find the writers, set a budget per episode and per idle hour, and meet it.

**B2. Sync repeats itself:** "received 24, sent 0 (ads found on another device)" appears 120 times in the iPhone log.
Pass 87 changed this. Prove it with a two-store test, and check the 60-second poll in `CloudSync.relayWhileActive`.

**B3. Memory:** iOS closed the app in the background up to 8 times a day on both devices. iPhone peaks reached
4.85 GB. Measure the peak for each stage and lower it. Fewer kills also means fewer cold launches (A1).

**B4. CPU:** 15 iPhone reports of about 90 s of CPU in 2–3 minutes, mostly the Reader's matrix maths. Confirm
`ReaderPacing` prevents them, using a long read in the background.

**B5. Scrolling and hangs:** scroll hitching reached 51 ms/s on 9 Dec and 34 ms/s on 7 Dec, against 1–3 ms/s on most
other days. Hangs reached 1.3 s. Find what was running, and profile Home, Library, a long show page and Up Next on a
large library while work runs.

**B6. Idle wake-ups:** 97 `Task.sleep` sites plus polling loops, and always-on animation (the 30 Hz marquee, the 12 Hz
artwork drift, several 1 Hz timers). Prove each stops when hidden, in the background, in Low Power Mode and with Reduce
Motion. Playback ticks should redraw only what shows the time.

**B7. Launch is already good** (setup about 0.2 s, first screen 0.2–0.4 s on the iPad). Add a check that keeps it there.

### C. Look and feel

**C1.** The last full screenshot tour was on 27.2 (Pass 70). Do one on the 27.3 iPhone and iPad simulators and the Mac
build: light, dark, largest text, Reduce Motion, Increase Contrast, landscape. Compare with the Apple references, run
the accessibility audit per screen, and fix every clipped, misaligned, dead-end or off-reference screen. Don't stop at
"nothing is broken": spacing, type, colour, motion and transitions should look as finished as Apple's. Put each changed
screen beside the Apple reference where one exists, and keep improving it until it holds up.

**C2.** Seen in the 14 Dec screenshots: Downloads & Storage has a large empty band above "Download Options" and mixes
rows with and without icons; Automatic Download Options has a dense explanatory paragraph; the "Choose Shows…" title
keeps the ellipsis that belongs only on the button.

**C3.** Known gaps: Search's Top Results and Episodes sections differ from Apple's (X48-05), the transcript layout, the
iPad layout (simulator only so far), and the Mac app (only ever checked with the demo library; try a copied real one).

**C4.** Read every user-facing string once: plain, short, no jargon.

**C5.** `testEpisodePage` has failed after its first screen since Pass 70. Fix or replace it.

### D. Functionality

**D1.** Long-open requests: record-level backup and restore, whole-library sync between devices, search parity, and
widgets, CarPlay and Live Activity in the signed build. Pick by value to me and say what you left.

**D2.** Make one Diagnostics export answer everything: per-day exits, crashes, hangs, hitches, CPU, writes, memory peak,
background windows (opened, started, finished, why not) and sync re-applies, plus the exact build. Keep enough history.

**D3.** Model labs and tests crowd Settings although the Reader is now the finder. Propose a tidier structure with
screenshots. **Don't hide, move or remove a feature until I approve it.**

**D4.** Decide whether anything in `stash@{0}` (catalogue transactions) is still needed and record why. Don't drop it.

### E. Housekeeping

**E1.** `build/` takes 50 GB and the internal disk has 24 GB free. Move cold pass folders, old result bundles and
screenshot sets to the T9 (check it is mounted; follow the ssd-storage-layout memory). Nothing the Reader jobs use.

**E2.** Trim `STATE.md` (over 430 lines) into HANDOFF, refresh FINISH-PLAN's status table (it stops at Pass 68), and
archive `claude/OPUS-5.5-PLAN.md` and `claude/PASS90-PROMPT.md`. Leave the untracked `.research/` note alone.

## How to work

1. **Baseline first.** Record unit and UI results, launch, stalls, hitches, memory peak, writes per episode and idle
   wake-ups. Write `build/p93/AUDIT.md`: each finding with evidence, effect on me, risk and planned fix, ranked by
   benefit for effort. Add what this survey missed. Keep this step short; A1 and A2 don't need to wait for it.
2. **Then batches, one theme each.** Suggested order: A1–A2, then A3–A6, B, C, A7–A8, D, E. Reorder if the audit says so.
3. **Each batch is done when** its new tests failed before and pass now, the full unit suite is green, the affected UI
   tests pass on iPhone and iPad, the device build passes, the Mac build passes if shared UI changed, and the before and
   after numbers are written down.
4. **Push each finished batch without asking:** the code commit alone first (it builds the IPA), then the docs with
   `[skip ci]`, each with `~/Developer/pk-tools/gitauth.sh push ORIGIN "${SHA}:refs/heads/main"` (capital ORIGIN).
   Check that the GitHub build succeeded.
5. Migrations only add, and are tested on a copied library. Never touch my devices, their data or the signing identity.
6. Say what is proven where: compiled, tested, seen in the simulator, or confirmed on a device.
7. After each batch, update the catalog (Pass 93 overlay), HANDOFF (§1z31) and STATE.

**Tools.** To look at or operate the app, use the Mac app's simulator tools and call `attach` first, so I can watch.
Simulators: iPhone 16 Pro `4244A908-1D13-466F-98A0-ECD414C93650`, iPad Pro 11-inch (M4)
`A64F7C4E-3141-46D5-B0F3-53075815313B`. Pass `IPHONEOS_DEPLOYMENT_TARGET=27.0` to every `xcodebuild`.
`build/p93/unit-full.sh` runs the whole suite (21 Dec: 834 tests, 3 skipped, the 2 failures in A2, about 7 minutes).
Also `Scripts/uitest.sh <Test> <tag> <sim>`, `Scripts/device-build.sh`, `Scripts/mac-build.sh [--run]`, and
`xcrun xctrace` for profiling. Detach long runs with `Tools/ReaderData/detach.py` and watch them with `Monitor`.
`gh` is not installed.

## Budget

Pro plan: 9 % of the week was used on 21 Dec, and it resets 28 Dec 02:00 UTC. The Reader needs room on 26–27 Dec, so
start no new batch once weekly use passes 65 %. Finish and push the batch in hand, then write `build/p93/NEXT.md`.

## What only I can do

- Phone and iPad checks and a new Diagnostics export. Look first in iCloud Drive › Downloads for a
  `PodSkipper-diagnostics-*.json` newer than 14 Dec.
- Approving any feature that would be hidden, moved or removed (D3).
- App Store questions, rewriting git history, or anything irreversible.

Collect phone checks into **one** pass at the end: one IPA, `PHONE-CHECKLIST.md` cut to what changed or needs hardware
(including B16 with the A2 fix), and one export to send back.

## Done means

Every finding is fixed with evidence or written down with the reason it was left. Unit and UI tests are green on 27.3
and don't depend on leftovers in the simulator. Device and Mac builds pass. The screenshot set has no open defects.
Before and after numbers exist for background windows that do work, stalls, hitches, memory, writes and idle wake-ups.
The IPA is built and the phone checklist is ready. The Reader program is untouched. Don't call the product complete
while phone checks are open.
