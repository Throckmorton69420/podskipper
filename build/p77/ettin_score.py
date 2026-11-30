#!/usr/bin/env python3
"""Pass 77 Track 2 scoring (pre-registered): the trained Ettin-68M stage-1 Reader (float16-rounded, as the app would run
it), its operating point fixed exactly as Track 1 — one scalar b_show on the show log-probability, smallest value in
[-4, 8] whose show s cut on Pass 76's 204 val episodes (46 shows, held out of Ettin training) <= finalv4's 1,263.4 —
then scored ONCE on clean (113) and p67 (200) with the app's Swift detector; same C1/C2 bars.

    ettin_score.py <stage1.pt>  → build/p77/ettin/result.json"""
import json, os, sys, time
os.environ.setdefault("BACKBONE", "jhu-clsp/ettin-encoder-68m")
os.environ.setdefault("MAXLEN", "2048")
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p77")
import numpy as np  # noqa: E402
import torch  # noqa: E402
import s2_calib as C  # noqa: E402  (imports s2_pilot → tagger with the env above)

S, T = C.S, C.S.T


def main():
    path = sys.argv[1]
    out = f"{ROOT}/build/p77/ettin"
    os.makedirs(out, exist_ok=True)
    assert T.BACKBONE.endswith("ettin-encoder-68m") and T.MAXLEN == 2048, (T.BACKBONE, T.MAXLEN)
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
    for bench, (epath, _) in S.BENCHES.items():
        for e in MB.load(f"{ROOT}/{epath}"):
            L[f"{S.FEAT}/bench-{bench}/{S.key(e['guid'])}.npz"] = logp(e["sents"])
    pred_s = round(time.time() - t0)
    C.log(f"predicted {len(L)} episodes in {pred_s} s")
    C.logits_of = lambda _model, p: L[p]          # the calibration/scoring code reads these instead of stage-2 logits
    name = "Ettin68M-2048-cal"
    b, tgt, chosen, trace = C.calibrate(name, None, va)
    res, bars = C.score(name, None, b)
    rep = {"weights": os.path.relpath(path, ROOT), "b_show": round(b, 4), "val target show s cut": tgt,
           "val at b_show": chosen, "trace": trace, "benchmarks": res, "bars": bars, "predict seconds": pred_s}
    json.dump(rep, open(f"{out}/result.json", "w"), indent=1)
    for bench in ("clean", "p67"):
        for n, v in res[bench].items():
            if n != "episodes":
                C.log(f"{bench:5} {n:18} sens {v['sens']:6.2f} spec {v['spec']:7.3f} ppv {v['ppv']:6.2f} "
                      f"lr+ {v['lr+']:6.1f} show s cut {v['show s cut']:8.1f}")
    C.log(f"{name}: bars {bars}")


if __name__ == "__main__":
    main()
