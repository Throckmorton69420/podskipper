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

## Pass 92 (20–21 Dec 2026) — decisions while Kaggle's GPU week is spent
- **Quota:** A/B/C each used 29 of 30 GPU h by 20 Dec (the students' three chained sessions each). Next refresh Sat 26 Dec
  00:00 UTC. Students stu1/2/3 have checkpoints after session 3 and need ≈ 7 / 11 / 7 h more; the driver resumes them then.
- **Qwen4 thinking-on rematch (round 2 item 2b):** same 160 episodes, same 535 windows and why-first prompt as 15 Dec;
  only thinking on (`--reasoning-budget -1`, `enable_thinking`), max_tokens 12,288, 3 slots × 24,576 ctx (15 Dec prompts:
  median 6,461, max 13,607 tokens). Kernel `build/p92/q4think/kernel/q4think.py`, runner flags `--thinking --max-tokens
  --no-schema` (Tools/ReaderData/kaggle_teacher.py). The leftover hour of A/B/C (20 Dec 21:38, thirds of the windows) is the
  dry run: it builds and saves llama-server (`llama-b13356-sm75.tgz`, the build alone took 37 of 41 setup minutes on 18 Dec),
  probes whether the JSON grammar still lets the model think (else drops the schema), and measures thinking tokens per window
  to size the Saturday session. Collector: `build/p92/q4think/collect.sh` → SSD p92/q4think/{A,B,C}.
- **vLLM speed check: closed by size.** The smallest Qwen4-35B-A3B int4 checkpoints are 45.7 GB (AWQ) and 66.9 GB (GPTQ) vs
  32 GB on 2×T4; llama.cpp fits only because its 11.5 GB per-layer table stays in host RAM (`per_layer_token_embd=CPU`).
  vLLM would need CPU offload of ≥ 14 GB per step, slower than llama.cpp. llama.cpp stays the Kaggle server.
- **Bonsai 27B (P7, 160 eps, all regions judged, out21):** alone cost 61.39 vs pair 11.86 s/h, Δ +49.53 [36.53, 64.75],
  sens 66.4 vs 94.0; after the app's cut check Δ +2.32 [−1.61, 6.27]. Loses by the P7 rule: not a labeller or a teacher.
- **Instrument (round 2 item 4):** `sb_channels.py funnel` (build/p92/sb/funnel.txt): under Pass 58's rules only 39 podcast
  channels (1,098 videos, 410 at ≤ 15 a channel) are unused, and every select2 channel is already in a route. 39 shows on
  eval's 239 narrow the cost CI by ~7 %: not worth a fetch + transcription + judging cycle now. The 400-episode Qwen4 set is
  what resolves the fusion's cost interval. Plug-scored and English-only cost are reported with every G3 decision.
- **Round 2 item 1 decided (20 Dec 22:30; 400 eval-v9 episodes, 239 shows, every region judged: out21–22).** Qwen4 thinking
  off. Alone vs pair: Δcost +6.88 [2.34, 11.97], Δsens −5.41 [−8.53, −2.66] (worse). App-checked: Δcost −0.96 [−2.55,
  0.47]. **Fused (fuse.py +log 4) vs pair: Δcost −0.87 [−2.02, +0.17], Δsens +0.29 [−0.19, +0.96]** (heard 6.49 → 6.08, cut
  1.80 → 1.57). Amendment C §2 passes (point ≤ +0.25, upper ≤ +1.0) but the pre-written ΔSens CI lower > 0 fails: Qwen4
  (thinking off) does NOT enter the round-2 targets. Promising, unresolved: the 160-episode sensitivity gain (+1.25) shrank
  to +0.29 at 400; the cost gain held at about −0.9 s/h.
- **Thinking-on rule (fixed now, before any thinking-on answer is scored).** Rematch = the 160 (15 Dec subset), scored
  alone and fused exactly as above. (a) Alone Δcost point ≤ 0 and Δsens point ≥ 0 → run the 240 r2 episodes thinking on and
  decide on all 400 by Amendment C §2 + ΔSens CI lower > 0: pass alone → Qwen4-think labels as many corpus episodes as its
  measured speed allows; pass fused only → it reads disputed spans. (b) Otherwise, fused-160 Δcost point ≤ −1.54 (0.5 s/h
  better than thinking-off fusion's −1.04 on the same 160) → run the 240 and decide the fusion on 400 by the same rule.
  (c) Neither → Qwen4 is closed as a labeller; round 2's new information is his corrections + the acoustic edge stage if
  the edge probe supports it.
- **Round 2 item 5, audio probe at the pair's edges (20 Dec 22:10; eval v9's own audio, all 941 episodes).** Pauses from
  transcript timestamps (`build/p92/edge_gap.py`): at the pair's 1,020 wrong edges (median error 2.7 s) the true boundary's
  pause AUC is 0.68 and beats the pair's own boundary only 58 %. Pass 72's DSP frame features at every boundary
  (`edge_feats.py`, 17 min for 1,016 h) + a show-held-out GBM re-ranker over pair edge ± 4 sentences (`edge_model.py`):
  3,078 edges, 962 wrong; pause-only fixes 343 / breaks 138, edge-error seconds 4,064 → 3,736 (−8 %); **pause + audio
  fixes 346 / breaks 102, 4,064 → 3,475 (−14.5 %, ≈ −0.58 s/h of edge error)**. The audio adds over the pause. This is the
  measured case for **B (acoustic boundary stage)**: new information the text pair cannot have, cheap on the phone (vDSP).
  Next: train it on the ~2,700 non-eval SponsorBlock episodes that have audio (sb58/65/66; SponsorBlock edges are marked in
  seconds), apply it after the decoder, score eval v9 cost vs the pair by Amendment C (its own disputed regions pooled
  and judged), then port features + trees to Swift if it passes. Eval v9 is never trained on.
- **Acoustic boundary stage B — design and rule, fixed 20 Dec 22:40 before any eval-v9 number of it exists.**
  build/p92/edge_stage.py. Scorer: HistGradientBoosting trained only on the 2,140 SponsorBlock episodes outside eval
  v9 that share no show with it (321 shows; sb58/65/66 audio; SponsorBlock edges). Simulated proposals (3 per true
  edge, uniform in ±4 sentences) and offset-free features, so the scorer learns the audio, not the pair's errors. The
  pair's prior enters at apply time as logit p + λ·[stay] − μ·|move|, λ/μ cross-fitted on eval v9's own show folds
  at b = +0.25 (as b is), applied to ad/selfPromo/crossPromo cut edges at every b. Its own over-cut/missed regions
  (b −0.5…+1.0) are pooled and judged blind before scoring. **Rule:** G3a does not apply (no probability changes);
  ship when Amendment C §2 holds (Δcost ≤ +0.25 at the point, CI upper ≤ +1.0) AND the point Δcost < 0 (a stage
  that adds code must help); then port it to Swift (vDSP features + the trees) and check parity. Reported alongside:
  plug-scored cost, English-only (the transcript check finds only 2 of 941 episodes non-English, so it equals the
  full set to within noise), share of episodes meeting ≤ 10 heard and ≤ 5 cut s/h. Dry run on 298 training episodes:
  top-1 true edge 62.3 % of windows (chance 11.1 %), show-grouped CV.
- **Stage B decided 20 Dec 23:20: dropped, before fetching data or porting.** (1) The audio-only scorer trained on the
  2,140 non-eval episodes does not transfer to the pair's edges (true edge top-1 49 % in pair-centred windows vs the
  pair's own 69 %); cross-fitted λ/μ keep every edge (cost 8.24 unchanged). (2) The pair trained on every non-eval
  sb58/65/66 episode (`EXTERNAL`), so its edges there are in-sample, and a shippable stage would need new SponsorBlock
  episodes. Before paying for that, a go/no-go fit on eval's own other show folds (optimistic; never a ship gate):
  probe-style re-ranker Δcost +1.02 [+0.55, +1.58]. That exposed a mapping bug (edges indexed by first/last sentence
  overlapped, one boundary late for an edge 0.3 s into a sentence); after mapping to the time-nearest boundary, +0.34
  [−0.17, +0.90]. Re-ranker trained on EVERY edge with the true cost change per candidate as its target: **Δcost −0.07
  [−0.27, +0.10]** (margin 1 s: −0.06 [−0.13, +0.02]). Even optimistically the stage is worth ≤ 0.27 s/h (~3 %).
  The probe's edge-seconds gain (v2: 5,538 → 3,492 s on edges with a true edge within ±4) doesn't reach cost: 37 % of
  pair ad edges have no true edge within ±4, and moving outward pays show cut at 2×. Where the heard seconds are (b +0.25):
  untouched breaks 2.44 s/h (40 %), > 4 sentences from an edge 1.53 (25 %), ≤ 4 sentences 1.66 (27 %), partial
  sentences 0.54 (9 %). So 65 % is content the Reader doesn't recognise. Round 2's lever stays new label information
  for the Reader (students, targeted Qwen4, his corrections), not boundaries. Files: build/p92/edge_stage.py,
  edge_cv.py (v1), edge_cv2.py (cost target), edge_model_v2.py (probe, corrected mapping), edge_diag.py.
- **Thinking-on rematch staged 20 Dec 22:38.** Dry run (45 windows over A/B/C): schema kept and thinking on (reasoning
  in every answer), 45/45 valid JSON, all finish=stop; completion median 648 tokens (p90 1,899; thinking off: 84);
  ≈ 34 s/window per account with 3 slots; llama-server prebuilt (63 MB, removes the 37-min build). Full run = the
  remaining 490 windows ≈ 4.6 h on one account: build/p92/q4think/saturday.sh (detached) waits for 26 Dec 00:05 UTC
  and the first finished B/C student, holds that account, pushes <owner>/p92-q4-think-full (kits uploaded to B and C),
  collects, then collect → score.py check/pool → fuse.py cuts/pool q4think → "ready to judge". The rule (a/b/c) above.
- **20 Dec 23:50.** (1) Instrument growth re-checked by channel: the looser channel finder (channels-min3, 303) adds 75
  channels no route used, and they are not podcasts (non-English, gadget/comedy video channels, SPoRC name collisions;
  5 podcast titles in 8,633 videos on one bad row). The SponsorBlock podcast supply is used up (560 shows in sb58/65/66;
  the non-eval ones trained the pair, so they can't join eval). Deferral stands. (2) For rule (a)/(b): the 240 r2
  episodes thinking on (882 windows ≈ 8.3 account-h) are staged as <owner>/p92-q4-think-r2 on B (slice 0/2) and C
  (1/2), kits uploaded; push both kernels once the 160's regions are judged and the rule says (a) or (b).

## Round 1 results (from 25 Dec 2026 23:57)
- **stu1** (270,905 windows, 1 epoch, finished in session 4; `diag-stu1.json`, NBOOT 2000, vs t400+s3b PR-AUC 99.463, Sens@99.8 97.90):
  alone ΔPR −0.063 [−0.127, −0.007], Sens@99.8 97.68 → **fails G3a**; +s3b −0.010 [−0.047, +0.025], 97.87 → **fails G3a**;
  +t400+s3b **+0.007 [−0.013, +0.027]**, 97.95 → passes G3a at the point (lower bounds ≥ −0.05), so its cost path runs
  (`build/p91/g3.sh`). Its PR gain's CI includes 0: volume alone has not shown a gain ("ΔPR CI lower > 0" is round 2's volume test).
- **26 Dec 00:06 — the round-1 labels carry the teacher's false alarms (measured; before any stu2/stu3 or Qwen4 result).** Asked first whether T400's
  Kaggle fp16 labels were corrupt: no (`labelcheck.py`: 0 non-finite; `align.py`/`align2.py`: cue words peak at offset 0 for both teachers).
  But S3b and T400 dispute far more on podcasts than on eval v9: S3b-ad/T400-show 6,756 sentences beside 23,483 agreed ads in the
  sampled lab8 spans, against 298 beside 15,962 on eval v9 (one episode in three). Cause: lab8 gives each episode's span = S3b's most ad-like 120 sentences;
  where an episode has no ad that is ordinary talk, and the pair rates such talk 0.5–0.8 ad (read by hand: a blood-test question, a Swahili
  sketch, an audiobook). Those soft targets are in every student's corpus. Eval v9 (YouTube audio of 239 shows) hardly triggers it, so it can
  neither show the damage nor reward the repair. His own episodes agree in direction (show cut 4.0–4.4 s/h vs 1.0–1.3 on v9, RETHINK §3).
  Consequence for round 2, whichever rule fires: repair the doubtful spans' labels, and measure on held-out RSS episodes too (reported, never gating G3).
- **26 Dec 00:10 — held-out podcast set ("RSS set"), fixed before any reader is scored on it.** `rss_select.py`: 148 SPoRC feed episodes (118 h) of 46
  of his shows, which every training selection excluded; no cue filter, ≤ 6 a show, seed 26. `rss.py`: the app's decoder at each candidate's
  operating point (pair family b +0.25, S3b 0.00); every region any reader cuts as ad is judged blind (RUBRIC); report false-cut and
  missed seconds per hour and precision, paired against t400+s3b, episode bootstrap. It is reported with G3 and used to choose round 2's
  data; it never gates G3 (his shows only; ads no reader finds are invisible).
- **26 Dec 00:09 — leak audit corrected.** The "not an eval show" filter (plan.py, audit.py) compares "YouTube @<channel id>" with podcast
  names, so it never matched (412,473 episodes before and after). Up to 68 of eval v9's 239 channels have the same-named podcast in some training
  selection (`showleak.py`, includes chance matches such as "Breaking News!"). Episodes themselves stay protected by title + 6-gram shingles, and
  that text only ever carried model labels. G3 is therefore also computed without those channels (sensitivity check, reported).
- **26 Dec 00:35 — stu1+t400+s3b passes G3b, so it passes G3 as written** (`logs/cost-stu1trio.log`, `build/p84/decision-v9-stu1+t400+s3b.json`; its 18 new
  regions judged blind → `adj/out23.json`: 11 show, 6 ad, 1 plug): v9 cost 8.44 vs 8.47 s/h, **Δ −0.04 [−0.40, +0.31]**, ΔSens −0.07. Point ≤ +0.25 and
  upper ≤ +1.0 hold. Both halves pass at the point only: a tie in effect. Which passing candidate ships is decided after stu2/stu3 and the
  combined ensembles ("several pass → highest PR-AUC"). A trio with T400 needs a second 733 MB encoder on the phone.
- **26 Dec 00:30 — Kaggle sign-in gap.** kagglesdk 2.2.5 renews its 12 h token only 30 min after expiry, so all accounts look signed out for 30 min twice a day
  (00:23–00:53). `saturday.sh` took that for "finished" and failed; the kernel was unaffected. Replaced by `q4think/collect-full.sh` on `kwait.sh`.
- **26 Dec 00:52 — leak sensitivity (reported, not gating), stu1.** The 68 eval channels whose podcast name also occurs in the training text removed
  (486 episodes, 171 channels, NBOOT 2000, `build/p91/diag-stu1-noleak.json`; the name match includes chance hits): vs t400+s3b PR 99.470, Sens@99.8 97.92 —
  stu1 ΔPR −0.097 [−0.206, −0.016]; stu1+s3b −0.031 [−0.089, +0.019]; stu1+t400+s3b **−0.003 [−0.027, +0.022]**, Sens@99.8 97.92. The trio's
  point gain (+0.007) is not there on clean channels: read its G3 pass as a tie, not an improvement.
- **26 Dec 01:15 — stu3 (session 4 done 00:20, collected 00:57).** Point values (`diag-quick-stu3.json`; intervals follow from the driver's diag), pair PR 99.463 / Sens@99.8 97.90:
  stu3 99.359 / 97.73; stu3+s3b 99.441 / 97.91; **stu3+t400+s3b 99.467 / 98.01**; stu1+stu3+s3b 99.454 / 97.91; **stu1+stu3+t400+s3b 99.468 / 97.96**.
  No 400M student beats T400 alone; the two combinations that pass G3a's points do so by ≤ 0.005 PR. Grids for both: `logs/g3-stu3.log`.
- **26 Dec 01:30 — new-label idea tested and dropped for eval v9: ad copy repeated across shows** (`build/p95/ng.c`, `addinfo.py`; every 8-word phrase of eval v9 against 507,491
  corpus episodes, 154,763 shows, 9 min). Phrases said by ≥ 3 shows: 4.0 % of ad sentences the pair finds, 3.7 % of those it misses, 3.8 % of show sentences, 4.0 % of false
  alarms: no separation. Show-held-out model pair + repetition ΔPR −0.030 vs pair raw (pair refit alone −0.028): adds nothing. Podcast-feed check running (`podq.py`).
- **26 Dec 01:30 — stu3's G3a from the driver's diag (NBOOT 2000, `diag-stu1-stu3.json`).** vs t400+s3b: stu3 ΔPR −0.104 [−0.206, −0.026] fail; stu3+s3b −0.022 [−0.066, +0.016] fail;
  **stu3+t400+s3b +0.004 [−0.017, +0.026], Sens@99.8 98.01 (+0.11), pass**; stu1+stu3+s3b −0.009 fail; **stu1+stu3+t400+s3b +0.005 [−0.021, +0.033], +0.06, pass**; stu1+t400+s3b
  +0.008 [−0.013, +0.027], pass. stu3 trio's 12 new regions judged blind (`adj/out24.json`: 8 show, 2 ad, 1 plug, 1 mixed).
- **26 Dec 01:36 — repetition on podcast feeds** (`build/p95/podcheck.py`, the 60 blind-judged disputed runs). OTHER shows saying a phrase of the run: no separation (generic phrases). **Other
  episodes of the SAME show: ≥ 1 in 4 of 9 ad runs, 3 of 4 plug runs, 3 of 46 show runs.** Specific but only half sensitive (the corpus holds ~3 episodes a show). Free evidence for a round-2
  label model over disputed runs; not enough alone.
- **26 Dec 01:45 — window-choice bias in round 1's targets** (`build/p95/selbias.py`, 31,491 lab8 episodes, 3.50 M sentences). The window was S3b's most ad-heavy 120 sentences and S3b is half of
  its target, so S3b's false alarms are over-sampled and taught (blind check: S3b-only runs 1 ad in 26). Size: 14.1 % of sentences with target ad ≥ .5 are ones T400 calls show; 8.5 % of
  episodes hold an S3b-only run ≥ 4 sentences. Moderate, not the whole story. **Round 2 targets: on windows S3b chose, the S3b-only runs take T400's verdict** (independent of the choice).
- **26 Dec 02:05 — stu3+t400+s3b passes G3b, so G3 as written** (`logs/cost-stu3trio.log`): v9 cost 8.46 vs 8.47, **Δ −0.01 [−0.58, +0.57]**, ΔSens +0.21, cut +0.16 s/h. Again a tie.
- **26 Dec 02:20 — podcast-feed set read (reported, never gating): the readers' real weakness.** 148 held-out SPoRC feed episodes, 118 h, 142 regions any reader cuts judged blind
  (`build/p91/rss/out-1.json`; `rss.py report`), app decoder at b +0.25 (S3b 0). Show seconds wrongly cut per hour / ads missed (among those any reader found) / precision / cost:
  t400+s3b **61.4** / 1.3 / 58.7 % / 124.1 · s3b 69.8 / 2.2 / 55.3 % / 141.7 · **t400 56.6 / 0.8 / 60.8 % / 113.9** (Δ −10.2 [−21.3, +0.1]) · stu1 58.2 / 1.6 / 59.9 % / 117.9 (Δ −6.2
  [−17.8, +4.1]) · stu1+t400+s3b 60.5 / 1.3 / 59.0 % / 122.4. Eval v9's wrong-cut figure is 1.29 s/h. Judging caveat: long regions read at the edges + every 5th line.
  **Cause candidate (`rssdiag.py`): SPoRC lines are broken mid-sentence at diarised turn boundaries** ("he / 's about / to go"). Wrong cuts by share of unpunctuated lines: 0–10 % 32 s/h,
  10–30 % 40, 30–50 % 66, > 50 % 90. Unpunctuated lines: eval v9 1 %, podcast set 31 %, **training shard 7 27 %**. The app's own transcripts look like eval v9's, so the phone is
  probably not this bad, but round 1's teacher read and labelled this broken text. Test next: re-join the lines, re-score the same episodes (labels carried over by time).
- **26 Dec 02:30 — cause confirmed: broken lines, not the podcast domain.** `build/p95/rejoin.py` joins lines split at speaker-label flips (175,715 → 110,634 lines; unpunctuated 31 % → 11 %).
  S3b, same 148 episodes, scored by time (`build/p91/rss2.py report s3b J:s3b`): wrong cuts **69.6 → 19.4 s/h**, missed 2.3 → 6.6, precision 55 → 81 %, cost **141.4 → 45.3, Δ −96.1
  [−126.5, −68.3]** (3.5 s/h of new cuts not judged yet). T400, stu1 and the pair on the same text are running (`pandscar/p91-rssj-pred`).
  **Consequence.** All 508,647 stage-1/1b episodes were built by the same splitter (`sporc_sb_distill_pipeline.turn_sentences`), so round 1's teacher read damaged text and its students were
  trained on that text with those labels. Re-joined text + fresh teacher labels is new label information, not more of the same: the leading round 2 candidate. (S3b's and T400's own gold SPoRC
  episodes came through the same builder too.)
- **Round 2 rule, fixed 26 Dec 02:26 before its numbers exist (go test running: `build/p95/flip.py`, `pandscar/p91-rssj-pred`).**
  **Go** if both hold: (1) on 200 training episodes at least 15 % of the ad seconds S3b called on broken lines vanish on repaired ones (point); (2) the pair's podcast-set cost falls on
  repaired lines with the CI below 0, after new cuts are judged blind. Otherwise text repair is dropped as a lever and round 2 is new label information only.
  **What runs:** `stu4` = stu1 again (same third of the corpus, seed 1, gold corpus, T400 start, one pass, 10 % noise) with one change: lines re-joined (`rejoin.py`), relabelled by the pair on
  those lines (`build/p95/kaggle/lab9`, repairs in the kernel, no new upload), and S3b-only runs on S3b-chosen windows taking T400's verdict. So stu4 − stu1 measures the repair by itself.
  **Decide:** G3 unchanged against t400+s3b (stu4, stu4+s3b, stu4+t400+s3b). The other two thirds are repaired if stu4 alone beats stu1 alone on eval v9 PR-AUC at the point **and** on
  podcast-set cost at the point. If not, stop at one third. The gold corpus's SPoRC half stays as it is in this step, so only one thing changes; it is the next repair if stu4 wins.
  **Quota:** ~12 h labels + ~36 h training. The Qwen4 240 (rule a/b, ~8.4 h on B + C) goes first if it fires.
  **Go test (1), 02:30: passes.** 200 training episodes (shards 7, 34, 61, 88; 111 h), S3b: ad seconds per hour 82.7 on broken lines, 57.2 on repaired; 39.8 only on broken, 14.3 only on
  repaired. **48.2 % [30.2, 66.6] of the broken-text ad seconds vanish**; 22 % of episodes change by ≥ 10 s.
  **Go test (2), 02:55: passes, so round 2 text repair is GO.** Podcast set, all cuts judged blind (`rss2.py report`, 10 more regions: `outJ-1.json`). Repaired vs broken lines, pair:
  wrong cuts 61.2 → **16.0 s/h**, missed 1.6 → 7.1, precision 58.6 → 83.5 %, cost **124.0 → 39.0, Δ −85.0 [−114.1, −57.6]**. t400 alone 43.7, s3b alone 50.3, so on clean text the pair is the best teacher.
  Lost ads are 62 runs, 671 s, 531 s of it in 14 runs: long comedy host-reads and sponsor tags. End-to-end smoke on 6 episodes: lab9 → prep2 → ettin_items, line counts match.
  **Started:** labels for stu1's 31 shards, `ionisger/p95-lab9-1` (16) and `-2` (15), ~7 h each.
- **26 Dec 03:01 — checks on the podcast set.** Four pairs of its 148 episodes are reposts (or share over half their text), now counted once (144; `build/p91/rss/dups.json`), so figures above move. **Use these (144 episodes): pair 108.6 → 34.9, Δ −73.7 [−101.5, −49.1]; wrong cuts 53.5 → 14.1 s/h, missed 1.6 → 6.6, precision 59.0 → 83.6 %; on
  repaired text t400 alone 39.7, s3b alone 45.4.** The go decision is unchanged.
  Overlapping speaker turns shuffle only 0.1 % of lines (about 3 % of episodes have ≥ 1 %), here and in training: not worth a second repair. What the pair still cuts wrongly on
  repaired text (`rss2false.py`): 1,881 s, 63 % of it in 11 whole cuts of product talk that isn't an ad (QVC, a ring review, a guest's own practice), the rest around real ads.
- stu3+t400+s3b secondary (`extras.py`): plug-scored Δ +0.13 [−0.30, +0.61], English −0.01, no leaked channel −0.51 [−1.27, +0.12], share ≤10/≤5 83.2 % vs 83.3 %. A tie throughout.
- **The gold corpus has the same damage (26 Dec 03:05).** Its three SPoRC sources (patterns 707, mid 1,743, teacher-train 8,426 = 10,876 of 13,959 entries, 10,630 unique episodes, 9,657 h) have 30–32 % unpunctuated lines;
  the three SponsorBlock sources 1 %. So T400 and S3b themselves learned partly from broken text. Repair is prepared, not started (`build/p95/goldshard.py` → shard 900): it runs if stu4 wins.
- **Round 1 students on repaired podcast lines, 26 Dec 03:42 (all cuts judged blind, outJ-1…3; `rss2.py report`).** Cost (Δ vs the pair's 35.2): stu1 42.5 (+7.3 [−0.7, +18.1]); stu3 37.4 (+2.2
  [−6.6, +11.5]); stu1+t400+s3b 35.1 (−0.1 [−2.4, +1.9]); stu3+t400+s3b 35.3 (+0.1 [−2.6, +3.5]); stu1+stu3+t400+s3b 33.9 (−1.3 [−4.5, +1.5]). Ties, as on eval v9.
  **stu1 alone (42.5) is the bar stu4 must beat** (Round 2 rule).
- **Qwen4 thinking-on rematch decided, 26 Dec 03:55: (c), closed as a labeller.** 160 episodes, all 535 windows answered, 9 new regions judged blind (`adj/out25.json`), 0 unjudged.
  Alone vs pair: cost 9.72 vs 12.04, Δ −2.32 [−5.97, +0.71]; sens 93.34 vs 93.85, **Δ −0.50** [−2.41, +1.75] → (a) needs Δsens ≥ 0: fails. Fused vs pair: **Δcost −0.14** [−2.36, +2.64],
  Δsens +0.80 [+0.11, +1.84] → (b) needs ≤ −1.54: fails. The 240 are not run; their quota (~8.4 h on B + C) goes to stu4. (`build/p90/p7/report-q4think.json`.)
  Observed, not acted on: thinking on, it cuts far less show than the pair (0.41 vs 1.91 s/h) and misses more. Both CIs include 0 on 160 episodes, and the rule was fixed first.
- **26 Dec 04:09 — a trained student converts for the Neural Engine unchanged** (`build/p91/ne-student.sh`, the shipped `ne16v4` recipe): stu1 2,048 tokens, 0 below 0.99, min cos 0.9921 (T400
  0.9942), sentence min 0.999985 (`logs/ne-stu1-tok.log`). Same architecture as T400, so a trio adds T400's cost again: 0.68 s per window on the Mac, ~7.9 s per audio hour, and ~733 MB.
- **26 Dec 06:01 — Round 1 decided (`diag-stu1-stu2-stu3.json`, NBOOT 2000; reference t400+s3b PR 99.462, Sens@99.8 97.89).**
  stu2: alone ΔPR −0.131 [−0.247, −0.047], Sens 97.41; +s3b −0.039 [−0.087, +0.001], 97.72; +t400+s3b −0.010 [−0.034, +0.013], 97.85 → **all fail G3a**.
  All three: +s3b −0.017 [−0.059, +0.026], 97.89; +t400+s3b −0.005 [−0.036, +0.028], 97.95 → **both fail G3a** (ΔPR ≤ 0). No grid, pool or judging needed for them.
  Passers: stu1+t400+s3b (PR 99.470, +0.007 [−0.013, +0.027]; Δcost −0.04 [−0.40, +0.31]) and stu3+t400+s3b (99.466, +0.003; Δcost −0.01 [−0.58, +0.57]).
  **Rule (highest PR-AUC ships): R2 = stu1+t400+s3b.** It is a tie, not a measured gain: every interval includes 0. It costs a second ~733 MB reader and T400's reading time again.
  Averaging more students did not help (three + pair is below stu1 + pair): they share one teacher and its mistakes. More of the same labels is closed, as RETHINK §5 says (no ΔPR CI lower > 0).
  Ship path: app support for a second large reader (stu4 would use the same path), added from Files like T400, so the phone keeps the pair until the user adds it.
- **26 Dec 06:04 — the same tie at one fixed operating point** (`fixedb.py`, `fixedb-stu1+t400+s3b-stu3+t400+s3b.json`; the app ships one b, the gate's cross-fit picks one per fold). At +0.25 (the pair's
  shipped point and R2's 1-SE plateau centre) R2 costs 8.38 vs 8.28 s/h: **+0.11 [−0.14, +0.40]**, inside G3b; mean over b −1…+1: +0.03. Plug-scored at +0.25: +0.40 [+0.01, +0.86] (reported only).
  stu3's trio: −0.05 [−0.35, +0.22], mean −0.23. The order between the two is noise; the rule's pick (PR-AUC) stands. **R2 ships at b +0.25 as an optional second file and is described as no measured gain.**
- **26 Dec 07:10 — R2's ship path (Pass 95).** `ReaderT400B` = stu1 as ne16v4 + head, `SSD p91/readers/ReaderT400B.aar`, 733,566,541 bytes, SHA-256 `161934ee…4713a8`, b +0.25. Swift vs Python, encoder on the
  CPU: max |Δp| 6.9e-5 over 3 episodes (`logs/ne-g1-stu1.log`). App: a second slot after the larger reader; it reads only beside ReaderT400 (`NeuralReaderStore.partners`: with S3b alone stu1 failed G3a);
  the two large encoders load one after the other (`SentenceTagger.lanes`). Unit 931 / 0 failures (`p95-1`); both real archives install and blend; UI test on → removed → offered, both text sizes; device and Mac builds pass.
  PodSkipper Test (lab-bench-v95, one sample each, never gating): Basic 98 / 98 / 98 %, Hard 93 / 93 / **98** % for S3b / pair / R2 (show lines cut 7 / 7 / 0).
  **G1 passes, 26 Dec 09:19** (`ne-g1.sh stu1`, `diag-g1-stu1.json`, `g1-agreement-stu1.json`): 941 episodes on the Mac's Neural Engine, 0 non-finite windows, trio PR-AUC 99.470 on the Neural Engine and on the T4s, Sens@99.8 97.95 both;
  37 of 1,188,465 sentences change class, largest |Δp| 0.085. Code pushed as `d5412ba`; the file is in iCloud Drive › PodSkipper.
- **26 Dec 09:38 — the user's 11 test episodes (reported, never gating; `test11/compare.txt`, app's Swift reader on the Neural Engine, detector HEAD):** heard / show cut s/h: S3b 16.3 / 1.4, pair 11.9 / 0.9, R2 13.9 / 1.8.
  R2 − pair: heard +1.9 [−1.2, +7.1], cut +1.0 [−0.2, +2.9]. With b +0.25 fixed (+0.11 [−0.14, +0.40]) and plug-scored (+0.40 [+0.01, +0.86]), nothing reported favours R2 except Hard (one sample). The rule ships it as an optional file; the advice to
  the user is to leave it out. Pair − S3b on the same episodes: heard −4.3 [−14.4, +2.5], cut −0.5.
- **28 Dec 06:26 — stu4 trained (4 sessions) and scored; round 2 not decided yet (`build/p95/diag-stu4.json`, NBOOT 2000).** Reference PR 99.462, Sens@99.8 97.89. stu4 alone ΔPR −0.041 [−0.097, +0.007], 97.74 → fails G3a;
  +s3b −0.005 [−0.034, +0.024], 97.87 → fails; **+t400+s3b +0.009 [−0.008, +0.027], 97.96 → passes G3a.** stu4 alone 99.422 vs stu1 alone 99.402: the first half of the round 2 rule holds at the point.
  Left: G3b for the trio (own regions judged blind) and the podcast set for stu4 alone (bar 42.5; predictions started 28 Dec 15:23, `logs/rss2-stu4.log`).
- **28 Dec 17:05 — round 2 rule applied: GO, at the point only.** Podcast set (144 episodes, all cuts judged blind, `outJ-4.json`): stu1 42.50, **stu4 41.56 (Δ −0.94 [−13.49, +9.12])**, pair 35.19. Eval v9 PR-AUC stu4 99.422 vs stu1 99.402.
  Both halves hold at the point, so the other two thirds and the gold corpus are repaired. Neither difference is a measured gain: both intervals include 0.
- **Round 2, second step, fixed 28 Dec 17:50 before any of its numbers exist (`build/p95/r3drive.py`).** `stu5` = stu4's weights and recipe, one pass over the 62 shards stu4 never saw (repaired lines, pair labels) + the gold corpus with its SPoRC half
  (10,630 episodes) on repaired lines and pair labels read in full, and its SponsorBlock half as it was. Why from stu4: it already holds the first third, and a fresh start would cost another ~36 GPU h.
  **Decide:** G3 unchanged against t400+s3b (stu5, stu5+s3b, stu5+t400+s3b). A passer replaces the optional second reader only if its PR-AUC beats stu1+t400+s3b's at the point **and** its podcast-set cost is not above the pair's at the point.
  If no candidate passes, or the passer is again a tie, more relabelling by this pair is closed as a lever: three students of the same teacher tie with it, so the next gain needs new label information.
- **28 Dec 19:30 — stu4's trio fails G3b, so round 2's first step ships nothing** (`build/p84/decision-v9-stu4+t400+s3b.json`; its 5 new regions judged blind, `adj/out26.json`). v9 cost 8.84 vs the pair's 8.50, **Δ +0.34 [−0.48, +1.67]**; the rule asks ≤ +0.25
  at the point and ≤ +1.0 at the top. ΔSens +0.10, cut +0.25 s/h. Alone and with S3b it had already failed G3a. The optional second reader stays stu1. The "go" for the second step stands: that rule was about stu4 against stu1.
- 28 Dec 20:19 — rehearsing the gold step found that WEAK (old labels by line number) would land on the wrong re-joined lines; `r3drive.py` builds repaired text without it. Five sampled stage-1 shards have no such episodes, and the clean half keeps its lines, so nothing built so far changes.
- **29 Dec 2026 07:00 — new label information exists: the ads hosts add at download (RETHINK §4C, first real test; `build/p98/`).** Hosts add ads only for podcast apps they recognise. The same enclosure asked for without a client name often returns
  the file as uploaded, and MPEG frames outside the added ads are identical, so the difference is an exact label with no reader involved. Size-only survey of Apple's US top 60 in 19 genres (`scale.py`, 1,134 shows, no audio fetched): 1,033 answered both ways,
  **395 (38.2%) had a smaller file without a name** (median 1.65 MB, p90 6.8 MB). For 178 of the 395 that file is within 1% of a standard constant bitrate at the feed's stated length. The size gap alone doesn't prove clean: Megaphone and Acast sometimes only fill
  fewer or other ads. Full copies of 25 of the user's shows (`twocopy.py`): 10 carry added ads the plain copy lacks. Libsyn answers 400 without a name.
- **Next label route, designed 29 Dec before any of its numbers (starts only after stu5 is judged).** Labels: for each show with a clean copy, frame-exact spans from the app's own comparison (`AdFreeCopy.probe`, policy 3 only: the clean file is as long as the feed says, ±6 s).
  Train on the **downloaded** copy's transcript: added spans = ad (certain); everything else keeps the pair's label, because host-read ads are in both copies. Its value is the ads the pair misses or clips, so measure that first and cheaply:
  1. **Probe, 40 episodes from 40 shows, one per show, no show or host-feed in eval v9 or the podcast set:** the share of exact added seconds that the pair misses. Report with a bootstrap CI over shows.
  2. **Go** if the pair misses ≥ 5% of the added seconds at the point; below that these labels hold little the teacher doesn't know, and the set is kept as a test of real added ads only.
  3. On a go: scale to every qualifying chart show, transcribe on the Mac/Kaggle, fine-tune from the best student, judge by G3 unchanged.
- **29 Dec 07:15 — two copies that both carry ads are enough (`build/p98/refill.py`, full files).** For the 8 library shows without a clean copy (7 with nothing, This Past Weekend with an open end), a second download under another client name was filled differently:
  85–100% of its frames match in order and what differs are whole slots (Durag and the Deertag: all five, two of them replaced at the same length). So the exact method covers shows with no clean copy at all. Next: in the app (`AdFreeCopy`), then as labels.
- **29 Dec 07:25, before the probe's number: what it can and can't justify.** The app now finds these ads itself, to the frame, on 12 of 14 library shows, so a Reader that misses them costs the listener only where the comparison has nothing (the same ad in every answer, an old download, no network).
  The Reader's own job narrows to what is in every copy: host-read ads, plugs, promos. The go rule stands (≥ 5% of added seconds missed), but a "go" ranks behind any label source for host-read ads, and G3 on eval v9 (YouTube audio, no added ads) can't show this gain; a set of added ads has to be scored beside it.
- **29 Dec 08:55, the probe's result: GO by the 07:00 rule.** 40 chart shows, 136 added breaks, 171 min known to the frame (`build/p98/probescore.py score`, `probe/score-*.json`): the shipped pair misses **8.3% [5.6, 12.0]**, S3b alone 8.3% [6.0, 11.6]; the 400M adds nothing here. 10 of the 136 breaks are missed whole. Extra cuts were not measured: outside the added breaks nothing is labelled.
  Of the 14.1 missed minutes 3.3 have no words (music, effects: no text reader can find them), so about 6.3% can be learned. The whole misses are of one sort: mood pieces for a brand (Disney four times, Meta, a district in New Jersey) and trailers for other shows or an appeal by the publisher, none of which sound like a read.
- **What the next step is, fixed 29 Dec 09:00, before any of its data (starts when stu5 is judged):**
  1. **Test set first.** The 40 probe shows are the test set for added ads and are never trained on, nor is any show on the same feed. Number reported beside G3: missed share of the worded added seconds.
  2. **Training labels.** Other chart shows whose host adds ads: added breaks are exact positives. Lines outside them stay unlabelled (host reads sit there): the loss leaves them out, and the present labels cover them. One show gives at most 5 episodes, so no advertiser or show dominates; a recording heard in several shows counts once per show.
  3. **Decision.** G3a and G3b unchanged on eval v9 and the podcast set (Amendment C). It ships only if it also misses fewer worded added seconds than the shipped pair on the 40 shows, at the point estimate; the interval is reported, not a gate (40 shows give about ±3 points).
  4. **Where it ranks.** Behind any new source of labels for host reads: the app finds added ads itself on 12 of 14 library shows, so this gain reaches only downloads that can't be compared.
- **29 Dec 09:03, what is there to train on (`build/p98/added_list.py`, metadata only):** 96 shows in 16 genres after leaving out all 58 shows looked at for the probe, the user's and every evaluation show. Five episodes each: 480 episodes, about 390 h of audio, 34 h of added ads, 52 GB to fetch, 9.5 h to transcribe on this Mac (88 s per hour of audio).
  Weakness: 69 of the 96 are on Simplecast, so few ad sellers. Shows without a clean copy can be labelled from two answers filled with different ads (`AdSlots`, 97.7% found, nothing beyond): the survey is run again that way first, and no host may give more than half of the episodes. Nothing heavy before the labels of round 2 are done.
- **29 Dec 09:09, the second survey (`build/p98/scale2.py`, `added_pool.py` → `added-pool.json`, sizes only):** 400 of 729 other shows answer with different sizes. Together 494 shows in 19 genres (96 with a clean copy, 398 by two answers; for 36 of those only the no-name answer differs). Megaphone 29%, Simplecast 16%, Triton 15%: the one-host weakness is gone and the half cap holds. Different sizes are not yet exact breaks: each pair still has to pass the frame comparison. Two episodes a show would be about 823 h of audio, so the number of episodes is chosen when stu5 is judged, not now.
- **29 Dec 09:41, the pool holds up (`build/p98/pilot24.py`, usability rule written in the script before the run):** 23 of 24 "two answers" shows over eight ad networks give exact breaks by the frame comparison (96%, interval 80 to 99%): 71 breaks of 8 s or more, 81 min. The one miss gave the same ads both times. Limit: a break filled with the same ad in both answers stays unseen, so what lies outside the found breaks is never "show", as the 09:00 design already says. Collecting starts when stu5 is judged, as fixed on 29 Dec 07:00.
- **29 Dec, windows for the added breaks rehearsed (`build/p98/added_windows.py`):** lines at least 80% inside an exact break become "A", every other line has no label and is left out of the loss by the present trainer, unchanged. The 58 probe shows are refused; lines the pair takes for the show's own promotion get no label either. Run once on the probe transcripts for the format only (40 episodes, 222 windows, no show labels in them), and those files are deleted.
- **1 Jan 2027 23:20, order changed before any of its data: collecting starts now, not after stu5's verdict.** stu5 trains on Kaggle for about 50 GPU h (50,000 steps at stu4's 3.56 s), two days in which the Mac would stand idle. The old order kept the Mac free for round 2's labels, which are done; the go came from the probe, not from stu5.
  Nothing else moves: what stu5 is judged by, the design of 29 Dec 09:00, the 40 test shows. Only collecting and transcribing run now (`build/p98/added_get.py`, `added_tx.py`); training waits for the verdict, because it starts from the better student.
  First round: the one surveyed episode of each of the 494 shows (411 h of audio, 28 GB a copy, about 10 h to transcribe). Usable by pilot24's rule, unchanged: replaced stretches at most 40% of the download and at least one of 8 s or more. A second episode per show is decided by how many added minutes the first round gives.
- **2 Jan 2027 00:35, added ads, round 1 and the second episode.** 400 of 494 shows usable, 351 h, 1,184 added minutes (19.7 h; 29 Dec had expected 34 h from 480 episodes). Largest host 20% of the added minutes, so the half cap holds. Not usable: 87 gave the same ads both times, 5 no MP3 frames, 2 encoded anew.
  **Yes to a second episode per show** (`added_get2.py`, `added_tx.py 2`): the yield is below the estimate and the Mac is free until stu5 is trained. Hosts fill breaks at download time, so it is fetched only after round 1 is transcribed, hours later, to get other ads and not the same ones again. A random one of the feed's episodes 3–40 of 20–90 minutes; same usable rule. Then it stops: how much of round 2's ad text repeats round 1's is measured before any third.
- **2 Jan 2027 00:41, the probe of 29 Dec was measured wrongly; written before the corrected number exists.** Found while rehearsing the windows: on the first 28 training episodes the pair calls 99.6% of the added seconds an ad, far from the probe's 8.3% missed. Cause: `probescore.py` gave the detector one row per transcriber line, the app reads its own sentences (split at . ? ! and pauses over 1.2 s, `SegmentDetector.sentences`); a sentence without a row counts as show, so 3.8% of the sentences were left in, in the middle of ads the pair scores 1.00. A lab error, not the app's.
  Checked at once (`build/p98/appsents.py`): eval v9 0 of 1,188,465 sentences without a row (941 episodes), podcast set 0 of 110,634 (148): every verdict so far and stu5's instruments stand.
  The probe is run again on the app's sentences (`reprobe.sh`), and so are the predictions and windows of the added set. **Same rule as 29 Dec 07:00:** the pair misses ≥ 5% of the added seconds at the point → go on; below → the labels hold little the pair doesn't know: no second episode, no training on them, and the 400 episodes are kept as a test of real added ads.
- **2 Jan 2027 00:49, the corrected probe: still GO.** The pair misses **6.0% [3.1, 10.5]** of 171 added min (S3b 6.2%), not 8.3%; ≥ 5% at the point, so the rule says go on. Where the 10.3 missed minutes are (`probe_lines.py`): 3.4 the Reader calls show (what training can teach; 2.8% of the worded seconds [1.1, 5.4]), 3.5 the Reader calls ad and the detector leaves in, 3.4 without words. On worded seconds the pair misses 4.6%; that is the number stu6 has to beat, in place of 8.3%. So the most this training can win is small; it costs about 5 GPU h and stays behind everything in stu5's judging.
- **2 Jan 2027, a break may not run over a long wordless stretch (rule written before its eval numbers).** 2.0 of the 3.5 detector minutes are one show: Relatos de la Noche, Spanish, transcribed as US English (the app does that for every show), so nothing between two ad breaks has words; they become one 21-minute ad, which is dropped as too long. A shorter wordless stretch would be cut with the ads. Evidence for the limit: in 354 exactly known added stretches (116 episodes, `quiet.py`) the longest wordless pause inside an ad is 6.3 s, none reaches 10; outside them 97 are over 15 s. On eval v9 5 of the pair's 2,959 cuts are ads over more than 15 s without words, 2 over more than 20 (`quiet_cuts.py`).
  Change: `Tuning.quietGapSeconds` = 20 (three times the longest seen): each side of such a stretch is decoded on its own and has to be worth a break itself. **Ships if** on eval v9, pair at b +0.25 and S3b at 0.00, Δ(ads heard + 2 × show cut) ≤ +0.1 s/h at the point for both (only a handful of episodes can change, so the interval says nothing more), and the probe's missed share doesn't rise. The detector's version stays 72: the phone would read its whole library again for a rare case; new episodes get it.
  **Result 2 Jan 01:01: passes** (`quiet_report.py`; lab build v98, identical to v83b on all 941 episodes with the limit off). Pair at +0.25: cost 8.277 → 8.268, Δ −0.009 [−0.032, 0.000], 2 episodes change; S3b at 0.00: Δ +0.001 [0.000, +0.004], 3 episodes. Probe: the pair misses 6.0 → **5.0%** [2.8, 8.4], S3b 6.2 → 5.2%. Relatos: both breaks cut (102 s), and 14 s of misheard Spanish cut by mistake: a Reader trained on English can't judge a show in another language.
  For the added-ads training this moves the line: with the new detector the pair sits at the go rule's 5%. The go stands by the rule as written (the shipped pair, 6.0%), and stu6 is compared with the pair **under the new detector**. Expect little: 3.4 of the 171 minutes are the Reader's to learn.
