#!/usr/bin/env python3
"""Every stretch the pair calls ad inside an exact added break that the detector leaves in, with what was cut next to it."""
import json, sys, numpy as np
R = "/Users/shashankpandya/Developer/podskipper/build/"; sys.path[:0] = [R + "p83", R + "p81"]
import evalv2 as V
E = {e["k"]: e["sents"] for e in json.load(open(R + "p98/probe/in/rss-episodes.json"))}; Z = [np.load(R + f"p98/probe/out/{n}-rss-logp.npz") for n in ("s3b", "t400")]; C = json.load(open(R + "p98/probe/score-t400+s3b.json"))["cuts"]; out = []
for r in json.load(open(R + "p98/probe40.json")):
    k = str(r["n"])
    if not r.get("spans") or k not in E: continue
    S = E[k]; P = V.softmax_b(sum(z[k].astype(float) for z in Z) / 2, .25); allc = C[k]; cut = V.union([(x[0], x[1]) for x in allc if x[2] in ("ad", "crossPromo")])
    for s, e in r["spans"]:
        run = []
        for i, (x, p) in enumerate(zip(S, P)):
            a, b = max(s, x["start"]), min(e, x["end"])
            if b - a > 0 and p[1] >= .5 and (b - a) - V.cover(a, b, cut) > .3: run.append((i, a, b, (b - a) - V.cover(a, b, cut), round(float(p[1]), 2)))
        g = []
        for q in run:
            if g and q[0] - g[-1][-1][0] <= 2: g[-1].append(q)
            else: g.append([q])
        for q in g: out.append((sum(z[3] for z in q), r["show"], k, s, e, q, [(round(c[0]), round(c[1]), c[2]) for c in allc if c[1] > s - 60 and c[0] < e + 60], S[-1]["end"]))
out.sort(key=lambda t: -t[0]); tot = sum(o[0] for o in out); print(len(out), "stretches", round(tot), "s")
for o in out[:22]:
    q = o[5]; sents = E[o[2]]; whole = V.cover(o[3], o[4], [(c[0], c[1]) for c in o[6]])
    print(f"{o[0]:4.0f} s {o[1][:24]:24} ep {o[7]:.0f} s, break {o[3]:.0f}–{o[4]:.0f}, left {q[0][1]:.0f}–{q[-1][2]:.0f} ({len(q)} lines, p {min(z[4] for z in q)}–{max(z[4] for z in q)}) cuts near {o[6]}\n       “{sents[q[0][0]]['text'][:70]} … {sents[q[-1][0]]['text'][-50:]}”")
small = [o for o in out if o[0] < 5]; print("stretches under 5 s:", len(small), round(sum(o[0] for o in small)), "s")
