# Pass 89 — S5 plan (written 14 Dec 2026, before any T400 or S4 number exists)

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
