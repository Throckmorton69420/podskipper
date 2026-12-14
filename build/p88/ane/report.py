#!/usr/bin/env python3
"""Pass 88: bench-68m.json + bench-big.json (bench.py) → ane/RESULTS.md: per-window and per-audio-hour cost of each
encoder size × precision × compute unit on this Mac, and what it means for the iPhone's ReaderPacing budget.
Constants measured this pass: 11.6 windows per audio hour (150 SPoRC episodes, the app's windows); phone (iPhone 16 Pro,
build e09d588, Pass 87 export) 68M Swift-CPU Reader 11.8 s per audio hour on screen, 65.5 s paced off screen (medians)."""
import json, os
D = os.path.dirname(os.path.abspath(__file__))
WPH = 11.6; PHONE_FG, PHONE_BG = 11.8, 65.5
GMAC = {"68m": (86.7, 81.6, 33.3), "150m": (225.9, 141.7, 57.2), "400m": (702.8, 240.5, 95.6)}   # linear, dense attn, band attn
rows = []
for f in ("bench-68m.json", "bench-big.json", "bench-band.json"):
    if os.path.exists(f"{D}/{f}"): rows += json.load(open(f"{D}/{f}"))
R = {(r["size"], r["quant"], r["cu"]): r for r in rows if "wall_s" in r}
L = ["# Pass 88 — Core ML / Neural Engine proxy for the Reader encoder (Mac M1 Pro, 16 GB)\n",
     "One 2,048-token window (the app's unit), Ettin encoders written in plain ops (`bench.py`; plain-ops vs HF max |Δh| = 0 "
     "for all three), converted to ML Programs (iOS 18 target), each package timed in a fresh process (median of 7 after "
     "a warm-up). 68M = the shipped S3b weights; 150M/400M = base weights (latency/memory proxy). Agreement = sentence-free "
     "token hidden states vs the float32 PyTorch forward on a real transcript window. fp16band = fp16 with block-banded "
     "sliding-window attention (64-token blocks, 192 keys per query block, instead of the 2,048² masked product). CPU s = process user+system time "
     "(what `ReaderPacing` and iOS's CPU limit count). NE share = the compute plan's estimated cost on the Neural Engine.\n",
     "| size | weights | unit | s/window | CPU s/window | first load s | peak MB | package MB | min / mean token cos | NE share |",
     "|---|---|---|---|---|---|---|---|---|---|"]
for size in ("68m", "150m", "400m"):
    for q in ("fp16", "fp16band", "int8", "int4"):
        for cu in ("CPU_ONLY", "CPU_AND_GPU", "CPU_AND_NE"):
            r = R.get((size, q, cu))
            if not r: continue
            ne = (r.get("plan") or {}).get("ne_cost_share")
            L.append(f"| {size} | {q} | {cu.replace('CPU_AND_', '').replace('CPU_ONLY', 'CPU')} | {r['wall_s']:.3f} | {r['cpu_s']:.3f} | {r['first_s']:.1f} | "
                     f"{r['peak_mb']} | {r['pkg_mb']} | {r['min_cos']:.4f} / {r['mean_cos']:.5f} | {'' if ne is None else f'{100 * ne:.0f} %'} |")
L += ["", f"## Per audio hour ({WPH} windows/h) — fp16, this Mac\n",
      "| size | GMAC/window (linear + dense-masked attn; band-aware attn) | NE s/h | NE CPU s/h | GPU s/h | CPU-only s/h (CPU s/h) |", "|---|---|---|---|---|---|"]
base = None
for size in ("68m", "150m", "400m"):
    ne, gp, cp = (R.get((size, "fp16", c)) for c in ("CPU_AND_NE", "CPU_AND_GPU", "CPU_ONLY"))
    if not ne: continue
    lin, att, band = GMAC[size]
    L.append(f"| {size} | {lin + att:.0f} ({lin + band:.0f}) | {WPH * ne['wall_s']:.1f} | {WPH * ne['cpu_s']:.2f} | "
             f"{WPH * gp['wall_s']:.1f} | {WPH * cp['wall_s']:.1f} ({WPH * cp['cpu_s']:.1f}) |")
    if size == "68m": base = (ne["wall_s"], lin + att)
L += ["", "## iPhone 16 Pro projection (to confirm on the phone)\n"]
if base:
    for size in ("150m", "400m"):
        ne = R.get((size, "fp16", "CPU_AND_NE"))
        if not ne: continue
        lin, att, _ = GMAC[size]; k = (lin + att) / base[1]
        L.append(f"- **{size}**: {k:.1f}× the 68M's work per window. Swift CPU Reader (today's path) scaled: ~{PHONE_FG * k:.0f} s/h on screen, "
                 f"~{PHONE_BG * k:.0f} s/h paced off screen (68M: {PHONE_FG} / {PHONE_BG}). Neural Engine on this Mac: {WPH * ne['wall_s']:.1f} s/h "
                 f"wall, {WPH * ne['cpu_s']:.2f} CPU-s/h, peak {ne['peak_mb']} MB.")
# fp16 agreement detail (tokdiag.py → tokdiag.jsonl)
if os.path.exists(f"{D}/tokdiag.jsonl"):
    L += ["", "## fp16 agreement: which tokens break (`tokdiag.py`)\n",
          "| package | unit | tokens < 0.99 cos | which | min cos other tokens | sentence-mean min / mean cos |", "|---|---|---|---|---|---|"]
    for l in open(f"{D}/tokdiag.jsonl"):
        if not l.startswith("{"): continue
        d = json.loads(l)
        L.append(f"| {d['pkg']} | {d['cu'].replace('CPU_AND_', '').replace('CPU_ONLY', 'CPU')} | {d['bad_tokens']} / {d['tokens']} | "
                 f"{' '.join(t.replace(chr(0x120), '_') for t in (d['bad_tok'] or [])[:6])} | {d['min_cos_excl_bad']} | {d['sent_min_cos']} / {d['sent_mean_cos']} |")
band = [(sz, R.get((sz, "fp16", "CPU_AND_NE")), R.get((sz, "fp16band", "CPU_AND_NE"))) for sz in ("68m", "400m")]
band = [(sz, a, b) for sz, a, b in band if a and b]
if band:
    L += ["", "## Band-aware sliding attention (fp16band vs fp16, Neural Engine)\n"]
    for sz, a, b in band:
        L.append(f"- **{sz}**: {a['wall_s']:.3f} → {b['wall_s']:.3f} s/window ({100 * (1 - b['wall_s'] / a['wall_s']):.0f} % less time), "
                 f"min cos {b['min_cos']:.4f}, peak {a['peak_mb']} → {b['peak_mb']} MB, first load {a['first_s']:.0f} → {b['first_s']:.0f} s.")
CONC = os.path.join(D, "conclusions.md")
if os.path.exists(CONC): L += ["", open(CONC).read().rstrip()]
open(f"{D}/RESULTS.md", "w").write("\n".join(L) + "\n"); print("\n".join(L))
