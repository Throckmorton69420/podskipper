#!/usr/bin/env python3
"""Pass 80 Wave 1 (pre-registered in build/p80/architecture-decision.md §3 before any run): G1 = E1 (Ettin ⊕ finalv4
geometric mean, α 0.5 — P79's recipe, unchanged) with ONSET AGREEMENT: at the start of every break the more
conservative reader decides.

Per episode, at b = 0: E1 log-probs; a "run" is a maximal stretch of sentences whose E1 P(show) < 0.5. The onset zone of
a run is the PRE = 2 sentences before it (that are not themselves in a run) plus its first sentences up to and excluding
the first one BOTH readers alone call promo (P(show) < 0.5 in each), at most K = 2 sentences into the run. In the onset
zone the show log-prob becomes max(Ettin's, finalv4's); everywhere else E1 is untouched. Gating only ever moves a
sentence towards the show (max >= mean), so recall away from break starts is E1's.

The operating point is the P77/P79 protocol: b_show = smallest value in [-4, 8] (14 bisection steps) whose show s cut on
Pass 76's 204 val episodes <= finalv4's 1,263.4 s, then clean (113) + p67 (200) scored ONCE with the Swift detector.

    onset_gate.py score   → build/p80/w1-result.json, cuts + breakdown in build/p80/w1/"""
import json, os, shutil, sys, time
import numpy as np

ROOT = "/Users/shashankpandya/Developer/podskipper"
PRE, K, ALPHA = 2, 2, 0.5


def _p_show(L):
    """P(show) from a row-wise log-score array (renormalised)."""
    z = L - L.max(1, keepdims=True)
    e = np.exp(z)
    return e[:, 0] / e.sum(1)


def runs(promo):
    """[(first, last)] maximal stretches of True."""
    out, i, n = [], 0, len(promo)
    while i < n:
        if promo[i]:
            j = i
            while j + 1 < n and promo[j + 1]:
                j += 1
            out.append((i, j)); i = j + 1
        else:
            i += 1
    return out


def onset_zone(LT, LF, pre=PRE, k=K):
    """Boolean mask of the sentences whose show log-prob the gate replaces."""
    E1 = ALPHA * LT + (1 - ALPHA) * LF
    promo = _p_show(E1) < 0.5
    agreed = (_p_show(LT) < 0.5) & (_p_show(LF) < 0.5)
    zone = np.zeros(len(LT), dtype=bool)
    for s, e in runs(promo):
        for i in range(max(0, s - pre), s):
            if not promo[i]:
                zone[i] = True
        i = s
        while i <= e and i < s + k and not agreed[i]:
            zone[i] = True; i += 1
    return zone


def gate(LT, LF, pre=PRE, k=K):
    """G1 log-scores: E1 everywhere, show column = max(Ettin, finalv4) in the onset zone."""
    LT = np.asarray(LT, dtype=np.float64); LF = np.asarray(LF, dtype=np.float64)
    assert LT.shape == LF.shape and LT.ndim == 2, (LT.shape, LF.shape)
    out = ALPHA * LT + (1 - ALPHA) * LF
    z = onset_zone(LT, LF, pre, k)
    out[z, 0] = np.maximum(LT[z, 0], LF[z, 0])
    return out


def main():
    os.environ.setdefault("HOLD_TEST", "1"); os.environ.setdefault("HOLD_MULTIGENRE", "1")
    assert os.environ["HOLD_TEST"] == "1" and os.environ["HOLD_MULTIGENRE"] == "1"
    sys.path.insert(0, f"{ROOT}/build/p77"); sys.path.insert(0, f"{ROOT}/build/p79"); sys.path.insert(0, f"{ROOT}/build/p80")
    import s2_calib as C
    import keyword_fp as KF
    import diag_val as DV
    S = C.S
    out = f"{ROOT}/build/p80/w1"
    os.makedirs(out, exist_ok=True)
    for f in ("val-target.json", "val-episodes.json"):
        if not os.path.exists(f"{out}/{f}"):
            shutil.copy(f"{ROOT}/build/p79/ettin-s1/{f}", f"{out}/{f}")
    C.OUT, S.OUT, C.VALROWS = out, out, f"{ROOT}/build/p79/ettin-s1/valrows"
    E = np.load(f"{ROOT}/build/p79/ettin-s1/logp.npz")
    ET = {k.replace("|", "/"): E[k] for k in E.files}
    zone_n = [0, 0]

    def logits_of(_model, path):
        LF = np.log(np.clip(np.load(path)["pair"].astype(np.float64), 1e-6, 1.0))
        z = onset_zone(ET[path], LF); zone_n[0] += int(z.sum()); zone_n[1] += len(z)
        return gate(ET[path], LF)
    C.logits_of = logits_of
    _, va, _ = C.val_episodes()
    name = "G1-onset-agreement"
    t0 = time.time()
    b, tgt, chosen, trace = C.calibrate(name, None, va)
    res, bars = C.score(name, None, b)
    import multigenre_bench as MB
    breakdown = {}
    for bench, (epath, cpath) in S.BENCHES.items():
        beps = [{"guid": e["guid"], "sents": e["sents"], "labels": e["labels"]} for e in MB.load(f"{ROOT}/{epath}")]
        cuts = json.load(open(f"{out}/mg-{bench}-{name}.json"))
        breakdown[bench] = {"keyword_fp": KF.analyse(beps, cuts), "edge split (show s)": DV.edge_split(beps, cuts)}
    rep = {"experiment": "W1 G1 = E1 with onset agreement (PRE 2, K 2)", "alpha": ALPHA, "pre": PRE, "k": K,
           "b_show": round(b, 4), "val target show s cut": tgt, "val at b_show": chosen, "trace": trace,
           "benchmarks": res, "bars": bars, "breakdown": breakdown,
           "onset-zone share of sentences scored": round(zone_n[0] / max(1, zone_n[1]), 4), "seconds": round(time.time() - t0)}
    json.dump(rep, open(f"{ROOT}/build/p80/w1-result.json", "w"), indent=1)
    for bench in ("clean", "p67"):
        for n, v in res[bench].items():
            if n != "episodes":
                C.log(f"{bench:5} {n:20} sens {v['sens']:6.2f} spec {v['spec']:7.3f} ppv {v['ppv']:6.2f} "
                      f"lr+ {v['lr+']:6.1f} show s cut {v['show s cut']:8.1f}")
        C.log(f"{bench:5} edge split {breakdown[bench]['edge split (show s)']}")
    C.log(f"{name}: bars {bars}")


if __name__ == "__main__" and sys.argv[1:] == ["score"]:
    main()
elif __name__ == "__main__":
    raise SystemExit(__doc__)
