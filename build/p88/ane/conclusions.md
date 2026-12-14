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
