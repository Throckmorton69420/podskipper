# Pass 78 — rescuing the Ettin-68M run (30 Nov 2026, written before any Pass 78 scoring)

The experiment is unchanged: Pass 77 Track 2 as pre-registered (`build/p77/architecture-decision.md` §4 + addendum):
same corpus (Gate L env, 2,837 train episodes = 3,133 minus Pass 76's 46 val shows), same recipe (Ettin-68M,
MAXLEN 2,048, one epoch, seed 13, LR 5e-5 / head 1e-3, PROMO_W 2, PU, WEAK_OVER_SHOW, warm-up 6 %, linear decay,
fp32), same scorer (`build/p77/ettin_score.py`: val-only b_show → clean + p67 once; C1/C2 bars). Pass 78 changes how it
runs, not what it measures.

## 1. Why Pass 77's run stalled (measured, not guessed)
- PID 26401 died between 18:23 and 19:31 after step 600 with no error line (trap cleared the lock). Step time doubled
  each 200 steps (333 s → +641 → +1,361).
- Probe A (fp16 autocast, padded shapes, `empty_cache`; 100 real shuffled steps) — `footprint` of the training process:
  **14 GB on a 16 GB Mac**: 8.9 GB MPS (dense 2,048 × 2,048 attention in all 19 layers, batch 2) + **~5.4 GB Python heap**
  (the corpus: 1.75 GB loaded, 5.0 GB once windows are built — ~3.5 M per-sentence objects; clearing the episodes only
  got it to 4.1 GB: fragmentation). Swap 4.7 → 9.4 GiB in 5 min. Cause = memory, not shapes or fp32.
- A further ~0.4 s/step of host overhead: the PU loss mask written into an MPS tensor one sentence at a time.
- Encoder alone (fwd+bwd, MPS, fp32): 0.636 s per 2,048-token window vs 0.412 s for 4 × 512 — attention is ~35 %.

## 2. Probes (`build/p78/probe-{A..F}.json`, same seed and first 60–100 real batches as the run)
| probe | config | s/step (10-step intervals) | trend last/first ¼ | MPS driver peak | process peak | swap | ETA |
|---|---|---|---|---|---|---|---|
| A | fp16, batch 2 | 2.0–2.5 | 0.89 | 8.97 GiB | ~14 GB | 4.7 → 9.4 | 10 h |
| B | A + grad-ckpt + LEAN | 2.64–2.94 | 1.03 | 3.16 | 8.2 | 5.9 → 5.2 | 13.6 h |
| C | fp32, 1 × 2 accum, LEAN | 1.68–2.25 | 1.07 | 7.11 | 12.0 | 5.1 → 9.4 | 8.8 h |
| D | C from packed window cache, CPU PU mask | 1.55–1.74 | 1.10* | 7.11 | 8.8 | 5.4 → 6.3 | 7.9 h |
| **E** | **D + exact banded local attention** | **1.24–1.31** | **1.04*** | **5.17** | **7.0** | **5.7 → 5.5** | **6.3 h** |
| F | E with batch 2 (no accum) | 1.19–1.26 | 1.08 | 7.18 | 8.7 | 5.5 → 6.6 | 6.0 h |
\* the last interval contains a full checkpoint write (819 MB, 1.1–1.7 s). Step-10 loss identical across C/D/E (0.4469).

**Chosen: E.** Flat step time, ~5 GB of headroom, swap not growing. F is 5 % faster but grows swap 1.1 GiB in 2 min.

## 3. What changed (all in `Tools/DetectionLab/tagger.py`, env-gated, defaults train bit-identically to Pass 77)
- **Packed window cache** (`ITEMS_CACHE`, `build/p78/ettin_items.py`): windows built once in their own process → one
  1.05 GB `.npz` on the SSD (35,198 windows, 70.4 M tokens — the same 35,198 as Pass 77); the training process loads
  only flat arrays. Refuses a cache built under other settings.
- **Exact banded local attention** (`ATTN=banded`): ModernBERT's sliding layers (|q − k| ≤ 64) as 64-token query blocks
  over their 192-key neighbourhood, band mask gathered from the model's own dense mask. Same function: hidden states and
  logits within 2× of stock SDPA-vs-eager fp32 noise, encoder gradient 1.5e-4 relative L2 (SDPA vs eager 5e-5).
  Ettin's inference in scoring and any Swift port compute the same local attention either way.
- **Survivability:** resumable checkpoint every 500 steps (model, AdamW, scheduler, order, position, RNG; atomic
  rename; removed at the end; refuses a foreign checkpoint); launcher auto-resumes up to 3 times and kills an attempt
  whose log is silent for 40 min (the Pass 77 failure mode); MPS watermarks 0.8/0.6 (fail loudly rather than swap);
  `empty_cache` every 50 steps; padded shape buckets (TPAD 256, ROWPAD 64, BUCKET 8).
- **Two deviations from the pre-registered recipe, both numerically minor, stated now:** (1) two windows per optimiser
  step are accumulated as 2 × 1 (each window's weighted-mean loss averaged) instead of one 2-window weighted mean;
  (2) BUCKET 8 groups each 16-window chunk of the shuffled order by length. Same windows, epochs, LR schedule, steps.

## 4. Kaggle vs this Mac (live 19:35)
- A (`throck`): 17.03 GPU-h left, `mid-gemma-a` RUNNING; the B-on-A fallback needs ≥ 11 GPU-h on A after it → not free.
- B (`ionisger`): 30.00 GPU-h left but `mid-gemma-b` QUEUED since 06:26 (13 h+): the account's T4 queue is not
  starting runs, and a second B run could compete with `mid-gemma-b` the moment it starts.
- A Kaggle trainer would also need a new kernel (the runner is llama.cpp-only) and a ~1 GB upload. Expected T4 time
  ~1.5–3 h, but an unknown queue. **Local E (6.3 h, starts now, resumable) is the reliable path**; Kaggle stays the
  fallback if this run fails twice.

## 5. sporc66 soft-teacher replay — not in stage 1 (decision)
- The 26,987 `sporc66` episodes have no hard/weak labels — only soft probabilities from the Pass 66 Reader ensemble
  (`sporc66/probs/` 24,490 + `build/p66/distill/sporcprobs/` 2,497).
- Pass 66 distilled exactly those into the Reader: gate A passed (+3.3) but **gate B failed** (11 test episodes 93.6 →
  88.6, show cut up). In stage 1 they would (a) pull the new backbone toward the old ELECTRA Reader's behaviour — the
  opposite of testing whether the backbone is better; (b) multiply the epoch ~8× (≈ 50 h here).
- **Belongs in stage 2, bounded:** only after the Ettin stage-1 score lands, as a leakchecked (Gate L over the slice),
  capped (≤ 2,800 episodes, ≈ the labelled corpus) soft replay with SOFT_W ≤ 0.5 and human/gold rows zero-weighted
  (`softsw`), scored against the same C1/C2 bars.
- `mid-agree.json` (Kaggle mid-episode labels) is not merged (B still queued), so it is not in this run; it is the
  first labels lever for the next stage-1/stage-2 retrain.

## 6. Results
(appended after the run: training log `build/p78/ettin.log`, scores `build/p77/ettin/result.json`)
