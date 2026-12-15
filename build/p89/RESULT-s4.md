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

### The pair's own disputed regions (15 Dec 09:38–09:55)
`pair-eval.sh` cut the pair's grid under the shipped decoder (v83b, b −2…+4, 25 points; v83 at −1/+2), and
`pool_v9.py extend t400+s3b` added the regions no earlier system had raised: **27** (24 over-cut, 434 s; 3 missed, 54 s)
→ `build/p84/adj/batch14.json`. Judged by Claude in this session under `RUBRIC.md`, from the batch file alone (shuffled,
no system names, no labels). For five items the ±2 context lines were not enough, so wider transcript text (no labels)
was read with `build/p89/judge_context.py`. Verdicts → `adj/out14.json`: SHOW 13, AD 8, MIXED 5, PLUG 1. Judgement
calls worth a second look: the lead-in banter before an ad read counted as AD (#21 "paying the bills time", then the
gold-sponsor read; #25 the SeatGeek skit's set-up; #26 the joke riffing on the ShipStation read), and the show's own
contest (Mega Bowl) and network club (Hagerty Drivers Club) counted as PLUG.

### The pair's v9 cost, and the ship rule (15 Dec 09:58)
`EXTRA_SYS=S3BB,T400+S3BB EXTRA_REF=S3BB EVAL_GRID_MIN=-2 V9_SUFFIX=-pair evalv9.py` → `build/p84/decision-v9-pair.json`,
log `build/p89/logs/evalv9-pair.log` (batch 14 judged; every pooled region judged, no "unjudged" warning):

| v9, cross-fitted | cost s/h | heard | 2×cut | Sens | plateau (b) |
|---|---|---|---|---|---|
| S3b (shipped) | 8.87 | 5.81 | 1.53 | 96.24 | −0.50…+0.25 |
| **T400 + S3b** | **8.18** | 5.61 | 1.29 | 96.37 | +0.00…+0.50 |
| E150 teacher (EB) | 9.31 | 6.37 | 1.47 | 95.89 | |

Pair vs S3b: **Δcost −0.69 [−1.40, +0.00]**, ΔSens +0.13, Δcut −0.24. Pair vs E150: −1.13 [−2.39, −0.11].

**PREREG Amendment C, reference = shipped S3b: the pair PASSES.** §1 ΔPR +0.070 > 0 with lower bound +0.034; ΔSens@99.8
+0.33 > 0; ΔROC lower −0.01 ≥ −0.05. §2 cost point −0.69 ≤ +0.25 and upper +0.00 ≤ +1.0. Operating point: the
pair's all-data plateau centre, b +0.25.

**What stands between this and the phone (his decision first).** Today's Reader runs Swift on the CPU (16 Pro: 11.8 s/h
on screen, 65.5 s off screen); the 400M on the CPU would be ~66 / ~367 s/h — not shippable. Core ML's GPU package is
faithful (min/mean token cos 0.998 / 1.000) but iOS gives background work the GPU only through `BGContinuedProcessingTask`
with `.gpu`, which needs an entitlement a sideloaded build may lack (`Services/BackgroundWork.swift` already asks for
it and falls back). The Neural Engine runs in the background (M1 Pro: 7.3–10.8 s/h, 1.2 GB peak) but the fp16 400M
package has a few overflowing tokens (mean cos 0.9985, min −0.27, ~7 of 2,048 punctuation tokens) — its effect on
the Reader's scores is unmeasured; fixing it (fp32 for the overflowing ops) and measuring ΔPR on device-equivalent
outputs is the first engineering step. Download +755 MB (fp16band).
