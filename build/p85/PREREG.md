# Pass 85 — pre-registered Reader ship rule (written 9 Dec 02:50, before any S3 result)

Yardstick: eval v9 (941 held-out episodes, 239 shows; `build/p84/evalv9.py`), with every candidate's own over-cut /
missed regions pooled and judged blind (`build/p84/pool_v9.py extend <cand>`, rubric `build/p84/adj/RUBRIC.md`) before
its numbers are read. Reference = shipped reader (Pass 81 student + span decoder v70, b 1.00).

## 1. Discrimination (threshold-free; `build/p85/diag.py`)
Score = logit of p(ad) + p(network promo) — what the app auto-skips. Ad vs show sentences, seconds-weighted; plugs
and unscorable excluded. Show-cluster bootstrap (300).
- Required: ΔPR-AUC > 0 and ΔROC-AUC > 0 (point), neither CI lower bound below −0.05.
- Reported: Sens/Spec at b −0.75 / 0 / 1, PPV/NPV at 5/10/15 % prevalence, Sens at Spec 99.0/99.5/99.8.

## 2. Listener outcome (operating point chosen by data, not by a fixture)
- b for each system = v9 5-fold show-clustered cross-fit (1-SE plateau centre), exactly as Pass 84.
- Required: v9 cross-fitted cost Δ (s/h, heard + 2 × show cut) < 0 with 95 % CI upper bound < 0.
- The shipped b is set to the candidate's all-data plateau centre.
- v8 (unadjudicated) reported, not gating: v9 supersedes it (≈⅓ of disputed seconds mislabelled).

## 3. Fixtures and the app path (regression checks, not operating-point setters)
- Basic and Hard v6 through the app's own path at the chosen b: report both. Fail only on a catastrophic
  regression: Basic < 90 or Hard < 85. A single synthetic episode never vetoes a gain in §1–§2 on its own.
- If Hard drops a read the shipped reader catches, inspect it: a genuine failure mode is reported as such (and, if
  real-world evidence disagrees, Hard may be revised — with the reason written down), not hidden.

## 4. Engineering
- Swift parity (fp16, app path) max |Δp| ≤ 1e-4 on 3 eval episodes (`build/p83/parity/prob_parity.py`, PBIAS = b).
- Mac CPU time and peak footprint within 10 % of the shipped reader (same architecture ⇒ expected equal).
- `./Scripts/unit-test.sh`, `./Scripts/device-build.sh`, affected UI/bench tests fresh on the final commit.

## Amendment A (9 Dec 03:05, before any S3 result) — Hard v6 vs his real shows
Evidence (`build/p85/test11/`, `lab-segments-op` = HEAD detector with `LAB_OPPOINT`, `test_cuts.py` + `compare.py`):
his 11 held-out test episodes (7 of his shows, 80 breaks; untouched since Pass 74), read by the app's own Swift
reader + detector:

| reader @ b | Everyday | heard s/h | show cut s/h | Hard v6 |
|---|---|---|---|---|
| shipped @ 1.00 | 86.0 | 25.4 | 0.8 | 97 |
| S2 @ −0.75 | 89.4 | 15.5 (Δ −9.9 [−19.7, −3.9]) | 1.6 (Δ +0.7 [+0.1, +2.0]) | 81 |
| e150 @ 0 | 89.6 | 18.2 (Δ −7.2 [−16.7, −0.9]) | 1.2 (Δ +0.4 [−0.7, +1.9]) | 73 (82 @ 1.0) |

Hard v6 penalises exactly the readers that do better on his real shows: its trap scenes (joke ad, tour stories)
and its resumed read do not predict what happens on his episodes. Per his Pass 85 authorisation, Hard's role changes:
- **New gate (his shows):** on the 11 test episodes at the candidate's chosen b, paired Δheard ≤ 0 (point) and
  Δshow cut upper 95 % ≤ +2.0 s/h vs the shipped reader at 1.00.
- **Hard v6:** reported every time with what it cuts/misses; catastrophic floor lowered from 85 to 75 (Basic floor 90
  unchanged). The unit-test floor that pins Hard is updated to match, with this file as the reason.

## Amendment B (9 Dec 10:40, after S2 shipped, before any S3b/S3c result) — grid below −1.00
S2B's and SOUP23B's cross-fitted plateaus touch the grid's lower edge (−1.00). For S3b/S3c and a robustness check of
the shipped point, the v9 grid is extended to −2.00…+4.00 (step 0.25) for every B system (SB, EB, S2B, S3B, SOUP23B and
new candidates): `EVAL_GRID_MIN=-2 evalv9.py report`. The shipped point is revised only if S2B's plateau centre moves
and the move itself clears §2 (cross-fitted, CI upper < 0) — otherwise −0.75 stays.

## Amendment C (9 Dec 21:40, after S2/S3a/soup23/S3c results, before any S3b result) — his challenge to the gates
His Pass 85 follow-up: the 11-episode check is a small, biased sample (7 of his shows) and must not gate; a cost gate
that demands significance discards real gains; separation comes first, the cutoff second. Evidence today:
candidate-vs-S2 cost CIs are ±0.6–1.1 s/h (S3a +0.34 [−0.43, +1.20], soup23 +0.04 [−0.54, +0.71], S3c +0.51
[−0.67, +1.65]) — the cost metric cannot resolve differences this size, while sentence-level separation (1.17 M
sentences) is the stabler statistic. Rule for every candidate from here (reference = shipped S2, `EXTRA_REF=S2B`):
- **§1 (primary, superiority):** ΔPR-AUC > 0 and ΔSens@Spec 99.8 > 0 (point); ROC/PR CI lower bounds ≥ −0.05.
- **§2 (non-inferiority, not superiority):** v9 cross-fitted cost Δ vs S2B point ≤ +0.25 s/h and 95 % CI upper ≤
  +1.0 s/h (the measured noise floor). b = the candidate's v9 all-data plateau centre, nothing else.
- **His 11 episodes: reported only, never gating** (Amendment A's gate is withdrawn). Hard v6: reported, floor 75.
- If several pass, ship the one with the highest PR-AUC. soup23's numbers were seen before this rule was written:
  if it is the only one passing, that is said plainly.
