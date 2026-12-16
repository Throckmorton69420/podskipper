#!/usr/bin/env python3
"""Pass 91 rethink, part 3: the largest isolated wholly-missed ad runs — judged (in the v9 pool) or raw SponsorBlock,
and their text, for reading. Text stays out of git (prints only)."""
import json, sys
sys.argv = sys.argv[:1]
sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p91")
import errors as R
E9, V = R.E9, R.V
eps = E9.episodes_v9(); cuts_by = json.load(open(R.CUTS))
pool = json.load(open("/Users/shashankpandya/Developer/podskipper/build/p84/pool.json")); vd = E9.verdicts()
pooled = {}
for r in pool:
    for i in range(r["a"], r["b"] + 1): pooled[(r["guid"], i)] = vd.get(r["id"], {}).get("verdict", "unjudged")
rows = []
for e in eps:
    S, L = e["sents"], e["labels"]
    ivs = V.union([(c[0], c[1]) for c in cuts_by[e["guid"]]])
    for a, b in R.runs(S, L, "A"):
        if V.cover(a, b, ivs) > 0: continue
        d = min([min(abs(a - y), abs(x - b)) for x, y in ivs] or [1e9])
        if d <= 60: continue
        idx = [i for i, s in enumerate(S) if L[i] == "A" and s["start"] >= a - 1e-6 and s["end"] <= b + 1e-6]
        src = sorted({pooled.get((e["guid"], i), "sponsorblock") for i in idx})
        rows.append((b - a, e["show"], e.get("title", "")[:50], src, " | ".join(S[i]["text"] for i in idx)[:420]))
rows.sort(key=lambda r: -r[0])
import collections
c = collections.Counter(); cs = collections.Counter()
for r in rows:
    k = "judged AD" if "AD" in r[3] or "MIXED" in r[3] else ("sponsorblock (never judged)" if r[3] == ["sponsorblock"] else str(r[3]))
    c[k] += 1; cs[k] += r[0]
print({k: (c[k], round(cs[k])) for k in c})
for r in rows[:int(sys.argv[1]) if len(sys.argv) > 1 else 24]: print(f"\n{r[0]:.0f}s {r[1][:30]} | {r[2]} | {r[3]}\n  {r[4]}")
