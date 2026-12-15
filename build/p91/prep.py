#!/usr/bin/env python3
"""Pass 91: one stage-1 shard → SOFT files + the episode list ettin_items.py turns into training windows.
Soft targets are the T400+S3b log-average (as build/p86/s5_prep.py). Where T400 read the whole episode (the Mac's
label-ne.sh, B's lab7) the episode keeps every sentence; where it read one span (lab8: S3b's most ad-heavy 120
sentences, or a seeded span when S3b saw no ad) the episode keeps that span, about one 2,048-token window. Only if T400
is missing does an episode fall back to a seeded span with S3b's targets alone. Every labelled episode contributes.
    prep.py <t6-episodes-g.json> <labout dir> <soft out dir> <episodes out json>"""
import glob, hashlib, json, os, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; SPAN = int(os.environ.get("SPAN", "120"))
key = lambda g: hashlib.sha256(g.encode()).hexdigest()[:20]


def load(pat, want):
    d = {}
    for f in sorted(glob.glob(pat, recursive=True)):
        z = np.load(f); d.update({k: z[k] for k in z.files if k in want})
    return d


def main(epf, labout, out, epout):
    sys.path.insert(0, f"{ROOT}/Tools/DetectionLab"); import reader_distill as rd
    eps = json.load(open(epf)); want = {key(e["guid"]) for e in eps}
    S = load(f"{labout}/**/t6-s3b-*.npz", want); Tt = load(f"{labout}/**/t6-t400-*.npz", want)
    Ts = load(f"{labout}/**/t6-t400s-*.npz", want); SP = load(f"{labout}/**/t6-span-*.npz", want)
    os.makedirs(out, exist_ok=True); keep = []; n = {"pair": 0, "pair span": 0, "s3b span": 0, "missing": 0}
    for ep in eps:
        k = key(ep["guid"]); s = S.get(k); t = Tt.get(k); m = len(ep["sents"])
        if s is None or s.shape[0] != m or (t is not None and t.shape != s.shape): n["missing"] += 1; continue
        if t is not None:
            z = 0.5 * (s.astype(np.float64) + t.astype(np.float64)); a, b = 0, m; n["pair"] += 1; who = "T400+S3b"
        elif k in Ts and k in SP and Ts[k].shape[0] == int(SP[k][1] - SP[k][0]):
            a, b = int(SP[k][0]), int(SP[k][1]); z = np.zeros_like(s, dtype=np.float64)
            z[a:b] = 0.5 * (s[a:b].astype(np.float64) + Ts[k].astype(np.float64)); n["pair span"] += 1; who = "T400+S3b span"
            ep = dict(ep, sents=ep["sents"][a:b], labels=(ep.get("labels") or [None] * m)[a:b])
        else:
            z = s.astype(np.float64); a = int(np.random.default_rng(int(k[:8], 16)).integers(0, max(1, m - SPAN + 1)))
            b = min(m, a + SPAN); n["s3b span"] += 1; who = "S3b (screened: no ad)"
            ep = dict(ep, sents=ep["sents"][a:b], labels=(ep.get("labels") or [None] * m)[a:b])
        z = z[a:b]; z -= z.max(1, keepdims=True); p = np.exp(z); p /= p.sum(1, keepdims=True)
        rows = [[x["start"], x["end"]] + [round(float(v), 6) for v in r] for x, r in zip(ep["sents"], p)]
        json.dump({"fold": None, "teacher": f"P91 {who}", "rows": rows},
                  open(os.path.join(out, rd.rc.key_of({"guid": ep["guid"]}) + ".json"), "w"))
        keep.append(ep)
    json.dump(keep, open(epout, "w"))
    print(f"prep {os.path.basename(epf)}: {n} → {len(keep)} episodes", flush=True)


if __name__ == "__main__":
    main(*sys.argv[1:5])
