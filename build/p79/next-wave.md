# Pass 79 next wave — pre-registered 1 Dec 2026, written before the run (this file predates build/p79/ensemble-E1.log)

## Evidence it rests on (measured this pass)
- Ettin-68M stage 1 (`build/p79/ettin-stage1-result.json`, P77 scorer unchanged): clean Sens 88.91 / show 609.4 s
  (C1 ✗ by 39.5 s), p67 91.37 / 1,586.9 s (C2 ✗ by 44.7 s). +8.6 / +4.7 Sens over finalv4, ~7 % more show cut.
- `build/p79/keyword_fp.py` (show seconds of ad/crossPromo cuts over C sentences, split by the cut's own words):
  Ettin's extra show seconds are mostly edge spill around real ads (clean 308 → 410 s; p67 812 → 979 s); keyword-only
  false alarms vanish on clean (41 → 0 s) but grow on p67 (82 → 200 s). finalv4's edges are tighter.
- Near-clone ELECTRA ensembles share ~97 % of missed seconds (P72); Ettin is a different backbone, tokenizer and
  context length, so its errors should not be the pair's.

## The one experiment: E1 = Ettin ⊕ finalv4 (geometric mean)
- Per sentence: log p = 0.5 · log p_Ettin + 0.5 · log p_finalv4-pair (renormalised by the scorer's softmax). α = 0.5
  fixed — no sweep. p_Ettin = the float16-rounded stage1.pt logits already saved (`build/p79/ettin-s1/logp.npz`);
  p_finalv4 = the cached pair probabilities the P76/P77 scorers use (SSD `p76-s2/{pool,bench-*}/*.npz["pair"]`).
- Operating point exactly as P77: b_show = smallest value in [−4, 8] (14 bisection steps) whose show s cut on the 204
  val episodes ≤ finalv4's 1,263.4 s. Then clean (113) + p67 (200) scored ONCE with the Swift detector.
- Bars unchanged: C1 clean Sens > 80.75 & show ≤ 569.9; C2 p67 Sens > 86.68 & show ≤ 1,542.2.
- Pass → lock E1 as the candidate (C3 needs the Swift ModernBERT port; OOF folds / rule v6 / the 11-episode held-out
  check need his go-ahead). Fail → recorded; no second α, no retuning this pass.
- On-device cost if it ships: both readers run (finalv4 pair as today + Ettin-68M ≈ 140 MB fp16).

## Result
Single run, `build/p79/ensemble-E1-result.json` (b_show −0.9451; val 94.03 Sens at 1,263.8 s):

| bench | engine | Sens | Spec | PPV | LR+ | show s cut | bar |
|---|---|---|---|---|---|---|---|
| clean | finalv4 | 80.28 | 99.826 | 95.42 | 460.5 | 569.9 | |
| clean | Ettin stage 1 | 88.91 | 99.814 | 95.57 | 477.0 | 609.4 | C1 ✗ (+39.5 s) |
| clean | **E1** | **84.64** | 99.824 | 95.61 | 481.5 | **574.7** | **C1 ✗ (+4.8 s)** |
| p67 | finalv4 | 86.68 | 99.744 | 94.27 | 338.8 | 1,481.4 | |
| p67 | Ettin stage 1 | 91.37 | 99.726 | 94.18 | 333.4 | 1,586.9 | C2 ✗ (+44.7 s) |
| p67 | **E1** | **90.66** | 99.739 | 94.40 | 347.5 | **1,510.4** | **C2 ✓** |

**E1 FAILS as pre-registered** (C1 misses by 4.8 s = 0.8 % of finalv4's clean show cut). Not retuned. Findings, not
bars: E1 beats finalv4 on p67 on both axes; on clean it trades +4.36 Sens for +4.8 s; LR+ and PPV are higher on both.
The ensemble cut Ettin's excess show seconds by 88 % (clean) / 72 % (p67) while keeping half its Sens gain.
