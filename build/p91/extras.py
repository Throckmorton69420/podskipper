#!/usr/bin/env python3
"""extras.py <cand>…: the measures reported (never gating) with each G3 decision, vs t400+s3b, on eval v9's adjudicated labels:
plug-scored cost (S counted as ad), English-only cost, share of episodes with ≤ 10 heard AND ≤ 5 cut s/h, and v9 cost without the
channels in showleak.json. Cut grids and judged regions must exist already (g3.sh). → build/p91/extras-<cands>.json"""
import copy, json, os, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; C = sys.argv[1:]; REF = "t400+s3b"
os.environ["EVAL_GRID_MIN"] = "-2"; os.environ["P91_AVG"] = ",".join(c for c in C if "+" in c)
sys.path[:0] = [f"{ROOT}/build/p92", f"{ROOT}/build/p84", f"{ROOT}/build/p85", f"{ROOT}/build/p83"]
import evalv9 as E9
from edge_stage import english
V = E9.V; TAG = "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5"; SYS = {c: (TAG, c) for c in [REF, *C]}
eps = E9.episodes_v9(); ps = copy.deepcopy(eps)
for e in ps: e["labels"] = ["A" if l == "S" else l for l in e["labels"]]
leak = {c for v in json.load(open(f"{ROOT}/build/p91/showleak.json")).values() for c in v["channels"]}
X, res = E9.score(eps, SYS); Xp, _ = E9.score(ps, SYS); en = np.array([english(e) for e in eps]); cl = np.array([e["show"] not in leak for e in eps]); al = np.ones(len(eps), bool)
out = {}
for name, x, m in (("v9", X, al), ("plug-scored", Xp, al), ("English only", X, en), ("no leaked channel", X, cl)):
    sub = [e for e, k in zip(eps, m) if k]; out[name] = {"episodes": int(m.sum())}
    for c in SYS:
        s = V.metrics(x[c][m]); d = V.boot(x[REF][m], x[c][m], sub); out[name][c] = dict(V.rnd(s), vs_ref=d)
        print(f"{name:18} {int(m.sum())} eps {c:22} cost {s['cost s/h']:6.2f} heard {s['heard s/h']:5.2f} cut {s['show cut s/h']:5.2f} sens {s['sens']:6.2f} | Δcost {d['cost s/h']['delta']:+.2f} {d['cost s/h']['ci95']}")
for c in SYS:
    x = X[c]; ok = ((x[:, 0] - x[:, 1]) / x[:, 4] <= 10) & (x[:, 3] / x[:, 4] <= 5); out.setdefault("share ≤10 heard and ≤5 cut", {})[c] = float(ok.mean()); print(f"share meeting ≤10 heard and ≤5 cut s/h: {c:22} {100*ok.mean():.1f} %")
json.dump(out, open(f"{ROOT}/build/p91/extras-{'-'.join(C)}.json", "w"), indent=1, default=float)
