# Pass 76 Phase C — a trained episode-level context layer over the shipped Reader (pre-registered 30 Nov 2026, before any run)

## Why this lever (first principles, from measured evidence)
- The open gap is clean multi-genre **sensitivity**: shipped finalv4 80.28 vs four 80.75 (Spec is ≥ 99.76 everywhere).
- `build/p75/mg-miss-diag.json`: of finalv7pu's missed mid-episode sponsor seconds, **43 % (clean) / 32 % (p67) sit inside a
  read the detector partly cut**, with the missed line's own p_skip < 0.2; 57 % / 47 % of those have no sponsor cue within
  40 s. Whole reads the Reader never sees are 11 % / 22 % (the label lever — the Kaggle mid-episode teacher batch launched
  this pass). The Reader answers each sentence from one ≤ 512-token window; nothing it runs is trained to carry "this is
  still the read" across windows.
- Falsified already (do not repeat): re-weighting the existing windows (P75 V1/V2), edge/decoder stages on a near-clone
  base (P72–P74), near-clone ensembles, audio side features (route 2), threshold/smoothing tweaks.
- A bigger backbone (DeBERTa/ModernBERT/Ettin) widens the per-window encoder but not the cross-window context the
  diagnosis points at, and needs the full two-stage distillation chain (≈ 8 h MPS per seed pair) plus a Swift encoder port.
  It is the follow-up if this fails for capacity reasons, not the first experiment.

## Architecture (this pilot)
A **stage-2 episode sequence model** reading, for every sentence of an episode in order, what the frozen shipped finalv4
pair already computes in the app: both readers' 6 probabilities (as logits), both readers' 256-d pooled sentence vectors and
the 22 side features (position, pauses, length, speed). Output: a residual on the pair's averaged logits, initialised to
zero (it starts as exactly finalv4). Trained with the Reader's loss (cross-entropy on labelled sentences, PU marginal for
SponsorBlock categories an episode's users never marked, `PU_ANCHOR` 0.1, A/S/N/I/O ×2 as `PROMO_W`).

| config | sequence layer | params | receptive field |
|---|---|---|---|
| **S2-GRU** | in 546 → 64 (GELU, dropout 0.2) → BiGRU 2×64, 2 layers → 6 | ≈ 0.11 M | whole episode |
| **S2-TCN** | in 546 → 64 → 5 residual dilated conv blocks (k 3, dilation 1,2,4,8,16) → 6 | ≈ 0.07 M | ±62 sentences (≈ ±5 min) |

On-device budget: runs once per episode after the encoder on the CPU, float32, < 0.5 MB of weights, ≈ 2 MFLOP per
sentence (an episode of 2,000 sentences ≈ 4 ms) — no GPU/ANE needed when locked; the encoder cost is unchanged.

## Data (fail-closed hold-out)
- Train/val pool: SponsorBlock `sb58` + `sb65` (labelled), through `reader_distill.external_episodes` with
  `HOLD_TEST=1 HOLD_MULTIGENRE=1 PU=1`, **minus the 68 SponsorBlock episodes finalv4's stage 2 trained on**. Validation =
  shows hashed into 15 % (show-disjoint), used only for early stopping.
- **Caveat, measured not hidden:** `pre13dist_v3` (two stages before finalv4) pretrained one epoch on sb58 + sb65, so the
  stage-2 inputs on this pool are weakly in-sample. Reported: finalv4's own sponsor-second recall on the pool vs on clean
  multi-genre. If the pool recall is much higher, stage 2 learns to trust the base and the pilot fails conservatively.
- Gate L (before any training): `build/p75/batch_leakcheck.py`-style check of the pool's guids/channels against the 11
  test episodes and both multi-genre benchmarks must report **0 overlaps**, else Phase C stops.
- Gate 0: the Python centre pair (finalv4, float16-rounded) reproduces the cached Swift finalv4 cuts on both benchmarks.
- Nothing is uploaded to Kaggle (both accounts are busy with the teacher batch); MPS/CPU here, detached.

## Single go/no-go bar (per config; all must hold; fixed now)
| id | scope | pass if |
|---|---|---|
| C1 | clean multi-genre (113 ep), seconds | Sens **> 80.75** (four) and show seconds cut ≤ finalv4's (so Spec, PPV and LR+ do not fall below finalv4's) |
| C2 | p67 multi-genre (200 ep), seconds | Sens > finalv4's and show seconds cut ≤ finalv4's + 0.30 s/h |
| C3 | LabBench Hard ≥ 98 17/17, Basic ≥ 93 | needs the Swift port (Python rows don't line up with LabBench's lines, P75) — **not measurable in this pilot**; a passing config takes it as the first step of the next pass |
Reported, not bars: Spec/PPV/LR+/LR− on both, base-missed mid A seconds recovered, stage-2 time per episode.

## Branches
- A config passes C1 + C2 → next pass: Swift port of the stage-2 layer (SentenceTagger after the pair), LabBench C3, rule v6
  + `clinical.py` on folds, then the 11 test one-shot. **Nothing ships from this pass.**
- Both fail → recorded falsified; the stage-2-over-frozen-Reader family is not re-tried (2-strike). Next structural levers:
  the teacher labels now running on Kaggle (whole-read coverage), then an end-to-end retrain with cross-window context
  (CTX over episode-level vectors inside training) or a stronger encoder.
- No retuning after scoring; one run per config; the 11 test episodes are not read.
