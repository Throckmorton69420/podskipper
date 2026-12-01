#!/usr/bin/env python3
"""Pass 79 E1 (pre-registered in build/p79/next-wave.md): Ettin ⊕ finalv4 geometric mean, α = 0.5, val-calibrated b_show,
scored once on clean + p67 with the P77 scorer's calibrate/score. Writes build/p79/ensemble-E1-result.json; cuts and
temp files in build/p79/ens-E1/."""
import json, os, shutil, sys, time
ROOT = "/Users/shashankpandya/Developer/podskipper"
os.environ.setdefault("HOLD_TEST", "1"); os.environ.setdefault("HOLD_MULTIGENRE", "1")
sys.path.insert(0, f"{ROOT}/build/p77")
import numpy as np  # noqa: E402
import s2_calib as C  # noqa: E402

S = C.S
OUT = f"{ROOT}/build/p79/ens-E1"
ALPHA = 0.5
assert os.environ["HOLD_TEST"] == "1" and os.environ["HOLD_MULTIGENRE"] == "1"
os.makedirs(OUT, exist_ok=True)
for f in ("val-target.json", "val-episodes.json"):
    if not os.path.exists(f"{OUT}/{f}"):
        shutil.copy(f"{ROOT}/build/p79/ettin-s1/{f}", f"{OUT}/{f}")
C.OUT, S.OUT, C.VALROWS = OUT, OUT, f"{ROOT}/build/p79/ettin-s1/valrows"

E = np.load(f"{ROOT}/build/p79/ettin-s1/logp.npz")
ETTIN = {k.replace("|", "/"): E[k] for k in E.files}


def logits_of(_model, path):
    pair = np.load(path)["pair"].astype(np.float64)
    et = ETTIN[path]
    assert pair.shape == et.shape, (path, pair.shape, et.shape)
    return ALPHA * et + (1 - ALPHA) * np.log(np.clip(pair, 1e-6, 1.0))


def main():
    C.logits_of = logits_of
    _, va, _ = C.val_episodes()
    name = "E1-ettin+finalv4"
    t0 = time.time()
    b, tgt, chosen, trace = C.calibrate(name, None, va)
    res, bars = C.score(name, None, b)
    rep = {"experiment": "E1 Ettin ⊕ finalv4 geometric mean", "alpha": ALPHA, "b_show": round(b, 4),
           "val target show s cut": tgt, "val at b_show": chosen, "trace": trace, "benchmarks": res, "bars": bars,
           "seconds": round(time.time() - t0)}
    json.dump(rep, open(f"{ROOT}/build/p79/ensemble-E1-result.json", "w"), indent=1)
    for bench in ("clean", "p67"):
        for n, v in res[bench].items():
            if n != "episodes":
                C.log(f"{bench:5} {n:18} sens {v['sens']:6.2f} spec {v['spec']:7.3f} ppv {v['ppv']:6.2f} "
                      f"lr+ {v['lr+']:6.1f} show s cut {v['show s cut']:8.1f}")
    C.log(f"{name}: bars {bars}")


if __name__ == "__main__":
    main()
