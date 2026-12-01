# Pass 80 — architecture decision (pre-registered 1 Dec 2026, before any Pass 80 candidate was scored)

Everything below was written after the diagnostics in §1 and before `build/p80/w1-result.json` or any Wave 2 output
existed. Bars, operating-point rule and candidate list are fixed here; nothing is re-tuned after a benchmark is read.

## 1. Diagnosis (measured this pass)

Scripts: `build/p80/diag_val.py --bench` → `build/p80/diag-val.json`; `build/p80/diag_lead.py val|clean|p67` →
`build/p80/diag-lead-*.json`. Each engine at its own P77/P79 val-calibrated point (finalv4 b 0, Ettin S1 b −0.1973,
E1 b −0.9451). "Lead" = show seconds a cut that overlaps a real promo takes before its first promo sentence; "tail" =
after its last; "false alarm" = cut overlapping no promo.

| show s cut by kind | val finalv4 | val Ettin | val E1 | clean finalv4 | clean Ettin | clean E1 | p67 finalv4 | p67 Ettin | p67 E1 |
|---|---|---|---|---|---|---|---|---|---|
| lead | 617.6 | 485.7 | 608.7 | **153.8** | **268.9** | **284.4** | **505.5** | **616.1** | **650.0** |
| tail | 153.3 | 293.6 | 215.2 | 137.6 | 123.8 | 120.7 | 338.5 | 317.9 | 331.3 |
| inside (between two promo stretches) | 172.6 | 212.9 | 172.6 | 17.5 | 19.3 | 19.3 | 0 | 87.8 | 71.9 |
| false alarm | 319.8 | 268.2 | 267.3 | 260.9 | 197.3 | 150.4 | 637.4 | 565.1 | 457.2 |

1. **The whole C1 miss is cut starts.** E1 vs finalv4 on clean: lead +130.6 s, false alarms −110.5 s, tail −16.9 s
   (net +4.8 s = the miss). Same direction on p67 (lead +144.5 s). Tails are not worse. P79's "boundary spill" is
   one-sided.
2. Lead seconds sit mostly 1–3 sentences before the first promo sentence (clean Ettin: 98.3 / 56.2 / 50.1 s at
   distance 1 / 2 / 3 of 268.9 s).
3. About half of the lead sentences inside each engine's cuts have that engine's own P(promo) < 0.5 (clean: finalv4 58 %
   of them, Ettin 52 %, E1 42 %) — the Swift detector's word-driven edge walks (`SegmentDetector.grow`: brand mentions
   up to 45 s back, lead-in rules) add them. The other half are the Reader's own early onsets. On Ettin's clean lead
   sentences finalv4 says promo only 27 % of the time, Ettin 48 %: the two readers disagree at onsets.
4. Val does not show it: Ettin's val lead is *lower* than finalv4's (485.7 vs 617.6 s). Finalv4's val Sens is 92.25
   vs 80.28 on clean — the 204 val episodes (sb58/sb65 shows) are very likely inside finalv4's stage-1 lineage
   (pre13dist from sb58+sb65), so the val target 1,263.4 s is finalv4's near-in-sample show cut, and val cannot be
   used to select a lead fix (any finalv4-leaning rule looks too good there). Hence fixed rules, no val selection
   beyond the single b_show scalar.
5. The new labels (`build/p79/weak/mid-agree-avail.json`, 2,206 episodes) are **positive-only** (A/S/N/I/O, no agreed
   show), 2,068 episodes are SPoRC shows Ettin never trained on, and their edges are LLM-teacher edges — training on
   them as-is pushes cut starts the wrong way.
6. **Stage 2 over Ettin features is not run:** every train-pool episode was in Ettin's training (`stage1.pt.json`:
   2,837 episodes = all of sb58/sb65/sb66/p69 minus the 46 val shows), so a stage 2 would learn from in-sample Ettin
   outputs; only the 204 val episodes are out of sample and they are the calibration set.

## 2. Fixed protocol, bars and hold-outs (unchanged from P77/P79)

- Operating point: one scalar b_show added to the show log-score; smallest value in [−4, 8] (14 bisection steps)
  whose show s cut on Pass 76's 204 val episodes ≤ finalv4's 1,263.4 s (`build/p77/s2_calib.py calibrate`, unchanged).
  Then clean (113) + p67 (200) scored ONCE with the app's Swift detector (`s2_calib.score`, unchanged).
- **C1:** clean Sens > 80.75 and show ≤ 569.9 s. **C2:** p67 Sens > 86.68 and show ≤ 1,542.2 s. Pass = C1 and C2.
- HOLD_TEST=1, HOLD_MULTIGENRE=1; fail-closed `reader_distill.py leakcheck build/phone-1029/results.json` with each
  run's exact env, logged in `build/p80/`. The 11 held-out test episodes are never read or scored.
- Reported for every candidate (not bars): Spec, PPV, LR+, `keyword_fp.py` split, and the §1 lead/tail split.
- At most two scored waves; three candidate scorings in total this pass (W1: 1, W2: 2).

## 3. Wave 1 — G1 "onset agreement" (no training; cached logits)

`build/p80/onset_gate.py score`. Inputs: P79's float16-rounded Ettin stage-1 logits (`build/p79/ettin-s1/logp.npz`)
and the cached finalv4 pair (SSD `p76-s2`). Per episode at b = 0: E1 = 0.5·log p_Ettin + 0.5·log p_finalv4 (P79's
recipe, unchanged). A run = maximal stretch with E1 P(show) < 0.5. Onset zone = the PRE = 2 sentences before each run
(not themselves in a run) + the run's first sentences up to (excluding) the first one where *each* reader alone has
P(show) < 0.5, at most K = 2. In the onset zone the show log-score = max(Ettin's, finalv4's); elsewhere E1. PRE, K
and α are fixed here (no sweep). Rationale: §1.1–1.3 — at onsets the readers disagree and the more conservative one
should decide; gating only ever moves toward the show, so recall away from onsets is E1's.

- Pass → G1 is the candidate (ship path §5). Fail → recorded; no PRE/K/α variant this pass.
- Expected mechanism check (not a bar): clean/p67 lead seconds below E1's 284.4 / 650.0 s.

## 4. Wave 2 — S1b: Ettin stage 1 fine-tuned for cut starts (+ mid-episode core labels)

One run, `build/p80/run-w2.sh` (detached, resumable). From `build/p77/ettin/stage1.pt` (INIT), same backbone
(jhu-clsp/ettin-encoder-68m), MAXLEN 2,048, ATTN banded, fp32, BATCH 1 × ACCUM 2, P78's padding/bucket/cache knobs.
- **Objective change (the lever):** `LEAD_W=3 LEAD_REACH=3` (new tagger knob, `build/p80/test_p80.py`): every human
  show label 1–3 sentences before a break start weighs 3×. Everything else as stage 1 (PROMO_W 2, PU, PU_ANCHOR 0.1,
  WEAK_W 0.5, WEAK_OVER_SHOW 1).
- **Data:** stage 1's corpus (sb58, sb65, sb66, p69 patterns; minus the 46 val shows) + 1,743 SPoRC mid episodes
  (SSD `p80/sporc-mid-episodes.json`, labels None) carrying `build/p80/weak/mid-core.json`: the agreed mid labels with
  each teacher run's first 2 and last 1 sentences dropped (runs ≤ 3 dropped) — interiors only, 40,109 sentences on
  1,857 episodes (§1.5: teacher edges never train starts).
- Schedule: 0.5 epoch, LR 2e-5 (encoder) / 2e-4 (head), 6 % warm-up then linear decay, seed 17. CKPT every 500 steps.
- Probe first (60 steps, same env): abort/downshift if swap grows > 512 MB, step time drifts > 2× or MPS OOMs.
- Candidates, each with the §2 protocol: **W2a** S1b alone (float16-rounded, as `build/p79/ettin_score.py`);
  **W2b** S1b ⊕ finalv4 geometric mean α 0.5 (E1's recipe, unchanged). Pass = either passes C1 + C2; if both pass,
  W2b ships only if it is not worse than W2a on both benchmarks' Sens (else W2a: one reader is cheaper).
- Scoring runs automatically at the end of `run-w2.sh` (`build/p80/w2_score.py`) → `build/p80/w2-result.json`.

## 5. On-device feasibility and ship path (only after a pass and his go-ahead)

- Ettin-68M: 68.2 M params ≈ 136 MB fp16 (P77 smoke: fp16 |Δp| 2.8e-7, torch.export OK). Per 1-h episode ≈ 12–15
  windows of 2,048 tokens ≈ 2·68 M·~30 k tokens ≈ 4 TFLOP → seconds on the iPhone GPU; peak activations at 2,048 tokens
  are tens of MB. Path: (a) Core ML (mlprogram, fp16, compute units GPU — coreai-build crashes for the ANE on Xcode
  27.2) or (b) a Swift/Metal ModernBERT port beside the ELECTRA tagger (RoPE, GeGLU, alternating 128-token local /
  global attention, OLMo BPE tokenizer). Either needs C3 (Swift-vs-Python parity on the benchmark rows).
- G1 / W2b keep the shipped finalv4 pair and add Ettin; the onset gate is ~20 lines over the probability rows before
  `SegmentDetector` (no detector change). Background budget: transcription already dominates; Ettin adds one encoder
  pass per window.
- Then C3, OOF folds, `build/p71/rule_v6.py`, and only with his explicit approval the 11-episode held-out check.

---

## Addendum A (after W1 ran, 1 Dec 13:10) — Wave 1 result: G1 FAILS as pre-registered

`build/p80/w1-result.json` (log `build/p80/w1.log`; leakcheck with stage 1's env `build/p80/leakcheck-w1.txt`, 0 on 11).
b_show −1.2483 (E1: −0.9451); val 93.80 Sens at 1,261.3 s (E1: 94.03 at 1,263.8 s — the gate was not a better val
frontier either).

| bench | engine | Sens | Spec | PPV | LR+ | show s cut | lead | all false alarms | keyword-only FA | bar |
|---|---|---|---|---|---|---|---|---|---|---|
| clean | E1 (P79) | 84.64 | 99.824 | 95.61 | 481.5 | 574.7 | 284.4 | 150.4 | 0.0 | C1 ✗ (+4.8) |
| clean | **G1** | **84.56** | 99.801 | 95.06 | 425.7 | **649.4** | 271.4 | 220.4 | 0.0 | **C1 ✗ (+79.5)** |
| p67 | E1 (P79) | 90.66 | 99.739 | 94.40 | 347.5 | 1,510.4 | 650.0 | 457.2 | 36.0 | C2 ✓ |
| p67 | **G1** | **90.74** | 99.755 | 94.73 | 370.6 | **1,417.8** | 631.9 | 378.1 | 30.1 | **C2 ✓** |

Why: the gate removed val show seconds, so val calibration moved b 0.30 towards promo; on clean that bought +70 s of
false alarms (all "selling"-word cuts) while lead fell only 13 s — the clean lead spill is mostly the detector's
word-driven edge walks, not the Readers' onsets (§1.3). On p67 the same trade was a clear win (−92.6 s, Sens +0.08).
No PRE/K/α variant will be run. The lesson for any later probability-space fix: with the val target fixed, a change
that lowers val show seconds is converted into a lower b, so it only helps a benchmark if its benefit there is
larger than on val.

## Addendum B (13:16) — Wave 2 pre-launch probe and the one downshift

Probe 1 (`build/p80/probe-w2-first.{json,log}`, exact env + INIT, 60 steps): 1.30 s/step, trend 0.99, MPS driver
5.2 GiB, process 7.06 GiB, but swap 5.47 → 6.10 GiB (+0.63 GiB > 512 MB; most of it during the cache/weights load, flat
over the last 20 steps). Per the guardrail, one downshift that leaves the maths untouched: EMPTY_CACHE 50 → 10, MPS
watermarks 0.8/0.6 → 0.7/0.5 (`build/p80/w2-env.sh`). Probe 2 (`build/p80/probe-w2.{json,log}`): swap 6.00 → 6.11
GiB (+0.11), trend 0.97, 1.33–1.37 s/step, process 6.74 GiB, checkpoint 1.1 s / 819 MB; losses identical to probe 1
step for step. Launched 13:18 (`build/p80/w2.log`, PID in `w2.log.pid`); in-run leakcheck 0 on 11; step 100 at
1.33 s/step, ETA 3.7 h. Window cache: 39,930 windows (stage 1's 35,198 + 4,732 SPoRC mid), 4,580 episodes, 2,203 shows.
