# Pass 94: the Ad Finder page (option A), then what Pass 93 left open

The user's words, 22 Dec 2026: "Go with option a and continue finishing the rest." You own the route. Pass 93's rules and evidence:
`claude/PASS93-PROMPT.md`, HANDOFF §1z31, `build/p93/PLAN.md`, `build/p93/AUDIT.md`. Batches 1–7 are pushed; code `6250756`, IPA run 50996405243 succeeded.

## 1. Option A: Settings › Ad Skipping becomes three pages (approved)
Everything stays; only where it is changes. Nothing is hidden, removed or switched off, and every setting keeps its stored value.

| Page | Holds |
|---|---|
| Ad Skipping | What to Skip · How Eager to Be · Playing · Processing (Lock Screen progress, only while charging, silence and loudness, Background App Refresh when off) · one row "Ad Finder: PodSkipper Reader ›" (the row names the finder in use) |
| Ad Finder (new, behind that row) | Find Ads With · When Locked or in the Background · Larger Ad Reader · Learned on This iPhone · "Models and Tests ›" |
| Models and Tests (new, behind that row) | Compare Models · Core AI, MLX and CPU libraries · External Drive · The PodSkipper Test |
| Downloads & Storage | unchanged; Models and Caches stays here |

He was told: Ad Skipping fits on about one and a half iPhone screens, Compare Models ends up two taps further in, and links from other pages (Diagnostics, Activity) still go straight to it.

Where it is now: `Views/SettingsViews.swift`: `groupPage(.adSkipping)` shows `adSection`, `aiSection`, `processingSection`; `aiSection` (about line 569) holds the finder,
the libraries, Compare Models and what was learned; `SettingsGroup.sections` and `SettingsJump` drive the section index and jumps, so check every `SettingsJump.ai` user.
Trap: a page pushed by `NavigationLink(destination:)` swallows value links inside it; push the new pages by value.
UI tests that open this page and must follow the rows to where they now are: 16, `testPass54SyncAndChecks`, `testModelSelfTestButton`, `testDiagnostics`, `testPassTwentyOne`, `testPassTwentyThreeClearDownloads`, `testPass55SyncTransport`, `testAccessiblePass70ImportWithoutDrive`, `testPass63RoutingAndCPULibrary`, `testPass63LearnedReader`, `testPass56CompareLoad`, `testAccessibleCompareFoldsStayPut`, `testCoreAIModelDisclosure`, `testModelDownloadControls`, `testAccessibleModelsAndSound`, `testAccessiblePass93RefreshNotice`, `testPass93AdSkippingPageShots`.
Add one test that walks Ad Skipping → Ad Finder → Models and Tests → Compare Models and back, and asserts each row in the table is on its page.
Also check large text, the iPad and the Mac (shared UI changed). Picture of the page before: `build/p93/D3/ad-skipping-now.png`.

## 2. Left open by Pass 93
- **C6, not settled:** the pink "more" link in a show page's header was never measured by itself. A sample near it, on a coloured header, read 2.82 (`build/p93/contrast.py` understates thin text). Measure the link's own
  area on several covers. If it is below 4.5, make it primary as C18 did for pink on colour. Correct AUDIT row C6 with the numbers.
- **UI set:** Pass 93 ran the affected UI tests per batch, not the whole set after the last one. After option A, run the whole set once on iPhone and iPad and settle every failure.
- **His devices:** nothing in Pass 93 is proven on a device. When a Diagnostics export newer than `PodSkipper-diagnostics-1797278041.json` is in iCloud Drive › Downloads, compare it with
  `build/p93/days-before.txt`, fill in the "his next export decides" column of the HANDOFF table, and fix what it shows. Until then this waits for him; `claude/PHONE-CHECKLIST.md` is his list.

## 3. Rules
- A batch is done when its new tests failed before and pass now, the unit suite is green, affected UI passes on both devices, and device and Mac builds pass. Helpers: `build/p93/unit.sh <tag> ALL`,
  `build/p93/ui.sh <tag> iphoneTests [ipadTests or -]`, `./Scripts/device-build.sh`, `build/p93/mac-check.sh build`. No heavy work beside UI tests.
- Push finished batches without asking: `git fetch`, then code alone (that builds the IPA), then `[skip ci]` docs, both through `~/Developer/pk-tools/gitauth.sh push ORIGIN "${SHA}:refs/heads/main"`. Confirm the GitHub run succeeded.
  Update HANDOFF, catalog, STATE, FINISH-PLAN, and the checklist's commit (add a line for the new pages). Leave the old `D build/p75…p77` deletions and `.research/pass39-…md` out of commits.
- Reader program, from Pass 93's brief and still in force unless he lifts it: "Never stop, pause, restart or edit these: `build/p91/driver.py`, `build/p90/supervisor.sh`, `build/p92/q4think/saturday.sh`. Don't use the Kaggle accounts."
  "Don't touch `build/p90/`, `build/p91/`, `build/p92/`, `Tools/ReaderData/` (running `detach.py` is fine), the SSD's `p90`–`p92` folders, or the weights in `Resources/Detection/`."
  "Don't change what the detector finds: no `AdDetector.version` bump, thresholds, decoder changes or new weights."
- `.claude/keep-working` holds the Reader's open items. Add a Pass 94 section above that block, leave the block word for word, and remove only your section at the end. When only that block is left, say so in one line.
- "Never touch my devices, their data or the signing identity." Start no new batch once weekly usage passes 65 % (33 % on 22 Dec).

## Done
Option A is pushed with its IPA built, C6 is settled with numbers, the whole UI set is green on both devices or each failure is explained, notes are updated, and the exports are read if they have arrived.
