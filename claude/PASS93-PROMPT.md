/opus-execution

# PodSkipper Pass 93 — make the app itself far better while the Reader waits for Kaggle (written 21 Dec 2026)

## The goal

Make PodSkipper much better as an app: faster, lighter on the battery, more reliable, closer to Apple Podcasts
27.3 in look and behaviour, and more complete. This is a whole-app pass, not a Reader pass. Every route decision is
yours (models of work, order, tools, how deep each fix goes): decide, write one line of why in `build/p93/PLAN.md`, act.
Bring me only what only I can supply (phone checks, a product decision that removes or hides a feature, anything
irreversible). "100x better" is the ambition, not a metric: turn it into measured before/after numbers for every
change you make.

Repo: `/Users/shashankpandya/Developer/podskipper` (`main`). Model: Opus 5.5. Check `get_usage` first and pace by it
(see "Budget" below).

## Read first (in this order, skim the history parts)

1. `CLAUDE.md` (project rules), `STATE.md` (top two sections), `claude/HANDOFF.md` §1 (where the code is, scripts,
   simulators) and §1z23–§1z25 (Passes 87–89: the last app work and the last phone findings).
2. `claude/FINISH-PLAN.md` ("Every open item and who closes it"), `claude/PHONE-CHECKLIST.md`,
   `claude/REQUEST-CATALOG.md` (the overlays at the top; rows marked OPEN, PARTIAL, REGRESSED).
3. Your memory index (`MEMORY.md`), especially: ui-test-sheet-quirks, sim-container-shared, modelactor-main-thread,
   swiftdata-query-prefetch, destination-push-value-links, test-host-heavy-slot, ui-tests-under-lab-load,
   mac-catalyst-lessons, xcode273-mlx-availability, crash-symbolication, skip-ci-push-order, push-without-asking,
   github-run-status, long-jobs-detach, keep-working-monitored.
4. `ApplePodcastsReference/ios27.3/` and `macos27.3/`: the visual and behavioural reference.

## Do not break the Reader program (it runs unattended beside you)

- All three Kaggle accounts are out of GPU hours until **Sat 26 Dec 00:00 UTC**. Then the Reader jobs resume on their
  own: the driver (`build/p91/driver.py`, log `build/p91/logs/driver.log`), its supervisor (`build/p90/supervisor.sh`)
  and the Qwen4 rematch starter (`build/p92/q4think/saturday.sh`, log `build/p92/logs/q4think-full.log`).
  Never stop, pause (SIGSTOP), restart or edit them, and never push Kaggle kernels or use the Kaggle accounts.
- Hands off these paths: `build/p90/`, `build/p91/`, `build/p92/`, `Tools/ReaderData/`, the SSD's `p91/` and `p92/`
  folders, the Reader weights in `Resources/Detection/`. Do not change shipped detection behaviour either:
  no `AdDetector.version` bump, no detector thresholds, no decoder changes, no new weights. The Reader program owns
  detection quality and measures it on eval v9; a detector change from this pass would invalidate its comparisons.
  (The on-device learner bug below is yours: it is app code, not shipped detection.)
- `.claude/keep-working` is the Stop hook's marker and currently lists the Reader program's open items (all waiting
  for 26 Dec). Add your own deliverables in a section **above** that block and keep the Reader block word for word.
  When your work is done, remove only your section.
- A future Reader session will also commit docs (`STATE.md`, `HANDOFF`, catalog) after 26 Dec: always
  `git pull --rebase` before you push, and keep your doc edits in your own sections.
- If the Reader jobs start heavy local work (check `uptime` load), pause your UI tests, not the jobs.

## Tools and gates you already have

- Simulators (iOS 27.3): iPhone 16 Pro `4244A908-1D13-466F-98A0-ECD414C93650`, iPad Pro 11-inch (M4)
  `A64F7C4E-3141-46D5-B0F3-53075815313B`. Every `xcodebuild` passes `IPHONEOS_DEPLOYMENT_TARGET=27.0` (MLX breaks
  otherwise).
- Unit: `./Scripts/unit-test.sh <sim>` or `build/p93/unit-full.sh` (the whole suite, summary + warning count).
  UI: `./Scripts/uitest.sh <Test[,Test]> <tag> <sim>`. Device compile: `./Scripts/device-build.sh` (Core AI code
  compiles only there). Mac: `./Scripts/mac-build.sh [--run]` (Mac Catalyst, data in
  `~/Library/Containers/com.yourname.podskipper`). Instruments: `xcrun xctrace` (Time Profiler, Allocations, Leaks,
  Hangs, SwiftUI, File Activity) attached to the simulator app or the Mac build.
- The app's own `MainThreadWatch`, `PlaybackTrace`, Diagnostics export and MetricKit capture.
- Long runs: detach with `Tools/ReaderData/detach.py`, watch with `Monitor` filtered to milestones, never `nohup &`.
- Push: `~/Developer/pk-tools/gitauth.sh` with the literal `ORIGIN`; the code commit alone first (it builds the IPA
  on GitHub), then a `[skip ci]` docs commit. Pushing validated batches needs no question.

## What a survey on 21 Dec already found (verify each before acting; live code at HEAD wins over this list)

Baseline: HEAD `9ff1643`; the last app-code commit is `8c98fdb` (15 Dec). The full unit suite at HEAD on the 27.3
iPhone simulator (21 Dec, 412 s): **834 tests, 3 skipped, 2 failed** — `Pass38LearnerTests.
testAnchorSetMatchesTheShippedReaders` and `Pass66Tests.testReadersAreBundledWithTheirAnchorSet`, both from item 1
below (log `build/p93/unit-full.log`; 10 unique warnings in the test build). Device build warnings: 7 unique (all
deprecations: `cblas_sgemm`, and AVAssetWriter's iOS 27 replacements).

**Correctness and reliability**
1. **On-device learner loses its anchor set when the larger reader is installed.** `SentenceTagger.weightURLs`
   appends `NeuralReaderStore.readyURLs()` (Pass 90), so with `ReaderT400` ready the ensemble is [S3b, T400], while
   `ReaderAnchor.json` names only S3b. `ReaderAnchor.load(readers:)` then returns `[]`, and in
   `OnDeviceReaderLearner` the anchor replay, the silver/learned down-weighting and the anchor-drift check all
   become no-ops (`anchorTotal == 0`). On his phone this happens as soon as he adds the larger reader (checklist
   B16). Fix it per reader (anchors keyed by reader identity, or anchors built for T400 too, or learning limited
   to readers that have anchors), with tests. The two failing unit tests fail at HEAD only because the shared simulator container still holds a `ReaderT400` from Pass 90's checks
   (`…/Application Support/Readers/ReaderT400.*`). Make the unit tests hermetic: they must not depend on what is
   installed in the simulator container.
2. **Phone evidence is all from before the Pass 87 fixes.** His newest exports, iPhone on `e09d588` to 13 Dec and
   iPad on `beb82eb` to 14 Dec, show:
   - background memory-pressure exits on most days (1–8 a day on both devices);
   - CPU-resource-limit exits and 14 CPU-exception reports on the iPhone;
   - one background-task assertion timeout;
   - app hangs up to about 1.2 s;
   - 3 disk-write exception reports, and 0.5–3.3 GB of logical writes a day, even on days with zero foreground time;
   - "Cloudflare sync: received N, sent 0 (ads found on another device)" repeated about 120 times.

   Pass 87 targeted all of these (ReaderPacing, CPUBudget, the sync ledger) but nothing has confirmed it. Reproduce
   what you can (overnight-style processing in the simulator and the Mac build, with Allocations and File
   Activity), cut what you find, and make Diagnostics summarise exits, hangs, CPU, writes and sync re-applies per
   day, so his next single export answers every question.
3. **Background App Refresh is off on both his devices.** Diagnostics records it, but the app never tells him. Show
   a short, dismissible notice with a Settings link where it matters (new episodes, overnight finding).
4. `testEpisodePage` UI test has failed after its first screen since Pass 70. Fix it or replace it.
5. Swift 5 language mode with `SWIFT_STRICT_CONCURRENCY: minimal` (project.yml). The app has 56
   `nonisolated(unsafe)`, 35 `@unchecked Sendable` and 98 `Task.detached`. Move the app target to complete checking
   in steps (targeted, then complete), fixing real races. Aim for Swift 6 mode if the packages allow. Leave package
   targets at their own settings.
6. 776 `try?` in app code. The saves were already fixed (L21), so audit the rest for swallowed failures that matter:
   writes of user data, decoding user files and models, deletes, migration. Keep the intentional ones.
7. 16 `try! Regex(…)`. Several are compiled on every call inside detector, feed and YouTube loops, which costs time
   and crashes if a pattern is ever mistyped. Make them compiled-once statics or regex literals. These are behaviour-
   identical refactors; prove it with the existing detector and feed tests.

**Performance and battery**
8. Find the disk writers: transcripts, checkpoints, logs, SwiftData autosave churn, the sync ledger, MetricKit
   files. Set a per-episode and per-idle-hour write budget and meet it.
9. Background memory peak during Reader and model work against iOS's background limits (jetsam). Measure peak
   footprint per stage. `HeavyWorkCoordinator` must keep one heavy job at a time.
10. Polling loops: 97 `Task.sleep` and 12 `while true` sites, and `watchDrive()`'s 3-s stat. Replace polling with
    events where possible, and prove nothing wakes the CPU while the app is idle or in the background without
    work.
11. Animation and timeline views: the Marquee (30 Hz), the player's artwork drift (12 Hz), and 1-Hz `TimelineView`s
    in ActivityNow, Theme, Compare Models and PodTest. Confirm each stops off screen, in the background, in Low
    Power Mode and with Reduce Motion, using the SwiftUI and Core Animation instruments.
12. View invalidation scope in the biggest files: `PlayerViews` 4.4k lines, `LibraryViews` 3.4k, `Theme` 2.4k,
    `DiscoverViews` 1.6k. Make sure playback-time ticks redraw only the elements that show the time.
13. Launch is already good (iPad: setup 204 ms, first screen 379 ms). Keep it there, and add a launch-time
    regression test or log check.

**Visuals and UI (Apple Podcasts 27.3)**
14. The last full screenshot tour was on 27.2 (Pass 70). Do a full tour on the 27.3 simulators (iPhone and iPad)
    and the Mac build, on every screen:
    - each mode: light, dark, largest Dynamic Type, Reduce Motion, Increase Contrast, landscape;
    - compare against `ApplePodcastsReference/ios27.3` and `macos27.3`;
    - fix every clipped, misaligned, dead-end or off-reference screen;
    - run `performAccessibilityAudit` per screen.

    Keep the screenshot set (not in git) and the defect list.
15. Known gaps:
    - the blurred hero card (`heroBlur`) is not shipped;
    - Search results' Top Results / Episodes sections differ from Apple's (X48-05);
    - the transcript layout;
    - the iPad layout (Pass 89, simulator only);
    - the Mac app (checked only in the demo library; also try it against a copy of a real library).
16. Plain-language pass over every user-facing string: no implementation jargon in product flows.

**Functionality**
17. Long-open items from the catalog:
    - record-level backup and restore;
    - whole-library cross-device sync and its two-device acceptance;
    - widgets, CarPlay and Live Activity in the signed build (personal sideload keeps every capability);
    - search parity;
    - the old catalogue-transaction stash (`stash@{0}`): decide whether anything in it is still needed, then
      record the decision.

    Pick by value to him; say what you did not get to.
18. The lab surfaces (Compare Models, The PodSkipper Test, the MLX, Core AI and CPU model libraries) dominate
    Settings, while the Reader is now the finder. Propose a decluttered structure, for example an "Experiments"
    area. **Do not remove or hide anything until I say so** (Pass 70: every feature stays).

**Repo and docs hygiene**
19. `build/` takes 51 GB on the internal disk (25 GiB free). Move cold pass folders, old `.xcresult`s and screenshot
    sets to the T9, following the SSD layout memory (symlinks), and check the T9 is mounted first. Never move
    anything the Reader jobs use (p90, p91, p92) or anything in progress.
20. Trim `STATE.md` (439 lines) to what is current and move history into HANDOFF.
    - Archive the stale plan docs (`claude/OPUS-5.5-PLAN.md`, `claude/PASS90-PROMPT.md`).
    - Refresh FINISH-PLAN's status table, which stops at Pass 68.
    - Decide what to do with the untracked `.research/` notes (September–October).
21. The repo pack is 761 MB because each Reader's weights were committed directly. Do not rewrite history. For
    future weights, propose a pinned download (as for `ReaderT400.aar`) or LFS. That choice is mine.

## How to work

1. **Baseline and audit first.** Write `build/p93/AUDIT.md`: each finding with evidence (file:line, measurement,
   log), user impact, risk and the fix you would make, ranked by impact per unit of effort. Measure before you
   change anything: unit and UI tests, launch, main-thread stalls in a scripted tour, memory peak and disk writes
   per processed episode, idle CPU wakeups (the Mac build: `top -stats pid,cpu,idlew`), and screenshot defects.
2. **Then batches.** Each batch is one coherent theme:
   - tests that fail before the fix and pass after;
   - the full unit suite green;
   - the affected UI tests on iPhone and iPad;
   - the device build;
   - the Mac build where the change touches shared UI;
   - before and after numbers;
   - the code commit pushed alone, then docs.

   Suggested order: (1) correctness (the anchor bug, hermetic tests, the UI test), (2) battery, disk writes and
   memory, (3) the concurrency hardening, (4) the visual tour and its fixes, (5) functionality, (6) hygiene. Reorder
   if the audit says so, and write why.
3. Use migrations that only add (versioned, with defaults) and test them on a disposable copy of a library. Never
   touch my phone, its app data or the signing identity.
4. No small-batch measuring. Run the whole suite or the whole tour, detached, and watch it with `Monitor`.
5. At the end, prepare **one** phone pass:
   - one IPA (the GitHub run green);
   - `PHONE-CHECKLIST.md` rewritten to cover only what changed and what needs hardware, including B16 for the
     larger reader with the learner fix;
   - the exact Diagnostics export you need back.
6. After each batch, update the catalog (a Pass 93 overlay) and HANDOFF (§1z31), and keep STATE short.

## Budget

Pro plan. On 21 Dec the weekly limit was 8 % used, resetting 28 Dec 02:00 UTC. The Reader program needs budget on
26–27 Dec (judging regions and two pre-registered decisions). Stop starting new batches once weekly use passes
about 65 %. Finish the batch in hand, push it, and leave a precise next-session prompt in `build/p93/NEXT.md`.

## What only I can do (ask only these)

- Phone and iPad checks, and Diagnostics exports. If my newest export (in iCloud Drive › Downloads,
  `PodSkipper-diagnostics-*.json`) is newer than 14 Dec, use it first.
- Hiding, removing or restructuring features (item 18), App Store questions, history rewrites (item 21).

## Done means

Every audit finding is either fixed with evidence, or written down with the reason it was left. The unit and UI
suites are green and hermetic on 27.3, and the device and Mac builds pass. There is a screenshot set with no open
defects. Before and after numbers exist for launch, stalls, memory, disk writes and idle wakeups. The IPA is built
and the phone checklist is ready for me. STATE, HANDOFF and the catalog are current. The Reader program is
untouched. Do not call the product complete while the phone gates stay open.
