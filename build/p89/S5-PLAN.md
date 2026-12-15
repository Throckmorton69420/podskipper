# Pass 89 — S5 plan (written 14 Dec 2026, before any T400 or S4 number exists)

> **Outcome (15 Dec 08:34): rule 1 fired — S5 stopped.** S4 vs S3b ΔPR −0.067 [−0.161, +0.007] (lower < −0.05),
> Sens@Spec 99.8 97.32 vs 97.65 (`build/p89/RESULT-s4.md`, `build/p89/diag-s4-vs-s3b.json`). The Mac label loop and S4's
> eval chain were stopped 08:35 (resumable); no S5a windows were built. The lever is labels with new information.

**Goal.** The next on-device Reader (Ettin-68M, the size that ships) trained on the whole-SPoRC stage-1 corpus, so that
separation (threshold-free, eval v9) improves on S3b — the only route to lower cost that Pass 88's table supports.

## Inputs
- **Episodes:** stage 1 = 408,889 unused usable SPoRC episodes in 75 audited shards (`build/p88/stage1/`, 25 tranches,
  ≥ ⅓ no-cue, leak audit vs eval v9 and Pass 86 hold-outs). ≈ 8.5× S4's new data (47,902) and ≈ 12× S3b's t4.
- **Labels:** e150 and S3b log-probs per episode (Mac `label_cm.py`, Kaggle `lab6.sh`), averaged as the labeller
  (the e150+S3b ensemble: PR 99.445, Sens@99.8 97.81) — unless the T400 decision (`build/p87/PREREG-t400.md` §2)
  names a different teacher set. If T400 wins, only the tranches S5 actually uses are relabelled with T400 (Kaggle).
- **Base corpus:** S3b's 376,447 windows (student 75k + t2 96k + t4 205k), plus S4's t5 when S4 lands.

## Gates before spending the compute
1. **S4 first.** S4 is S3b's recipe plus 47,902 more teacher-labelled episodes. If S4's ΔPR-AUC vs S3b has CI lower
   bound < −0.05, more episodes under the same teachers are not helping: stop S5 at the data level and the lever is
   human labels (SponsorBlock route — his call), not volume. Otherwise S5 proceeds.
2. **Teacher.** PREREG-t400 §2 picks the labeller.

## Training
- Ettin-68M from the base (as S3b/S4), `kaggle/s4/s4.py` mechanics: all caches memory-mapped, DEADLINE checkpoints,
  sessions chained by `s4-chain.sh`. LR 1e-4 / head 1e-3, 1.0 epoch.
- **Curriculum by tranche, measured, not assumed:** S5a = base corpus + tranches 1–5 (~82 k episodes); S5b = + all 25.
  Each is evaluated; S5b runs only if S5a improves on S4/S3b by the primary measure (a flat or worse S5a means volume
  isn't the limit).
- **Compute:** 2×T4 at S3b's ~30 k windows/h. S5a fits ~2 sessions on one account; S5b ≈ 5 sessions (both accounts'
  weekly quota). The TPU smoke (`throck/p88-tpu1`) decides whether TPU v5e-8 (20 h/week/account, unused) carries
  S5b; it must match T4 labels (parity) before any training runs there.

## Evaluation (unchanged instruments)
- `build/p85/diag.py` on eval v9 (941 eps, adjudicated labels, show-cluster bootstrap, NBOOT 2000), reference S3b.
- **Primary:** ΔPR-AUC(S5 − S3b) CI lower > 0 and ΔSens@Spec99.8 > 0; holds with the most influential show dropped.
- **Cost:** cross-fitted v9 cost non-inferior to S3b (Amendment C); b chosen on the plateau, not per episode.
- His 11 episodes and Basic/Hard reported only (no small-sample gates).
- Ship path as S3b: float16 export, Swift parity, phone timing, unit + UI tests, then his acceptance.

## Erratum (14 Dec, 18:45 — arithmetic only; gates and measures unchanged)
- A tranche is **24,000 episodes** (4 shards × ~5,980; `plan-5.json` `tranche_size`), so S5a's tranches 1–5 are
  **~120 k episodes**, not ~82 k; the corpus has 25 tranches over 75 shards (tranches 17–25 are 1–3 shards).
- Windows: S4's t5 built 5.7 windows/episode (~34 k per 6 k-episode shard, ~1.1 GB, ~3 min to build), so S5a adds
  ~680 k windows to the 376 k base: ~1.06 M windows ≈ **35 h** of 2×T4 at ~30 k windows/h — three 11.3-h sessions,
  i.e. most of both accounts' weekly 30 h GPU quota, not "~2 sessions on one account". Both accounts are near their
  quota this week (lab5, T400, S4 ×2), so S5a's GPU time starts after the weekly reset unless the TPU smoke passes.
- Labelling is not the bottleneck: the Mac labels ~10 shards/day (e150 GPU + S3b Neural Engine); with A's lab6 a1
  (4 shards after T400) tranches 1–5 (20 shards) are labelled by ~16 Dec.
