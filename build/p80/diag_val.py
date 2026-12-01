#!/usr/bin/env python3
"""Pass 80 diagnosis (val only for anything that could steer a choice; benchmark cuts already on disk are only re-read
for the error breakdown, never to fit anything): where each engine's show seconds come from at its own pre-registered
operating point.

  * per-cut breakdown (build/p79/keyword_fp.py) on Pass 76's 204 val episodes for finalv4 (b 0), Ettin stage 1
    (b −0.1973) and E1 (b −0.9451) — the points their P77/P79 scorers fixed on val;
  * edge spill split by side: show seconds a cut that overlaps a real promo takes BEFORE the first promo sentence it
    covers (lead), AFTER the last one (tail), or between two promo stretches (inside);
  * per-sentence: mean P(promo) on show sentences 1–3 away from a promo stretch vs. further away.

    diag_val.py            → build/p80/diag-val.json (counts and seconds only; no transcript text)
    diag_val.py --bench    + the same split for the benchmark cuts P79 already wrote (diagnosis only)"""
import collections, json, os, sys
ROOT = "/Users/shashankpandya/Developer/podskipper"
os.environ.setdefault("HOLD_TEST", "1"); os.environ.setdefault("HOLD_MULTIGENRE", "1")
sys.path.insert(0, f"{ROOT}/build/p77"); sys.path.insert(0, f"{ROOT}/build/p79")
import numpy as np  # noqa: E402

PROMO = set("ASNIO")
SPILL_KINDS = ("ad", "crossPromo")


def edge_split(eps, cuts_by):
    """Show seconds of ad/crossPromo cuts that overlap a labelled promo, by where they sit relative to it."""
    out = collections.Counter()
    n_sents = collections.Counter()
    for e in eps:
        S, L = e["sents"], e["labels"]
        for c in cuts_by.get(e["guid"], []):
            a, b, kind = c[0], c[1], c[2]
            if kind not in SPILL_KINDS:
                continue
            ov = [(i, max(0.0, min(b, S[i]["end"]) - max(a, S[i]["start"]))) for i in range(len(S))]
            ov = [(i, o) for i, o in ov if o > 0]
            promo = [i for i, _ in ov if L[i] in PROMO]
            if not promo:
                out["false-alarm"] += sum(o for i, o in ov if L[i] == "C")
                continue
            first, last = promo[0], promo[-1]
            for i, o in ov:
                if L[i] != "C":
                    continue
                side = "lead" if i < first else ("tail" if i > last else "inside")
                out[side] += o
                n_sents[side] += 1
    return {k: round(v, 1) for k, v in out.items()} | {f"{k} sentences": v for k, v in n_sents.items()}


def near_promo_p(eps, probs):
    """Mean P(promo) = 1 − P(show) on show sentences by distance (in sentences) to the nearest promo sentence."""
    acc = collections.defaultdict(list)
    for e in eps:
        L = e["labels"]
        P = probs[e["guid"]]
        pos = [i for i, l in enumerate(L) if l in PROMO]
        if not pos:
            continue
        pos = np.array(pos)
        for i, l in enumerate(L):
            if l != "C":
                continue
            d = int(np.abs(pos - i).min())
            k = str(d) if d <= 3 else ("4-10" if d <= 10 else ">10")
            acc[k].append(1.0 - float(P[i][0]))
    order = ["1", "2", "3", "4-10", ">10"]
    return {k: {"n": len(acc[k]), "mean p_promo": round(float(np.mean(acc[k])), 4),
                "share > 0.5": round(float(np.mean(np.array(acc[k]) > 0.5)), 4)} for k in order if acc[k]}


def main():
    import s2_calib as C
    import keyword_fp as K
    S = C.S
    out_dir = f"{ROOT}/build/p80/diag"
    os.makedirs(out_dir, exist_ok=True)
    C.OUT = S.OUT = out_dir
    C.VALROWS = f"{ROOT}/build/p79/ettin-s1/valrows"
    E = np.load(f"{ROOT}/build/p79/ettin-s1/logp.npz")
    ET = {k.replace("|", "/"): E[k] for k in E.files}
    _, va, _ = C.val_episodes()
    items = [(e["guid"], C.val_tx(e), e["sents"]) for e in va]
    paths = {e["guid"]: f"{S.FEAT}/pool/{S.key(e['guid'])}.npz" for e in va}
    lp4 = {g: np.log(np.clip(np.load(p)["pair"].astype(np.float64), 1e-6, 1.0)) for g, p in paths.items()}
    engines = {"finalv4": (lambda g: lp4[g], 0.0),
               "ettin": (lambda g: ET[paths[g]], -0.1973),
               "E1": (lambda g: 0.5 * ET[paths[g]] + 0.5 * lp4[g], -0.9451)}
    eps = [{"guid": e["guid"], "sents": e["sents"], "labels": e["labels"]} for e in va]
    rep = {"val episodes": len(va)}
    for name, (fn, b) in engines.items():
        probs = {g: C.softmax_b(fn(g), b) for g in paths}
        cuts = C.cuts_for(items, probs)
        json.dump(cuts, open(f"{out_dir}/val-{name}.json", "w"))
        m, _ = C.scope(os.path.relpath(f"{ROOT}/build/p79/ettin-s1/val-episodes.json", ROOT), {name: cuts})
        rep[name] = {"b_show": b, "metrics": m[name], "breakdown": K.analyse(eps, cuts),
                     "edge split (show s)": edge_split(eps, cuts), "near-promo p": near_promo_p(eps, probs)}
        print(name, json.dumps(rep[name]["metrics"]), json.dumps(rep[name]["edge split (show s)"]), flush=True)
    if "--bench" in sys.argv:
        import multigenre_bench as MB
        cutfiles = {"finalv4": None, "ettin": "build/p79/ettin-s1/mg-{b}-Ettin68M-2048-cal.json",
                    "E1": "build/p79/ens-E1/mg-{b}-E1-ettin+finalv4.json"}
        for bench, (epath, cpath) in S.BENCHES.items():
            beps = MB.load(f"{ROOT}/{epath}")
            beps = [{"guid": e["guid"], "sents": e["sents"], "labels": e["labels"]} for e in beps]
            rep[f"bench-{bench}"] = {}
            for name, f in cutfiles.items():
                cuts = json.load(open(f"{ROOT}/{cpath if f is None else f.format(b=bench)}"))
                rep[f"bench-{bench}"][name] = {"breakdown": K.analyse(beps, cuts), "edge split (show s)": edge_split(beps, cuts)}
                print(bench, name, json.dumps(rep[f"bench-{bench}"][name]["edge split (show s)"]), flush=True)
    json.dump(rep, open(f"{ROOT}/build/p80/diag-val.json", "w"), indent=1)


if __name__ == "__main__":
    main()
