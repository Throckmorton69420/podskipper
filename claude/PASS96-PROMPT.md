# Pass 96: the lost listening history first; then Apple's pages stay at parity by themselves; then close Reader round 2

Written 28 Dec 2026, 15:40 EST, by the Reader session; Part 0 added 28 Dec, 17:00 EST. The user starts this brief by sending its prompt. You own the route.

**The user's request, 28 Dec, in their words:** "is the app designed in a way that it consistently stays updated and has parity with the Apple Podcasts app in terms of the home tab, new tab, search
tab, categories, each category page, subpages, etc.? If not then you should make sure to implement that. Like the podskipper app needs to be able to do that by itself on a somewhat regular and
consistent basis without me having to bring it here and prompt you to do it. It should be built into the app"

**Finish line.** Part 0: the user's phone shows their played episodes again and the log says where they came from (section 0). Part A: every gap in section 2 fixed, or written down with why not; the app keeps those pages current and copes with changes on Apple's side with nobody prompting; unit and UI tests on both
27.3 simulators, device and Mac builds, pushed, IPA built, PHONE-CHECKLIST updated. Part B: stu4 judged and round 2 decided by its fixed rule (section 4). Tell the user plainly what cannot be automatic (section 3).

## 0. Part 0, top priority: the lost listening history (fixed in code `6d5cb1f`, not yet confirmed on the phone)
**The user, 28 Dec:** "I lost my listen history. I can no longer see which episodes were played. That is a top priority and needs to be fixed."
- **Cause (strong evidence, and reproduced in a test):** PodSkipper kept its library where SwiftData puts it unasked: `default.store` in the App Group folder. Feather gives every app signed with one certificate the same group
  (`group.f4c6f25ba5674ecb.3` on the iPhone), so another SwiftData app of the user's, EMSSuitController (IPA of 27 Dec 23:41 EST), opened the same file. SwiftData then removes every table the opening app doesn't have. On the phone:
  28 Dec 09:21Z and 20:18Z, the only two library opens near 500 ms in two weeks (normal 13–38 ms), each followed by an unusual sync send. No restore, no recovery entry. PodSkipper's fault either way: it should never have used a shared
  file, and its sync then recorded the missing marks as cleared by the user.
- **Fix:** `Services/LibraryHome.swift` (library in Application Support; copied once from the shared folder, checked, the shared file untouched), `Services/LostLibrary.swift` (an emptied library is refilled from sync instead of clearing
  it; a one-time repair of the synced copy), `CloudSync` (shows missing here stay listed; marks without a time count). `Tests/Pass96LibraryHomeTests.swift` replays 28 December from start to finish.
- **Verified:** 944 unit tests, 0 failures (`build/p93/unit.sh p96b ALL`); in the iPad simulator, signed with a real App Group, the app moved 30 shows, 4,288 episodes and 1,449 played marks out of the shared folder. Mac build compiles.
  **Not run:** UI tests, and anything on the phone.
- **What the repair can bring back:** (1) episodes finished after 14 Dec, from what finishing leaves behind (a last-played time and position 0) in the phone's synced copy; (2) played and saved marks, show settings, bookmarks and stations
  as of 14 Dec, from the iPad's file in the sync storage. (3) By hand: Settings, import `iCloud Drive/PodSkipper/Apple Podcasts History.json` (to mid-September; only adds). **May stay lost:** episodes marked played by hand after 14 Dec
  (no last-played time), corrections and found ads the synced copy no longer has.
- **Next, when the user sends new diagnostics:** look in `background.events` for "Library moved to PodSkipper's own folder: … shows, … episodes" (or "another app had replaced it"), "Library: … played", and "Sync: put back what a replaced
  library had cleared: … played, … saved, …". If "put back" is missing: was sync reached, and was `damaged` false because the clearing came in batches under 5 or before `LostLibrary.since`? Change the rule on a copy of the evidence, with a test,
  and raise the key `cloud.repairedLostLibrary.v1` to v2 so it runs again.
- **Tell the user to keep to this until both devices have the new build:** don't open EMSSuitController; don't delete PodSkipper; iPhone first, then the iPad (its sync file is the best record of the marks up to 14 Dec, and the old build would
  overwrite it).
- EMSSuitController has the same fault and probably lost its own data each time PodSkipper opened the file. Its fix belongs in its own repository and session; a card for it was offered on 28 Dec.

## 1. What already works (read in the code on 28 Dec; not re-tested in the app)
- `Services/StorePage.swift` (`StoreClient`) downloads Apple's own page descriptions from podcasts.apple.com and `Views/StoreViews.swift` draws them. New, Search's tiles, category pages, rooms and
  charts are therefore Apple's current content and order, not something built into the app.
- A copy is trusted for 2 hours, and an old copy shows while a new one loads. `refreshHome()` refetches New and Search when the app comes to the front and in the background feed refresh
  (`Views/Views.swift`, about lines 33 and 199). Other pages are fetched when opened. Pull to refresh works on all of them.
- A shelf type the app doesn't know is drawn in the nearest familiar style instead of being dropped.

## 2. Gaps found
Live check, 28 Dec: `python3 -I build/p96/probe.py`, output `build/p96/probe-2026-12-28.txt`, US storefront, 61 page sections, 21 with a shelf or item type the app doesn't know. "Code" = read in the source; confirm each one in the app first.
1. **Home has none of Apple's shelves (code + live).** `HomeView` shows only Continue Playing, New Episodes and Up Next. Apple's `/us/home` has Popular Shows, Now with Video, New Shows for You and Essential
   Listens (signed-out version). `refreshHome()` never fetches it.
2. **An open tab doesn't take the refreshed page (code).** `DiscoverView.applePage` is set only in `loadApplePage`, from `.task` or a pull. When the app returns to the front with New showing, the cache is
   renewed but the screen isn't told.
3. **An empty page can replace a good one (code).** `load` stores whatever `parse` returns, even with 0 shelves, so a change of shape on Apple's side could blank New for 2 hours instead of keeping the last good page.
4. **Nothing notices a change.** Unknown shelf types, dropped items and unreadable pages are recorded nowhere, so parity decays silently.
5. **Shelf types Apple sends today that have no drawing of their own:** `verticalLargeLockup` and `episodeWithArtwork` (every "See All" room), `channel`, `episodeSwoosh`, `channelHeader`,
   `upsellBanner`, `subscriptionLink`, `externalLinkListInline`, `label`, `labelWithoutTopSeparator`. Check whether `ChannelHeader` and `Label` items are dropped altogether, which would leave channel pages without a header.
6. **"See All" on charts goes to the wrong place (code).** `fetchable` turns every private chart address into the general `/charts`: from a category's chart page the category is lost, and on Top Charts every See All
   opens Top Charts again. The address carries `chart`, `genre` and `types`; `AppleCatalog.get` already holds the token for that API. Test whether it gives longer lists.
7. **"See All" on multi-room pages (code + live, 12 links seen)** points at `amp-api…/editorial/<cc>/rooms/<id>`, which `fetchable` refuses, so only the shelf's own items show. The public page `/us/room/<id>` exists (checked for 6818658666).
8. **"Podcasts in Spanish" and "Podcasts by Language"** arrive as links to `/us/new` on the web, so those tiles open New. Find the real pages, or handle them sensibly.
9. **The fallback is a fixed US list:** 18 built-in categories and `country: "us"` charts (`DiscoverService`), and `AppleCatalog` is also US only. Apple's Search has 37 tiles today. Follow the storefront.
10. The saved pages are in Caches, which iOS may empty; then there is nothing to show offline. Weigh keeping the last good New, Search and Home elsewhere.

## 3. What "by itself" should mean (a starting design; improve it)
- **Content:** Home, New, Search, and the category pages the user opens, refreshed on a schedule in the background and on return to the app, delivered to whatever is on screen without a jump in scroll position.
- **Self-check:** each fetched page is judged against the last good one (shelves read, unknown types, dropped items). A suspicious page never replaces a good one. Findings go to Diagnostics in plain words.
- **A second source** for the same content if the web page changes shape: the catalogue API `AppleCatalog` already uses. Prove it with a test that breaks the first.
- **Rules that update without a new IPA:** consider a small, versioned data file (shelf type → drawing style, field names) that the app fetches from the public repository about once a day, with a built-in copy as fallback. Data
  only, never code, strictly validated. A scheduled GitHub job running the probe could flag new types; it must not trigger IPA builds.
- **Can't be automatic, and the user must hear it:** a redesign of Apple's app itself (new screens, spacing, buttons) is inside Apple's app, not in the page data, so it needs an app update. Rows Apple personalises from an Apple Account aren't
  available signed out; the app's own `TasteProfile` shelves stand in.
- Keep data use modest: New is 3.5 MB per fetch, Home 1.6 MB, a category about 1–2 MB. No whole-library or main-thread work; respect Low Data Mode and Low Power Mode.

## 4. Part B: Reader round 2 (do it while builds run; never beside UI tests or timing)
- **stu4 finished training 28 Dec 06:10** (4 sessions). `build/p95/diag-stu4.{log,json}`, 941 episodes, reference t400+s3b PR-AUC 99.462, Sens@99.8 97.89:
  stu4 99.422 (Δ −0.041), 97.74; stu4+s3b 99.458 (−0.005), 97.87; **stu4+t400+s3b 99.471 (+0.009 [−0.008, +0.027]), 97.96**; stu1 99.402. So only the trio passes G3a at the point (check the ROC and PR CI floors in the
  json). stu4 alone beats stu1 alone on PR-AUC (99.422 vs 99.402): half of the round 2 rule.
- **Still to do:** (1) G3b for the trio: v9 cross-fitted cost, after its own disputed regions are pooled and judged blind (`build/p84/evalv9.py`, `pool_v9.py`, `build/p84/adj/RUBRIC.md`).
  (2) The podcast set for stu4 alone: predictions finished 28 Dec 15:45, 148 episodes (`build/p91/logs/rss2-stu4.log`; output `build/p91/rss2stu/out/stu4-rss-logp.npz`). Then put them where `build/p91/rss2.py` looks
  (SSD `p91/rss2/out/*/`, as was done for stu1), and `cuts`, `pool`, judge blind, `report`. **stu4 must cost less than stu1's 42.5.**
- **Rule, fixed 26 Dec, don't change it** (`build/p91/PLAN.md`, "Round 2 rule"): both halves won → repair the other two thirds and the gold corpus (`build/p95/goldshard.py`); otherwise stop at one third.
  A trio that passes G3 may ship through the Pass 95 slot. Round 1's trio was a tie and the advice was to leave it out, so say plainly if this is another tie.
- The supervisor (`build/p90/logs/supervisor.log`) may still run; round 2's driver ended normally. Kaggle quota refreshes 1 Jan 19:00 EST.

## 5. Limits
- Never touch the user's devices, their data or the signing identity; never copy, print or commit signing files or tokens. No Gemma inference on this Mac. No installing over the phone app.
- Push without asking once validated: code alone first, then `[skip ci]` notes. Leave the `D build/p75…p77` deletions and `.research/pass39-…md` out of commits.
- App changes need `build/p93/unit.sh <tag> ALL` (no test within 40 s = hung: end it and retry, `build/p94/m2.sh`), UI tests on both simulators, `Scripts/device-build.sh` and `Scripts/mac-build.sh`.
- Only podcasts.apple.com and Apple's public catalogue; nothing about the user goes in any request.

## 6. Read first
STATE.md (top), HANDOFF §1z34, `Services/LibraryHome.swift`, `Services/LostLibrary.swift`, `Services/StorePage.swift`, `Views/StoreViews.swift`, `Views/DiscoverViews.swift` (first 420 lines), `Views/HomeView.swift`, `Services/AppleCatalog.swift`, `ApplePodcastsReference/ios27.3/`. Memory: ui-test-sheet-quirks,
clipped-image-takes-taps, destination-push-value-links, no-mac-copy-beside-ui-tests, skip-ci-push-order, reader-eval-v2, no-small-sample-gates, shared-default-store.
