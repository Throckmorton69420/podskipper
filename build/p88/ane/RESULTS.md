# Pass 88 — Core ML / Neural Engine proxy for the Reader encoder (Mac M1 Pro, 16 GB)

One 2,048-token window (the app's unit), Ettin encoders written in plain ops (`bench.py`; plain-ops vs HF max |Δh| = 0 for all three), converted to ML Programs (iOS 18 target), each package timed in a fresh process (median of 7 after a warm-up). 68M = the shipped S3b weights; 150M/400M = base weights (latency/memory proxy). Agreement = sentence-free token hidden states vs the float32 PyTorch forward on a real transcript window. fp16band = fp16 with block-banded sliding-window attention (64-token blocks, 192 keys per query block, instead of the 2,048² masked product). CPU s = process user+system time (what `ReaderPacing` and iOS's CPU limit count). NE share = the compute plan's estimated cost on the Neural Engine.

| size | weights | unit | s/window | CPU s/window | first load s | peak MB | package MB | min / mean token cos | NE share |
|---|---|---|---|---|---|---|---|---|---|
| 68m | fp16 | CPU | 0.306 | 0.784 | 1.5 | 692 | 139 | 0.9684 / 0.99997 |  |
| 68m | fp16 | GPU | 0.113 | 0.013 | 1.7 | 798 | 139 | 0.9999 / 1.00000 |  |
| 68m | fp16 | NE | 0.256 | 0.002 | 38.7 | 602 | 139 | 0.9998 / 1.00000 | 99 % |
| 68m | fp16band | CPU | 0.178 | 0.438 | 1.3 | 709 | 132 | 0.9982 / 0.99999 |  |
| 68m | fp16band | GPU | 0.086 | 0.013 | 2.0 | 764 | 132 | 0.9997 / 1.00000 |  |
| 68m | fp16band | NE | 0.168 | 0.002 | 71.9 | 582 | 132 | 0.9993 / 1.00000 | 99 % |
| 68m | int8 | CPU | 0.316 | 0.798 | 1.3 | 660 | 74 | 0.9400 / 0.99993 |  |
| 68m | int8 | GPU | 0.154 | 0.013 | 2.9 | 629 | 74 | 0.8682 / 0.99987 |  |
| 68m | int8 | NE | 0.254 | 0.002 | 41.9 | 684 | 74 | -0.1694 / 0.96511 | 99 % |
| 68m | int4 | CPU | 0.331 | 0.768 | 1.4 | 699 | 45 | 0.0903 / 0.99682 |  |
| 68m | int4 | GPU | 0.133 | 0.014 | 1.8 | 577 | 45 | 0.0906 / 0.99683 |  |
| 68m | int4 | NE | 0.304 | 0.098 | 30.8 | 598 | 45 | 0.0905 / 0.99682 | 50 % |
| 150m | fp16 | CPU | 0.552 | 1.385 | 2.5 | 1022 | 293 | -0.5214 / 0.99733 |  |
| 150m | fp16 | GPU | 0.235 | 0.017 | 3.9 | 1109 | 293 | 0.9970 / 0.99999 |  |
| 150m | fp16 | NE | 0.481 | 0.003 | 78.8 | 756 | 293 | -0.3752 / 0.99765 | 99 % |
| 150m | int8 | CPU | 0.665 | 1.401 | 2.5 | 890 | 151 | -0.6088 / 0.99653 |  |
| 150m | int8 | GPU | 0.337 | 0.016 | 3.0 | 809 | 151 | -0.6117 / 0.99602 |  |
| 150m | int8 | NE | 0.474 | 0.003 | 92.2 | 726 | 151 | -0.6031 / 0.64105 | 99 % |
| 150m | int4 | CPU | 0.515 | 1.403 | 2.0 | 873 | 89 | -0.6362 / 0.89834 |  |
| 150m | int4 | GPU | 0.236 | 0.015 | 1.7 | 669 | 89 | -0.6357 / 0.89772 |  |
| 150m | int4 | NE | 0.570 | 0.223 | 54.5 | 956 | 89 | -0.6381 / 0.89723 | 41 % |
| 400m | fp16 | CPU | 1.021 | 2.800 | 6.0 | 1967 | 762 | -0.2525 / 0.99863 |  |
| 400m | fp16 | GPU | 0.542 | 0.018 | 7.1 | 2133 | 762 | 0.9366 / 0.99996 |  |
| 400m | fp16 | NE | 0.928 | 0.003 | 161.7 | 1235 | 762 | -0.2726 / 0.99879 | 99 % |
| 400m | fp16band | CPU | 0.906 | 1.763 | 12.0 | 1700 | 755 | -0.3530 / 0.99887 |  |
| 400m | fp16band | GPU | 0.464 | 0.028 | 7.6 | 2015 | 755 | 0.9982 / 1.00000 |  |
| 400m | fp16band | NE | 0.626 | 0.003 | 326.2 | 1216 | 755 | -0.2754 / 0.99854 | 99 % |
| 400m | int8 | CPU | 1.064 | 2.830 | 4.5 | 1648 | 386 | 0.7490 / 0.99935 |  |
| 400m | int8 | GPU | 0.831 | 0.020 | 4.5 | 1318 | 386 | -0.2173 / 0.99880 |  |
| 400m | int8 | NE | 0.905 | 0.003 | 162.9 | 1158 | 386 | -0.2709 / 0.50718 | 99 % |
| 400m | int4 | CPU | 1.020 | 2.793 | 4.9 | 1477 | 221 | -0.3278 / 0.96795 |  |
| 400m | int4 | GPU | 0.569 | 0.020 | 3.9 | 949 | 221 | -0.3273 / 0.96791 |  |
| 400m | int4 | NE | 1.256 | 0.684 | 104.4 | 1645 | 221 | -0.3250 / 0.96782 | 23 % |

## Per audio hour (11.6 windows/h) — fp16, this Mac

| size | GMAC/window (linear + dense-masked attn; band-aware attn) | NE s/h | NE CPU s/h | GPU s/h | CPU-only s/h (CPU s/h) |
|---|---|---|---|---|---|
| 68m | 168 (120) | 3.0 | 0.02 | 1.3 | 3.6 (9.1) |
| 150m | 368 (283) | 5.6 | 0.03 | 2.7 | 6.4 (16.1) |
| 400m | 943 (798) | 10.8 | 0.04 | 6.3 | 11.8 (32.5) |

## iPhone 16 Pro projection (to confirm on the phone)

- **150m**: 2.2× the 68M's work per window. Swift CPU Reader (today's path) scaled: ~26 s/h on screen, ~143 s/h paced off screen (68M: 11.8 / 65.5). Neural Engine on this Mac: 5.6 s/h wall, 0.03 CPU-s/h, peak 756 MB.
- **400m**: 5.6× the 68M's work per window. Swift CPU Reader (today's path) scaled: ~66 s/h on screen, ~367 s/h paced off screen (68M: 11.8 / 65.5). Neural Engine on this Mac: 10.8 s/h wall, 0.04 CPU-s/h, peak 1235 MB.

## fp16 agreement: which tokens break (`tokdiag.py`)

| package | unit | tokens < 0.99 cos | which | min cos other tokens | sentence-mean min / mean cos |
|---|---|---|---|---|---|
| 150m/fp16.mlpackage | CPU | 6 / 2048 | ? , _the . . . | 0.99432 | 0.999033 / 0.9997921 |
| 150m/fp16.mlpackage | NE | 22 / 2048 | . . . _the . , | 0.99138 | 0.998355 / 0.9994805 |
| 400m/fp16.mlpackage | CPU | 7 / 2048 | , . _for _of . _for | 0.99207 | 0.999143 / 0.9999675 |
| 400m/fp16.mlpackage | GPU | 1 / 2048 | _for | 0.99628 | 0.999924 / 0.9999984 |
| 68m/fp16.mlpackage | NE | 0 / 2048 |  | 0.99984 | 1.0 / 0.9999998 |

## Band-aware sliding attention (fp16band vs fp16, Neural Engine)

- **68m**: 0.256 → 0.168 s/window (34 % less time), min cos 0.9993, peak 602 → 582 MB, first load 39 → 72 s.
- **400m**: 0.928 → 0.626 s/window (33 % less time), min cos -0.2754, peak 1235 → 1216 MB, first load 162 → 326 s.

## What this means for the iPhone (Pass 88 reading; phone confirmation still open)

1. **Neural Engine changes the budget.** `ReaderPacing` paces CPU time (0.4 CPU-s per wall-s off screen) because
   today's Reader is Swift on the CPU: 11.8 s per audio hour on screen and 65.5 s off screen on the 16 Pro. On the
   Neural Engine the encoder costs ~0.002–0.003 CPU-s per window at every size, so CPU pacing stops binding. That
   includes 400M. iOS lets Core ML use the Neural Engine in the background but not the GPU, so the GPU rows only matter
   on screen.
2. **Size is affordable; quality is the gate.** On this M1 Pro's Neural Engine (11 TOPS; the A18 Pro's is rated 35),
   per audio hour costs **68M 3.0 s → 2.0 s with band attention, 150M 5.6 s, 400M 10.8 s → 7.3 s with band
   attention**. Peak memory is 0.6 / 0.8 / 1.2 GB, against the 6.33 GB the increased-memory entitlement allows. The
   catch is that e150 does **not** separate better than S3b on eval v9 (ΔPR −0.064 [−0.156, 0.013],
   `build/p87/discrim-v9.md`). A bigger encoder ships only once stage 1 (whole-SPoRC teacher labels → S5 / T400
   distillation) shows a separation gain under the Amendment C rule.
3. **Ship fp16 and use band attention. No weight quantization.** int8 and int4 are no faster on the Neural Engine
   or GPU, and they break agreement (int8 NE mean cos 0.51–0.64; int4 falls back to the CPU for 60–77 % of cost).
   Block-banded sliding attention is exact (|Δh| 0 vs HF) and saves about a third of each window at 68M and 400M.
4. **fp16 risk is per-token, not per-sentence.** For the base 150M/400M on the CPU and Neural Engine, 6–22 of 2,048
   tokens (punctuation, "the", "for") fall below 0.99 cos. Their sentence means still agree ≥ 0.998, and the trained
   68M S3b has none. Any trained candidate gets the same `tokdiag.py` check, plus a Reader-level parity check (stage-1
   labeller: Core ML vs MPS log-probs) before it ships.
5. **First load is the hidden cost.** The Neural Engine compile at first load takes 72 s (68M) to 326 s (400M band)
   on this Mac. The app must compile once per model version in the foreground, or ship a precompiled `.mlmodelc`
   and let the OS cache the specialization, and must never recompile in a background task.
6. **Text + SPoRC acoustics hybrid: not pursued.** SPoRC's acoustic features are diarized per-turn MFCC/pitch
   summaries computed offline. The phone can't produce the same inputs, and Pass 74/75 audio side features reached
   only AUC 0.56–0.58.

**Next on device (needs the phone):** a Core ML Reader build (68M fp16band on the Neural Engine) timed by the existing
Reader timing tour, on screen and off screen. Pass criterion: per-hour wall time ≤ today's, CPU-s per hour ≤ 1, no
jetsam, and identical cuts on the 11 test episodes.
