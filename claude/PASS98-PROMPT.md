# PodSkipper: brief for a fresh session (29 December 2026)

It is the user's request. You own the route. Read this, then `STATE.md`'s first section and HANDOFF §1z36. Limits: CLAUDE.md, and §5 of [PASS96-PROMPT](PASS96-PROMPT.md).

## How to work with the user
- **You test. The user doesn't.** No phone checklists and no "please check". [PHONE-CHECKLIST](PHONE-CHECKLIST.md) is your own test record: run its rows after you change what they cover, on both 27.3 simulators. What only a real phone shows, you read from the diagnostics exports.
- **Use every machine there is:** Kaggle accounts A, B and C (`HOME=~`, `~/.kaggle-b`, `~/.kaggle-c`), each with 30 GPU hours a week, and this Mac's GPU. Check all three with `kaggle quota` before saying time is out.
- **Stay inside PodSkipper.** Other apps are other projects; leave them out of plans and reports.
- Short, plain reports: what works now, what doesn't, one question at most.

## 1. Finish the Reader: round 2, second step
Runs unattended: `build/p95/r3drive.py` (labels on A, B and C, then windows, training, scoring) and `build/p95/mac_label.py` (the Mac's GPU, 4.4 h a full batch; `touch build/p91/hold-mac` pauses it for tests, remove it afterwards).
- Look: `tail -3 build/p95/r3drive.log build/p95/mac_label.log`. What is left: `~/Developer/pk-ml/bin/python build/p97/left.py`.
- GPU hours come back 1 Jan 19:00 EST. After a reboot start both again with the line in each header; the supervisor doesn't.
- When the log says "== round 2, second step complete": judge stu5 by the rule in `build/p91/PLAN.md` (fixed 28 Dec 17:50, not to be changed), and ship it or close the round. Then plan what comes next from the results.

## 2. The next diagnostics export (iCloud Drive/Downloads)
Read it without being asked, as soon as a new one is there. It now answers these by itself:
- **Listening history** and **Listening history last restored** (Device facts): full means about 3,450 to 3,550 played, back to 30 June 2017. If the first day is in autumn 2026, the restore file has not been read yet: the user opens Library › Statistics › Listening History › ⋯ › Restore History ›
  Restore From a File › `PodSkipper Listening History Restore.json` (iCloud Drive › PodSkipper). That is the only step that needs the user, because the app may not open iCloud Drive on its own.
- `History: from …` in the log: what a restore marked, what it left out and why.
- `The ad reader didn't open: …`: why, if it happens again (X98-02). It is tried again by itself.
- Crashes and freezes on the new build: symbolicate with `build/p93/symbolicate.sh` and fix.

## 3. After that
The open rows in [REQUEST-CATALOG](REQUEST-CATALOG.md) and [FINISH-PLAN](FINISH-PLAN.md), most useful first.

## What is settled about the history
- Full record from Apple Podcasts on the Mac: 3,628 rows, 3,626 played, 30 Jun 2017 to 17 Nov 2026. Against the live feeds 3,546 can be marked: 44 are from shows not followed, 36 are no longer in their feeds. One show has no feed any more.
- Minutes listened, ads skipped and streaks from before 28 Dec are gone: no copy exists on the phone (the 9 Oct backup holds no library), the Mac or in iCloud Drive.
- From now on: daily copies on the device and in the user's Cloudflare storage, and a check at each launch that puts a lost history back.
- The restore file is personal: iCloud Drive and `build/p97/` only, never in the repository or an IPA.
