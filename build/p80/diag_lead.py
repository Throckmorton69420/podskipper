#!/usr/bin/env python3
"""Pass 80 diagnosis: the lead-spill sentences (show sentences a cut covers before its first promo sentence) — how much of
each is covered, and what each engine's own P(promo) was there. Counts only, no text.
    diag_lead.py val|clean|p67"""
import collections, json, os, sys
ROOT = "/Users/shashankpandya/Developer/podskipper"
os.environ.setdefault("HOLD_TEST", "1"); os.environ.setdefault("HOLD_MULTIGENRE", "1")
sys.path.insert(0, f"{ROOT}/build/p77")
import numpy as np
import s2_calib as C
S = C.S
PROMO = set("ASNIO")
E = np.load(f"{ROOT}/build/p79/ettin-s1/logp.npz"); ET = {k.replace("|", "/"): E[k] for k in E.files}
which = sys.argv[1]
if which == "val":
    _, va, _ = C.val_episodes()
    eps = [{"guid": e["guid"], "sents": e["sents"], "labels": e["labels"]} for e in va]
    tag = "pool"; cutf = {n: f"build/p80/diag/val-{n}.json" for n in ("finalv4", "ettin", "E1")}
else:
    import multigenre_bench as MB
    epath, cpath = S.BENCHES[which]
    eps = MB.load(f"{ROOT}/{epath}"); tag = f"bench-{which}"
    cutf = {"finalv4": cpath, "ettin": f"build/p79/ettin-s1/mg-{which}-Ettin68M-2048-cal.json",
            "E1": f"build/p79/ens-E1/mg-{which}-E1-ettin+finalv4.json"}
B = {"finalv4": 0.0, "ettin": -0.1973, "E1": -0.9451}
rep = {}
for name, f in cutf.items():
    cuts_by = json.load(open(f"{ROOT}/{f}"))
    frac = []; pp = collections.defaultdict(list); dist = collections.Counter(); per_cut = []
    for e in eps:
        p = f"{S.FEAT}/{tag}/{S.key(e['guid'])}.npz"
        lp4 = np.log(np.clip(np.load(p)["pair"].astype(np.float64), 1e-6, 1)); let = ET[p]
        P = {"finalv4": C.softmax_b(lp4, 0.0), "ettin": C.softmax_b(let, -0.1973), "E1": C.softmax_b(0.5 * let + 0.5 * lp4, -0.9451)}
        Ss, L = e["sents"], e["labels"]
        for c in cuts_by.get(e["guid"], []):
            a, b, kind = c[0], c[1], c[2]
            if kind not in ("ad", "crossPromo"): continue
            ov = [(i, max(0.0, min(b, Ss[i]["end"]) - max(a, Ss[i]["start"]))) for i in range(len(Ss))]
            ov = [(i, o) for i, o in ov if o > 0]
            promo = [i for i, _ in ov if L[i] in PROMO]
            if not promo: continue
            lead = [(i, o) for i, o in ov if i < promo[0] and L[i] == "C"]
            per_cut.append(sum(o for _, o in lead))
            for i, o in lead:
                frac.append(o / max(1e-6, Ss[i]["end"] - Ss[i]["start"]))
                dist[promo[0] - i] += o
                for n in P: pp[n].append(1 - P[n][i][0])
    frac = np.array(frac); pc = np.array(per_cut)
    rep[name] = {"lead sentences": len(frac), "lead s": round(float(pc.sum()), 1), "cuts with real promo": len(pc),
                 "cuts with any lead": int((pc > 0).sum()), "lead s per such cut (median)": round(float(np.median(pc[pc > 0])), 2) if (pc > 0).any() else 0,
                 "covered fraction: full (>0.95)": int((frac > 0.95).sum()), "partial": int((frac <= 0.95).sum()),
                 "lead s by distance to first promo sentence": {str(k): round(v, 1) for k, v in sorted(dist.items())[:6]},
                 "own-engine mean P(promo) on lead sentences": {n: round(float(np.mean(v)), 3) for n, v in pp.items()},
                 "share of lead sentences own P(promo) > 0.5": {n: round(float(np.mean(np.array(v) > 0.5)), 3) for n, v in pp.items()}}
json.dump(rep, open(f"{ROOT}/build/p80/diag-lead-{which}.json", "w"), indent=1)
