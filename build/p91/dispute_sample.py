"""Round 2 diagnosis: blind sample of SPoRC ad runs (>= 4 sentences) from lab8 spans, strata: both teachers skip (B), S3b only (S), T400 only (T).
Writes dispute-batch.json (blind, adj format) + dispute-key.json (stratum, probabilities). One sampled run per episode; seed 26."""
import glob, json, random
import numpy as np
SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"; LAB = f"{SSD}/p88/labout"; HERE = "/Users/shashankpandya/Developer/podskipper/build/p91"
rng = random.Random(26); shards = [7, 24, 60, 80]; want = {"B": 14, "S": 26, "T": 20}
sk = lambda L: np.exp(L.astype(np.float64))[:, [1, 3]].sum(1)
text = {}
for g in shards:
    for e in json.load(open(f"{SSD}/p88/kdata/new6-episodes-{g}.json")): text[e["k"]] = [s["text"] for s in e["sents"]]
print(len(text), "episodes of shards", shards)
C = {k: [] for k in want}
for f in sorted(glob.glob(f"{LAB}/l8-*/**/t6-t400s-*.npz", recursive=True)):
    T = np.load(f); ks = [k for k in T.files if k in text]
    if not ks: continue
    S = np.load(f.replace("t400s", "s3b")); A = np.load(f.replace("t400s", "span"))
    for k in ks:
        a, b = (int(x) for x in A[k]); t, s = sk(T[k]) >= .5, sk(S[k][a:b]) >= .5
        for name, m in (("B", t & s), ("S", s & ~t), ("T", t & ~s)):
            e = np.flatnonzero(np.diff(np.r_[0, m.astype(int), 0])); r = [(int(i) + a, int(j) + a) for i, j in zip(e[::2], e[1::2]) if j - i >= 4]
            if r: C[name].append((k, rng.choice(r)))
print({k: len(v) for k, v in C.items()}); used = set(); items = []; key = {}
for n, q in want.items():
    rng.shuffle(C[n]); c = 0
    for k, (i, j) in C[n]:
        if k in used or c == q: continue
        used.add(k); c += 1; x = text[k]; j2 = min(j, i + 14)      # long runs: the first 14 sentences
        items.append({"id": f"{k}#{i}-{j2-1}", "show_title": "", "lines": [dict(n=l, judge=i <= l < j2, text=x[l][:260]) for l in range(max(0, i - 3), min(len(x), j2 + 3))]}); key[items[-1]["id"]] = n
rng.shuffle(items); json.dump(items, open(f"{HERE}/dispute-batch.json", "w")); json.dump(key, open(f"{HERE}/dispute-key.json", "w")); print(len(items))
