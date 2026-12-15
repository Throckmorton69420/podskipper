# Pass 90 — the Reader program (written 15 Dec 2026, before any Pass 90 number exists)

## Finish line
A Reader in the shipped app that:
1. **Separates best on eval v9** (941 held-out episodes, 239 shows, adjudicated labels; `build/p85/diag.py`, show-cluster
   bootstrap): ΔPR-AUC CI lower > 0 and ΔSens@Spec 99.8 > 0 against the best Reader before it, with v9 cost
   non-inferior (PREREG Amendment C), and the most influential show dropped (LOSO) still holding.
2. **Beats every on-device general model the app can run** (MLX/Core ML LLMs such as Qwen 3.5 4B, Apple Intelligence) on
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
