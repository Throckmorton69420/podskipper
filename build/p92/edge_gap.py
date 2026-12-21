#!/usr/bin/env python3
"""Pass 92 round-2 item 5, step 1 (text timestamps only, no audio): at the shipped pair's break edges on eval v9, does the
pause between sentences single out the TRUE edge? The pause is free on the phone (transcript timestamps) and neither the
Reader nor the decoder reads it today.

For every pair cut (t400+s3b, v83b decoder, b = +0.25) overlapping an ad run (eval-v9 label A; S plug counts as ad-side,
None is skipped), each of its two edges is matched to the nearest true run edge within ±W sentences. Candidates = the
sentence boundaries within ±W of the true edge. Reported, for edges the pair got right and wrong (by ≥ 1 sentence):
  · AUC of the pause (start[i] − end[i−1]) for the true boundary vs the other candidates
  · how often the true boundary has the longest pause among the candidates (chance ≈ 1/(2W+1))
  · for wrong edges: how often the true boundary's pause beats the pause at the pair's own boundary
    python3 build/p92/edge_gap.py [W]"""
import json, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"
for p in ("build/p84", "build/p83", "build/p81"): sys.path.insert(0, f"{ROOT}/{p}")
import evalv9 as E9
W = int(sys.argv[1]) if len(sys.argv) > 1 else 6
C = json.load(open(f"{ROOT}/build/p83/evalx/cuts/v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5/t400+s3b/+0.25.json"))
res = {"right": [], "wrong": []}; beats = []; err_secs = {"right": [], "wrong": []}
for e in E9.episodes_v9():
    tx = json.load(open(e["tx"])); L = e["labels"]; n = len(tx)
    st = np.array([s["start"] for s in tx]); en = np.array([s["end"] for s in tx])
    gap = np.r_[np.inf, st[1:] - en[:-1]]                 # gap[i] = pause before sentence i
    adish = np.array([l in ("A", "S") for l in L])
    # true edges: boundary i is a start edge if adish[i] and not adish[i-1]; an end edge if adish[i-1] and not adish[i]
    starts = [i for i in range(1, n) if adish[i] and not adish[i - 1] and L[i - 1] is not None]
    ends = [i for i in range(1, n) if adish[i - 1] and not adish[i] and L[i] is not None]
    for cs, ce, kind in C.get(e["guid"], []):
        inside = np.where((st < ce) & (en > cs))[0]
        if len(inside) == 0 or not adish[inside].any(): continue
        for pb, true in ((inside[0], starts), (inside[-1] + 1, ends)):   # the pair's boundary index
            if not true or pb <= 0 or pb >= n: continue
            t = min(true, key=lambda i: abs(i - pb))
            if abs(t - pb) > W: continue
            cand = [i for i in range(max(1, t - W), min(n - 1, t + W) + 1)]
            g = gap[cand]; gt = gap[t]
            others = np.delete(g, cand.index(t))
            auc = (np.sum(gt > others) + 0.5 * np.sum(gt == others)) / max(1, len(others))
            key = "right" if t == pb else "wrong"
            res[key].append((auc, float(gt >= g.max()), len(cand)))
            err_secs[key].append(abs(st[t] - st[pb]))
            if key == "wrong": beats.append(float(gt > gap[pb]))
for k, v in res.items():
    if not v: continue
    a = np.array(v)
    print(f"{k:5} edges {len(v):5}: pause AUC true-vs-candidates {a[:, 0].mean():.3f} · true boundary has the longest pause "
          f"{100 * a[:, 1].mean():.1f} % (chance {100 * np.mean(1 / a[:, 2]):.1f} %) · |edge error| median {np.median(err_secs[k]):.1f} s")
if beats: print(f"wrong edges: the true boundary's pause is longer than the pair's own boundary's in {100 * np.mean(beats):.1f} % of {len(beats)}")
json.dump({k: np.array(v).tolist() for k, v in res.items()}, open(f"{ROOT}/build/p92/edge_gap-W{W}.json", "w"))
