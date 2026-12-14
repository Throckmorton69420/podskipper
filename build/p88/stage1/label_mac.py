#!/usr/bin/env python3
"""Pass 88 stage 1: label kdata shards ON THE MAC (Apple GPU through MPS) with the same two teachers and the same code
as the Kaggle lab5 kernels (e150 float16-rounded + S3b; build/p86/kaggle/lab5/lab5.py), so the Mac is a third labeller
next to Kaggle A and B and uses no GPU quota. Output matches lab5's: float16 log-probs per key in
<out>/t<gen>-<model>-mac-<part>.npz, flushed every FLUSH episodes. Resumable: keys already in <out> are skipped.
    label_mac.py <out dir> <shard.json>… [--limit N] [--gen 6]
MPS memory is bounded by one 2,048-token window at a time; torch.mps.empty_cache() after every flush."""
import argparse, glob, json, os, sys, time
import numpy as np
SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"; CODE = f"{SSD}/p86/lab5a"
os.environ.update(MAXLEN="2048"); os.environ.pop("INIT", None)
sys.path.insert(0, f"{SSD}/p86/labout/ionisger/code") if os.path.exists(f"{SSD}/p86/labout/ionisger/code/tagger.py") else None
import importlib.util
spec = importlib.util.spec_from_file_location("tagger", f"{CODE}/tagger86.py"); T = importlib.util.module_from_spec(spec); spec.loader.exec_module(T)
import torch
from transformers import AutoTokenizer
DEV = torch.device("mps" if torch.backends.mps.is_available() else "cpu")
HALF = os.environ.get("HALF", "0") == "1"   # fp16 autocast: 5.4 vs 6.4 s/ep but median |Δp| 0.03 vs fp32 on MPS (T4 fp16: 0.009) → off


def load(backbone, pt):
    T.BACKBONE = backbone; tok = AutoTokenizer.from_pretrained(backbone)
    m = T.build_model(backbone); m.load_state_dict({k: v.float() for k, v in torch.load(pt, map_location="cpu").items()})
    m = T.half_rounded(m).eval().to(DEV)
    return tok, m


def main():
    ap = argparse.ArgumentParser(); ap.add_argument("out"); ap.add_argument("shards", nargs="+")
    ap.add_argument("--limit", type=int, default=0); ap.add_argument("--gen", default="6"); ap.add_argument("--flush", type=int, default=500)
    a = ap.parse_args(); os.makedirs(a.out, exist_ok=True)
    T.device = lambda: DEV                                     # tagger.predict moves tensors to T.device()
    done = set()
    for f in glob.glob(f"{a.out}/t{a.gen}-s3b-mac-*.npz"):
        done |= set(np.load(f).files)
    part = len(glob.glob(f"{a.out}/t{a.gen}-s3b-mac-*.npz"))
    tokE, mE = load("jhu-clsp/ettin-encoder-150m", f"{CODE}/e150.pt")
    tokS, mS = load("jhu-clsp/ettin-encoder-68m", f"{CODE}/s3b.pt")
    print(f"device {DEV}; already labelled {len(done):,}; next part {part}", flush=True)
    L = {"e150": {}, "s3b": {}}; n = 0; t0 = time.time()

    def flush():
        nonlocal part
        if L["s3b"]:
            for k in L:                                        # e150 first: a key in s3b's file means both are written
                np.savez_compressed(f"{a.out}/t{a.gen}-{k}-mac-{part:03d}.npz", **L[k]); L[k] = {}
            part += 1
        if DEV.type == "mps": torch.mps.empty_cache()

    for f in a.shards:
        eps = json.load(open(f))
        for e in eps:
            if e["k"] in done: continue
            ep = {"sents": e["sents"], "labels": [None] * len(e["sents"]), "weight": 1.0}
            with torch.no_grad(), torch.autocast(DEV.type, dtype=torch.float16, enabled=HALF and DEV.type == "mps"):
                T.BACKBONE = "jhu-clsp/ettin-encoder-150m"; P = T.predict(mE, ep, tokE)
                L["e150"][e["k"]] = np.log(np.clip(P.astype(np.float64), 1e-6, 1.0)).astype(np.float16)
                T.BACKBONE = "jhu-clsp/ettin-encoder-68m"; P = T.predict(mS, ep, tokS)
                L["s3b"][e["k"]] = np.log(np.clip(P.astype(np.float64), 1e-6, 1.0)).astype(np.float16)
            n += 1
            if n % 100 == 0: print(f"{n} {(time.time() - t0) / n:.2f} s/ep ({os.path.basename(f)})", flush=True)
            if n % a.flush == 0: flush()
            if a.limit and n >= a.limit: break
        del eps
        if a.limit and n >= a.limit: break
    flush(); print(f"done {n} in {time.time() - t0:.0f} s ({(time.time() - t0) / max(n, 1):.2f} s/ep)", flush=True)


if __name__ == "__main__":
    main()
