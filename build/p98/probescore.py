#!/usr/bin/env python3
"""probescore.py build | score — step 1 of the inserted-ad route (PLAN 29 Dec 07:00): what share of the exactly known added seconds does the shipped pair miss?"""
import glob, json, os, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; H = ROOT + "/build/p98/probe"; D = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p98/probe40"
sys.path[:0] = [f"{ROOT}/build/p83", f"{ROOT}/build/p81", f"{ROOT}/build/p98"]
from appsents import app_sentences   # 2 Jan 2027: rows per transcriber line left 3.8% of the app's sentences without a prediction (= "show")
ROWS = [r for r in json.load(open(f"{ROOT}/build/p98/probe40.json")) if r.get("spans") and os.path.exists(f"{D}/{r['n']}.json")]
if sys.argv[1] == "build":
    E = []
    for r in ROWS:
        t = json.load(open(f"{D}/{r['n']}.json")); json.dump([dict(l, words=l.get("words") or []) for l in t], open(f"{H}/tx/{r['n']}.json", "w"))
        E.append({"k": str(r["n"]), "sents": app_sentences(t)})
    json.dump(E, open(f"{H}/in/rss-episodes.json", "w")); print(len(E), "episodes", sum(len(e["sents"]) for e in E), "lines"); sys.exit()
import evalx, evalv2 as V
base, env = V.env_of("v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5"); EP = {e["k"]: e for e in json.load(open(f"{H}/in/rss-episodes.json"))}
def system(names, b):
    Z = [dict(np.load(f"{H}/out/{n}-rss-logp.npz")) for n in names]; out = {}
    for k, e in EP.items():
        P = V.softmax_b(sum(z[k].astype(np.float64) for z in Z) / len(Z), b)
        out[k] = V.swift_cuts(base, f"{H}/tx/{k}.json", [[s["start"], s["end"]] + [float(v) for v in p] for s, p in zip(e["sents"], P)], env)
    return out
rng = np.random.default_rng(29)
for name, C in (("s3b", system(["s3b"], 0.0)), ("t400+s3b", system(["t400", "s3b"], 0.25))):
    X = []; whole = []
    for r in ROWS:
        iv = V.union([(x[0], x[1]) for x in C[str(r["n"])] if x[2] in ("ad", "crossPromo")]); add = miss = 0
        for s, e in r["spans"]:
            c = V.cover(s, e, iv); add += e - s; miss += e - s - c
            if c < .1 * (e - s): whole.append((r["n"], r["show"], s, e))
        X.append((add, miss, r["seconds"] / 3600))
    X = np.array(X); ix = [rng.integers(0, len(X), len(X)) for _ in range(4000)]; share = lambda i: 100 * X[i, 1].sum() / X[i, 0].sum()
    d = [share(i) for i in ix]; print(f"{name:9} episodes {len(X)}  added {X[:,0].sum()/60:.0f} min  missed {share(np.arange(len(X))):.1f}% [{np.percentile(d,2.5):.1f}, {np.percentile(d,97.5):.1f}]  = {X[:,1].sum()/X[:,2].sum():.1f} s/h; spans under a tenth cut {len(whole)} of {sum(len(r['spans']) for r in ROWS)}; episodes with any miss > 5 s {(X[:,1]>5).sum()}")
    json.dump({"cuts": C, "whole": whole, "x": X.tolist()}, open(f"{H}/score-{name}.json", "w"))
    for w in whole: print("   ", w[0], w[1][:34], round(w[2]), "–", round(w[3]))
