# Pass 89e — S4 and S5-PLAN gate 1 (15 Dec 2026, 08:34)

**Rule (S5-PLAN, written 14 Dec before any S4 number):** if S4's ΔPR-AUC vs S3b has a CI lower bound < −0.05, more
episodes under the same teachers are not helping: stop S5 at the data level; the lever is human labels, not volume.

**Measured** (`build/p85/diag.py s3b s4`, eval v9: 941 held-out episodes, 239 shows, 1,174,048 scored sentences,
show-cluster bootstrap NBOOT 2000; `build/p89/logs/s4-gate1.log`, `build/p89/diag-s4-vs-s3b.json`):

| | S3b (reference) | S4 |
|---|---|---|
| ROC-AUC | 99.942 [99.907, 99.972] | 99.934 [99.891, 99.966] |
| PR-AUC | 99.428 | 99.364 |
| ΔPR-AUC vs S3b | — | **−0.067 [−0.161, +0.007]** |
| Sens @ Spec 99.0 / 99.5 / 99.8 | 98.87 / 98.35 / 97.65 | 98.70 / 98.09 / 97.32 |
| Sens / Spec at b 0.0 | 96.30 / 99.950 | 95.48 / 99.960 |

**Gate 1 fails** (lower bound −0.161 < −0.05). S4 is below S3b on every threshold-free measure, so it is not a ship
candidate either (S5-PLAN's primary measure needs ΔPR CI lower > 0).

**Why, from the data rather than the rule.** S4 = S3b's recipe + 47,902 new episodes labelled by the e150+S3b
ensemble. That teacher is S3b averaged with e150 and separates only slightly better than S3b alone (PR 99.445 vs
99.428, Sens@99.8 97.81 vs 97.65): the new labels carry almost nothing S3b did not already know, and distilling them
cost more (−0.49 Sens@99.8 from teacher to student) than the teacher's lead. This is a statement about
pseudo-labels from a teacher this close to the student — not that data volume cannot help.

**What it means for S5 with T400.** The best teacher set measured, t400+s3b, leads S3b by +0.068 PR and +0.33
Sens@99.8 (`build/p89/RESULT-t400.md`). S4's distillation loss (−0.064 PR, −0.49 Sens@99.8 from its teacher) is about
that size, so relabelling S5a with T400 (~4 days of the Mac's GPU) is expected to land near S3b, not above it. Not
started; `build/p89/t400-coreml.sh`, `label-t400.sh`, `have_labels.py` and the `s5a-data.sh` teacher option stay
ready if a stronger teacher or a recorded amendment calls for them.

**Stopped (15 Dec 08:35, by PID; all resumable):** the Mac's stage-1 label loop (e150 + S3b; shards 0–7 complete,
shard 8 part-way; marker in `build/p88/logs/label-mac.log`) and S4's remaining eval (`cand-eval.sh` grid: v83b
b −2.00…−1.50 done; Basic/Hard done; his 11 not run). Kaggle: the TPU smoke `throck/p88-tpu1` is still queued
(only relevant to S5b training).

**Next lever (his decision):** labels with new information — human-checked ads (his own corrections in the app,
SponsorBlock segments matched to episodes, or adjudicated v9-style labels on new shows), or a teacher clearly
stronger than S3b by eval v9 before any relabelling. Route 1 (1,618 SponsorBlock episodes, Pass 65) did not beat the
shipped Reader; any new route is judged on eval v9 with the pre-registered measures.

## The remaining route: run T400 beside S3b on the device (measured 15 Dec 08:59)
S4 says distillation into 68M loses the teacher's lead, so the separation t400+s3b has can only ship as the pair itself.
Same instrument as gate 1, reference = shipped S3b (`build/p89/ens-vs-s3b.sh` → `build/p89/diag-ens-vs-s3b.json`):

| | PR-AUC | ΔPR vs S3b | ROC-AUC | Sens @ Spec 99.0 / 99.5 / 99.8 |
|---|---|---|---|---|
| S3b (shipped) | 99.428 | — | 99.942 | 98.87 / 98.35 / 97.65 |
| **T400 + S3b** | **99.496** | **+0.070 [+0.034, +0.123]** | 99.942 | **99.02 / 98.59 / 97.98** |
| T400 alone | 99.448 | +0.021 [−0.029, +0.075] | 99.927 | 98.97 / 98.55 / 97.89 |

The pair is the first candidate since S3b whose separation gain clears zero; T400 alone does not. v9's labels were
adjudicated on other systems' disputed regions, which favours those systems, so this gain is if anything understated.

**Not yet a ship result.** The ship rule is cost (s/h) at v9's cross-fitted operating point, after the candidate's own
disputed regions are pooled and judged: `build/p89/pair-eval.sh` (cut grid under the shipped decoder, pool extension),
then the new batches judged blind under `build/p84/adj/RUBRIC.md`, then `EXTRA_SYS=S3BB,T400+S3BB EXTRA_REF=S3BB
EVAL_GRID_MIN=-2 V9_SUFFIX=-pair evalv9.py`.

**What the pair would cost on the device** (Pass 88's M1 Pro proxy, `build/p88/ane/RESULTS.md`): the 400M model's
Neural Engine package loses fidelity (min token cosine −0.27; 400M fp16 on the NE is unusable as converted), the GPU
band package holds (0.998) at 0.464 s/window → ≈ 5.4 s per audio hour on top of S3b's ~3 s; package 755 MB; peak
≈ 2 GB while it runs. Unmeasured on the phone (A18 Pro GPU, background limits, thermal).
