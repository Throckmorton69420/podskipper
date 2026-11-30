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

## Result (30 Nov, one run per config, `build/p76/s2_pilot.py run` → `build/p76/s2/result.json`, log `build/p76/s2-run.log`)
Gate L 0 on 11 checks (1,752 episodes, 338 shows); Gate 0 113/113 + 200/200 (the Python finalv4 pair's cuts = the
cached Swift cuts, so "base (python)" equals finalv4 to the second). Split 1,548 train / 204 val (46 val shows).
Caveat measured: finalv4's A-sentence recall is **92.45 % on the pool's val shows vs 76.88 % on clean multi-genre** —
the pool is easier for the base (weakly in sample and/or a different mix), as anticipated.

| engine | clean Sens | Spec | PPV | LR+ | LR− | show s cut (≤ 569.9) | p67 Sens | p67 show s cut (≤ 1,542.2) | p67 LR+ |
|---|---|---|---|---|---|---|---|---|---|
| finalv4 | 80.28 | 99.826 | 95.42 | 460.5 | 0.198 | 569.9 | 86.68 | 1,481.4 | 338.8 |
| S2-GRU (0.16 M, 11 epochs, 2.6 h CPU) | **84.91** | 99.666 | 92.00 | 254.1 | 0.151 | 1,092.3 | **89.98** | 1,851.7 | 281.3 |
| S2-TCN (0.10 M, 6 epochs, 5 min CPU) | **83.86** | 99.683 | 92.29 | 264.7 | 0.162 | 1,035.7 | **90.96** | 2,297.3 | 229.2 |

**Both FAIL C1 and C2** (Sens clears the bar on both benchmarks — clean > 80.75 by 3–4 points, the first candidate to
do so — but show seconds cut rise ≈ 1.8–1.9× on clean and 1.25–1.55× on p67, so Spec/PPV/LR+ fall). C3 not measured.
Inference cost is negligible (stage 2 + Swift detector for 313 episodes: 22–25 s). Nothing ships; no retuning.

**Diagnosis.** The trained context layer moves a lot of missed sponsor time into cuts (+686 s clean, +925 s p67 for GRU)
— the context gap is real and learnable — but at this operating point it pays ≈ 0.76 s of show for every sponsor second
gained on clean. Two causes are visible in the setup, not tuned: (1) the loss weights sponsor sentences ×2 (`PROMO_W`)
and the PU marginal lets unmarked show be "any unmarked kind", both pushing probability mass toward skipping; (2) the
pool's base recall (92 %) is far above the benchmark's (77 %), so the layer learned on easier inputs. Whether stage 2 is a
better *frontier* (not just a more aggressive point) is not answered by this pre-registration and was not looked at.

**Next (pre-register before running; this family has used its 2 configs this pass):** an equal-show-cut comparison —
stage 2 with `PROMO_W` 1 and its operating point fixed on the pool's val shows to finalv4's show-cut rate there (no
benchmark look), judged by the same C1/C2 bars; and, independently, the mid-episode teacher labels now running on Kaggle,
which address the pool-vs-benchmark gap at the source.
