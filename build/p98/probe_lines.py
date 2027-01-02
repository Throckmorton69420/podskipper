#!/usr/bin/env python3
"""The probe's added seconds by where they are lost: no words, the pair itself says not-ad, or the pair says ad and the detector doesn't cut.  ~/Developer/pk-ml/bin/python build/p98/probe_lines.py"""
import json, sys, numpy as np
R = "/Users/shashankpandya/Developer/podskipper/build/"; sys.path[:0] = [R + "p83", R + "p81"]
import evalv2 as V
E = {e["k"]: e["sents"] for e in json.load(open(R + "p98/probe/in/rss-episodes.json"))}; Z = [np.load(R + f"p98/probe/out/{n}-rss-logp.npz") for n in ("s3b", "t400")]; C = json.load(open(R + "p98/probe/score-t400+s3b.json"))["cuts"]
T = dict(added=0., worded=0., reader=0., own=0., reader_missed=0., detector_missed=0., nowords_missed=0., total_missed=0.); per = []
for r in json.load(open(R + "p98/probe40.json")):
    k = str(r["n"])
    if not r.get("spans") or k not in E: continue
    P = V.softmax_b(sum(z[k].astype(float) for z in Z) / 2, .25); cut = V.union([(x[0], x[1]) for x in C[k] if x[2] in ("ad", "crossPromo")]); a0 = m0 = 0
    for s, e in r["spans"]:
        T["added"] += e - s; T["total_missed"] += e - s - V.cover(s, e, cut); w = 0
        for x, p in zip(E[k], P):
            a, b = max(s, x["start"]), min(e, x["end"]); d = b - a
            if d <= 0: continue
            w += d; miss = d - V.cover(a, b, cut); T["worded"] += d; ad = p[1] >= .5; T["reader"] += d * ad; T["own"] += d * (p[2] >= .5); T["detector_missed" if ad else "reader_missed"] += miss; a0 += d; m0 += d * (not ad)
        T["nowords_missed"] += max(0, (e - s - V.cover(s, e, cut)) - sum(max(0, min(e, x["end"]) - max(s, x["start"])) - V.cover(max(s, x["start"]), min(e, x["end"]), cut) for x in E[k] if min(e, x["end"]) > max(s, x["start"])))
    per.append((m0, a0, r["show"]))
print({k: round(v / 60, 1) for k, v in T.items()}, "minutes"); print("pair says ad on %.1f%% of worded added seconds" % (100 * T["reader"] / T["worded"]))
for m, a, s in sorted(per, reverse=True)[:8]: print(f"  {m:5.0f} of {a:5.0f} s  {s}")
p = np.array([x[:2] for x in per]); g = np.random.default_rng(1); b = [(lambda q: 100 * q[:, 0].sum() / q[:, 1].sum())(p[g.integers(0, len(p), len(p))]) for _ in range(4000)]; print("reader says not-ad: %.1f%% [%.1f, %.1f] over %d shows" % (100 * p[:, 0].sum() / p[:, 1].sum(), *np.percentile(b, [2.5, 97.5]), len(p)))
