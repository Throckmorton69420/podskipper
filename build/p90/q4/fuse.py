#!/usr/bin/env python3
"""Pass 90: a general model's ad spans FUSED with the T400+S3b pair, scored on eval v9 like any Reader candidate.

Fusion (fixed 15 Dec 2026 18:10, before any Qwen4 answer exists): for every sentence whose midpoint lies in one of the
model's PAID_AD / HOST_READ_AD spans, the pair's ad log-probability (column A) gains +log 4; inside a NETWORK_PROMO span
column N gains +log 4. Nothing else changes. The fused log-probabilities go through the shipped decoder (TAG) at every
grid point, the operating point is cross-fitted on all 941 episodes (the 781 the model did not read keep the pair's own
cuts, copied from its cache), and the subset's rows are compared with the pair's, paired, show-cluster bootstrap.

    fuse.py cuts <teacher>      → build/p81/evalv2/cuts/<TAG>/fuse-<teacher>/<b>.json (whole grid)
    fuse.py pool <teacher>      → its regions not yet judged, at b −1 / +2 (as pool_v9) → batches to judge
    fuse.py report <teacher>    → build/p90/q4/fuse-<teacher>.json + table
PREVIEW=<teacher> (as score.py): only the episodes it has read so far — a dry run of the code, not a result."""
import json, os, sys
from concurrent.futures import ThreadPoolExecutor
import numpy as np

ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p84"); sys.path.insert(0, f"{ROOT}/build/p90/p7")
import evalv9 as E9  # noqa: E402
import score as P7   # noqa: E402  (subset, PREVIEW)
V = E9.V
TAG = P7.TAG; PAIR = "t400+s3b"
BOOST = float(np.log(4.0))
A_COL, N_COL = 1, 3          # classes C, A, S, N, I, O
AD = {"PAID_AD": A_COL, "HOST_READ_AD": A_COL, "NETWORK_PROMO": N_COL}


def cand(teacher):
    return f"fuse-{teacher}{'-preview' if P7.PREVIEW else ''}"


def reads(teacher):
    d = os.path.join(ROOT, "build", "p90", "p7", "reads", teacher); out = {}
    for e in P7.subset():
        p = os.path.join(d, e["guid"].replace("/", "_") + ".json")
        if os.path.exists(p):
            out[e["guid"]] = json.load(open(p))["found"]
    return out


def fused(e, found):
    L = V.LOGITS[PAIR](e).copy()
    mids = np.array([(s["start"] + s["end"]) / 2 for s in e["sents"]])
    for f in found:
        col = AD.get(f["label"])
        if col is not None:
            L[(mids >= f["start"]) & (mids <= f["end"]), col] += BOOST
    return L


def cuts(teacher):
    every = E9.episodes_v9(); R = reads(teacher)
    eps = [e for e in every if e["guid"] in R]
    print(f"{len(eps)} episodes read by {teacher}; the other {len(every) - len(eps)} keep the pair's cuts")
    base, env = V.env_of(TAG); Lf = {e["guid"]: fused(e, R[e["guid"]]) for e in eps}
    for b in E9.GRID:
        p = V.cut_path(TAG, cand(teacher), b)
        if os.path.exists(p):
            continue
        out = json.load(open(V.cut_path(TAG, PAIR, b)))

        def job(e):
            P = V.softmax_b(Lf[e["guid"]], b)
            rows = [[s["start"], s["end"]] + [float(v) for v in r] for s, r in zip(e["sents"], P)]
            return e["guid"], V.swift_cuts(base, e["tx"], rows, env)
        with ThreadPoolExecutor(6) as ex:
            out.update(dict(ex.map(job, eps)))
        os.makedirs(os.path.dirname(p), exist_ok=True)
        json.dump(out, open(p + ".part", "w")); os.replace(p + ".part", p)
        print(f"b {b:+.2f} done", flush=True)


def pool(teacher):
    import pool_v9
    keep = set(reads(teacher)); every = pool_v9.evalx.episodes
    pool_v9.evalx.episodes = lambda: [e for e in every() if e["guid"] in keep]
    over = [V.cut_path(TAG, cand(teacher), -1.0)]; miss = [V.cut_path(TAG, cand(teacher), 2.0)]
    pool_v9.extend(over, miss)


def report(teacher):
    every = E9.episodes_v9(); row = {e["guid"]: i for i, e in enumerate(every)}
    keep = [g for g in (e["guid"] for e in P7.subset()) if g in reads(teacher)]
    pick = np.array([row[g] for g in keep]); eps = [every[i] for i in pick]
    X, res = E9.score(every, {"pair": (TAG, PAIR), "fused": (TAG, cand(teacher))})
    T = {k: X[k][pick] for k in X}
    out = {"teacher": teacher, "episodes": len(eps), "boost": BOOST, "picks": {k: res[k]["picks"] for k in X},
           "systems": {k: V.rnd(V.metrics(t)) for k, t in T.items()}, "fused vs pair": V.boot(T["pair"], T["fused"], eps)}
    json.dump(out, open(os.path.join(os.path.dirname(__file__), f"{cand(teacher)}.json"), "w"), indent=1, default=float)
    for k, m in out["systems"].items():
        print(f"{k:8} cost {m['cost s/h']:6.2f}  heard {m['heard s/h']:6.2f}  cut {m['show cut s/h']:5.2f}  sens {m['sens']:6.2f}")
    d = out["fused vs pair"]
    print(f"fused vs pair Δcost {d['cost s/h']['delta']:+.2f} {d['cost s/h']['ci95']}  Δsens {d['sens']['delta']:+.2f} {d['sens']['ci95']}")


if __name__ == "__main__":
    {"cuts": cuts, "pool": pool, "report": report}[sys.argv[1]](sys.argv[2])
