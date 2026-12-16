#!/usr/bin/env python3
"""Pass 91 rethink, part 4: is the edge error sentence rounding or whole sentences? Heard seconds in ad runs a cut
touches, split by whether the sentence they belong to is partly cut (the cut edge falls inside it: rounding scale)
or not cut at all (a whole sentence left in). Same for show seconds cut next to ads. → build/p91/errors4.json"""
import json, sys
import numpy as np
sys.argv = sys.argv[:1]
sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p91")
import errors as R
E9, V = R.E9, R.V
eps = E9.episodes_v9(); cuts_by = json.load(open(R.CUTS))
H = sum(e["sents"][-1]["end"] for e in eps) / 3600
heard = {"partial sentence": 0.0, "whole sentence": 0.0}; cut = {"partial sentence": 0.0, "whole sentence": 0.0}
dur = []
for e in eps:
    S, L = e["sents"], e["labels"]
    ivs = V.union([(c[0], c[1]) for c in cuts_by[e["guid"]]]); ad = V.union([(c[0], c[1]) for c in cuts_by[e["guid"]] if c[2] in ("ad", "crossPromo")])
    touched = [r for r in R.runs(S, L, "A") if V.cover(r[0], r[1], ivs) > 0]
    for s, l in zip(S, L):
        a, b = s["start"], s["end"]
        if b <= a: continue
        if l in ("A", "C"): dur.append(b - a)
        if l == "A" and any(r[0] <= a + 1e-6 and b <= r[1] + 1e-6 for r in touched):
            c = V.cover(a, b, ivs); u = (b - a) - c
            if u > 0: heard["partial sentence" if c > 0 else "whole sentence"] += u
        elif l == "C":
            c = V.cover(a, b, ad)
            if c > 0: cut["partial sentence" if c < (b - a) - 1e-6 else "whole sentence"] += c
out = {"heard_in_touched_runs_s_per_h": {k: round(v / H, 3) for k, v in heard.items()},
       "show_cut_s_per_h": {k: round(v / H, 3) for k, v in cut.items()},
       "sentence_s_quartiles": [round(float(q), 2) for q in np.percentile(dur, [25, 50, 75])]}
json.dump(out, open("/Users/shashankpandya/Developer/podskipper/build/p91/errors4.json", "w"), indent=1); print(out)
