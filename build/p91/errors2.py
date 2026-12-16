#!/usr/bin/env python3
"""Pass 91 rethink, part 2: the wholly-missed ad runs from errors.py by distance to the nearest cut, and the worst
episodes' error mix. python3 build/p91/errors2.py → build/p91/errors2.json"""
import json, sys, collections
import numpy as np
sys.argv = sys.argv[:1]
sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p91")
import errors as R
E9, V = R.E9, R.V
eps = E9.episodes_v9(); cuts_by = json.load(open(R.CUTS))
H = sum(e["sents"][-1]["end"] for e in eps) / 3600
bins = collections.Counter(); secs = collections.Counter(); lens = collections.defaultdict(list)
worst = []
for e in eps:
    S, L = e["sents"], e["labels"]; dur = S[-1]["end"]
    ivs = V.union([(c[0], c[1]) for c in cuts_by[e["guid"]]])
    ad = V.union([(c[0], c[1]) for c in cuts_by[e["guid"]] if c[2] in ("ad", "crossPromo")])
    A = sum(s["end"] - s["start"] for s, l in zip(S, L) if l == "A")
    Acut = sum(V.cover(s["start"], s["end"], ivs) for s, l in zip(S, L) if l == "A")
    Ccut = sum(V.cover(s["start"], s["end"], ad) for s, l in zip(S, L) if l == "C")
    miss = 0.0
    for a, b in R.runs(S, L, "A"):
        if V.cover(a, b, ivs) > 0: continue
        d = min([min(abs(a - y), abs(x - b)) for x, y in ivs] or [1e9])
        k = "≤15 s from a cut" if d <= 15 else ("15–60 s" if d <= 60 else "> 60 s (isolated)")
        bins[k] += 1; secs[k] += b - a; lens[k].append(b - a); miss += b - a
    h = dur / 3600
    worst.append(dict(show=e["show"], title=e.get("title", "")[:60], hours=round(h, 2), heard=round((A - Acut) / h, 1),
                      cut=round(Ccut / h, 1), cost=round(((A - Acut) + 2 * Ccut) / h, 1), whole_miss=round(miss / h, 1),
                      ad_s=round(A), cost_s=round((A - Acut) + 2 * Ccut)))
worst.sort(key=lambda w: -w["cost_s"])
tot = sum(w["cost_s"] for w in worst)
out = {"missed_runs": {k: dict(n=bins[k], s_per_h=round(secs[k] / H, 3), len_q=[round(float(q), 1) for q in np.percentile(lens[k], [25, 50, 75, 90])]) for k in bins},
       "worst20_share_of_cost_seconds": round(sum(w["cost_s"] for w in worst[:20]) / tot, 3), "worst20": worst[:20]}
json.dump(out, open("/Users/shashankpandya/Developer/podskipper/build/p91/errors2.json", "w"), indent=1)
print(json.dumps(out["missed_runs"], indent=1), out["worst20_share_of_cost_seconds"])
for w in worst[:20]: print(w)
