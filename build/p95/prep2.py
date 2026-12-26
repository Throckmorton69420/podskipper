#!/usr/bin/env python3
"""Round 2 (stu4): prep.py on RE-JOINED lines (build/p95/rejoin.py) with lab9 labels (r2-*). One more change: lab8/9 choose the window by S3b when S3b sees an ad
(max ad+plug mass ≥ .5), so there a run of ≥ RUN lines only S3b calls (S3b ≥ .5, T400 < .5) takes T400's row, not the average.
Pass 91: one stage-1 shard → SOFT files + the episode list ettin_items.py turns into training windows.
Soft targets are the T400+S3b log-average (as build/p86/s5_prep.py). Where T400 read the whole episode (the Mac's
label-ne.sh, B's lab7) the episode keeps every sentence; where it read one span (lab8: S3b's most ad-heavy 120
sentences, or a seeded span when S3b saw no ad) the episode keeps that span, about one 2,048-token window. Only if T400
is missing does an episode fall back to a seeded span with S3b's targets alone. Every labelled episode contributes.
    prep.py <t6-episodes-g.json> <labout dir> <soft out dir> <episodes out json>"""
import glob, hashlib, json, os, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; SPAN = int(os.environ.get("SPAN", "120")); RUN = int(os.environ.get("RUN", "3"))
sys.path.insert(0, f"{ROOT}/build/p95")
from rejoin import rejoin
key = lambda g: hashlib.sha256(g.encode()).hexdigest()[:20]


def load(pat, want):
    d = {}
    for f in sorted(glob.glob(pat, recursive=True)):
        z = np.load(f); d.update({k: z[k] for k in z.files if k in want})
    return d


def ad(z):
    p = np.exp(z - z.max(1, keepdims=True)); return p[:, 1:4].sum(1) / p.sum(1)


def mix(s, t, chosen, n):
    """log-average; S3b-only runs on S3b-chosen windows → T400"""
    z = 0.5 * (s + t)
    if chosen:
        only = (ad(s) >= .5) & (ad(t) < .5); i = 0
        while i < len(only):
            j = i
            while j < len(only) and only[j]: j += 1
            if j - i >= RUN: z[i:j] = t[i:j]; n["S3b-only lines → T400"] += j - i
            i = max(j, i + 1)
    n["lines"] += len(z); return z


def main(epf, labout, out, epout):
    sys.path.insert(0, f"{ROOT}/Tools/DetectionLab"); import reader_distill as rd
    eps = json.load(open(epf))
    for e in eps: e["sents"] = rejoin(e["sents"]); e["labels"] = [None] * len(e["sents"])
    want = {key(e["guid"]) for e in eps}
    S = load(f"{labout}/**/r2-s3b-*.npz", want); Tt = load(f"{labout}/**/r2-t400-*.npz", want)
    Ts = load(f"{labout}/**/r2-t400s-*.npz", want); SP = load(f"{labout}/**/r2-span-*.npz", want)
    os.makedirs(out, exist_ok=True); keep = []; n = {"pair": 0, "pair span": 0, "s3b span": 0, "missing": 0, "S3b-only lines → T400": 0, "lines": 0}
    for ep in eps:
        k = key(ep["guid"]); s = S.get(k); t = Tt.get(k); m = len(ep["sents"])
        if s is None or s.shape[0] != m or (t is not None and t.shape != s.shape): n["missing"] += 1; continue
        if t is not None:
            z = 0.5 * (s.astype(np.float64) + t.astype(np.float64)); a, b = 0, m; n["pair"] += 1; who = "T400+S3b"
        elif k in Ts and k in SP and Ts[k].shape[0] == int(SP[k][1] - SP[k][0]):
            a, b = int(SP[k][0]), int(SP[k][1]); z = np.zeros_like(s, dtype=np.float64)
            z[a:b] = mix(s[a:b].astype(np.float64), Ts[k].astype(np.float64), ad(s.astype(np.float64)).max() >= .5, n); n["pair span"] += 1; who = "T400+S3b span"
            ep = dict(ep, sents=ep["sents"][a:b], labels=(ep.get("labels") or [None] * m)[a:b])
        else:
            z = s.astype(np.float64); a = int(np.random.default_rng(int(k[:8], 16)).integers(0, max(1, m - SPAN + 1)))
            b = min(m, a + SPAN); n["s3b span"] += 1; who = "S3b (screened: no ad)"
            ep = dict(ep, sents=ep["sents"][a:b], labels=(ep.get("labels") or [None] * m)[a:b])
        z = z[a:b]; z -= z.max(1, keepdims=True); p = np.exp(z); p /= p.sum(1, keepdims=True)
        rows = [[x["start"], x["end"]] + [round(float(v), 6) for v in r] for x, r in zip(ep["sents"], p)]
        json.dump({"fold": None, "teacher": f"R2 {who}", "rows": rows},
                  open(os.path.join(out, rd.rc.key_of({"guid": ep["guid"]}) + ".json"), "w"))
        keep.append(ep)
    json.dump(keep, open(epout, "w"))
    print(f"prep {os.path.basename(epf)}: {n} → {len(keep)} episodes", flush=True)


if __name__ == "__main__":
    main(*sys.argv[1:5])
