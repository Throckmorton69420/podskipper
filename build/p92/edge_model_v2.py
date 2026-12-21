#!/usr/bin/env python3
"""Pass 92 item 5, step 3 (v2, 20 Dec 23:00: edges mapped to the time-nearest sentence boundary, seconds at gap middles — v1 mapped an edge 0.3 s into a sentence one boundary late): could a boundary stage move the shipped pair's break edges to the true ones?
Candidates: every sentence boundary within ±W of each pair edge (cuts as edge_gap.py; true edge = nearest eval-v9 run
edge within ±W). Features per candidate: signed offset from the pair's boundary, is-the-pair's-boundary, and either
(a) the pause only or (b) pause + the 27 acoustic numbers (edge_feats.py), plus the same for its two neighbours.
Model: HistGradientBoosting, GroupKFold(5) by show; per edge the highest-scoring candidate is chosen.
Reported per arm: edges kept right / broken, wrong edges fixed, and the edge-error seconds |t_choice − t_true| summed
(baseline = the pair's own boundary). An arm that fixes many more seconds than it breaks is the case for building B.
    python3 build/p92/edge_model.py [W]"""
import hashlib, json, sys, collections
import numpy as np
from sklearn.ensemble import HistGradientBoostingClassifier
from sklearn.model_selection import GroupKFold
ROOT = "/Users/shashankpandya/Developer/podskipper"
for p in ("build/p84", "build/p83", "build/p81"): sys.path.insert(0, f"{ROOT}/{p}")
import evalv9 as E9
FE = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p92/edgefeats"
W = int(sys.argv[1]) if len(sys.argv) > 1 else 4
C = json.load(open(f"{ROOT}/build/p83/evalx/cuts/v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5/t400+s3b/+0.25.json"))
X, y, grp, edge_id, info = [], [], [], [], []
eid = 0
for e in E9.episodes_v9():
    key = e.get("key") or hashlib.sha256(e["guid"].encode()).hexdigest()[:20]
    F = np.load(f"{FE}/{key}.npy"); tx = json.load(open(e["tx"])); L = e["labels"]; n = len(tx)
    st = np.array([s["start"] for s in tx]); en = np.array([s["end"] for s in tx])
    adish = np.array([l in ("A", "S") for l in L])
    starts = [i for i in range(1, n) if adish[i] and not adish[i - 1] and L[i - 1] is not None]
    ends = [i for i in range(1, n) if adish[i - 1] and not adish[i] and L[i] is not None]
    for cs, ce, kind in C.get(e["guid"], []):
        inside = np.where((st < ce) & (en > cs))[0]; gm = np.r_[np.nan, (en[:-1] + st[1:]) / 2]; nb_ = lambda x: 1 + int(np.argmin(np.abs(gm[1:] - x)))
        if len(inside) == 0 or not adish[inside].any(): continue
        for side, pb, true in (("start", nb_(cs), starts), ("end", nb_(ce), ends)):
            if not true or pb <= 1 or pb >= n - 1: continue
            t = min(true, key=lambda i: abs(i - pb))
            if abs(t - pb) > W: continue
            for c in range(max(2, pb - W), min(n - 2, pb + W) + 1):
                nb = np.r_[F[c - 1, :1], F[c + 1, :1]] if c + 1 < n else np.r_[F[c - 1, :1], 0]
                X.append(np.r_[c - pb, float(c == pb), float(side == "end"), F[c], nb, F[c, 0] - F[c - 1:c + 2, 0].max()])
                y.append(int(c == t)); grp.append(e["show"]); edge_id.append(eid)
                info.append((eid, c, pb, t, gm[c], gm[t], gm[pb]))
            eid += 1
X, y, grp, edge_id = np.array(X, np.float32), np.array(y), np.array(grp), np.array(edge_id)
print(f"{eid} pair edges within ±{W} of a true edge; {len(y)} candidates; wrong edges {len({i[0] for i in info if i[2] != i[3]})}")
ARMS = {"pause": [0, 1, 2, 3, 31, 32, 33], "pause+audio": list(range(X.shape[1]))}
for arm, cols in ARMS.items():
    score = np.zeros(len(y))
    for tr, te in GroupKFold(5).split(X, y, grp):
        m = HistGradientBoostingClassifier(max_iter=300, learning_rate=0.05, max_leaf_nodes=31, random_state=0)
        m.fit(X[tr][:, cols], y[tr]); score[te] = m.predict_proba(X[te][:, cols])[:, 1]
    best = {}
    for k, (e_, c, pb, t, sc, stt, spb) in enumerate(info):
        if e_ not in best or score[k] > best[e_][0]: best[e_] = (score[k], c, pb, t, sc, stt, spb)
    cnt = collections.Counter(); secs_base = secs_new = 0.0
    for s, c, pb, t, sc, stt, spb in best.values():
        right = pb == t
        cnt[("right kept" if c == t else "right broken") if right else ("wrong fixed" if c == t else ("wrong moved" if c != pb else "wrong kept"))] += 1
        secs_base += abs(spb - stt); secs_new += abs(sc - stt)
    print(f"{arm:12} {dict(cnt)} · edge-error seconds {secs_base:.0f} → {secs_new:.0f} ({secs_new - secs_base:+.0f})")
