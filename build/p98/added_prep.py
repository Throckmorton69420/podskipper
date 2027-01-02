#!/usr/bin/env python3
"""Joins the added-ads sets, transcripts and the pair's predictions → SSD p98/added-eps.json, added_windows.py's input; prints what the labels hold. Nothing is trained here.
    ~/Developer/pk-ml/bin/python build/p98/added_prep.py   (episodes still missing a transcript or a prediction are left out and counted)"""
import collections, json, os, re, sys
import numpy as np
R = "/Users/shashankpandya/Developer/podskipper/build/"; D = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p98/"; sys.path[:0] = [R + "p81"]
import evalv2 as V
S = "CASNIO".index("S"); A = "CASNIO".index("A"); out = []; miss = collections.Counter(); seen = collections.defaultdict(set); tot = own = low = 0.0; lines = 0; first = {1: set(), 2: set()}; rep = [0, 0]; shows = collections.defaultdict(lambda: [0.0, 0.0])
norm = lambda t: " ".join(re.findall(r"[a-z0-9']+", t.lower()))
for rnd, f in ((1, "added-set.json"), (2, "added-set2.json")):
    for r in json.load(open(R + "p98/" + f)) if os.path.exists(R + "p98/" + f) else []:
        if not r["usable"]: continue
        k = r["k"]; t = f"{D}added/{k}.json"; L = [f"{D}added-pair/{n}/{k}.npy" for n in ("s3b", "t400")]
        if not os.path.exists(t): miss[f"round {rnd}: no transcript"] += 1; continue
        if not all(map(os.path.exists, L)): miss[f"round {rnd}: no prediction"] += 1; continue
        s = [dict(text=l["text"], start=l["start"], end=l["end"]) for l in json.load(open(t))]; Z = [np.load(p).astype(np.float64) for p in L]
        if not s or any(len(z) != len(s) for z in Z): miss[f"round {rnd}: lengths differ"] += 1; continue
        P = V.softmax_b(sum(Z) / 2, .25); out.append(dict(guid=k, show=r["show"], title=r["title"], net=r["net"], round=rnd, sents=s, breaks=r["breaks"], pair=[[round(float(x), 4) for x in p] for p in P]))
        for x, p in zip(s, P):
            d = max(1e-6, x["end"] - x["start"]); c = sum(max(0, min(x["end"], b) - max(x["start"], a)) for a, b in r["breaks"])
            if c < .8 * d: continue
            lines += 1; tot += d; own += d * (p[S] >= .5); n = norm(x["text"])
            if p[S] < .5: low += d * (p[A] + p[S] < .5); shows[r["show"]][0] += d; shows[r["show"]][1] += d * (p[A] < .5)
            if len(n.split()) >= 6: first[rnd].add((r["feed"], n)); rep[0] += rnd == 2; rep[1] += rnd == 2 and n in seen["any"]
            if rnd == 1: seen["any"].add(n)
json.dump(out, open(D + "added-eps.json", "w")); print(len(out), "episodes", collections.Counter(e["round"] for e in out), "| left out", dict(miss))
if out:
    print(f"worded lines inside breaks {lines}, {tot/60:.0f} min; own promotion by the pair {100*own/tot:.1f}%; of the rest the pair gives ad < .5 on {100*sum(v[1] for v in shows.values())/max(1,sum(v[0] for v in shows.values())):.1f}% of the seconds")
    if rep[0]: print(f"round 2's ad lines of 6 words or more already heard in round 1: {100*rep[1]/rep[0]:.0f}% of {rep[0]}")
    c = collections.Counter(e["net"] for e in out); print("largest host", c.most_common(1)[0][0], f"{100*c.most_common(1)[0][1]/len(out):.0f}% of episodes")
