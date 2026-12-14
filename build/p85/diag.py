#!/usr/bin/env python3
"""Pass 85 — intrinsic discrimination on eval v9 (941 held-out episodes, 239 shows), separate from the operating point.
Per sentence: score = logit of p(ad)+p(network promo) — what the app auto-skips (threshold-free). Ad (A) vs show (C) sentences,
plugs (S) and unscorable (None) excluded; every sentence weighted by its seconds.
  ROC-AUC, PR-AUC (avg precision), Sens/Spec at the shipped b, PPV/NPV at 5/10/15 % ad prevalence,
  show-cluster bootstrap of each Δ vs the reference.
    diag.py <ref> <cand>…   (candidates as evalv2/evalx LOGITS names; e.g. student e150 s2)"""
import json, os, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p84"); sys.path.insert(0, f"{ROOT}/build/p85")
import evalv9 as E9
V = E9.V
try:
    import p85cands  # noqa: F401  (registers Pass 85 candidates in V.LOGITS)
except ImportError:
    pass
NB = int(os.environ.get("NBOOT", "300"))

def collect(eps, name):
    f = V.LOGITS[name]; S, Y, W, G = [], [], [], []
    for i, e in enumerate(eps):
        L = f(e); pa = (np.exp(L[:, 1]) + np.exp(L[:, 3])).clip(1e-7, 1 - 1e-7)
        sc = np.log(pa) - np.log1p(-pa)
        for j, (s, l) in enumerate(zip(e["sents"], e["labels"])):
            d = s["end"] - s["start"]
            if l in ("A", "C") and d > 0:
                S.append(sc[j]); Y.append(l == "A"); W.append(d); G.append(i)
    return np.array(S), np.array(Y), np.array(W), np.array(G)

def auc_pr(s, y, w):
    o = np.argsort(-s, kind="mergesort"); s, y, w = s[o], y[o], w[o]
    tp = np.cumsum(w * y); fp = np.cumsum(w * ~y); P, N = tp[-1], fp[-1]
    # ties: take last index of each tied block
    last = np.r_[np.diff(s) != 0, True]
    tp, fp = tp[last], fp[last]
    tpr = np.r_[0, tp / P]; fpr = np.r_[0, fp / N]
    auc = np.trapezoid(tpr, fpr)
    prec = tp / np.maximum(tp + fp, 1e-12); rec = tp / P
    ap = np.sum(np.diff(np.r_[0, rec]) * prec)
    return auc, ap

def at_b(s, y, w, b):
    cut = s > b  # b is added to log p(show): higher b ⇒ fewer cuts. Pass 88: callers passed −b before (rows sign-flipped)
    sens = (w * (cut & y)).sum() / (w * y).sum(); spec = (w * (~cut & ~y)).sum() / (w * ~y).sum()
    out = {"sens": 100 * sens, "spec": 100 * spec}
    for pi in (0.05, 0.10, 0.15):
        ppv = sens * pi / (sens * pi + (1 - spec) * (1 - pi)); npv = spec * (1 - pi) / (spec * (1 - pi) + (1 - sens) * pi)
        out[f"ppv@{int(pi*100)}"] = 100 * ppv; out[f"npv@{int(pi*100)}"] = 100 * npv
    return out

def main(names):
    eps = [e for e in E9.episodes_v9() if e["show"] not in os.environ.get("EXCLUDE_SHOWS", "").split(",")]; nshow = sorted({e["show"] for e in eps})
    sid = np.array([nshow.index(e["show"]) for e in eps])
    D = {n: collect(eps, n) for n in names}
    ref = names[0]; rng = np.random.default_rng(85)
    picks = [rng.integers(0, len(nshow), len(nshow)) for _ in range(NB)]
    res = {}
    prev = (D[ref][2] * D[ref][1]).sum() / D[ref][2].sum()
    print(f"{len(eps)} eps, {len(nshow)} shows; scored sentences {len(D[ref][0])}; ad share of scored seconds {100*prev:.2f} %")
    boot = {n: [] for n in names}
    for pk in picks:
        cnt = np.bincount(pk, minlength=len(nshow))
        for n in names:
            s, y, w, g = D[n]; ww = w * cnt[sid[g]]; m = ww > 0
            boot[n].append(auc_pr(s[m], y[m], ww[m]))
    for n in names:
        s, y, w, g = D[n]; auc, ap = auc_pr(s, y, w); b = np.array(boot[n]); r = np.array(boot[ref])
        res[n] = {"roc_auc": round(100 * auc, 3), "pr_auc": round(100 * ap, 3),
                  "roc_auc_ci": [round(100 * x, 3) for x in np.percentile(b[:, 0], [2.5, 97.5])],
                  "d_roc_vs_ref": [round(100 * x, 3) for x in (np.mean(b[:, 0] - r[:, 0]), *np.percentile(b[:, 0] - r[:, 0], [2.5, 97.5]))],
                  "d_pr_vs_ref": [round(100 * x, 3) for x in (np.mean(b[:, 1] - r[:, 1]), *np.percentile(b[:, 1] - r[:, 1], [2.5, 97.5]))],
                  "at_b": {str(bb): {k: round(v, 2) for k, v in at_b(s, y, w, bb).items()} for bb in (-0.75, 0.0, 1.0)}}
        # equal-specificity sensitivity: Sens at the threshold giving the ref's Spec at b 1.0
        print(f"{n:10s} ROC-AUC {res[n]['roc_auc']:.3f} {res[n]['roc_auc_ci']}  PR-AUC {res[n]['pr_auc']:.3f}  "
              f"ΔROC {res[n]['d_roc_vs_ref']} ΔPR {res[n]['d_pr_vs_ref']}")
        for bb, m in res[n]["at_b"].items():
            print(f"     b {bb:>5}: Sens {m['sens']:.2f} Spec {m['spec']:.3f} PPV@10 {m['ppv@10']:.2f} NPV@10 {m['npv@10']:.2f}")
    # Sens at matched Spec (99.0, 99.5, 99.8)
    for sp in (99.0, 99.5, 99.8):
        line = []
        for n in names:
            s, y, w, g = D[n]; neg = np.sort(s[~y]); cw = np.cumsum(w[~y][np.argsort(s[~y])]); thr = neg[np.searchsorted(cw / cw[-1], sp / 100)]
            line.append(f"{n} {100 * (w * (s > thr) * y).sum() / (w * y).sum():.2f}"); res[n][f"sens@spec{sp}"] = float(line[-1].split()[-1])
        print(f"Sens at Spec {sp}: " + " | ".join(line))
    out = os.environ.get("OUT", f"{ROOT}/build/p85/diag-{'-'.join(names)}.json")
    json.dump(res, open(out, "w"), indent=1); print("→", out)

if __name__ == "__main__":
    main(sys.argv[1:])
