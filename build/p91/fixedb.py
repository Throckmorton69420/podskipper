#!/usr/bin/env python3
"""fixedb.py <cand>…: eval v9 cost at each FIXED operating point (the app ships one), candidate vs t400+s3b: at the same b, and against the pair at its shipped +0.25.
(The gate's cross-fitted cost picks b per fold.) → build/p91/fixedb-<cands>.json"""
import json, os, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; C = sys.argv[1:]; REF = "t400+s3b"
os.environ["EVAL_GRID_MIN"] = "-2"; os.environ["P91_AVG"] = ",".join(c for c in C if "+" in c)
sys.path[:0] = [f"{ROOT}/build/p84", f"{ROOT}/build/p85", f"{ROOT}/build/p83"]
import evalv9 as E9, inspect
V = E9.V; TAG = "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5"; eps = E9.episodes_v9()
if "--src" in C: print(inspect.getsource(E9.score)); sys.exit()
import copy
ps = copy.deepcopy(eps)
for e in ps: e["labels"] = ["A" if l == "S" else l for l in e["labels"]]
grid = [round(-2 + .25 * i, 2) for i in range(25)]; out = {}
for name, E in (("v9", eps), ("plug-scored", ps)):
    T = {c: V.load_tallies(TAG, c, E) for c in [REF, *C]}; out[name] = {}
    for c in C:
        print(f"\n{name}: {c} vs {REF}\n    b   ref cost  cand cost   Δ same b                    Δ vs pair at +0.25")
        for b in grid:
            if b > 1.5 or b < -1.25: continue
            r, m = V.metrics(T[REF][b]), V.metrics(T[c][b]); s = V.boot(T[REF][b], T[c][b], E)["cost s/h"]; f = V.boot(T[REF][.25], T[c][b], E)["cost s/h"]
            out[name].setdefault(c, {})[b] = dict(ref=r["cost s/h"], cand=m["cost s/h"], heard=m["heard s/h"], cut=m["show cut s/h"], same=s, vs_shipped=f)
            print(f"{b:+.2f}  {r['cost s/h']:7.2f}  {m['cost s/h']:8.2f}   {s['delta']:+.2f} {s['ci95']}   {f['delta']:+.2f} {f['ci95']}")
        d = np.mean([V.metrics(T[c][b])["cost s/h"] - V.metrics(T[REF][b])["cost s/h"] for b in grid if -1 <= b <= 1]); print(f"mean Δ over b −1…+1: {d:+.2f}"); out[name][c]["mean −1…+1"] = d
json.dump(out, open(f"{ROOT}/build/p91/fixedb-{'-'.join(C)}.json", "w"), indent=1, default=float)
