#!/usr/bin/env python3
"""Pass 79: score build/p77/ettin/stage1.pt with Pass 77's pre-registered scorer (build/p77/ettin_score.py: float16-
rounded weights; b_show calibrated on Pass 76's 204 val episodes to finalv4's val show cut; then clean (113) + p67 (200)
ONCE with the Swift detector; C1/C2 bars). main() below is P77's main() line for line except that every output and temp
file goes to build/p79/ (build/p76–p77 stay read-only) and inference uses ATTN=banded (the training attention; Pass 79
fixed its B > 1 crash on MPS).

    ettin_score.py <stage1.pt>  → build/p79/ettin-stage1-result.json (+ cuts in build/p79/ettin-s1/)"""
import json, os, shutil, sys, time
os.environ.setdefault("ATTN", "banded")
ROOT = "/Users/shashankpandya/Developer/podskipper"
OUT = f"{ROOT}/build/p79/ettin-s1"
RESULT = f"{ROOT}/build/p79/ettin-stage1-result.json"
sys.path.insert(0, f"{ROOT}/build/p77")
import numpy as np  # noqa: E402
import torch  # noqa: E402
import ettin_score as P77  # noqa: E402  (sets BACKBONE / MAXLEN; imports s2_calib → s2_pilot → tagger)

C, S, T = P77.C, P77.S, P77.T
assert os.environ.get("HOLD_TEST") == "1" and os.environ.get("HOLD_MULTIGENRE") == "1"
os.makedirs(OUT, exist_ok=True)
for f in ("val-target.json", "val-episodes.json"):           # the same val target every Pass 77 scoring used
    if not os.path.exists(f"{OUT}/{f}"):
        shutil.copy(f"{C.OUT}/{f}", f"{OUT}/{f}")
C.OUT, S.OUT, C.VALROWS = OUT, OUT, f"{OUT}/valrows"


def main():
    path = sys.argv[1]
    assert T.BACKBONE.endswith("ettin-encoder-68m") and T.MAXLEN == 2048 and T.ATTN == "banded", (T.BACKBONE, T.MAXLEN)
    from transformers import AutoTokenizer
    import multigenre_bench as MB
    tok = AutoTokenizer.from_pretrained(T.BACKBONE)
    m = T.build_model(T.BACKBONE)
    m.load_state_dict(torch.load(path, map_location="cpu"))
    m = T.half_rounded(m).eval().to(T.device())
    t0 = time.time()
    L = {}

    def logp(sents):
        ep = {"sents": [{"text": s["text"], "start": s["start"], "end": s["end"]} for s in sents],
              "labels": [None] * len(sents), "weight": 1.0}
        return np.log(np.clip(T.predict(m, ep, tok).astype(np.float64), 1e-6, 1.0))
    _, va, _ = C.val_episodes()
    for e in va:
        L[f"{S.FEAT}/pool/{S.key(e['guid'])}.npz"] = logp(e["sents"])
    C.log(f"val predicted ({len(va)}) in {round(time.time() - t0)} s")
    for bench, (epath, _) in S.BENCHES.items():
        for e in MB.load(f"{ROOT}/{epath}"):
            L[f"{S.FEAT}/bench-{bench}/{S.key(e['guid'])}.npz"] = logp(e["sents"])
    pred_s = round(time.time() - t0)
    C.log(f"predicted {len(L)} episodes in {pred_s} s")
    np.savez_compressed(f"{OUT}/logp.npz", **{k.replace('/', '|'): v for k, v in L.items()})
    C.logits_of = lambda _model, p: L[p]
    name = "Ettin68M-2048-cal"
    b, tgt, chosen, trace = C.calibrate(name, None, va)
    res, bars = C.score(name, None, b)
    rep = {"weights": os.path.relpath(path, ROOT), "b_show": round(b, 4), "val target show s cut": tgt,
           "val at b_show": chosen, "trace": trace, "benchmarks": res, "bars": bars, "predict seconds": pred_s,
           "attn": T.ATTN}
    json.dump(rep, open(RESULT, "w"), indent=1)
    for bench in ("clean", "p67"):
        for n, v in res[bench].items():
            if n != "episodes":
                C.log(f"{bench:5} {n:18} sens {v['sens']:6.2f} spec {v['spec']:7.3f} ppv {v['ppv']:6.2f} "
                      f"lr+ {v['lr+']:6.1f} show s cut {v['show s cut']:8.1f}")
    C.log(f"{name}: bars {bars}")


if __name__ == "__main__":
    main()
