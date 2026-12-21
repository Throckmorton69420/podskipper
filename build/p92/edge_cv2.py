#!/usr/bin/env python3
"""Pass 92 B feasibility v2 (20 Dec 23:05): every pair edge trains (not only windows holding a true edge), the target
is the eval-cost change of moving the edge to each candidate (C seconds ×2 inside ad/crossPromo cuts, A seconds ×1), a
regressor picks the least predicted change (staying = 0). v1 below moved edges with no true edge nearby at random.

Pass 92 B feasibility v1 (NOT a ship gate — its re-ranker is fit on eval-v9 labels of the other show folds): does a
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


def dcost(e, side, pb, c, kind):
    """Eval-cost change (s) of moving this edge from boundary pb to c, sentence seconds by their label."""
    if c == pb: return 0.0
    L = e["labels"]; S_ = e["sents"]; wc = 2.0 if kind in ("ad", "crossPromo") else 0.0
    grow = (c < pb) if side == "start" else (c > pb)
    span = range(min(c, pb), max(c, pb))
    d = 0.0
    for i in span:
        ln = S_[i]["end"] - S_[i]["start"]
        if L[i] == "A": d += -ln if grow else ln
        elif L[i] == "C": d += wc * ln if grow else -wc * ln
    return d


def fx2(F, c, w, kind, st):
    return np.r_[fx(F, c, w), float(kind == "ad"), st[c] - st[w[1]]]


X, y, g_of = [], [], []
byg = {e["guid"]: e for e in eps}
for e in eps:
    g = e["guid"]; F = mv.F[g]; st = mv.tx[g][0]
    for (cs_, ce_, kind), ww in zip(base[0.25][g], mv.windows(g, base[0.25][g])):
        if ww is None: continue
        for w in ww:
            if not w or w[3] < w[2]: continue
            for c in range(w[2], w[3] + 1):
                X.append(fx2(F, c, w, kind, st)); y.append(dcost(e, w[0], w[1], c, kind)); g_of.append(fold_of[g])
X, y, g_of = np.array(X, np.float32), np.array(y), np.array(g_of)
print(f"{len(y)} training candidates over {K} folds; oracle Δcost if every window took its best: {sum(min(0, v) for v in y):.0f} s (summed per candidate, upper bound)", flush=True)
from sklearn.ensemble import HistGradientBoostingRegressor
models = {k: HistGradientBoostingRegressor(max_iter=300, learning_rate=0.05, max_leaf_nodes=31, l2_regularization=1.0,
                                           random_state=0).fit(X[g_of != k], y[g_of != k]) for k in range(K)}

# every window of every b, predicted in one batch per fold
keys = {}
for C in base.values():
    for g, cuts in C.items():
        for (cs_, ce_, kind), ww in zip(cuts, mv.windows(g, cuts)):
            if ww:
                for w in ww:
                    if w and w[3] >= w[2]: keys[(g,) + w + (kind,)] = None
cache = {}
for k in range(K):
    ks = [q for q in keys if fold_of[q[0]] == k]; rows, spans = [], []
    for q in ks:
        a = len(rows); rows += [fx2(mv.F[q[0]], c, q[1:5], q[5], mv.tx[q[0]][0]) for c in range(q[3], q[4] + 1)]; spans.append((a, len(rows)))
    p = models[k].predict(np.array(rows, np.float32))
    for q, (a, b) in zip(ks, spans): cache[q] = p[a:b]
print(f"scored {len(cache)} windows", flush=True)


def choose(g, w, kind, margin):
    side, pb, lo, hi = w; p = cache[(g,) + w + (kind,)].copy(); cs = np.arange(lo, hi + 1)
    p[cs == pb] = 0.0
    j = int(np.argmin(p))
    return int(cs[j]) if p[j] < -margin else pb


def move(g, cuts, margin):
    st, en = mv.tx[g]; out = []
    for (cs_, ce_, kind), ww in zip(cuts, mv.windows(g, cuts)):
        if ww is None: out.append([cs_, ce_, kind]); continue
        ws, we = ww
        a = choose(g, ws, kind, margin) if ws and ws[3] >= ws[2] else None
        z = choose(g, we, kind, margin) if we and we[3] >= we[2] else None
        if a is not None and z is not None and z <= a: a, z = ws[1], we[1]
        gm = S.gaps(st, en)
        ncs = cs_ + (gm[a] - gm[ws[1]]) if a is not None else cs_
        nce = ce_ + (gm[z] - gm[we[1]]) if z is not None else ce_
        out.append([float(ncs), float(max(nce, ncs + 0.5)), kind])
    return out


systems = {"pair": (S.TAG, S.PAIR)}
MODES = {"edgecvr0": 0.0, "edgecvr1": 1.0, "edgecvr3": 3.0}   # margin (s) a move must be predicted to save
for mode, margin in MODES.items():
    cand = f"{S.PAIR}+{mode}"; systems[mode] = (S.TAG, cand)
    for b, C in base.items():
        p = V.cut_path(S.TAG, cand, b); os.makedirs(os.path.dirname(p), exist_ok=True)
        json.dump({g: move(g, cuts, margin) for g, cuts in C.items()}, open(p, "w"))
Xs, res = E9.score(eps, systems)
out = {"picks": {k: r["picks"] for k, r in res.items()}, "systems": {k: V.rnd(V.metrics(Xs[k])) for k in Xs}}
for k, m in out["systems"].items():
    print(f"{k:8} cost {m['cost s/h']:6.2f}  heard {m['heard s/h']:6.2f}  cut {m['show cut s/h']:5.2f}  sens {m['sens']:6.2f}  picks {out['picks'][k]}")
for mode in MODES:
    d = V.boot(Xs["pair"], Xs[mode], eps); out[f"{mode} vs pair"] = d
    print(f"{mode} vs pair: Δcost {d['cost s/h']['delta']:+.2f} {d['cost s/h']['ci95']}  Δheard {d['heard s/h']['delta']:+.2f} "
          f"Δcut {d['show cut s/h']['delta']:+.2f}  Δsens {d['sens']['delta']:+.2f}")
json.dump(out, open("/Users/shashankpandya/Developer/podskipper/build/p92/report-edgecv2.json", "w"), indent=1, default=float)
