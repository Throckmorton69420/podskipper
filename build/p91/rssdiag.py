import json, glob, sys, collections, re
import numpy as np
sys.argv = ["x", "none"]; exec(open("build/p91/rss.py").read().split('if __name__')[0])
pool_ = {r["id"]: r for r in json.load(open(f"{HERE}/pool.json"))}; v = {o["id"]: o for f in glob.glob(f"{HERE}/out-*.json") for o in json.load(open(f))}
frag = lambda T: (np.mean([not re.search(r"[.!?…\"']\s*$", t) for t in T]), np.mean([len(t.split()) for t in T]), np.mean([len(t.split()) <= 2 for t in T]))
E = {e["k"]: e for e in EPS}; c = json.load(open(f"{HERE}/cuts/t400+s3b.json")); rows = collections.Counter(); tot = 0
for i, r in pool_.items():
    o = v[i]; e = E[r["k"]]; m = inside(e, c)
    for n in range(r["a"], r["b"] + 1):
        s = e["sents"][n]; bad = o["verdict"] == "SHOW" or (o["verdict"] == "MIXED" and n not in o["ad_lines"] and n not in o["plug_lines"])
        if bad and m[n]: rows[i] += s["end"] - s["start"]; tot += s["end"] - s["start"]
idx = {x["id"]: j for j, x in enumerate(json.load(open(f"{HERE}/batch-1.json")))}
print("false-cut seconds", round(tot), "in", len(rows), "regions; top:")
for i, s in rows.most_common(14):
    e = E[i.split("#")[0]]; f = frag([x["text"] for x in e["sents"]]); print(f"  #{idx[i]:3d} {s:6.0f} s  {e.get('show','')[:28]:28} unpunctuated {100*f[0]:.0f} %  words/line {f[1]:.1f}")
fr = np.array([frag([x["text"] for x in e["sents"]])[0] for e in EPS]); H = np.array([e["sents"][-1]["end"] / 3600 for e in EPS]); per = collections.Counter()
for i, s in rows.items(): per[i.split("#")[0]] += s
fc = np.array([per[e["k"]] for e in EPS])
for lo, hi in ((0, .1), (.1, .3), (.3, .5), (.5, 1.01)):
    k = (fr >= lo) & (fr < hi); print(f"episodes with {100*lo:.0f}–{100*hi:.0f} % unpunctuated lines: {k.sum()}  hours {H[k].sum():.0f}  false cut {fc[k].sum()/max(H[k].sum(),1e-9):.1f} s/h")
ev = json.load(open("/Volumes/Samsung PSSD T9 Media/PodSkipper/p95/eval.json")); print("eval v9 unpunct %, words/line, ≤2 words:", np.round(np.mean([frag([s['text'] for s in e['sents']]) for e in ev[::5]], 0), 3)); print("RSS set:", np.round(np.mean([frag([s['text'] for s in e['sents']]) for e in EPS], 0), 3))
tr = json.load(open("/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/kdata/new6-episodes-7.json")); print("training shard 7:", np.round(np.mean([frag([s['text'] for s in e['sents']]) for e in tr[::20]], 0), 3), "share of episodes ≥30 % unpunctuated", np.mean([frag([s['text'] for s in e['sents']])[0] >= .3 for e in tr[::20]]))
