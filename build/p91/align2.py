import glob, json, re, collections
import numpy as np
SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"; LAB = f"{SSD}/p88/labout"; H = "/Users/shashankpandya/Developer/podskipper/build/p91/"
exec(open(H + "align.py").read().split("for g in map")[0].split('"""', 2)[2])
text = {}
for g in (7, 24, 60, 80):
    for e in json.load(open(f"{SSD}/p88/kdata/new6-episodes-{g}.json")): text[e["k"]] = [s["text"] for s in e["sents"]]
ex = lambda L: np.exp(L.astype(np.float64)); off = {n: collections.defaultdict(list) for n in ("t400", "s3b")}; lab = {}
for f in sorted(glob.glob(f"{LAB}/l8-*/**/t6-t400s-*.npz", recursive=True)):
    T = np.load(f); ks = [k for k in T.files if k in text]
    if not ks: continue
    S = np.load(f.replace("t400s", "s3b")); A = np.load(f.replace("t400s", "span"))
    for k in ks:
        a, b = map(int, A[k]); t = T[k]; s = S[k][a:b]; lab[k] = (a, t, s)
        hit = [i - a for i in range(a, b) if W.search(text[k][i])]
        for d in (-10, -3, -1, 0, 1, 3, 10):
            for n, z in (("t400", t), ("s3b", s)): off[n][d] += [float(np.exp(z[i + d].astype(float))[[1, 3]].sum()) for i in hit if 0 <= i + d < len(z)]
for n in off: print(n, {d: round(float(np.mean(v)), 3) for d, v in off[n].items()}, len(off[n][0]))
b = json.load(open(H + "dispute-batch.json")); K = json.load(open(H + "dispute-key.json"))
for i in (8, 11, 28, 15, 1, 23, 13):
    r = b[i]; k = r["id"].split("#")[0]; a, t, s = lab[k]; print(f"\n#{i} {K[r['id']]} episode {len(text[k])} sentences, span {a}-{a+len(t)}")
    for l in r["lines"]:
        j = l["n"] - a
        if 0 <= j < len(t): print("*" if l["judge"] else " ", "T", " ".join(f"{v:.2f}" for v in ex(t[j])[:4]), "| S", " ".join(f"{v:.2f}" for v in ex(s[j])[:4]), "|", l["text"][:90])
