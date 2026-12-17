# Pass 90 — the Reader program (written 15 Dec 2026, before any Pass 90 number exists)

## Finish line
A Reader in the shipped app that:
1. **Separates best on eval v9** (941 held-out episodes, 239 shows, adjudicated labels; `build/p85/diag.py`, show-cluster
   bootstrap): ΔPR-AUC CI lower > 0 and ΔSens@Spec 99.8 > 0 against the best Reader before it, with v9 cost
   non-inferior (PREREG Amendment C), and the most influential show dropped (LOSO) still holding.
2. **Goal (17 Dec, his full delegation):** the most accurate Reader achievable with the resources we have (Mac, three Kaggle accounts, the SSD corpus), trained on as many episodes as possible, aiming at flawless (17 Dec: his hypothetical about terabyte devices meant 'unbeatable because near-perfect', not literally benchmarking frontier models; every route decision is mine). Phone models (Qwen3.5-4B, Bonsai 27B) are a floor the Reader already clears or is being checked against (MLX/Core ML LLMs such as Qwen 3.5 4B, Apple Intelligence) on
   the same episodes (paired; memory `fair-engine-comparison`).
3. **Runs in the background on his iPhone 16 Pro** (locked, minimized, another app) on the Neural Engine or CPU, within
   ~2 min per audio hour, measured on the phone. His signing profile has no background-GPU entitlement.
4. **Learns from every usable episode**: all ~695k transcribed SPoRC episodes contribute (pretraining and/or labels),
   plus every real label, minus the eval-v9 leak audit.

## Why volume hasn't helped yet (the diagnosis that drives the plan)
None of the SPoRC transcripts carry ad labels. Every SPoRC label so far came from our own models. S4 added 47,902
episodes labelled by e150+S3b, a teacher barely above the 68M student (PR 99.445 vs 99.428). The student lost more in
distillation (−0.064 PR) than the teacher's lead, so it landed below S3b (`build/p89/RESULT-s4.md`). Extra episodes
add something only when they carry information the model doesn't already have:
- **(a) Self-supervised pretraining** on all transcripts teaches podcast language and how ad reads sound, with no labels.
- **(b) Pseudo-labels from a teacher clearly above the student.**
- **(c) A student at least as large as its teacher, trained with noise.** Noisy-student self-training is how students
  overtake their teachers; a 68M copying a 150M+68M pair cannot.
- **(d) Real labels:** his in-app corrections, SponsorBlock.

## Assets (verify at the start)
- **SPoRC:** transcripts (turns) for ~695k episodes on the SSD; the 1.12M is the catalogue. Stage 1 plans 408,889
  unused usable episodes in 75 audited shards (`build/p88/stage1/`; all 75 built). Shards 0–7 were labelled by
  e150+S3b on the Mac and shard 8 is partial (`label-mac.log`, ledger).
- **Training corpus of S3b:** 376,447 windows (student 75k + t2 96k + t4 205k), soft targets.
- **Models:**
  - Shipped: S3b (Ettin-68M), e150 (150M), T400 (Ettin-400M on e150's 75,041 windows).
  - Pair T400+S3b: ΔPR +0.070 [+0.034, +0.123] and v9 cost 8.18 vs 8.87 s/h vs S3b; passes Amendment C
    (`build/p89/RESULT-s4.md`).
  - Base weights on the SSD (`PodSkipper/models/huggingface`): Ettin 68M, 150M, 400M. The 1B is not downloaded yet.
- **Core ML 400M** (`build/p88/ane/RESULTS.md`):
  - GPU package: faithful.
  - Neural Engine fp16 package: mean token cos 0.9985 but min −0.27 (about 7 of 2,048 punctuation tokens overflow).
  - Mac Neural Engine: 7.3–10.8 s per audio hour, 1.2 GB peak.
  - Phone estimate: about ⅓ of the Mac time (A18 Pro NE rated 35 TOPS vs 11).
- **Compute:**
  - Kaggle A and B: about 30 h/week of 2×T4 and 20 h/week of TPU v5e-8 each. The TPU path is unproven: smoke
    `throck/p88-tpu1` was queued since 14 Dec.
  - The Kaggle CLI refused both accounts briefly at 10:35 on 15 Dec, then worked again; a refusal is not proof of expiry.
  - The Mac: M1 Pro, 16 GB; GPU and Neural Engine for conversion, timing and labelling; CPU for eval-v9 scoring
    (`build/p83/evalx.py`).

## Decisions (mine, with the reason)
1. **Bigger Reader, on the Neural Engine.** His time budget is minutes, and the NE is the background-safe accelerator.
   400M first, then 1B if 150M → 400M → 1B keeps paying.
2. **Ship the pair (R1) as soon as the NE 400M is faithful.** It is the only measured gain in hand, and the NE runner
   it needs is the ship path for every later, larger Reader. S3b stays the fallback while the 400M downloads (+755 MB).
3. **Make all ~695k episodes count:**
   - self-supervised domain pretraining (DAPT) of the 400M on every transcript;
   - then a stronger teacher;
   - then noisy-student training of a student at least as big as its teacher on all stage-1 episodes, iterated while
     each round gains.
4. **The TPU carries the full-corpus passes; the T4s carry fine-tuning and predictions.** One DAPT pass over ~17B tokens
   is about 4e19 FLOPs: about a day of v5e-8, against weeks of T4 quota. If the TPU can't be made to work, DAPT runs on
   a sampled subset sized to the T4 quota, and the plan says so.
5. **Real labels keep flowing:** his corrections become training data; SponsorBlock expansion is assessed after phase 4.

## Phases (run in parallel where independent)
- **P1 — NE-faithful 400M + app runner (Mac).**
  - Re-convert T400 with fp32 for the overflow-prone ops (residual adds, norms, softmax; op-selected
    `compute_precision`) or with activation scaling.
  - Gate **G1**: NE min token cos ≥ 0.99 vs PyTorch, and the NE-run pair's eval-v9 PR-AUC within 0.01 of the PyTorch pair's.
  - Then the Swift Core ML runner (NE, CPU fallback), the averaging with S3b, background scheduling, unit tests,
    simulator check and phone timing.
- **P2 — ship R1 (the pair).** IPA, then his phone acceptance (background, locked screen, timing).
- **P3 — DAPT (Kaggle TPU; T4 fallback).**
  - Prove the TPU path: smoke, then parity of logits against the T4 within 1e-2.
  - MLM-continue Ettin-400M on all SPoRC transcripts except eval-v9 shows and episodes (leak audit). Probe first at about
    2B tokens.
  - Gate **G2**: the DAPT-400M, fine-tuned exactly as T400 (`items-2048-student.npz`), against T400 gives ΔPR CI lower
    > 0. If G2 fails at the probe, DAPT stops, the budget moves to P4/P5 with T400+S3b as teacher, and the reason is recorded.
- **P4 — teacher v2.** The DAPT-400M (or T400 if G2 fails), fine-tuned on S3b's full 376k-window corpus plus real
  labels, ensembled with S3b/T400. It becomes the labeller only if it separates above T400+S3b (CI lower > 0).
- **P5 — noisy student over everything.**
  - Label all 408,889 stage-1 episodes, then the rest of the ~695k after the leak audit, with the best labeller (TPU
    inference, or the Mac NE/GPU).
  - Train R2 = 400M (DAPT init) on the base corpus plus all pseudo-labels, with noise: dropout, 10–15 % token masking,
    random window offsets.
  - Gate **G3** (Amendment C vs the best Reader so far). If R2 passes, it becomes the next teacher (R3), repeating while
    each round passes G3.
- **P6 — scale.** Ettin-1B through P3–P5 if the 400M rounds keep gaining.
  - Gate **G4**: Mac NE ≤ 1.5 s per 2,048-token window, i.e. well under 2 min per audio hour on the phone.
- **P7 — beat the generalists.**
  - Run the app's general-model paths (its own prompts) on a fixed, show-stratified eval-v9 subset of at least 150
    episodes, paired with the Reader on the same episodes.
  - Run them on Kaggle T4 or on Mac MLX for ≤ 4B; never Gemma on this Mac.
  - The finish line needs the Reader ≥ every one.
- **P8 — ship each Reader that passes.** float16 export, Swift parity, unit + UI tests, IPA, phone timing, his acceptance.

## Instruments and rules (unchanged unless a flaw is shown)
- **Separation:** `diag.py` (NBOOT 2000), reference = the best Reader before the candidate.
- **Cost:** eval v9 cross-fitted, after the candidate's own disputed regions are pooled (`pool_v9.py extend`) and judged
  blind under `build/p84/adj/RUBRIC.md`.
- His 11 episodes are reported only.
- Eval-v9 episodes and shows are never trained on.

## Log (decisions and measurements as they land)
- **15 Dec — corpus is smaller than written above.** SPoRC turns hold 701,630 episodes, ~4.39B Whisper tokens = 5.14B
  Ettin tokens (not ~17B). After the leak audit (`build/p90/p3/dapt_corpus.py`: eval-v9 titles 933, eval shows 239,
  his shows 16, P76 val shows 46, 6-gram eval-content overlap 1, non-English 2, <64 tokens 2,445) the DAPT corpus is
  699,150 episodes in 2,511,700 windows of 2,048: bucket a (blake2b(eid) % 4 == 0) 629,142 windows / 1.29B tokens for the
  probe, bucket b 1,882,558 windows / 3.85B tokens the rest. A full pass is ~3e18 FLOPs: ~2 h of v5e-8 at 30 % MFU, so the probe and
  the full pass both fit one week's TPU quota on A.
- **15 Dec — P1 NE fix.** T400's residual stream carries "massive activations" (~35k on [SEP]/punctuation, layers 18–27,
  `build/p90/p1/actdiag-t400.jsonl`); fp16 overflowed in two places: LayerNorm variance (x² ~1e9) and the MLP's Wo
  accumulation at layer 17 (out 34,428). `convert_ne.py` (generated by `make_convert_ne.py`): residual scaled by 1/4,
  per-token max-division before the native layer_norm where the calibrated input max > 128, and each MLP's up-projection
  divided by a calibrated power of two (target 512) and multiplied back after Wo. Package `ne16v4` (755 MB): NE min token
  cos 0.99416 on the reference window, 0 tokens < 0.99 (was 1,210); 0.68 s/window on the Mac NE (~7.9 s per audio hour),
  1.2 GB peak, 343 s first compile. G1's eval-v9 half runs as `build/p90/p1/g1.sh`.
- **15 Dec — the app's runner.** `NeuralReaderEncoder` (Core ML, NE then CPU) + `NeuralReaderStore` + PSTG reader files
  with `encoder: coreml` (head + tokenizer only, `export_neural_reader.py`). Several ModernBERT readers blend as their mean
  log-probability, then the neural reader's `show_bias` (+0.25) — the pair exactly as scored. Swift vs Python with the
  encoder on the CPU: T400 alone max |Δp| 6.5e-5 over 3 episodes; the pair 1.8e-5 (`swift_parity.py`). A reader is used
  only after a foreground load has compiled it (`.ready`), so no background reading triggers the NE compile.
- **15 Dec — delivery: one pinned archive added from Files.** The 733 MB reader can't ride in the IPA, and CLAUDE.md
  keeps model files out of the repository, so no orphan branch; GitHub releases/Hugging Face/R2 need credentials only
  he holds. So: `ReaderT400.aar` (Apple Archive, lzfse) in his iCloud Drive; Settings ▸ "Add Larger Ad Reader…" copies it
  in while hashing, unpacks only an archive whose SHA-256 and size are pinned in `NeuralReaderPackage.known`, then gets it
  ready in the foreground (HeavyWorkCoordinator `.preparation`). S3b alone reads until then. Simulator: real archive
  installs in 2.4 s and prepares.
- **15 Dec — Kaggle.** B's TPU kernels run on the CPU image (TPU quota 0.00 h on B, even with the TPU docker image), so B
  only smoke-tests code; A is the TPU route and queues for capacity. The combined `p90-dapt` kernel (setup → parity →
  sizing → DAPT on bucket a, 8.4 h budget) replaces separate smokes so one TPU start buys the probe. Setup pins torch to
  torch_xla's version and drops torchvision/torchaudio (their ABI breaks transformers' import after the pin).
- **15 Dec — G2 redesigned as a same-pipeline comparison.** T400's fine-tune was 9,939 steps at global batch 8 on 2×T4
  (11 h, `build/p85/t400out/throck/t400.json`); one more such run for the DAPT init would eat most of a week's T4 quota
  and still differ from T400 in hardware and numerics. `build/p90/kaggle/ft/ft.py` reproduces T400's recipe on the TPU
  (the dataset's own tagger.py model code; the same loss written with masked sums instead of boolean indexing; every
  window padded to 2,048 tokens / 1,280 rows, one per chip, 8 chips = batch 8; bf16 encoder, fp32 pooling and loss) and
  runs **base** (Ettin-400M) then **dapt** (p90-dapt's output) in one session, each predicting the 941 eval episodes.
  G2 = dapt vs base from the same pipeline (diag.py, ΔPR CI lower > 0); base vs T400 checks the port (expected within
  noise). CPU smokes on B (Ettin-17M) pass for both kernels: DAPT trains, holds out, writes both checkpoints;
  the fine-tune trains, predicts every sentence of 3 episodes. The first A push would have crashed: its save_pretrained on
  XLA tensors would have failed at the pre-decay checkpoint (fixed: CPU copies), so A was re-queued with the fix.
- **15 Dec — P4/P5 inputs staged on A.** `ft.py` takes runs as `name:init:corpus:steps`; corpus `s3b` merges S3b's
  376,447 windows exactly as its kernel did (student + t2 with e150 soft overrides + six t4 parts; B smoke: counts match).
  A already held `throck/p85-s3b-data` (14 Dec). The 408,889 audited stage-1 episodes (75 shards, 25 GB) upload to
  `throck/p90-stage1` for TPU labelling by whichever teacher P4 crowns.
- **15 Dec 16:00 — G1 PASSES; R1 shipped.** Eval v9 (941 eps, NBOOT 2000, `build/p90/p1/diag-g1.json`): t400ne+s3b
  PR-AUC 99.501 = t400+s3b 99.501 (ΔPR −0.000 [−0.000, +0.000]); Sens@Spec 99.0/99.5/99.8 99.02/98.60/98.00 both;
  S3b 99.430 and 97.70. Agreement (`g1-agreement.json`): 0 non-finite windows, max |Δp| 0.073, 50 argmax flips over
  1,188,465 sentences (4.2e-5). Mac NE 10.4 s/episode while other work ran. Code 519dc8c pushed (IPA run 49646301051 ✓);
  `ReaderT400.aar` copied to his iCloud Drive › PodSkipper. Phone acceptance (background, locked, timing) is his step.
- **15 Dec 16:50 — P7 started; R1 row fixed (8c98fdb).** Generalist subset: 160 eval-v9 episodes, one per show
  (seed 90; `build/p90/p7/subset.json`, 161 audio h). Qwen 3.5 4B through the app's current MLX read path; 120 s per
  audio hour. Scoring decision: eval-v9 cost (heard + 2×cut, s/h) on the same 160 episodes, the generalist's cuts after
  the app's own check vs the pair at its cross-fitted operating point, its new disputed regions judged blind first —
  PR-AUC needs per-sentence scores, which a generalist does not give.
- **15 Dec 17:10 — P5 labeller ready.** `ft.py` LABEL=name:corpus:checkpoint labels every stage-1 shard on the TPU:
  4 windows per call at one fixed shape ([4, 2048] ids, 1,280 rows), centre window per sentence, chips take every 8th
  shard → `t6-<name>-k<g>.npz` (have_labels.py's contract). B smoke (17M, CPU): 20 episodes, 115 windows, one shape,
  every sentence covered, rows sum to 1. Estimate on A: 408,889 episodes ≈ 2.35 M windows ≈ 1.5–2 h of v5e-8.
  Stage-1 data on A: `throck/p90-stage1`. P7 scorer `build/p90/p7/score.py` (app check rebuilt from today's sources;
  Reader's operating point cross-fitted on all 941, subset rows taken); dry run of the Reader side works.
- **15 Dec 17:25 — DAPT hedge on B's GPUs (decision).** A's TPU has queued 3.5 h (it once queued > 24 h) and B's GPU
  week (9.3 h) was idle, so `daptgpu.py` runs the same DAPT recipe on 2×T4 (DDP, fp16 + scaler, per-GPU batch sized
  on GPU 0, total steps set from the measured step time so the WSD decay ends inside 8.3 h). Expect ~0.2–0.4B tokens vs
  the TPU's 1.29B. Whichever DAPT model exists first goes into G2 (base vs dapt in the same `ft.py` pipeline); if both
  exist, both are fine-tuned and the token count's effect is measured, not assumed. Mac CPU smoke (gloo, 17M) passed.
  Kernel `ionisger/p90-dapt-gpu` RUNNING 17:21. Ettin-1B downloaded to the SSD; G4 (1B on the Neural Engine, ≤ 1.5 s
  per window) queued behind P7 (`build/p90/p6/g4.sh`).
- **15 Dec 17:35 — P7 set fixed (decision).** The finish line needs the Reader ahead of every general model the app can
  run, so the generalists are the strongest of each kind in the catalogue, read through the app's own MLX path on the
  same 160 episodes, one after another on the Mac (one heavy job at a time): Qwen 3.5 4B (running), then G4, then
  Qwen 3.5 4B Instruct 6-bit (his export's best small model: Hard 99 % vs the Reader's 97 %; `listenerEdges` rules),
  then Bonsai 27B 1-bit (the largest; lean rules, 3,000-token stretches, as `ModelPromptPlan` gives it). Gemma models
  are never run on this Mac; the Gemma 4 entries were weaker in his export (E2B Hard 64 %). Chains:
  `build/p90/p7/after-g4.sh`, `after-ins.sh`; logs `build/p90/logs/p7-*.log`.
- **15 Dec 17:45 — P7 preview (24 of 160 episodes, regions not yet judged; indicative only).** Cost s/h: pair 12.45,
  S3b 22.14, Qwen 3.5 4B alone 32.03 (Δ vs pair +19.6 [+2.5, +39.5]), after the app's check 19.99 (+7.5 [−0.6, +17.0]).
  The scorer runs end to end (`PREVIEW=<teacher> score.py check|report`). B's GPU DAPT v1 ran out of GPU memory at its
  first DDP step (the batch probe's 1.8 GB stayed on GPU 0; DDP buckets on top of bs 8's 9.5 GB): probes now run in
  child processes, sizes need ≤ 11.5 GB alone, DDP shares gradient buckets. Measured T4 speed ~2,800 tokens/s per GPU,
  so a session gives ~0.15B DAPT tokens (12 % of the corpus) — a hedge only; the TPU run remains the real P3. v2 pushed.
- **15 Dec 17:55 — Gemma in P7 (decision).** The app reads Gemma with grammar-constrained JSON, its own token biases and
  Gemma's turn markers; on a T4 that path can only be approximated (another engine, bf16, another grammar library), and
  Gemma is never run on this Mac. So Gemma is read on Kaggle only if the best of Qwen 4B / 4B Instruct / Bonsai 27B
  comes within the confidence interval of the Reader; otherwise the comparison set stands, with this reason recorded.
- **15 Dec 18:05 — P7 regions judged as they come.** Preview pool for the 4B's first 28 episodes: +10 regions
  (9 show-cut, 1 ad-missed; batch15 → out15, judged blind under RUBRIC: 2 ad, 1 mixed, 7 show). Re-scored (28 eps, all
  regions judged): pair 20.47, S3b 30.13, 4B alone 50.25 (Δ vs pair +29.8 [+8.4, +54.7]), 4B checked 25.50
  (+5.0 [−1.1, +11.9]). The full run adds only regions not already judged.
- **15 Dec 18:00 — Qwen4-35B-A3B as a teacher candidate (his question; decision and rule written before any number).**
  Until now Pass 90's labellers were the Reader family only (T400+S3b, then teacher v2 = a DAPT-400M): every LLM
  measured as a teacher lost to the Reader (Qwen3.8 27B: 83.0 through the app's check vs 91.6, Pass 65; Qwen 3.5 4B
  64.5), so none was allowed to label. Qwen4-35B-A3B (released ~8 Dec: 35B MoE, 3B active, + a 20B n-gram table) is
  newer and larger than any teacher tried, so it is measured on the P7 instrument (the same 160 eval-v9 episodes) with
  Pass 66's why-first prompt: unsloth UD-Q4_K_XL GGUF on account A's 2×T4 (llama.cpp b13356; main weights 24.7 GB over
  both GPUs, n-gram table `per_layer_token_embd` pinned to host RAM), 535 windows, thinking off. Kernel
  `throck/p90-q4-teacher`, data `throck/p90-q4-batch`, code `build/p90/q4/q4teacher.py`. Rule (in that file): alone
  beats the pair (Δcost CI upper < 0) → it labels P5; else a fusion with the pair beats the pair → the fusion labels;
  else it labels nothing. It can't run on his phone, so it is a teacher only, never the shipped Reader.
- **15 Dec 18:30 — Pass 91: round 1 runs unattended (his direction: usage is scarce; use the ~million episodes; 1B as
  needed).** Compute is the limit (2×T4 = 2.17 windows/s ≈ 200k windows per account-week; A's TPU never scheduled; B's
  TPU = CPU image). Route in `build/p91/PLAN.md`: the pair labels stage-1 (B's T4s shards 3–6, account C 1/2/7 once
  Kaggle lets it run, the Mac NE 0 and 8…74), windows are built as labels land, three 400M students (T400 init, noisy,
  seeds 1–3) train on C/A/B, and `build/p91/driver.py` scores every ensemble on eval v9 against the pair by the rule
  fixed there. B's GPU DAPT was stopped (no stage uses it). 1B waits for a TPU (fp32 AdamW does not fit a T4).

- **15 Dec 21:20 — P7 (generalists) + G4 + Qwen4.** Same 160 eval-v9 episodes, every disputed region judged blind
  (build/p84/adj/out17–19, not committed: transcript text), Amendment C cost, show-cluster bootstrap
  (`build/p90/p7/report-*.json`):
  - Qwen3.5-4B (MLX on the Mac GPU, the app's on-device generalist): alone vs T400+S3b Δcost **+16.27 s/h [10.41,
    23.04]**, Δsens −8.07 [−12.0, −4.26] → the Reader beats it clearly. With the app's cut check (which vetoes on the
    Reader's show probabilities) +0.81 [−2.55, 4.15].
  - Qwen4-35B-A3B (teacher candidate, A's 2×T4, 29.5 s/episode): alone +5.02 [−1.2, 11.27]; fused with the pair
    (`q4/fuse.py`) −1.04 [−3.40, 1.36], Δsens +1.25 [0.13, 2.75] → labels nothing (q4teacher.py rule).
  - G4 (Ettin-1B as an NE-faithful Core ML package, convert_ne.py): **fails** — 0 of 1,724 ops placed on the Neural
    Engine (1.96 GB package; the planner put all of it on the CPU), 9.32 s per 2,048-token window, min cos 0.9971.
    A 1B on the phone needs a split (chunked) package before it can be a candidate; decided after round 1.
  - Still reading: Qwen3.5-4B Instruct (`logs/p7-q35-4b-ins.log`), then Bonsai 27B (`logs/p7-bonsai-27b.log`).
