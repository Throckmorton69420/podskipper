#!/usr/bin/env python3
"""Cuts the shipped readers make on eval v9 that run over a wordless stretch of more than G s: how many, where, how much."""
import glob, json, os, sys
R = "/Users/shashankpandya/Developer/podskipper/build/"; sys.path[:0] = [R + "p83", R + "p81", R + "p98"]; import evalx, evalv2 as V
ev = {e["guid"]: e for e in evalx.episodes()}; TAG = "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5"
for cand, b in (("t400+s3b", .25), ("s3b", 0.)):
    p = V.cut_path(TAG, cand, b)
    if not os.path.exists(p): print("no file", p); continue
    C = json.load(open(p)); C = C.get("cuts", C); print(cand, b, len(C), "episodes", list(C)[:1]); n = {}; ex = []
    for k, cuts in C.items():
        e = ev.get(k)
        if not e: continue
        S = sorted(e["sents"], key=lambda s: s["start"]); G = [(a["end"], c["start"]) for a, c in zip(S, S[1:]) if c["start"] - a["end"] > 10]
        for c in cuts:
            for a, z in G:
                if c[0] < a and z < c[1]: ex.append((round(z - a), c[2], round(c[0]), round(c[1]), e["bench"], e["show"][:30], k))
    print("  cuts over a wordless stretch:", {g: sum(x[0] > g for x in ex) for g in (10, 15, 20, 30, 60)}, "of", sum(map(len, C.values())))
    for x in sorted(ex, reverse=True)[:25]: print("   ", x[:6])
