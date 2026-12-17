# Pass 91 — students over every stage-1 episode, run unattended (15 Dec 2026, 18:30)

Finish line (unchanged, `build/p90/READER-PLAN.md`): a Reader that learns from every usable episode, separates best on
eval v9 (beats T400+S3b under Amendment C), aims at the most accurate Reader achievable with the resources we have (Mac, three Kaggle accounts, the SSD corpus), trained on as many episodes as possible, aiming at flawless (17 Dec: his hypothetical about terabyte devices meant 'unbeatable because near-perfect', not literally benchmarking frontier models; every route decision is mine), and runs in the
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

## Pass 91b — the whole corpus, not shards 0–7 (15 Dec 18:50; supersedes route items 1–2 where they differ)
**Accounting** (`build/p88/stage1/plan.py`, live counts): 701,630 SPoRC episodes have transcripts on the SSD.
78,517 have < 40 sentences (under ~3 min: trailers, clips; audit.py's floor), 2 are not English, 613 are his shows
(kept for his report), and eval-v9 shows never train. That leaves 622,782: 110,928 already trained on (Passes 66–86),
408,889 in stage 1 (shards 0–74) and 102,965 in stage 1b (shards 75–92, `SEL=selection-6.json`: the < 10 min,
< 80-sentence, > 4 h and over-cap episodes stage 1 had filtered out; `build/p91/build-1b.sh`). Every one gets labels.

**Labels = T400+S3b, one window per episode** (`build/p91/kaggle/lab8/lab8.py`). Measured on 9,000 stage-1 episodes'
S3b labels: 79 % have a sentence S3b calls ad/promo ≥ 0.5, so screening whole episodes saves nothing. Instead S3b reads
every episode in full and T400 reads one 120-sentence span (≈ one 2,048-token window): the most ad-heavy one, or a
seeded one when S3b sees no ad. Cost ≈ S3b + a third of T400 per episode. Shards the Mac NE (`label-ne.sh`, now 74
downwards) or B's lab7 label in full keep every window. The driver gives the next shards in plan order to whichever
account is free (A, B, C), sized to finish inside one session; `r1-data.sh` turns each labelled shard into windows.

**Students** = three Ettin-400M (stu1/2/3 on C/A/B), each on a third of the shards (g % 3) plus T400's gold corpus,
one pass, capped at 400k windows, chained sessions; they start once every shard is labelled (or 23 Dec).

**Qwen4-35B-A3B is not the bulk labeller** — two measured reasons, not caution: (1) accuracy: the largest general
LLM checked so far (27B) scored 83.0 against the Reader's 91.6 on the app check, and the Reader's teacher pair is at
PR-AUC 99.5 on eval v9; students copy their teacher's mistakes, so labels from a weaker model make the Reader worse
(north star: pseudo-labels only from a teacher clearly better). (2) cost: its 160-episode measurement is budgeted at up
to 10.5 h of A's 2×T4; at even 30 s an episode, 512k episodes would need ~4,300 T4-hours ≈ a year of all three
accounts. Its measurement finishes tonight; if it beats the pair under `build/p90/q4/q4teacher.py`'s rule, it
labels the episodes where S3b and T400 disagree most (what the quota allows) and its spans enter the students' targets
through `build/p90/q4/fuse.py`.

**Budget** (measured 16 Dec 00:48 on lab8-1: 0.62–0.68 s/episode/GPU = 0.33 s/episode a session, 0.57 h a shard, 73 %
of episodes flagged): labels ≈ 47 session-hours for all 508,647 stage-1/1b episodes (sessions now take ~17 shards); students ≈ 3 × 36 h. Quota: ~40 h left this week (C 30, A after Qwen4, B after lab7), 90 h a week from
19 Dec 00:00 UTC. Labels finish ~21–22 Dec, students ~28–30 Dec. A TPU slot (C's probe is queued) would cut the
student time ~10×, and is the only place a 1B can train.

**Results, 15 Dec 20:40.** Qwen4 (160 eval-v9 episodes, every disputed region judged blind: build/p84/adj/out17–18):
alone vs the pair Δcost +5.02 s/h [−1.2, 11.27], Δsens −3.86 [−8.02, 0.15]; fused (`fuse.py`) vs the pair Δcost −1.04
[−3.40, 1.36], Δsens +1.25 [0.13, 2.75]. Neither CI upper bound is < 0, so by the rule it labels nothing. (The fusion
finds more ads but cuts more show; a bigger instrument could resolve it, but each 160 episodes costs 1.3 h of 2×T4 and
the corpus labels and students come first.) Speed: 29.5 s per episode (4,714 s for 160 on 2×T4) → 512k episodes
≈ 4,200 T4-hours. **TPU: none of the three accounts gets one through the API** (C's TpuV5E8 session ran on a 4-CPU
image, as B's did; A's queues forever). So the 1B route, if round 1 shows capacity is what limits the students and G4
shows the phone runs a 1B in budget, is 2×T4 with FSDP + 8-bit Adam (~10 GB of weights/grads/states sharded over
two 16 GB cards; ~0.9 windows/s), decided after the round-1 scores.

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

## Amendment 16 Dec 2026 17:30 (before any student exists or is scored) — G3 restored to his Amendment C
G3a/G3b above were stricter than his pre-registered PREREG Amendment C (build/p85/PREREG.md, 9 Dec); a student equal to
the pair would fail G3b from noise. Replaced, word for word from Amendment C, reference t400+s3b:
- **G3a (§1, superiority in separation):** ΔPR-AUC > 0 and ΔSens@Spec 99.8 > 0 at the point; ROC/PR CI lower ≥ −0.05.
- **G3b (§2, non-inferior cost):** v9 cross-fitted Δcost ≤ +0.25 s/h at the point and 95 % CI upper ≤ +1.0 s/h, after the
  candidate's own disputed regions are pooled and judged blind. Several pass → highest PR-AUC ships.
- Reported, never gating: plug-scored cost (S counted as ad), English-only cost, share of episodes meeting ≤ 10 heard
  and ≤ 5 cut s/h, his 11 episodes, Hard v6.
**Round 2 (fixed now, build/p91/RETHINK.md §5).** (1) Qwen4 fusion on 240 more eval-v9 episodes (400 with the first 160),
regions judged blind, decided by Amendment C §2 plus ΔSens CI lower > 0; pass → Qwen4 reads the disputed spans (S3b and
T400 disagree, or pair ad probability 0.2–0.8) of as many stage-1/1b episodes as the quota allows, fused by fuse.py's
+log 4 rule into the round-2 targets. (2) If a round-1 student passes G3 with ΔPR CI lower > 0, volume still helps:
round 2 adds the newly labelled shards and the chunked-1B work starts; if none passes, round 2 is new information only
(the fusion, his corrections, SponsorBlock-matched episodes), not more of the same labels. (2b, 17 Dec, his intent: Qwen4 labels the corpus) Fairness check first: the 15 Dec run had
thinking OFF, 400-line windows and the older teachers' prompt; rerun the same 160 with thinking on, and measure vLLM batching
on 2×T4 — if Qwen4 then beats the pair alone under Amendment C, it labels as many episodes as its speed allows. (3) Audio probe on his
library (pause/loudness/music at the pair's edges vs his corrected edges) before any acoustic stage is built.

## Route (17 Dec 2026 14:00, his full delegation: "most accurate Reader from the resources we have, on as many episodes as possible")
- **Labeller = the best measured one, not the biggest.** On eval v9 the T400+S3b pair finds 94.1 % of ad time vs Qwen4-35B
  alone 90.2 %, and labels an episode ~90× faster. Round 1 (running unattended): the pair labels all 508,647 stage-1/1b
  episodes, three 400M students train on them, Amendment C decides.
- **SponsorBlock is not a volume route.** The dump yields ~1.8k trustworthy podcast episodes under Pass 58 rules (route 1
  fetched/transcribed 1,618 in Nov; they are in the gold corpus). Its best use now is the *instrument*: more real-labelled
  test episodes narrow the cost intervals (±0.6–1.1 s/h on 941). Next session: count what a relaxed rule adds to eval.
- **Round 2 order** (next session, after the 21 Dec usage reset): (1) Qwen4 fair rematch on the 160 (thinking on; vLLM
  batching speed); (2) fusion retest on 240 more (prepared); (3) students' G3 → if a student beats the pair, it becomes the
  next teacher (relabel the corpus, iterate) and the chunked 1B starts; if not, new information goes into the labels
  (Qwen4 on disputed spans, his corrections) rather than more of the same; (4) audio probe at edges.

## Runbook
- Driver: `tail build/p91/logs/driver.log` (milestones start "== "); state `build/p91/driver-state.json`.
- Labels: `tail build/p91/logs/label-ne.log`, `lab7.log` (B), `lab7-c.log` (C); windows: `r1-data.log`.
- Results: `build/p91/diag-<students>.json` and `logs/diag-<students>.log`.
- Account C sign-in: `build/p91/kaggle-c-login.sh` (done 15 Dec 18:19; token in `~/.kaggle-c`).
