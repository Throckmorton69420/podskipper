# The Reader: finish round 1, settle the Qwen4 test, start round 2

Written 25 Dec 2026, 22:50 EST, by the Pass 94 session (its app work is finished and pushed). You own the Reader from here, and the route. The user starts
this brief by sending its prompt; that message is their OK for the restart in section 2.

**Finish line:** (1) the three round-1 students trained, compared with today's pair, their disputed regions judged, and G3 decided; (2) the Qwen4 thinking-on
test judged and decided by its rule (a/b/c); (3) round 2 chosen from those two results by the written plan and running unattended. If a student passes G3: its
Neural Engine packages, Swift runner, tests and IPA, then one phone check for the user. Every number from a command, notes updated, pushed.

## 1. State on 25 Dec, 22:43 EST (check it again first)
- **Kaggle, running without the Mac:** session 4 of each student, pushed 19:10 EST with a budget of 10.8 h (so until about 06:00 EST, 26 Dec):
  `throck/p91-stu2-s4` (account A), `ionisger/p91-stu3-s4` (B), `pandscar/p91-stu1-s4` (C). Last seen running 21:00. On 20 Dec they needed about
  7 (stu1), 11 (stu2) and 7 (stu3) more hours, so one may need a session 5. Checkpoints carry over.
- **Stopped on this Mac:** the supervisor, the driver and `saturday.sh`. Last signs of life: driver state 21:30, supervisor log 21:34; none by 22:01. The Mac did
  not reboot (up since 22 Dec 03:44). The Claude app started 22:36, so quitting it may have ended them, although they were started with `detach.py`. Not proven.
- `build/p91/driver-state.json` has all three students `running`, k = 4, no failures. No `build/p91/hold-*` file. `saturday.sh` never got past waiting.
- SSD mounted. Internal disk: 17 GB free.

## 2. First: restart the two scripts, once
1. Check that nothing runs already: `ps -axo pid,command | grep -E "p90/supervisor|p91/driver|saturday.sh" | grep -v grep`. Two drivers would collide.
2. `python3 -I Tools/ReaderData/detach.py build/p90/logs/supervisor.log zsh build/p90/supervisor.sh`. Within 5 minutes it restarts the driver from its dead pid
   file; don't start the driver by hand.
3. `python3 -I Tools/ReaderData/detach.py build/p92/logs/q4think-full.log zsh build/p92/q4think/saturday.sh`. It waits for the first of stu3 / stu1 to finish,
   holds that account, pushes `p92-q4-think-full` (about 4.6 h), collects and scores. It gives up on 29 Dec 00:00 UTC.
4. Confirm the driver's first STATUS line and write the new PIDs into STATE.md.
5. Find out whether quitting the Claude app ends `detach.py` jobs (test with a harmless `sleep`, not with these). If it does, make them survive it, or tell the user
   in one line to keep the app open. A Mac restart always ends them.

## 3. Then, as results arrive (rules were fixed before any result; don't change them)
- **Students** (`build/p91/logs/driver.log`, "== diag … done"; numbers in `build/p91/diag-<students>.json`): pool and judge the candidate's own disputed regions
  blind, then decide G3 by `build/p91/PLAN.md` "Amendment 16 Dec": ΔPR-AUC > 0 and ΔSens@Spec 99.8 > 0 at the point, ROC/PR CI lower ≥ −0.05; Δcost ≤ +0.25 s/h
  at the point and CI upper ≤ +1.0. Reported, never gating: plug-scored cost, English-only cost, share of episodes at ≤ 10 heard and ≤ 5 cut s/h, the user's
  11 episodes, Hard v6. Reference: the T400+S3b pair.
- **Qwen4 thinking on** (`build/p92/logs/q4think-full.log`, "== q4think-full ready to judge"): judge the new batches in `build/p84/adj` (`RUBRIC.md` there,
  `build/p92/mkout.py`), then `build/p90/p7/score.py report q4think` and `build/p90/q4/fuse.py report q4think`; decide by PLAN's "Thinking-on rule".
  (a) or (b): push `<owner>/p92-q4-think-r2` on B and C (kits uploaded, about 4.2 h each). (c): Qwen4 is closed as a labeller.
- **Round 2** (PLAN "Round 2" and "Route (17 Dec)"): a student that passes becomes the next teacher; if none passes, round 2 is new label information
  (Qwen4 on disputed spans if it passed, the user's corrections), not more of the same labels.

## 4. Don't redo (measured and closed)
Bonsai 27B as a labeller; Qwen4 with thinking off in the round-2 targets (promising at 400 episodes, but the sensitivity rule failed); vLLM (too big for 2×T4); the
acoustic boundary stage; more SponsorBlock episodes for the instrument. Evidence: `build/p91/PLAN.md` "Pass 92".

## 5. Limits
- Never touch the user's devices, their data or the signing identity. Signing files and tokens are never copied, printed or committed. No Gemma inference on this Mac.
- Pass 94's "leave the Reader's files and Kaggle alone" ends with this brief. Shipping new weights or changing what the detector finds still needs G3 first.
- Push without asking once validated: code first, then `[skip ci]` notes (memory: skip-ci-push-order, github-run-status). Leave the `D build/p75…p77` deletions and
  `.research/pass39-…md` out of commits. App code changes need `build/p93/unit.sh <tag> ALL`; if no test starts within 40 s the run is hung, so end it and retry
  (`build/p94/m2.sh`).
- `.claude/keep-working` still holds the Pass 92 block, which says everything waits for 26 Dec. Replace it with this brief's open items.

## 6. Read first
STATE.md (top and Pass 90–92), `build/p91/PLAN.md` from "Decision rule for round 1" to the end, `build/p90/READER-PLAN.md`, and memory: reader-eval-v2,
gates-match-amendment-c, no-small-sample-gates, qwen4-not-bulk-labeller, long-jobs-detach, keep-working-monitored, kaggle-dual-accounts, kaggle-stuck-queue.
**Still open in the app, all the user's:** PHONE-CHECKLIST on the `2ff0f7e` IPA, and any newer Diagnostics export.
