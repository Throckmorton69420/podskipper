# Pass 91 — students over every stage-1 episode, run unattended (15 Dec 2026, 18:30)

Finish line (unchanged, `build/p90/READER-PLAN.md`): a Reader that learns from every usable episode, separates best on
eval v9 (beats T400+S3b under Amendment C), beats every on-device general model on the same episodes, and runs in the
background on his iPhone's Neural Engine or CPU within ~2 min per audio hour.

## What limits the Reader now (measured, not assumed)
- **Compute, not episodes.** 2×T4 trains a 400M Reader at 2.17 windows/s (T400: 75,041 windows × 1.06 epochs in
  36,653 s), so one 12 h session covers ~94k windows and an account's 30 GPU h ~200k. Stage-1 holds 408,889 episodes
  ≈ 1.2 M windows (~3 per episode at 2,048 tokens). A's TPU has never left the queue; B's TPU gives the CPU image;
  account C (pandscar, added 15 Dec) is "too new to run notebooks" for now.
- **Labels.** Before today only shards 0–7 had S3b labels (and e150's); no stage-1 episode had T400's.
- Claude usage is short this week, so everything below runs without a session: `build/p91/driver.py` (Kaggle),
  `label-ne.sh` (Mac NE), `r1-data.sh` (windows), all under `build/p90/supervisor.sh`.

## Route (decisions, with the reason)
1. **Teacher = T400+S3b** (best measured; G1 passed). Labels: B's last 7.8 GPU h → T400 on shards 3–6
   (`ionisger/p91-lab7`); C → shards 1, 2, 7 once Kaggle lets it run (`push-label.sh`, retries every 30 min); the Mac's
   Neural Engine (free, ~10 s/episode, exactly G1's runner) → shard 0, then 8…74 with S3b where missing. Labelling all
   408k up front was rejected: the T4s can train on ~200k windows per account-week, so labels beyond that sit idle;
   the free NE keeps labelling ahead of the trainers instead.
2. **Students, not a new teacher run first.** Three Ettin-400M students, each started from T400's weights and trained
   on T400's gold corpus (75,041 windows) plus every pair-labelled stage-1 window (soft targets = the pair's
   log-average), with noisy-student input noise (10 % of tokens → [MASK], training only), seeds 1/2/3 on accounts
   C/A/B (`build/p91/kaggle/stu/stu.py` = `t400.py` + init, seed, noise). Each sees ~200k windows (EPOCHS sized by the
   driver), spread over chained 10.8 h sessions. Three seeds because ensembles of separately trained Readers have paid
   every time (the pair itself), and the phone budget (minutes per episode) easily holds 3×400M on the NE (~10 s).
3. **1B waits for a TPU.** A 1B's fp32 weights + AdamW state (~16 GB) do not fit a 16 GB T4 under DDP, and T4 speed
   would give it < 80k windows a week. G4 (1B on the Mac NE) runs tonight; if C's TPU probe gets a v5e-8, the 1B student
   goes there.
4. **B's GPU DAPT hedge stopped** (18:15): ~0.15B tokens of MLM, and no stage of this route uses a DAPT model.
   A's TPU DAPT stays queued (costs nothing); the driver fetches it if it ever runs.
5. **Qwen4-35B-A3B** keeps running on A's T4s (his request); the driver collects it and runs the app check; its
   disputed regions are judged in a later session, then the rule in `build/p90/q4/q4teacher.py` decides.

## Decision rule for round 1 (fixed 15 Dec 18:30, before any student number exists)
- Candidates, per finished student s: s, s+s3b, s+t400+s3b; once ≥ 2 finished: S+s3b and S+t400+s3b (S = all
  finished students); all log-averages. Reference: t400+s3b. Instrument: `build/p85/diag.py`, eval v9 (941 episodes,
  239 shows), NBOOT 2000, show-cluster bootstrap — the driver runs it the moment a student finishes.
- **G3a (separation):** ΔPR-AUC 95 % CI lower bound > 0 vs t400+s3b. Among candidates passing G3a, the highest PR-AUC
  is the R2 candidate.
- **G3b (cost, Amendment C):** R2's eval-v9 cost after its own disputed regions are pooled and judged blind — not worse
  than the pair's (Δcost CI upper < +0.5 s/h). Pass → R2 ships (NE packages, Swift runner, tests, IPA, his phone check)
  and becomes round 2's teacher (relabel, next students). Fail on both → round 2 adds data (every shard labelled since)
  and keeps the pair as teacher; the result is recorded either way.

## Runbook
- Driver: `tail build/p91/logs/driver.log` (milestones start "== "); state `build/p91/driver-state.json`.
- Labels: `tail build/p91/logs/label-ne.log`, `lab7.log` (B), `lab7-c.log` (C); windows: `r1-data.log`.
- Results: `build/p91/diag-<students>.json` and `logs/diag-<students>.log`.
- Account C sign-in: `build/p91/kaggle-c-login.sh` (done 15 Dec 18:19; token in `~/.kaggle-c`).
