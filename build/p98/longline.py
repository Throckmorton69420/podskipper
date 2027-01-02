#!/usr/bin/env python3
"""How much of a line the pair calls ad stays in, by the line's length (probe, inside exact breaks, lines whose neighbours are ad too)."""
import json, sys, collections
R = "/Users/shashankpandya/Developer/podskipper/build/"; sys.path[:0] = [R + "p83", R + "p81"]; import evalv2 as V, numpy as np
E = {e["k"]: e["sents"] for e in json.load(open(R + "p98/probe/in/rss-episodes.json"))}; Z = [np.load(R + f"p98/probe/out/{n}-rss-logp.npz") for n in ("s3b", "t400")]; C = json.load(open(R + "p98/probe/score-t400+s3b.json"))["cuts"]; B = collections.defaultdict(list)
for r in json.load(open(R + "p98/probe40.json")):
    k = str(r["n"])
    if not r.get("spans") or k not in E: continue
    S = E[k]; P = V.softmax_b(sum(z[k].astype(float) for z in Z) / 2, .25); cut = V.union([(x[0], x[1]) for x in C[k] if x[2] in ("ad", "crossPromo")])
    for i, x in enumerate(S):
        if P[i][1] < .9 or not any(s - .5 <= x["start"] and x["end"] <= e + .5 for s, e in r["spans"]) or i in (0, len(S) - 1) or min(P[i-1][1], P[i+1][1]) < .5: continue
        d = x["end"] - x["start"]; B[min(7, int(d // 3))].append((d, V.cover(x["start"], x["end"], cut)))
for b in sorted(B): v = B[b]; print(f"{3*b:2}–{3*b+3} s: {len(v):4} lines, left in {sum(d-c for d,c in v):5.0f} s of {sum(d for d,_ in v):5.0f}; lines with > 3 s left {sum(d-c>3 for d,c in v)}")
