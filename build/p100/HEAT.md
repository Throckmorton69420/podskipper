# Why the phone got hot (31 Dec 2026)

Evidence: the three exports of 28–29 Dec (18 to 29 Dec in detail); scripts `heat.py`, `hot2.py`, `rates.py`, `unexplained.py`, output of `timings.json` in this folder.

- (Up to 19:38 on 29 Dec; with the later export it is 26: 10, 14 and 2.) 24 moves to "serious" from 18 to 29 Dec: 10 with a new episode's job in the 10 minutes before, 12 with only the player going, 2 with neither.
- The 94 off-screen re-reads by the Reader (23–27 Dec, on the charger): none was followed by a move to serious within 10 minutes. All began and ended at nominal.
- Same Reader (detector 72) since 16 Dec: about 12 s per hour of audio on screen. Off screen the same read costs 3 to 4 times the CPU-seconds (75–120 per audio hour against about 23) and takes far longer.
- In 7 of the job cases the stage could be timed: 4 transcribing (Apple's speech model), 2 measuring sound, 1 the Reader.
- New episodes begun at "fair": 5 of 10 ended at serious. Begun at nominal: 2 of 57.
- MLX and Core AI, for scale: 12 Dec shows 26,896 s of GPU time in one day; every day since 14 Dec is under 180 s.
- Not known: what heated the phone in the 12 "only playing" cases. The old log has no processor reading per period; `LoadLog` (seventh batch) adds the app's share beside the whole phone's.

## Verdict
- The Reader is not broken and is not what made the phone hot: same model since 16 Dec, seconds per episode, and its 94 long background reads never came before a hot spell.
- App fault, 10 of 24: episodes nobody asked for were begun one after another, also on a phone already warm, and mostly at the transcription stage.
- 12 of 24 with PodSkipper only playing, and 2 with neither: cause not shown by the log. Playback alone averaged 3.5% of one core on 19 Dec (357 CPU-s in 10,207 s). On 29 Dec at 18:00 the log also shows CarPlay and Bluetooth switching and no connection. An outside source is likely there, not proven.

## Fix (seventh batch)
- Work nobody asked for waits on a warm phone until it cools, or until 20 minutes after it turned warm or the last such job ended (`ProcessingPipeline.warmFor`). Of the warm spells in the log, 29 of 29 that turned hot did so within 20 minutes; 50 of 52 that cooled did too.
- The Reader takes its rests on a warm phone unless the job is one the user asked for (`ReaderPacing.refresh`).
- Stops at serious; `LoadLog` records the app's share beside the whole phone's.

## The evening of 29 Dec (export 1798694089, to 31 Dec 00:14)
- Hot (serious) on and off from 18:37 to 20:21, nominal from 20:24. In that time: no job started, no re-read, no processing window. Streaming, then from 20:01 a downloaded file, over CarPlay and Bluetooth; sync sends failing without a connection. Two jobs at 22:15 failed at the download, at nominal.
- So neither the Reader nor transcription ran that evening. Outside cause likely (car, charging, weak signal), not proven: iOS's total for 29 Dec isn't in the export yet.
- Read, not measured: `StreamEngine`, the player's tick, `NetworkStatus` and `CloudSync` have no loop that runs hard without a connection.
- 30 Dec: PodSkipper was hardly used; nominal at 23:46 and 00:14. Played 1,450 → 1,452: no history lost. The restore file still hasn't been opened.
