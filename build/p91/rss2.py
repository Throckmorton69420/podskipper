#!/usr/bin/env python3
"""The held-out podcast set on RE-JOINED lines (build/p95/rejoin.py) vs the original broken lines; same episodes, same readers, scored by time.
    rss2.py cuts <cand>…       decoder cuts on the joined text → p91/rss/cuts/J:<cand>.json
    rss2.py pool <tag> <sys>…  seconds a system cuts where nothing is judged yet → blind batch-J<tag>.json (joined lines); verdicts in outJ-<tag>.json
    rss2.py report <sys>…      <sys> = cand (original text) or J:cand; first = reference"""
import glob, json, os, random, sys
import numpy as np
sys.argv, ARG = ["x", "none"], sys.argv
exec(open("/Users/shashankpandya/Developer/podskipper/build/p91/rss.py").read().split("if __name__")[0])
S2 = S.replace("p91/rss", "p91/rss2"); E2 = json.load(open(f"{S2}/data/rss-episodes.json")); O = {e["k"]: e for e in EPS}; J = {e["k"]: e for e in E2}
def cuts2(c):
    from concurrent.futures import ThreadPoolExecutor
    Z = [dict(np.load(sorted(glob.glob(f"{S2}/out/*/{n}-rss-logp.npz"))[0])) for n in c.split("+")]; base, env = V.env_of(TAG); b = B(c); os.makedirs(f"{HERE}/txj", exist_ok=True)
    def job(e):
        tx = f"{HERE}/txj/{e['k']}.json"
        if not os.path.exists(tx): json.dump([dict(text=s["text"], start=s["start"], end=s["end"], words=[]) for s in e["sents"]], open(tx, "w"))
        P = V.softmax_b(sum(z[e["k"]].astype(np.float64) for z in Z) / len(Z), b); return e["k"], V.swift_cuts(base, tx, [[s["start"], s["end"]] + [float(v) for v in r] for s, r in zip(e["sents"], P)], env)
    with ThreadPoolExecutor(4) as ex: out = dict(ex.map(job, E2))
    json.dump(out, open(f"{HERE}/cuts/J:{c}.json", "w")); print("J:" + c, "b", b, "ad cuts", sum(x[2] in ("ad", "crossPromo") for v in out.values() for x in v))
def judged():
    """k → list of (start, end, label) judged intervals: the first pool on original lines, later pools on joined lines (first verdict wins)"""
    iv = {k: [] for k in O}
    def add(files, pool_, src):
        v = {o["id"]: o for f in files for o in json.load(open(f))}
        for r in pool_:
            o = v.get(r["id"]);
            if not o: continue
            for n in range(r["a"], r["b"] + 1):
                if "only" in r and n not in r["only"]: continue
                l = {"AD": "A", "PLUG": "S", "SHOW": "C"}.get(o["verdict"]) or ("A" if n in o.get("ad_lines", []) else "S" if n in o.get("plug_lines", []) else "C" if o["verdict"] == "MIXED" else "?")
                s = src[r["k"]]["sents"][n]; iv[r["k"]].append((s["start"], s["end"], l))
    add(glob.glob(f"{HERE}/out-*.json"), json.load(open(f"{HERE}/pool.json")), O)
    if os.path.exists(f"{HERE}/poolJ.json"): add(glob.glob(f"{HERE}/outJ-*.json"), json.load(open(f"{HERE}/poolJ.json")), J)
    return iv
load = lambda s: json.load(open(f"{HERE}/cuts/{s}.json")); civ = lambda cs, k: V.union([(x[0], x[1]) for x in cs[k] if x[2] in ("ad", "crossPromo")])
RES = 10   # tenths of a second
def raster(e, iv, val):
    g = np.zeros(int(e["sents"][-1]["end"] * RES) + 2, np.int8)
    for x in iv: g[int(x[0] * RES):int(x[1] * RES)] = val(x)
    return g
CODE = {"C": 1, "A": 2, "S": 3, "?": 4}
def pool2(tag, systems):
    P = json.load(open(f"{HERE}/poolJ.json")) if os.path.exists(f"{HERE}/poolJ.json") else []; iv = judged(); C = [load(s) for s in systems]; new = []
    for e in E2:
        k = e["k"]; g = raster(O[k], iv[k], lambda x: CODE[x[2]]); m = np.zeros(len(g), bool)
        for c in C: m |= raster(O[k], civ(c, k), lambda x: 1) > 0
        un = m & (g == 0); grp = []
        for i, s in enumerate(e["sents"]):
            a, b = int(s["start"] * RES), int(s["end"] * RES)
            if b <= a or un[a:b].mean() <= .5: continue
            if grp and i - grp[-1][-1] <= 2: grp[-1].append(i)
            else: grp.append([i])
        new += [dict(id=f"J{k}#{x[0]}-{x[-1]}", k=k, a=x[0], b=x[-1], only=x) for x in grp]
    json.dump(P + new, open(f"{HERE}/poolJ.json", "w")); random.Random(27).shuffle(new)
    json.dump([dict(id=r["id"], lines=[dict(n=i, judge=i in r["only"], text=J[r["k"]]["sents"][i]["text"]) for i in range(max(0, r["a"] - 3), min(len(J[r["k"]]["sents"]), r["b"] + 4))]) for r in new], open(f"{HERE}/batch-J{tag}.json", "w"))
    print(len(new), "new regions", sum(len(r["only"]) for r in new), "lines")
def report2(systems):
    global EPS
    dup=set(json.load(open(f'{HERE}/dups.json'))); EPS=[e for e in EPS if e['k'] not in dup]; print(len(EPS),'episodes (reposts counted once)')
    iv = judged(); hrs = np.array([e["sents"][-1]["end"] / 3600 for e in EPS]); R = {}
    G = {e["k"]: raster(e, iv[e["k"]], lambda x: CODE[x[2]]) for e in EPS}
    for s in systems:
        c = load(s); x = []
        for e in EPS:
            g = G[e["k"]]; m = raster(e, civ(c, e["k"]), lambda q: 1) > 0; x.append([(m & (g == 1)).sum(), (~m & (g == 2)).sum(), (m & (g == 2)).sum(), (m & (g == 0)).sum()])
        R[s] = np.array(x) / RES
    rng = np.random.default_rng(26); pk = [rng.integers(0, len(EPS), len(EPS)) for _ in range(2000)]; cost = lambda x, i: (x[i, 1].sum() + 2 * x[i, 0].sum()) / hrs[i].sum(); al = np.arange(len(EPS)); r0 = R[systems[0]]
    for s in systems:
        x = R[s]; t = x.sum(0) / hrs.sum(); d = [cost(x, i) - cost(r0, i) for i in pk]
        print(f"{s:26} false cut {t[0]:6.2f} s/h  missed {t[1]:6.2f}  ads cut {t[2]:6.2f}  unjudged cut {t[3]:5.2f}  precision {100*t[2]/max(t[0]+t[2],1e-9):5.1f} %  cost {cost(x, al):6.2f}  Δ {cost(x, al)-cost(r0, al):+.2f} [{np.percentile(d,2.5):+.2f}, {np.percentile(d,97.5):+.2f}]")
if __name__ == "__main__":
    a = ARG[2:]; {"cuts": lambda: [cuts2(c) for c in a], "pool": lambda: pool2(a[0], a[1:]), "report": lambda: report2(a)}[ARG[1]]()
