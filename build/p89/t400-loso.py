#!/usr/bin/env python3
"""Pass 89 — PREREG-t400 §3: drop each show in turn and recompute ΔPR-AUC(t400 − e150) and ΔSens@Spec99.8, to name the
most influential show (the one whose removal shrinks each Δ most). diag.py then re-runs §1 with it excluded."""
import json, os, sys
import numpy as np
sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p85")
import diag as G

def sens_at(s, y, w, sp=99.8):
    o = np.argsort(s[~y]); neg = s[~y][o]; cw = np.cumsum(w[~y][o])
    thr = neg[np.searchsorted(cw / cw[-1], sp / 100)]
    return 100 * (w * (s > thr) * y).sum() / (w * y).sum()

eps = G.E9.episodes_v9(); shows = sorted({e["show"] for e in eps})
sid = np.array([shows.index(e["show"]) for e in eps])
D = {n: G.collect(eps, n) for n in ("e150", "t400")}
def deltas(keep):
    out = []
    for n in ("t400", "e150"):
        s, y, w, g = D[n]; m = keep[sid[g]]
        out.append((100 * G.auc_pr(s[m], y[m], w[m])[1], sens_at(s[m], y[m], w[m])))
    return out[0][0] - out[1][0], out[0][1] - out[1][1]
full = deltas(np.ones(len(shows), bool))
rows = []
for k, sh in enumerate(shows):
    keep = np.ones(len(shows), bool); keep[k] = False
    dpr, dsens = deltas(keep); rows.append((sh, dpr, dsens))
pr_worst = min(rows, key=lambda r: r[1]); sens_worst = min(rows, key=lambda r: r[2])
res = {"full": {"d_pr": round(full[0], 4), "d_sens998": round(full[1], 3)},
       "most_influential_pr": {"show": pr_worst[0], "d_pr": round(pr_worst[1], 4), "d_sens998": round(pr_worst[2], 3)},
       "most_influential_sens": {"show": sens_worst[0], "d_pr": round(sens_worst[1], 4), "d_sens998": round(sens_worst[2], 3)},
       "shows": len(shows), "min_d_pr": round(min(r[1] for r in rows), 4), "min_d_sens998": round(min(r[2] for r in rows), 3)}
print(json.dumps(res, indent=1))
json.dump(res, open("/Users/shashankpandya/Developer/podskipper/build/p89/t400-loso.json", "w"), indent=1)
