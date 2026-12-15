# Pass 89 — T400 teacher: result against PREREG-t400 (15 Dec 2026, 03:58)

Instrument: `build/p85/diag.py`, eval v9 (941 episodes, 239 shows, adjudicated labels), show-cluster bootstrap, NBOOT
2000. Files: `build/p88/diag-t400.json` (§1), `build/p89/diag-t400-vs-e150s3b.json` (§2, reference e150+s3b),
`build/p89/t400-loso.json` + `build/p89/diag-t400-drop-pr.json` (§3). Chain: `build/p89/t400-decide.sh`.

| Check (pre-registered) | Measured | Holds |
|---|---|---|
| §1 ΔPR-AUC(t400 − e150), CI lower > 0 | +0.086 [0.023, 0.171] | yes |
| §1 ΔSens@Spec99.8 > 0 | 97.89 vs 97.36 | yes |
| §2 labeller = highest PR-AUC of {e150+s3b 99.447, t400+s3b **99.496**, t400+e150+s3b 99.485, t400 99.448}, Δ vs e150+s3b CI lower > −0.05 | t400+s3b: +0.051 [0.019, 0.094] | yes |
| §3 §1 with the most influential show dropped (LOSO over all 239 shows; most influential for both PR and Sens: one YouTube show) | ΔPR +0.066 [0.014, …]; Sens@99.8 97.93 vs 97.55; smallest LOSO ΔPR over all shows +0.0645 | yes |

Sens at Spec 99.0 / 99.5 / 99.8: e150+s3b 98.91 / 98.45 / 97.81 · t400+s3b 99.02 / 98.59 / 97.98.

**Decision (by the pre-registered rule): the S5 labeller is t400+s3b.**

## What it costs (not in the pre-registration)
- T400 predicted the 941 eval episodes in 4,710 s on Kaggle's T4 (`p87-t400.log`: trained 04:02:54, predicted
  05:21:23) — **~5.0 s per episode**.
- S5a's tranches 1–5 are ~120 k episodes → **~167 T4-hours**, against ~30 GPU-hours a week per account, both near
  quota this week. Relabelling on Kaggle GPU as S5-PLAN assumed is not feasible in this cycle.
- The Mac is the cheaper route: Pass 88's Core ML benchmark (`build/p88/ane/RESULTS.md`) times Ettin-400M at
  0.464 s per 2,048-token window on this Mac's GPU (fp16band; max token-cos loss 0.998) vs 0.235 s for 150M (e150's
  package), so T400 in e150's GPU slot labels ~5 shards a day instead of ~10 → S5a's 20 shards in ~4 days, no quota.
  e150 labels are no longer needed for S5 (t400+s3b replaces e150+s3b); S3b keeps the Neural Engine.
- Routes, to be chosen by measurement, not assumed: (a) TPU v5e-8 (20 h/week/account, unused) once the TPU smoke
  (`throck/p88-tpu1`, QUEUED) shows parity; (b) the Mac's GPU, after a timed probe (it currently labels e150 on the
  GPU, S3b on the Neural Engine, ~10 shards/day, so T400 there displaces e150 labelling); (c) S5a on e150+s3b labels
  as a recorded amendment, if neither route fits.
- S5 is gated first on S4 (S5-PLAN gate 1): S4 session 2 completed 08:05 15 Dec; its eval is running. If S4 passes:
  convert t400.pt to Core ML (`OUTNAME=t400 bench.py convert 400m …/t400.pt`, band), check parity with PyTorch on
  eval episodes as e150's package was, then switch the label loop's GPU model from e150 to t400 for tranches 1–5.
- Ready for that (written 15 Dec, not run): `build/p89/t400-coreml.sh` (convert + parity: label_cm.py t400 on the
  first 30 eval-v9 episodes vs `t400-logp.npz`, max |Δp| ≤ 0.01), `build/p89/label-t400.sh` (T400 on the GPU per
  shard, S3b on the Neural Engine only where its labels are missing; `done-t400-<g>`), `build/p89/have_labels.py`
  (a shard's labels by episode key, any folder depth), and `TEACHER=t400+s3b build/p89/s5a-data.sh` (its own
  `s5data-t400` / `soft-t6-t400` folders). Labels on hand: shards 0–7 complete for e150 and S3b (Kaggle a1 did all
  of 3–6), shard 8 part-way — so T400 needs only the GPU pass on 0–8.

**15 Dec 08:34 — not run.** S5-PLAN gate 1 failed (S4 vs S3b ΔPR −0.067 [−0.161, +0.007]; `RESULT-s4.md`), so S5 —
and with it the T400 relabel — stopped. T400's result stands as the best teacher measured; using it needs a reason to
expect distillation to keep more than S4 kept (see `RESULT-s4.md`).
