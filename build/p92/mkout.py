"""Turn my verdict lines ("i VERDICT [ad a-b,c|-] [plug a-b|-]") into build/p84/adj/outN.json (RUBRIC.md format)."""
import json, sys
batch, out, files = sys.argv[1], sys.argv[2], sys.argv[3:]
b = json.load(open(batch)); v = {}
def rng(s):
    if s in ("-", ""): return []
    r = []
    for p in s.split(","):
        a, _, c = p.partition("-"); r += list(range(int(a), int(c or a) + 1))
    return r
for f in files:
    for line in open(f):
        t = line.split()
        if not t: continue
        i, verdict = int(t[0]), t[1]
        o = {"id": b[i]["id"], "verdict": verdict}
        if verdict == "MIXED":
            o["ad_lines"], o["plug_lines"] = rng(t[2]), rng(t[3] if len(t) > 3 else "-")
            judged = {l["n"] for l in b[i]["lines"] if l["judge"]}
            assert set(o["ad_lines"]) | set(o["plug_lines"]) <= judged, (i, "lines outside the judged region")
        v[i] = o
assert sorted(v) == list(range(len(b))), f"missing {sorted(set(range(len(b))) - set(v))}"
json.dump([v[i] for i in range(len(b))], open(out, "w"), indent=0)
from collections import Counter; print(out, len(v), Counter(o["verdict"] for o in v.values()))
