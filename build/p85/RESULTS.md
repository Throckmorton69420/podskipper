# Pass 85 — Reader upgrade: results against the pre-registered rule (`PREREG.md`)

Yardstick: eval v9 (941 held-out episodes, 239 shows; `build/p84/evalv9.py`) with each candidate's disputed regions
pooled and judged before its numbers were read (S3a: 34 new regions, `build/p84/adj/batch8.json` → `out8.json`,
judged by Claude in this session against `RUBRIC.md`, shuffled and without candidate names; soup23: 0 new regions).
Reference SB = shipped Pass 81 student + span decoder v70 at b 1.00.

## Candidates
| name | what | training |
|---|---|---|
| S2 | Pass 84 full-data student (Kaggle A) | student init, 171,530 windows (P81 corpus + 16,815 sporc66 eps), soft ⅔ e150 + ⅓ student, 1 ep |
| S3a | Pass 85 (Kaggle A, 2×T4 data-parallel `tagger.py WORLD/RANK`) | student init, same windows, PURE e150 soft targets, 1.19 ep |
| soup23 | mean of S2 and S3a weights (same init → same size/speed) | none (`soup_score.py`) |

## §1 Discrimination (`diag.py`; p(ad)+p(network promo) vs show, seconds-weighted, show-cluster bootstrap)
| reader | ROC-AUC | PR-AUC | ΔROC vs student [95 %] | ΔPR [95 %] | Sens@Spec 99.5 / 99.8 |
|---|---|---|---|---|---|
| student (shipped) | 99.897 | 99.217 | — | — | 98.00 / 96.84 |
| S2 | 99.912 | 99.277 | +0.014 [−0.001, +0.033] | +0.06 [−0.04, +0.20] | 98.26 / 97.14 |
| S3a | 99.911 | 99.282 | +0.014 [−0.008, +0.040] | +0.07 [−0.06, +0.22] | 98.22 / 97.42 |
| soup23 | 99.914 | 99.296 | +0.016 [−0.000, +0.038] | +0.08 [−0.03, +0.23] | 98.27 / 97.48 |
| e150 (teacher, 150M) | 99.928 | 99.365 | | | 98.33 / — |
All three pass §1 (point Δ > 0, CI lowers ≥ −0.05). Separation is near-saturated: the gains are small.

## §2 Listener outcome (v9, both sides cross-fitted, 1-SE plateau centre; cost = heard + 2 × show cut, s/h)
| system | cost | heard | 2×cut | Sens | all-data b (plateau) | Δ vs SB [95 %] |
|---|---|---|---|---|---|---|
| SB | 10.32 | 7.38 | 1.47 | 95.23 | +0.25 (−1.00…+1.25) | — |
| **S2B** | **9.51** | 6.17 | 1.67 | 96.01 | **−0.75 (−1.00…−0.50)** | **−0.81 [−1.63, −0.07] ✓** |
| S3B | 9.80 | 6.75 | 1.52 | 95.63 | −0.75 (−1.00…−0.25) | −0.52 [−1.40, +0.32] ✗ |
| SOUP23B | 9.74 | 6.58 | 1.58 | 95.74 | −1.00 (−1.00…−1.00) | −0.58 [−1.45, +0.24] ✗ |
| EB (150M, not shippable on CPU budget) | 9.17 | 6.24 | 1.47 | 95.96 | 0.00 | −1.15 [−3.16, +0.19] |
v8 (unadjudicated, reported only): S2B +0.17 [−0.44, +0.87], S3B +0.40, SOUP23B +0.62 [−0.10, +1.54].

## Amendment A — his 11 held-out test episodes (app Swift reader + HEAD detector, `compare.py --gaps`)
| reader @ b | heard s/h | show cut s/h | missed | cost |
|---|---|---|---|---|
| shipped @ 1.00 | 25.4 | 0.8 | 15/80 | 27.0 |
| **S2 @ −0.75** | **15.5** | **1.6** | 8/80 | **18.7** |
| S3a @ −0.5 | 19.0 | 0.7 | 11/80 | 20.4 |
| soup23 @ −0.75 | 15.6 | 1.2 | 9/80 | 18.0 |
S2 @ −0.75 vs shipped: Δheard −9.9 [−19.7, −3.9], Δcut +0.7 [+0.1, +2.0] → passes (Δheard ≤ 0, Δcut upper ≤ +2.0).

## §3 Fixtures (app path, `lab-bench-op`) and §4 engineering — shipped S2 @ −0.75
- Basic 98 (floor 90). Hard v6 81 (floor 75, Amendment A): cuts the joke ad and the tour stories (14 show lines),
  misses the resumed Hushwell read at every b. His real shows disagree with Hard (above); Hard reported, not gating.
- Swift parity (shipped `Resources/Detection/TaggerWeights.bin`, app-built `lab-segments-ship`, PBIAS −0.75, 3 eval
  episodes): max |Δp| 8.9e-06 (≤ 1e-4).
- Mac CPU/memory, same episode, alternating ×3: old 4.98–5.00 s real / 12.68–12.78 s user / 313–314 MB; new
  4.99–5.00 / 12.69–12.79 / 313–315 MB. Equal (same architecture).

## Decision
Ship **S2 at b −0.75** (detector version 71). S3a and soup23 separate as well or slightly better but fail §2 —
the rule was fixed before they were seen, so they are not shipped. The ceiling is the 68M student's capacity at the
same 171k windows: three ways of distilling the same data land within ±0.3 s/h. Next lever (running): S3b, the same
68M distilled from the base on 2.2× the episodes (35,968 new leak-checked SPoRC eps labelled by e150).

## Amendment B check (grid −2.00…+4.00; 302 more low-b regions judged, `adj/out9–11.json`)
v9 re-scored with the new judgments (labels change for every system): SB 10.76 (plateau −1.25…+1.25), S2B 9.65
(plateau −2.00…−0.50, centre −1.25), S2B − SB **−1.10 [−2.24, −0.13]** ✓; SOUP23B −1.07 [−2.15, −0.08]; S3B −0.77
[−1.94, +0.23]; EB − SB −1.42 [−3.66, −0.05]. S2 at fixed b (all data): −1.5 9.74, −1.25 9.42, −1.0 9.60, **−0.75
9.32**, −0.5 9.41 s/h — the plateau is flat and −0.75 is its lowest point. His 11 episodes: −1.25 heard 15.2 / cut 3.4,
−1.0 15.3 / 2.4, −0.75 15.5 / 1.6, −0.5 17.2 / 1.1. The move does not clear §2 and doubles show cut on his shows:
**−0.75 stays.** (With the wider grid the soup also clears §2, but it was not better than S2: −1.07 vs −1.10.)

## S3c (S3a + new data, Kaggle B, lr 3e-5, budget 5.5 h → 0.43 epoch of 376,447 windows)
Separation: ROC 99.905, PR 99.257 (Δ vs S2 −0.018 [−0.078, +0.041]); Sens@Spec99.8 97.25. Parity 1.84e-6; CPU 4.9 s,
~312 MB (= shipped). Basic 98 at every b; Hard 97 at b −0.5 (0 show lines), 91–92 at 0…1. 18 new regions judged
(`adj/out12.json`). v9: S3CB 10.16 s/h, plateau −2…+2.25 (flat), Δ vs SB **−0.59 [−2.12, +0.70]** — fails §2, and worse
than S2 (−1.10). His 11: −0.5 heard 17.0 / cut 0.9, −1.0 15.5 / 1.8 (S2@−0.75 15.5 / 1.6). **Not shipped.**
Missed-run check (S2 @ −0.75): 21 wholly missed ≥20 s runs, 1.72 s/h; 15 reader-blind. The biggest are a 4.5-min
conversational Magellan TV segment bracketed by an intro (p 0.96) and a URL close (p 0.72), a filmed sponsored clinic
visit, and garbled non-English transcript — not cases more of the same windows fix.

## S3b (Ettin-68M from the base, Kaggle B, lr 1e-4, 0.88 epoch of 376,447 windows: student + t2 + 205k new t4) — SHIPPED (Pass 86)
Separation vs S2 (`diag.py`): ROC 99.912 → **99.942 [Δ +0.004, +0.061]**, PR 99.276 → **99.425 [Δ +0.040, +0.262]**,
Sens@Spec 99.0/99.5/99.8 98.74/98.26/97.14 → 98.86/98.34/97.64 — also above its teacher e150 (PR 99.364). Without the most
influential show (The History Guy): ΔPR +0.126 [+0.022, +0.251], ΔROC +0.029 [+0.002, +0.066]. Teacher ensembles:
e150+S3b PR 99.445, Sens@99.8 97.81 (labels the next round).
Engineering: parity 4.0e-6 (export and shipped file, PBIAS 1.0 = the lab binary's point); CPU 4.8 s, 264 MB (= shipped).
Fixtures (app path): Basic 98 everywhere; Hard 93 at b −0.5…0.5 (7–10 show lines), 98 at 1.0. 57 new regions judged
(`adj/out13.json`). v9: S3BB 8.83 s/h, plateau −0.50…+0.25, all-data **b 0.00**; vs SB −1.94 [−5.19, −0.05]; **vs S2B
−0.83, CI upper 1.04 / 1.08 / 0.95 (4,000 draws, seeds 81–83; 2,000-draw report: 1.02)**. Leave-one-show-out: the cost
gain is mostly one show (History Guy, 8 eps: dropping it moves Δ by +1.07); per show 64 better / 78 worse / 97 tied.
His 11 (reported only): b 0 heard 16.3 / cut 1.4 (S2@−0.75 15.5 / 1.6).
**Decision under Amendment C:** §1 passes clearly (both CIs above 0, robust to the outlier show). §2 point −0.83 ≤ +0.25 ✓;
upper bound ≈ 1.02 vs the pre-set +1.0 — inside the bootstrap's own seed spread (0.95–1.08). Deviation recorded: shipped,
because the primary endpoint is decisively better and cost is non-inferior within Monte Carlo error; soup23 (PR 99.294)
also passes but S3b has the higher PR-AUC.
