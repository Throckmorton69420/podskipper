#!/usr/bin/env python3
"""Whole-episode predictions of every reader found in the inputs (s3b.pt, t400.pt, stu*.pt) on the held-out podcast set (rss-episodes.json).
Writes <name>-rss-logp.npz (float32 log-probs per key). Same model code and float16 rounding as lab8 / stu.py's eval predictions."""
import glob, json, os, shutil, sys, time
W, KIN = "/kaggle/working", "/kaggle/input"
f = lambda n: sorted(glob.glob(f"{KIN}/**/{n}", recursive=True))
os.makedirs(f"{W}/code", exist_ok=True); shutil.copy(f("tagger86.py")[0], f"{W}/code/tagger.py")
os.environ.update(MAXLEN="2048"); os.environ.pop("INIT", None); sys.path.insert(0, f"{W}/code")
import numpy as np, torch, tagger as T
from transformers import AutoTokenizer
eps = json.load(open(f("rss-episodes.json")[0])); print(len(eps), "episodes", torch.cuda.get_device_name(0), flush=True)
for pt in sorted(f("s3b.pt")[:1] + f("t400.pt")[:1] + f("stu[0-9].pt")):
    name = os.path.basename(pt)[:-3]; bb = "jhu-clsp/ettin-encoder-68m" if name == "s3b" else "jhu-clsp/ettin-encoder-400m"; t = time.time()
    T.BACKBONE = bb; tok = AutoTokenizer.from_pretrained(bb); m = T.build_model(bb)
    m.load_state_dict({k: v.float() for k, v in torch.load(pt, map_location="cpu").items()}); m = T.half_rounded(m).eval().to(T.device()); L = {}
    for i, e in enumerate(eps):
        ep = {"sents": e["sents"], "labels": [None] * len(e["sents"]), "weight": 1.0}
        with torch.no_grad(): L[e["k"]] = np.log(np.clip(T.predict(m, ep, tok).astype(np.float64), 1e-6, 1.0)).astype(np.float32)
        if i % 25 == 0: print(name, i, round(time.time() - t), "s", flush=True)
    np.savez_compressed(f"{W}/{name}-rss-logp.npz", **L); print(name, "done", len(L), round(time.time() - t), "s", flush=True); del m; torch.cuda.empty_cache()
