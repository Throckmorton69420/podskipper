#!/usr/bin/env python3
"""Pass 88 — separate intrinsic DISCRIMINATION (threshold-free; does the reader rank ad seconds above show seconds?)
from the CUTOFF b (where the app draws the line), on eval v9 (941 held-out eps, 239 shows) and Hard v6.

Part A, intrinsic (per sentence; score = logit p(ad)+p(network promo); ad (A) vs show (C); plugs / unscorable out;
weighted by seconds), each with a show-cluster bootstrap 95 % CI and Δ vs the reference:
  ROC-AUC · PR-AUC (avg precision) · standardised partial ROC-AUC over FPR ≤ 1 % (McClish; 50 = chance, 100 = perfect)
  · Sens at matched Spec 99.0 / 99.5 / 99.8 with LR+ = Sens/(1−Spec) and LR− = (1−Sens)/Spec at those points.
Part B, cutoff b (b is added to log p(show): higher b ⇒ fewer cuts). Two rows per b:
  sentence level: Sens, Spec, LR+, LR−, PPV, NPV at the observed ad share (the score alone, no decoder);
  app path (decoder v72 = `v83b@TAILFLOOR 0.3, SPAN 10, SPANMIN 5` cut grids, seconds): Sens, Spec, PPV, NPV, heard s/h,
  show cut s/h, cost s/h = heard + 2 × cut; plus Hard v6 score through HEAD's detector (`bin/lab-bench-op87`).
  Then the eval v9 cross-fitted cost (5 show folds, b chosen on the other folds) and the 1-SE plateau (evalv8).
    discrim.py <ref> <cand>…      → build/p87/discrim-v9.json + discrim-v9.md     (NBOOT env, default 500)
Note: build/p85/diag.py's `at_b` rows were sign-flipped (they scored s > −b, so its "b 1.0" row is really b −1.0);
its ROC/PR numbers are unaffected. Fixed there in Pass 88."""
import json, os, subprocess, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p84"); sys.path.insert(0, f"{ROOT}/build/p85"); sys.path.insert(0, f"{ROOT}/build/p83")
import evalv9 as E9
import evalv8 as E8
V = E9.V
SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"
EXPORTS = {"student": f"{SSD}/p85/old-ship", "e150": f"{SSD}/p83/export-e150-b1.25", "s2": f"{SSD}/p84/export-s2",
           "s3": f"{SSD}/p85/export-s3", "s3b": f"{SSD}/p85/export-s3b", "s3c": f"{SSD}/p85/export-s3c",
           "soup23": f"{SSD}/p85/export-soup23", "t400": f"{SSD}/p85/export-t400", "s4": f"{SSD}/p85/export-s4"}
TAG = "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5"
BS = [-2.0, -1.5, -1.0, -0.75, -0.5, -0.25, 0.0, 0.25, 0.5, 1.0, 1.5, 2.0]
NB = int(os.environ.get("NBOOT", "500"))
SPECS = (99.0, 99.5, 99.8)
BENCH = f"{ROOT}/build/p87/bin/lab-bench-op87"


def collect(eps, name):
    f = V.LOGITS[name]; S, Y, W, G = [], [], [], []
    for i, e in enumerate(eps):
        L = f(e); pa = (np.exp(L[:, 1]) + np.exp(L[:, 3])).clip(1e-7, 1 - 1e-7)
        sc = np.log(pa) - np.log1p(-pa)
        for j, (s, l) in enumerate(zip(e["sents"], e["labels"])):
            d = s["end"] - s["start"]
            if l in ("A", "C") and d > 0:
                S.append(sc[j]); Y.append(l == "A"); W.append(d); G.append(i)
    s, y, w, g = map(np.array, (S, Y, W, G))
    o = np.argsort(-s, kind="mergesort")                     # sort once; bootstraps only re-weight
    return dict(s=s[o], y=y[o], w=w[o], g=g[o], last=np.r_[np.diff(s[o]) != 0, True])


def intrinsic(D, w):
    """Threshold-free metrics for one (sorted) score set under sentence weights w."""
    y = D["y"]; last = D["last"]
    tp = np.cumsum(w * y)[last]; fp = np.cumsum(w * ~y)[last]; P, N = tp[-1], fp[-1]
    tpr = np.r_[0, tp / P]; fpr = np.r_[0, fp / N]
    auc = np.trapezoid(tpr, fpr)
    prec = tp / np.maximum(tp + fp, 1e-12); ap = np.sum(np.diff(np.r_[0, tp / P]) * prec)
    # standardised partial AUC, FPR ≤ 0.01 (McClish 1989)
    m = 0.01; k = np.searchsorted(fpr, m, side="right")
    xs = np.r_[fpr[:k], m]; ys = np.r_[tpr[:k], np.interp(m, fpr, tpr)]
    pa = np.trapezoid(ys, xs); lo, hi = m * m / 2, m
    pauc = 0.5 * (1 + (pa - lo) / (hi - lo))
    out = {"roc": 100 * auc, "pr": 100 * ap, "pauc1": 100 * pauc}
    for sp in SPECS:                                         # Sens at matched Spec (largest TPR with FPR ≤ 1 − Spec)
        j = np.searchsorted(fpr, 1 - sp / 100, side="right") - 1
        se = tpr[j]; spv = 1 - fpr[j]
        out[f"sens@{sp}"] = 100 * se
        out[f"lr+@{sp}"] = se / max(1 - spv, 1e-9); out[f"lr-@{sp}"] = (1 - se) / max(spv, 1e-9)
    return out


def at_cut(D, b):
    s, y, w = D["s"], D["y"], D["w"]; cut = s > b               # b on log p(show) ⇒ cut iff logit(ad) > b (2-class view)
    A, C = (w * y).sum(), (w * ~y).sum(); tp = (w * (cut & y)).sum(); fp = (w * (cut & ~y)).sum()
    se, sp = tp / A, 1 - fp / C; fn, tn = A - tp, C - fp
    return {"sens": 100 * se, "spec": 100 * sp, "lr+": se / max(1 - sp, 1e-9), "lr-": (1 - se) / max(sp, 1e-9),
            "ppv": 100 * tp / max(tp + fp, 1e-9), "npv": 100 * tn / max(tn + fn, 1e-9)}


def app_metrics(T):
    A, Acut, C, Ccut, H = T.sum(0)
    m = V.metrics(T); fn, tn = A - Acut, C - Ccut
    return {"sens": m["sens"], "spec": m["spec"], "ppv": m["ppv"], "npv": 100 * tn / max(tn + fn, 1e-9),
            "lr+": (Acut / A) / max(Ccut / C, 1e-9), "lr-": (fn / A) / max(tn / C, 1e-9),
            "heard": m["heard s/h"], "cut": m["show cut s/h"], "cost": m["cost s/h"]}


def hard(name, b):
    exp = EXPORTS.get(name)
    if not exp or not os.path.exists(f"{exp}/TaggerWeights.bin"):
        return None
    r = subprocess.run([BENCH, "hard"], env={**os.environ, "LAB_OPPOINT": str(b), "LAB_TAGGER": f"{exp}/TaggerWeights.bin"},
                       capture_output=True, text=True, timeout=300)
    for line in r.stdout.splitlines() + r.stderr.splitlines():
        if "Score" in line:
            return int(line.split("Score ")[1].split("%")[0])
    return None


def ci(a):
    return [round(float(x), 3) for x in np.percentile(a, [2.5, 97.5])]


def main(names):
    eps = E9.episodes_v9(); shows = sorted({e["show"] for e in eps})
    sid = np.array([shows.index(e["show"]) for e in eps])
    D = {n: collect(eps, n) for n in names}; ref = names[0]
    rng = np.random.default_rng(88); picks = [np.bincount(rng.integers(0, len(shows), len(shows)), minlength=len(shows)) for _ in range(NB)]
    boot = {n: [intrinsic(D[n], D[n]["w"] * cnt[sid[D[n]["g"]]]) for cnt in picks] for n in names}
    keys = ["roc", "pr", "pauc1"] + [f"sens@{sp}" for sp in SPECS]
    prev = (D[ref]["w"] * D[ref]["y"]).sum() / D[ref]["w"].sum()
    res = {"meta": {"episodes": len(eps), "shows": len(shows), "sentences": int(len(D[ref]["s"])), "ad_share_pct": 100 * prev,
                    "nboot": NB, "decoder_tag": TAG, "b_convention": "b added to log p(show); higher b = fewer cuts"}}
    for n in names:
        point = intrinsic(D[n], D[n]["w"]); r = {"intrinsic": {k: round(v, 4) for k, v in point.items()}}
        for k in keys:
            a = np.array([x[k] for x in boot[n]]); d = a - np.array([x[k] for x in boot[ref]])
            r["intrinsic"][k + "_ci"] = ci(a); r["intrinsic"]["d_" + k] = [round(float(d.mean()), 3)] + ci(d)
        Tb = V.load_tallies(TAG, n, eps)
        r["cutoff"] = {}
        for b in BS:
            row = {"sentence": {k: round(v, 4) for k, v in at_cut(D[n], b).items()}}
            if b in Tb:
                row["app"] = {k: round(float(v), 4) for k, v in app_metrics(Tb[b]).items()}
            row["hard_v6"] = hard(n, b)
            r["cutoff"][f"{b:+.2f}"] = row
        if Tb:
            grid = {b: t for b, t in Tb.items() if b in E9.GRID}
            X, xp = E8.crossfit(grid, eps, V.folds_of(eps), "cost")
            allpick, plateau = E8.stable_cost_pick(grid, eps, np.ones(len(eps), bool), seed=941)
            r["xfit"] = {"picks": xp, "all_data_pick": allpick, "plateau": list(plateau), **{k: round(float(v), 3) for k, v in app_metrics(X).items()}}
        res[n] = r
        print(f"{n}: ROC {point['roc']:.3f} PR {point['pr']:.3f} pAUC1% {point['pauc1']:.2f} Sens@99.5 {point['sens@99.5']:.2f}", flush=True)
    out = os.environ.get("OUT", f"{ROOT}/build/p87/discrim-v9")
    json.dump(res, open(out + ".json", "w"), indent=1, default=float)
    open(out + ".md", "w").write(markdown(res, names)); print("→", out + ".json", out + ".md")


def markdown(res, names):
    m = res["meta"]; ref = names[0]; L = []
    L.append(f"# Pass 88 — intrinsic discrimination vs cutoff b (eval v9 + Hard v6)\n")
    L.append(f"{m['episodes']} held-out episodes, {m['shows']} shows, {m['sentences']:,} scored sentences, ad share of scored "
             f"seconds {m['ad_share_pct']:.2f} %. Show-cluster bootstrap ×{m['nboot']}; Δ vs **{ref}** (shipped). "
             f"b is added to log p(show) (higher b ⇒ fewer cuts). Generated by `build/p87/discrim.py`.\n")
    L.append("## A. Intrinsic discrimination (threshold-free, sentence seconds)\n")
    L.append("| reader | ROC-AUC [95 % CI] | PR-AUC [CI] | ΔPR vs ref [CI] | pAUC FPR≤1 % | ΔpAUC [CI] | Sens@Spec 99.5 (LR+ / LR−) | ΔSens@99.5 [CI] | Sens@99.8 (LR+) |")
    L.append("|---|---|---|---|---|---|---|---|---|")
    for n in names:
        i = res[n]["intrinsic"]
        L.append(f"| {n} | {i['roc']:.3f} {i['roc_ci']} | {i['pr']:.3f} {i['pr_ci']} | {i['d_pr'][0]:+.3f} {i['d_pr'][1:]} | "
                 f"{i['pauc1']:.2f} | {i['d_pauc1'][0]:+.2f} {i['d_pauc1'][1:]} | {i['sens@99.5']:.2f} ({i['lr+@99.5']:.0f} / {i['lr-@99.5']:.3f}) | "
                 f"{i['d_sens@99.5'][0]:+.2f} {i['d_sens@99.5'][1:]} | {i['sens@99.8']:.2f} ({i['lr+@99.8']:.0f}) |")
    L.append("\n## B. Cutoff b — sentence score alone vs app path (decoder v72), with Hard v6\n")
    for n in names:
        r = res[n]; x = r.get("xfit")
        L.append(f"### {n}" + (f" — eval v9 cross-fitted cost {x['cost']:.2f} s/h (heard {x['heard']:.2f} + 2×cut {x['cut']:.2f}); "
                               f"fold picks {x['picks']}; all-data pick {x['all_data_pick']:+.2f}, 1-SE plateau {x['plateau'][0]:+.2f}…{x['plateau'][1]:+.2f}" if x else ""))
        L.append("\n| b | sent Sens | sent Spec | sent LR+ | sent LR− | sent PPV | sent NPV | app Sens | app Spec | app PPV | app NPV | heard s/h | cut s/h | **cost s/h** | Hard v6 |")
        L.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
        for b, row in r["cutoff"].items():
            s = row["sentence"]; a = row.get("app")
            app = (f"{a['sens']:.2f} | {a['spec']:.3f} | {a['ppv']:.2f} | {a['npv']:.3f} | {a['heard']:.2f} | {a['cut']:.2f} | **{a['cost']:.2f}**"
                   if a else "– | – | – | – | – | – | –")
            L.append(f"| {b} | {s['sens']:.2f} | {s['spec']:.3f} | {s['lr+']:.0f} | {s['lr-']:.3f} | {s['ppv']:.2f} | {s['npv']:.3f} | {app} | "
                     f"{row['hard_v6'] if row['hard_v6'] is not None else '–'} |")
        L.append("")
    return "\n".join(L) + "\n"


if __name__ == "__main__":
    main(sys.argv[1:] or ["s3b", "e150", "s2", "s3", "s3c", "soup23", "student"])
