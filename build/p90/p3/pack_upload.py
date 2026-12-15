#!/usr/bin/env python3
"""Pass 90 P3: the DAPT probe bucket ("a", ~1.29B tokens) as one Kaggle dataset: all win-a-*.npy windows shuffled
globally (seed 90; parts are ordered by category) into shards of ≤ 160,000 windows (uint16 [n, 2048], ~655 MB).
    pack_upload.py <bucket a|b> <out dir>"""
import glob, json, os, sys
import numpy as np
SRC = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p90/dapt"; B, OUT = sys.argv[1], sys.argv[2]; os.makedirs(OUT, exist_ok=True)
fs = sorted(glob.glob(f"{SRC}/win-{B}-*.npy")); n = [np.load(f, mmap_mode="r").shape[0] for f in fs]; N = sum(n)
perm = np.random.default_rng(90).permutation(N); SH = 160_000
allw = np.empty((N, 2048), dtype=np.uint16); o = 0
for f, k in zip(fs, n):
    allw[o:o + k] = np.load(f); o += k
for i in range(0, N, SH):
    np.save(f"{OUT}/dapt-{B}-{i // SH:02d}.npy", allw[perm[i:i + SH]]); print("shard", i // SH, flush=True)
json.dump({"bucket": B, "windows": int(N), "tokens_incl_specials": int(N) * 2048, "shards": (N + SH - 1) // SH, "seed": 90,
           "source": "SPoRC turns, leak-audited (build/p90/p3/dapt_corpus.py)"}, open(f"{OUT}/dapt-{B}.json", "w"))
