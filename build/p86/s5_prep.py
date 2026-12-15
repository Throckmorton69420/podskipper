#!/usr/bin/env python3
"""Pass 86: SOFT files for selection-4 from the e150 + S3b log-average (the best-separating teacher pair on eval v9,
Sens@Spec99.8 97.81), one shard at a time.
    s5_prep.py soft <out dir> <e150 npz glob> <s3b npz glob> <t5-episodes-i.json> [teacher name]
Pass 89e: the first glob is whichever teacher S5a uses with S3b (e150 or t400, build/p89/s5a-data.sh); globs may use **
(Kaggle slots keep their files a level deeper); the teacher name goes in each SOFT file."""
import glob, hashlib, json, os, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"
key = lambda g: hashlib.sha256(g.encode()).hexdigest()[:20]

def load(pat, want):
    d = {}
    for f in sorted(glob.glob(pat, recursive=True)):
        z = np.load(f); d.update({k: z[k] for k in z.files if k in want})
    return d

def soft(out, pe, ps, epf, teacher="P86 e150+S3b log-average"):
    sys.path.insert(0, f"{ROOT}/Tools/DetectionLab"); import reader_distill as rd
    eps = json.load(open(epf)); want = {key(e["guid"]) for e in eps}
    E, S = load(pe, want), load(ps, want); os.makedirs(out, exist_ok=True); n = miss = 0
    for ep in eps:
        k = key(ep["guid"]); a, b = E.get(k), S.get(k)
        if a is None or b is None or a.shape[0] != len(ep["sents"]) or b.shape != a.shape: miss += 1; continue
        z = 0.5 * (a.astype(np.float64) + b.astype(np.float64)); z -= z.max(1, keepdims=True)
        p = np.exp(z); p /= p.sum(1, keepdims=True)
        rows = [[s["start"], s["end"]] + [round(float(v), 6) for v in r] for s, r in zip(ep["sents"], p)]
        json.dump({"fold": None, "teacher": teacher, "rows": rows},
                  open(os.path.join(out, rd.rc.key_of({"guid": ep["guid"]}) + ".json"), "w")); n += 1
    print(f"soft: {n} files, {miss} missing → {out}")

if __name__ == "__main__":
    {"soft": soft}[sys.argv[1]](*sys.argv[2:])
