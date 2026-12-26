#!/usr/bin/env python3
"""Held-out podcast set (148 SPoRC feed episodes of his 46 shows, never trained on). REPORTED ONLY, never a gate (PLAN 26 Dec).
    rss.py cuts <cand>…    the app's decoder (evalv9's shipped tag) at each candidate's operating point b (BIAS) → p91/rss/cuts/<cand>.json
    rss.py pool <tag> <cand>…  maximal regions any candidate cuts as ad/network promo, not judged yet → blind batch (tag) + pool.json
    rss.py report <cand>…  seconds per hour: false cut (SHOW), missed ad (AD found by any reader, not cut); plugs neutral
Truth outside the pooled regions is unknown: an ad NO reader cuts is invisible here, so 'missed' is relative to the pool (TREC-style)."""
import glob, json, os, random, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; S = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p91/rss"; HERE = f"{ROOT}/build/p91/rss"
sys.path[:0] = [f"{ROOT}/build/p83", f"{ROOT}/build/p81"]
import evalx, evalv2 as V
TAG = "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5"; BIAS = {"s3b": 0.0}; B = lambda c: BIAS.get(c, float(os.environ.get("B", "0.25")))
os.makedirs(f"{HERE}/tx", exist_ok=True); os.makedirs(f"{HERE}/cuts", exist_ok=True)
EPS = json.load(open(f"{S}/data/rss-episodes.json"))
def logits(c):
    Z = [dict(np.load(sorted(glob.glob(f"{S}/out/*/{n}-rss-logp.npz"))[0])) for n in c.split("+")]   # eager: npz reads aren't thread-safe
    return lambda k: sum(z[k].astype(np.float64) for z in Z) / len(Z)
def cuts(c):
    from concurrent.futures import ThreadPoolExecutor
    L = logits(c); base, env = V.env_of(TAG); b = B(c)
    def job(e):
        tx = f"{HERE}/tx/{e['k']}.json"
        if not os.path.exists(tx): json.dump([dict(s, words=[]) for s in e["sents"]], open(tx, "w"))
        P = V.softmax_b(L(e["k"]), b); return e["k"], V.swift_cuts(base, tx, [[s["start"], s["end"]] + [float(v) for v in r] for s, r in zip(e["sents"], P)], env)
    with ThreadPoolExecutor(4) as ex: out = dict(ex.map(job, EPS))
    json.dump(out, open(f"{HERE}/cuts/{c}.json", "w")); print(c, "b", b, "ad cuts", sum(x[2] in ("ad", "crossPromo") for v in out.values() for x in v), "episodes cut", sum(any(x[2] in ("ad", "crossPromo") for x in v) for v in out.values()))
def inside(e, cs):
    iv = V.union([(x[0], x[1]) for x in cs[e["k"]] if x[2] in ("ad", "crossPromo")]); return [V.cover(s["start"], s["end"], iv) > .5 * (s["end"] - s["start"]) for s in e["sents"]]
def pool(tag, cands):
    P = json.load(open(f"{HERE}/pool.json")) if os.path.exists(f"{HERE}/pool.json") else []; C = [json.load(open(f"{HERE}/cuts/{c}.json")) for c in cands]; new = []
    for e in EPS:
        cov = {i for r in P if r["k"] == e["k"] for i in range(r["a"], r["b"] + 1)}; M = [inside(e, c) for c in C]; g = []
        for i in range(len(e["sents"])):
            if i in cov or not any(m[i] for m in M): continue
            if g and i - g[-1][-1] <= 2: g[-1].append(i)
            else: g.append([i])
        new += [dict(id=f"{e['k']}#{x[0]}-{x[-1]}", k=e["k"], a=x[0], b=x[-1]) for x in g]
    json.dump(P + new, open(f"{HERE}/pool.json", "w")); random.Random(26).shuffle(new); T = {e["k"]: e["sents"] for e in EPS}
    json.dump([dict(id=r["id"], lines=[dict(n=i, judge=r["a"] <= i <= r["b"], text=T[r["k"]][i]["text"]) for i in range(max(0, r["a"] - 3), min(len(T[r["k"]]), r["b"] + 4))]) for r in new], open(f"{HERE}/batch-{tag}.json", "w"))
    print(len(new), "new regions", sum(r["b"] - r["a"] + 1 for r in new), "sentences")
def report(cands):
    pool_ = {r["id"]: r for r in json.load(open(f"{HERE}/pool.json"))}; v = {o["id"]: o for f in glob.glob(f"{HERE}/out-*.json") for o in json.load(open(f))}
    print("regions", len(pool_), "unjudged", len(set(pool_) - set(v))); lab = {e["k"]: [None] * len(e["sents"]) for e in EPS}
    for i, r in pool_.items():
        if i in v:
            for n in range(r["a"], r["b"] + 1):
                o = v[i]; lab[r["k"]][n] = {"AD": "A", "PLUG": "S", "SHOW": "C"}.get(o["verdict"]) or ("A" if n in o.get("ad_lines", []) else "S" if n in o.get("plug_lines", []) else "C" if o["verdict"] == "MIXED" else None)
    H = sum(e["sents"][-1]["end"] for e in EPS) / 3600; R = {}
    for c in cands:
        cs = json.load(open(f"{HERE}/cuts/{c}.json")); R[c] = np.array([[sum(s["end"] - s["start"] for s, m, l in zip(e["sents"], inside(e, cs), lab[e["k"]]) if l == L and m == want) for L, want in (("C", True), ("A", False), ("A", True), ("S", True))] for e in EPS])
    hrs = np.array([e["sents"][-1]["end"] / 3600 for e in EPS]); rng = np.random.default_rng(26); pk = [rng.integers(0, len(EPS), len(EPS)) for _ in range(2000)]; ref = cands[0]
    cost = lambda x, i: (x[i, 1].sum() + 2 * x[i, 0].sum()) / hrs[i].sum()
    for c in cands:
        x = R[c]; t = x.sum(0); d = [cost(x, i) - cost(R[ref], i) for i in pk]
        print(f"{c:22} false cut {t[0]/H:6.2f} s/h  missed {t[1]/H:6.2f}  ads cut {t[2]/H:6.2f}  precision {100*t[2]/max(t[0]+t[2],1e-9):5.1f} %  cost {cost(x, np.arange(len(EPS))):6.2f}  Δ vs {ref} {cost(x, np.arange(len(EPS)))-cost(R[ref], np.arange(len(EPS))):+.2f} [{np.percentile(d,2.5):+.2f}, {np.percentile(d,97.5):+.2f}]")
if __name__ == "__main__":
    a = sys.argv[2:]; [cuts(c) for c in a] if sys.argv[1] == "cuts" else pool(a[0], a[1:]) if sys.argv[1] == "pool" else report(a)
