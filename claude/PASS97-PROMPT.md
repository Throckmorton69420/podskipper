> Superseded 29 December 2026 by [PASS98-PROMPT](PASS98-PROMPT.md). Kept as a record.

# Pass 97: the listening history, for a fresh session (29 December 2026)

**Finish line:** the user's iPhone shows the full listening history again (Library › Statistics › Listening History), and it cannot be lost again. The code is
in commit `a4abed7`; what is left needs the phone. Read this, then HANDOFF §1z35. Limits: CLAUDE.md, and §5 of [PASS96-PROMPT](PASS96-PROMPT.md).

## What happened
- **28 Dec:** another app of the user's (EMSSuitController) opened the database file both apps shared, and SwiftData removed PodSkipper's tables (HANDOFF §1z34).
- **29 Dec, Pass 96 on the phone (diagnostics 1798523710):** the library moved to its own folder and 1,034 played marks came back. The user still saw an empty history. Three gaps in Pass 96, all ours:
  1. The History page and Statistics read only `ListeningSession` rows. Nothing ever synced or backed those up by itself, and they went with the library.
  2. The synced copy was capped at 200 KB, about 1,500 episodes. Older marks were on the phone only.
  3. The repair skipped cleared marks with no last-played time: every mark from the September import.

## What the user does
1. Install the new IPA over the app on the iPhone: `iCloud Drive/PodSkipper/PodSkipper Pass 97.ipa` (built on the Mac), or GitHub's `latest` release once it names commit `50915a3`. Open it, wait a minute on Wi-Fi.
2. Library › Statistics › Listening History › ⋯ › Restore History › **Restore From a File** › iCloud Drive › PodSkipper › `PodSkipper Listening History Restore.json`.
3. The same install on the iPad, before EMSSuitController is opened there. The iPad still has the old build and its library still sits in the shared file.
4. Send diagnostics from the iPhone.

## What to check in the next diagnostics
- `History: older copies on this device: …` lists every older copy found (backups, data from before a restore, a library set aside) with its played and session counts. **If one has sessions, minutes listened came back too.**
- `Sync: put back what a replaced library had cleared: … played` is the second, wider repair (`cloud.repairedLostLibrary.v2`).
- `Library: 19 shows, … played` should be about 3,500 after the import.

## What cannot come back unless an older copy turns up on the phone
Minutes listened, ads skipped and streaks for each session. Played episodes and the day each was last played do come back, from Apple Podcasts' own record on the Mac (30 Jun 2017 to 17 Nov 2026) and, after that, from sync.
**Dead end, proved:** the shared file holds no old rows (`build/p97/carve/lab.swift`: 0 of 1,500 left). There are no copies on the Mac, in iCloud Drive or in Finder backups.

## Also open
- GitHub had no machine for the IPA build on 29 Dec (run 52466376582 died after 15 min unstarted; 52468555607 replaced it). Check that it finished; if not, push an empty commit again.
- **EMSSuitController still uses the shared file** (`Storage/Schema.swift`, `SuitStore.container` gives no address of its own). It needs its own fix, in its own repository; another session has been working there.
- Reader round 2, second step: `tail -3 build/p95/r3drive.log`. When it says "== round 2, second step complete", judge stu5 by the rule in `build/p91/PLAN.md` (fixed 28 Dec 17:50). GPU hours refresh 1 Jan 19:00 EST.
- The phone checks in [PHONE-CHECKLIST](PHONE-CHECKLIST.md): items 0 and 4b first.

## Files
`Services/HistoryKeeper.swift` (copies, launch check, restore), `Services/HistoryRescue.swift` (older copies on the phone), `Services/LostLibrary.swift` (repair of the synced copy), `Services/HistoryImport.swift` (file format),
`Views/StatsViews.swift` (`HistoryLog`, `HistoryView`, `HistoryCopiesView`), `Tests/Pass97HistoryTests.swift`. The restore file is made by `build/p97/make_rescue.py`; it is personal, so it stays out of the repository.
