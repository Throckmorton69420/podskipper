#!/usr/bin/env python3
"""Wordless stretches: how long inside exactly known added breaks (probe40 + the added set so far), and which cuts on eval v9 span one (pair, v83b)."""
import glob, json, os, sys, numpy as np
R = "/Users/shashankpandya/Developer/podskipper/build/"; D = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p98/"; sys.path[:0] = [R + "p83", R + "p81", R + "p98"]
from appsents import app_sentences
def gaps(S): return [(a["end"], b["start"]) for a, b in zip(S, S[1:]) if b["start"] - a["end"] > 5]
X = [(r["show"], json.load(open(f"{D}probe40/{r['n']}.json")), r["spans"]) for r in json.load(open(R + "p98/probe40.json")) if r.get("spans") and os.path.exists(f"{D}probe40/{r['n']}.json")]
X += [(r["show"], json.load(open(f"{D}added/{r['k']}.json")), r["breaks"]) for r in json.load(open(R + "p98/added-set.json")) if r["usable"] and os.path.exists(f"{D}added/{r['k']}.json")]
inside = []; between = []; nb = 0
for show, t, br in X:
    G = gaps(app_sentences(t)); nb += len(br)
    M = []                                       # added stretches that touch are one break
    for s, e in sorted((b[0], b[1]) for b in br):
        if M and s - M[-1][1] < 2: M[-1][1] = max(e, M[-1][1])
        else: M.append([s, e])
    for a, b in G:
        if any(s + .5 < a and b < e - .5 for s, e in M): inside.append((round(b - a, 1), show))
        elif not any(a < e and b > s for s, e in M): between.append((round(b - a, 1), show))
inside.sort(reverse=True); g = np.array([x[0] for x in inside]); print(len(X), "episodes", nb, "added stretches; wordless > 5 s inside a break:", len(g)); print("longest inside", inside[:12]); print({t: int((g > t).sum()) for t in (10, 15, 20, 30, 45, 60)}, "| outside breaks", {t: sum(x[0] > t for x in between) for t in (10, 15, 20, 30, 45, 60)})
