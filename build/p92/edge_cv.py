#!/usr/bin/env python3
"""Pass 92 B feasibility (NOT a ship gate — its re-ranker is fit on eval-v9 labels of the other show folds): does a
re-ranker that knows the pair's offset pattern lower eval-v9 COST, not just edge seconds? If not, the boundary stage is
dropped before any new data is fetched; if so, the shippable stage needs SponsorBlock episodes the pair never trained
on (its training set holds every non-eval sb58/65/66 episode), since the pair's edges there are in-sample.

Per eval fold k (V.folds_of, show-disjoint): HistGradientBoosting on the other folds' pair edges at b = +0.25 whose true
edge lies in the ±W window; features = edge_stage.feats + offset from the pair's boundary + is-the-pair's-boundary.
Applied to every pair edge of fold k at every b. Two choices per window:
    edgecv   — the highest-scoring boundary
    edgecvx  — the boundary of least expected cost under the window's normalised scores (cut show 2 s per s, ad heard
               1 s per s, as eval v9's cost)
Scored like a candidate: cross-fitted b, show-cluster bootstrap vs the pair — on labels as they stand (its own new
regions are not judged; the numbers are a go/no-go, not a result)."""
import json, math, os, sys
import numpy as np
from sklearn.ensemble import HistGradientBoostingClassifier
sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p92")
import edge_stage as S
E9, V, eps = S._eval_eps(); mv = S.Mover.__new__(S.Mover)
mv.F = {e["guid"]: np.load(f"{S.FE}/{S._key(e)}.npy") for e in eps}
mv.tx = {e["guid"]: (np.array([s["start"] for s in e["sents"]]), np.array([s["end"] for s in e["sents"]])) for e in eps}
fold = V.folds_of(eps); K = fold.max() + 1; fold_of = {e["guid"]: fold[i] for i, e in enumerate(eps)}
base = {b: json.load(open(V.cut_path(S.TAG, S.PAIR, b))) for b in E9.GRID}


def fx(F, c, w):
    side, pb, lo, hi = w
    return np.r_[S.feats(F, c, lo, hi, side), c - pb, float(c == pb)]


X, y, g_of = [], [], []
for e in eps:
    g = e["guid"]; F = mv.F[g]; starts, ends = S.true_edges(e["labels"])
    for ww in mv.windows(g, base[0.25][g]):
        if ww is None: continue
        for w, T in zip(ww, (starts, ends)):
            if not w or w[3] < w[2] or not T: continue
            t = min(T, key=lambda i: abs(i - w[1]))
            if not w[2] <= t <= w[3]: continue
            for c in range(w[2], w[3] + 1): X.append(fx(F, c, w)); y.append(int(c == t)); g_of.append(fold_of[g])
X, y, g_of = np.array(X, np.float32), np.array(y), np.array(g_of)
print(f"{len(y)} training candidates over {K} folds", flush=True)
models = {k: HistGradientBoostingClassifier(max_iter=300, learning_rate=0.05, max_leaf_nodes=31, l2_regularization=1.0,
                                            random_state=0).fit(X[g_of != k], y[g_of != k]) for k in range(K)}

# every window of every b, predicted in one batch per fold
keys = {}
for C in base.values():
    for g, cuts in C.items():
        for ww in mv.windows(g, cuts):
            if ww:
                for w in ww:
                    if w and w[3] >= w[2]: keys[(g,) + w] = None
cache = {}
for k in range(K):
    ks = [q for q in keys if fold_of[q[0]] == k]; rows, spans = [], []
    for q in ks:
        a = len(rows); rows += [fx(mv.F[q[0]], c, q[1:]) for c in range(q[3], q[4] + 1)]; spans.append((a, len(rows)))
    p = models[k].predict_proba(np.array(rows, np.float32))[:, 1]
    for q, (a, b) in zip(ks, spans): cache[q] = p[a:b]
print(f"scored {len(cache)} windows", flush=True)


def choose(g, w, mode):
    side, pb, lo, hi = w; p = cache[(g,) + w]; cs = np.arange(lo, hi + 1)
    if mode == "edgecv": return int(cs[np.argmax(p)])
    q = p / p.sum(); bt = S.gaps(*mv.tx[g])[cs]
    # start edge at c, true t: c < t cuts show (2×), c > t leaves ad heard (1×); end edge: mirror
    d = bt[:, None] - bt[None, :]                      # [c, t] = bt[c] − bt[t]
    cost = np.where(d < 0, -2 * d, d) if side == "start" else np.where(d > 0, 2 * d, -d)
    return int(cs[np.argmin(cost @ q)])


def move(g, cuts, mode):
    st, en = mv.tx[g]; out = []
    for (cs_, ce_, kind), ww in zip(cuts, mv.windows(g, cuts)):
        if ww is None: out.append([cs_, ce_, kind]); continue
        ws, we = ww
        a = choose(g, ws, mode) if ws and ws[3] >= ws[2] else None
        z = choose(g, we, mode) if we and we[3] >= we[2] else None
        if a is not None and z is not None and z <= a: a, z = ws[1], we[1]
        gm = S.gaps(st, en)
        ncs = cs_ + (gm[a] - gm[ws[1]]) if a is not None else cs_
        nce = ce_ + (gm[z] - gm[we[1]]) if z is not None else ce_
        out.append([float(ncs), float(max(nce, ncs + 0.5)), kind])
    return out


systems = {"pair": (S.TAG, S.PAIR)}
for mode in ("edgecv", "edgecvx"):
    cand = f"{S.PAIR}+{mode}"; systems[mode] = (S.TAG, cand)
    for b, C in base.items():
        p = V.cut_path(S.TAG, cand, b); os.makedirs(os.path.dirname(p), exist_ok=True)
        json.dump({g: move(g, cuts, mode) for g, cuts in C.items()}, open(p, "w"))
Xs, res = E9.score(eps, systems)
out = {"picks": {k: r["picks"] for k, r in res.items()}, "systems": {k: V.rnd(V.metrics(Xs[k])) for k in Xs}}
for k, m in out["systems"].items():
    print(f"{k:8} cost {m['cost s/h']:6.2f}  heard {m['heard s/h']:6.2f}  cut {m['show cut s/h']:5.2f}  sens {m['sens']:6.2f}  picks {out['picks'][k]}")
for mode in ("edgecv", "edgecvx"):
    d = V.boot(Xs["pair"], Xs[mode], eps); out[f"{mode} vs pair"] = d
    print(f"{mode} vs pair: Δcost {d['cost s/h']['delta']:+.2f} {d['cost s/h']['ci95']}  Δheard {d['heard s/h']['delta']:+.2f} "
          f"Δcut {d['show cut s/h']['delta']:+.2f}  Δsens {d['sens']['delta']:+.2f}")
json.dump(out, open("/Users/shashankpandya/Developer/podskipper/build/p92/report-edgecv.json", "w"), indent=1, default=float)
