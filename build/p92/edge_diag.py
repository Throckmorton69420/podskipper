#!/usr/bin/env python3
"""Pass 92 B diagnostic: the stage's scorer on eval v9's pair edges, label-based (as edge_model.py): of the pair's ad
edges whose true edge lies within ±W, how many does each (λ, μ) fix / break, and the edge-error seconds; plus the
audio-only top-1 rate in pair-centred windows."""
import collections, json, math, sys
import numpy as np
sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p92")
import edge_stage as S
E9, V, eps = S._eval_eps(); mv = S.Mover(eps)
C = json.load(open(V.cut_path(S.TAG, S.PAIR, 0.25))); mv.prefetch([C])
rows = []
for e in eps:
    g = e["guid"]; st, en = mv.tx[g]; starts, ends = S.true_edges(e["labels"])
    for (cs, ce, kind), ww in zip(C[g], mv.windows(g, C[g])):
        if ww is None: continue
        for w, T in zip(ww, (starts, ends)):
            if not w or w[3] < w[2] or not T: continue
            side, pb, lo, hi = w; t = min(T, key=lambda i: abs(i - pb))
            if not lo <= t <= hi: continue
            rows.append((g, side, pb, lo, hi, t, st))
print(f"{len(rows)} pair edges with a true edge in their window; pair right {sum(r[2] == r[5] for r in rows)}")
for lam, mu in [(0, 0), (1, 0), (2, 0), (3, 0), (4, 0), (6, 0), (3, 0.5), (2, 1.0)]:
    cnt = collections.Counter(); sb = sn = 0.0
    for g, side, pb, lo, hi, t, st in rows:
        c = mv.choose(g, side, pb, lo, hi, lam, mu); right = pb == t
        cnt[("right kept" if c == t else "right broken") if right else ("wrong fixed" if c == t else ("wrong moved" if c != pb else "wrong kept"))] += 1
        gm = S.gaps(*mv.tx[g]); sb += abs(gm[pb] - gm[t]); sn += abs(gm[c] - gm[t])
    print(f"λ {lam} μ {mu}: {dict(cnt)} · edge-error s {sb:.0f} → {sn:.0f}")
