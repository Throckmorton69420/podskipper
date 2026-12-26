"""Do the teacher labels line up with the text the students trained on? For each shard: label length = sentence count; and does the pair's skip
probability coincide with obvious ad words (promo code / sponsored by / dot com slash …) better at offset 0 than at other offsets?"""
import glob, json, re, sys, collections
import numpy as np
SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"; LAB = f"{SSD}/p88/labout"
W = re.compile(r"promo code|brought to you by|sponsored by|dot com slash|\.com/|\.com slash|use code|free trial|% off|percent off|sponsor", re.I)
sk = lambda L: np.exp(L.astype(np.float64))[:, [1, 3]].sum(1)
for g in map(int, sys.argv[1:]):
    text = {e["k"]: [s["text"] for s in e["sents"]] for e in json.load(open(f"{SSD}/p88/kdata/new6-episodes-{g}.json"))}
    src = collections.Counter(); bad = n = 0; off = collections.defaultdict(list); jump = [0, 0]
    for f in sorted(glob.glob(f"{LAB}/**/t6-s3b-*.npz", recursive=True)):
        z = np.load(f); ks = [k for k in z.files if k in text]
        if not ks: continue
        src[f.replace(LAB, "").split("/")[1]] += len(ks)
        for k in ks[:: max(1, len(ks) // 400)]:
            p = sk(z[k]); x = text[k]; n += 1
            if len(p) != len(x): bad += 1; continue
            hit = [i for i, t in enumerate(x) if W.search(t)]
            for d in (-40, -10, -5, -2, -1, 0, 1, 2, 5, 10, 40):
                off[d] += [p[i + d] for i in hit if 0 <= i + d < len(p)]
    print(f"shard {g}: {dict(src)} checked {n}, length mismatch {bad}; mean skip p at cue sentence + offset:", {d: round(float(np.mean(v)), 3) for d, v in off.items()}, flush=True)
