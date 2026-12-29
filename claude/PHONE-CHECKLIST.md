# PodSkipper — test record (Claude runs every item; nothing here is for the user to do)

29 Dec 2026: the user does not test from a list. Each item below is run here, in the 27.3 simulators, the unit tests or on the Mac; what needs the real phone is read from the next diagnostics export. Rerun a row when its code changes.
Commands: `build/p93/ui.sh <tag> <tests>` (iPhone and iPad), `build/p93/unit.sh <tag> <classes>`. `touch build/p91/hold-mac` first, remove it afterwards.

| What | Test | Last run |
|---|---|---|
| Listening history: page, clear, restore, how far back it goes (X97-01, X98-01) | `testPass97History`; `Pass97HistoryTests`, `Pass98Tests`; the restore file against live feeds (`build/p97/real.txt`) | 29 Dec, Pass 98: iPhone ✓ iPad ✓; unit ✓; live feeds: 3,546 marked, 30 Jun 2017 to 17 Nov 2026 |
| Daily copies and putting them back by itself (X97-02) | `Pass97HistoryTests` | 29 Dec, `10264b5`: ✓ |
| Background App Refresh notice (A6) | `testPass93RefreshNotice` | 29 Dec, Pass 98: iPhone ✓ iPad ✓ |
| Larger and second ad reader rows, their status (X93-02, X95-03) | `testAccessibleLargerReaderStatusWraps`, `testSecondReaderRow`; same answers on the Mac's Neural Engine over 941 episodes | 29 Dec: iPhone ✓ iPad ✓ (the wrapped status is iPhone only); Neural Engine 26 Dec |
| Update Learned Reader explains itself (A2) | `testPass63LearnedReader` | 29 Dec, Pass 98: iPhone ✓ iPad ✓ |
| Titles level, nothing cut off (C1) | `testPass93TabTitlesLineUp` | 29 Dec: iPad ✓ (iPhone has no such line) |
| Video on and off, a stream; a link opens its own episode (X93-30, X93-33) | `testVideoPlayer`; `testTheLastEpisodeNeverReplacesOneBeingOpened` | 29 Dec, Pass 98: iPhone ✓ iPad ✓; unit ✓ |
| Unfollowing a show while it plays (X93-34) | `Pass93PlayersTests`, `ProcessingPipelineTests` | 29 Dec, `10264b5`: ✓ |
| Choosing episodes, the selection bar (X93-37) | `testBottomBarAndSelection` | 29 Dec, Pass 98: iPhone ✓ iPad ✓ (the test had picked a covered button on the iPhone; fixed) |
| Ads added on download, exactly (X98-06); a rest ends when the app is opened (X98-07) | `AdFreeCopyTests` (add `adfree` to `build/lab-tests.txt` for the live hosts), `Pass93PacingTests` | 29 Dec, `568e64c`: unit ✓; live: exact cuts on 12 of 14 shows, the other two one open end each; `slotcheck.py`: 97.7% of 206 min, nothing beyond |
| Activity card (X93-36) | `testActivity` | 29 Dec, Pass 98: iPhone ✓ iPad ✓ |
| Player on its side; turning and back (X93-38, X93-41) | `testPass93LandscapePlayer`, `testPass93TurnAndBack` | 29 Dec: iPhone ✓; turning also iPad ✓ |
| Search tiles and similar shows take their taps (X93-39, X93-42) | `testPass93SearchTilesTakeTheirOwnTaps`, `testPass93SimilarShowsOpen` | 29 Dec, Pass 98: iPhone ✓ iPad ✓ |
| Removing the download that is playing says why (X93-14) | `testPass93RemovingTheOneInThePlayerSaysWhy` | 29 Dec, Pass 98: iPhone ✓ iPad ✓ |
| Ad Finder pages, taps above and below the words (X94-01, X94-05) | `testPass94AdFinderPages` | 29 Dec, Pass 98: iPhone ✓ iPad ✓ |
| "more" is readable (X94-02) | `testPass94MoreLinkContrast` | 29 Dec, Pass 98: iPhone ✓ iPad ✓ |
| Transcript fills the iPad player (X94-04) | `testPass50Transcript` | 29 Dec, Pass 98: iPhone ✓ iPad ✓ |
| Hold opens a menu (X94) | `testPass94HoldOpensMenu` | 29 Dec, Pass 98: iPhone ✓ iPad ✓ |
| Backups leave the larger reader out (X94-08) | `BackupServiceTests`, `BackupRestoreTransactionTests` | 29 Dec, `10264b5`: ✓ |
| Apple's pages: Home, categories, charts, channels (X96-01) | `testPass96ApplePages`; GitHub reads the live pages every Monday (`apple-pages.yml`) | 29 Dec, Pass 98: iPhone ✓ iPad ✓ |
| Up Next, positions and played marks on two devices (X93-20) | `Pass93Tests`, `Pass54Tests`, `Pass97HistoryTests` (two libraries, one store) | 29 Dec, `10264b5`: ✓ |

## Read from the phone's own log (diagnostics 1798530877, iPhone, 23 to 29 Dec)
- **Background work:** 33 episodes finished, 12 of them in the background; the windows say what they did.
- **Headphones and speakers:** 118 changes of sound output, no crash at one.
- **Crashes:** one, 28 Dec 15:18Z on build 2ff0f7e: SwiftData's automatic save failed in Core Data at about the time the library was lost (28 Dec, HANDOFF §1z34). The library has had its own folder since Pass 96.
- **Freezes:** on 50915a3, four, 2.0 s in all, the longest 0.82 s at launch.
- **Ad reader:** 29 Dec 05:44Z it didn't open once, a minute after an update (X98-02).

## Can't be exercised here
CarPlay on a car, Picture in Picture on AirPods, the T9 over USB-C on the phone, heat over a night. Diagnostics covers the last; the others stay unverified and are said to be so.
