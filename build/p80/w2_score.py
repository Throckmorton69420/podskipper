#!/usr/bin/env python3
"""Pass 80 Wave 2 scoring (pre-registered, build/p80/architecture-decision.md §4): the fine-tuned Ettin reader S1b,
float16-rounded as the app would run it, predicted once on Pass 76's 204 val episodes and both multi-genre benchmarks
(ATTN banded), then two candidates through the unchanged P77 protocol (s2_calib.calibrate → b_show on val only;
s2_calib.score → clean + p67 once with the Swift detector):
  W2a  S1b alone
  W2b  S1b ⊕ finalv4 geometric mean, α 0.5 (P79 E1's recipe)
Logits → SSD p80/s1b-logp.npz; cuts → build/p80/w2a/, build/p80/w2b/; result → build/p80/w2-result.json.

    w2_score.py <s1b.pt>"""
import json, os, shutil, sys, time
os.environ.setdefault("ATTN", "banded")
os.environ.setdefault("BACKBONE", "jhu-clsp/ettin-encoder-68m")
os.environ.setdefault("MAXLEN", "2048")
ROOT = "/Users/shashankpandya/Developer/podskipper"
SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p80"
ALPHA = 0.5
import numpy as np  # noqa: E402


def combine(L_s1b, pair, alpha=ALPHA):
    """W2b log-scores: α·log p_S1b + (1 − α)·log p_finalv4 (pair probabilities clipped at 1e-6, as P79)."""
    return alpha * np.asarray(L_s1b, dtype=np.float64) + (1 - alpha) * np.log(np.clip(np.asarray(pair, dtype=np.float64), 1e-6, 1.0))


def bars_of(res, name):
    c, p = res["clean"][name], res["p67"][name]
    b = {"C1": bool(c["sens"] > 80.75 and c["show s cut"] <= 569.9), "C2": bool(p["sens"] > 86.68 and p["show s cut"] <= 1542.2)}
    b["PASS C1+C2"] = b["C1"] and b["C2"]
    return b


def main():
    assert os.environ.get("HOLD_TEST") == "1" and os.environ.get("HOLD_MULTIGENRE") == "1"
    os.environ.pop("INIT", None)                      # scoring loads S1b's own weights, never the init
    path = sys.argv[1]
    sys.path.insert(0, f"{ROOT}/build/p77"); sys.path.insert(0, f"{ROOT}/build/p79"); sys.path.insert(0, f"{ROOT}/build/p80")
    import torch
    import s2_calib as C
    import keyword_fp as KF
    import diag_val as DV
    import multigenre_bench as MB
    S, T = C.S, C.S.T
    assert T.BACKBONE.endswith("ettin-encoder-68m") and T.MAXLEN == 2048 and T.ATTN == "banded", (T.BACKBONE, T.MAXLEN, T.ATTN)
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(T.BACKBONE)
    m = T.build_model(T.BACKBONE)
    m.load_state_dict(torch.load(path, map_location="cpu"))
    m = T.half_rounded(m).eval().to(T.device())
    t0 = time.time()

    def logp(sents):
        ep = {"sents": [{"text": s["text"], "start": s["start"], "end": s["end"]} for s in sents],
              "labels": [None] * len(sents), "weight": 1.0}
        return np.log(np.clip(T.predict(m, ep, tok).astype(np.float64), 1e-6, 1.0))
    _, va, _ = C.val_episodes()
    L = {f"{S.FEAT}/pool/{S.key(e['guid'])}.npz": logp(e["sents"]) for e in va}
    C.log(f"val predicted ({len(va)}) in {round(time.time() - t0)} s")
    for bench, (epath, _) in S.BENCHES.items():
        for e in MB.load(f"{ROOT}/{epath}"):
            L[f"{S.FEAT}/bench-{bench}/{S.key(e['guid'])}.npz"] = logp(e["sents"])
    pred_s = round(time.time() - t0)
    os.makedirs(SSD, exist_ok=True)
    np.savez_compressed(f"{SSD}/s1b-logp.npz", **{k.replace('/', '|'): v for k, v in L.items()})
    C.log(f"predicted {len(L)} episodes in {pred_s} s")
    rep = {"weights": path, "predict seconds": pred_s, "attn": T.ATTN, "candidates": {}}
    variants = {"W2a-S1b-cal": ("w2a", lambda _m, p: L[p]),
                "W2b-S1b+finalv4": ("w2b", lambda _m, p: combine(L[p], np.load(p)["pair"]))}
    for name, (sub, fn) in variants.items():
        out = f"{ROOT}/build/p80/{sub}"
        os.makedirs(out, exist_ok=True)
        for f in ("val-target.json", "val-episodes.json"):
            if not os.path.exists(f"{out}/{f}"):
                shutil.copy(f"{ROOT}/build/p79/ettin-s1/{f}", f"{out}/{f}")
        C.OUT, S.OUT, C.VALROWS = out, out, f"{ROOT}/build/p79/ettin-s1/valrows"
        C.logits_of = fn
        b, tgt, chosen, trace = C.calibrate(name, None, va)
        res, bars = C.score(name, None, b)
        assert bars == bars_of(res, name), (bars, bars_of(res, name))
        breakdown = {}
        for bench, (epath, _) in S.BENCHES.items():
            beps = [{"guid": e["guid"], "sents": e["sents"], "labels": e["labels"]} for e in MB.load(f"{ROOT}/{epath}")]
            cuts = json.load(open(f"{out}/mg-{bench}-{name}.json"))
            breakdown[bench] = {"keyword_fp": KF.analyse(beps, cuts), "edge split (show s)": DV.edge_split(beps, cuts)}
        rep["candidates"][name] = {"b_show": round(b, 4), "val target show s cut": tgt, "val at b_show": chosen,
                                   "trace": trace, "benchmarks": res, "bars": bars, "breakdown": breakdown}
        json.dump(rep, open(f"{ROOT}/build/p80/w2-result.json", "w"), indent=1)
        for bench in ("clean", "p67"):
            for n, v in res[bench].items():
                if n != "episodes":
                    C.log(f"{bench:5} {n:18} sens {v['sens']:6.2f} spec {v['spec']:7.3f} ppv {v['ppv']:6.2f} "
                          f"lr+ {v['lr+']:6.1f} show s cut {v['show s cut']:8.1f}")
            C.log(f"{bench:5} edge split {breakdown[bench]['edge split (show s)']}")
        C.log(f"{name}: bars {bars}")
    rep["seconds"] = round(time.time() - t0)
    json.dump(rep, open(f"{ROOT}/build/p80/w2-result.json", "w"), indent=1)


if __name__ == "__main__":
    main()
