#!/usr/bin/env python3
"""Pass 91: T400 log-probs for stage-1 shards whose S3b labels already exist (lab6.py with T400 alone, float16-rounded,
fp16 autocast on each T4). GPU g reads new6-episodes files g, g+2 … one at a time. Writes /kaggle/working/
t6-t400-<g>-<part>.npz every 1,500 episodes (have_labels.py's contract); stops at STOP_H."""
import glob, json, os, shutil, subprocess, sys, time
W = os.environ.get("KW", "/kaggle/working"); KIN = os.environ.get("KIN", "/kaggle/input")
STOP = float(os.environ.get("STOP_H", "11.2")) * 3600
def find(n): return sorted(glob.glob(f"{KIN}/**/{n}", recursive=True))[0]
if len(sys.argv) == 1:
    procs = [subprocess.Popen([sys.executable, __file__, str(g)], env=dict(os.environ, CUDA_VISIBLE_DEVICES=str(g))) for g in range(2)]
    print("exit codes", [p.wait() for p in procs], flush=True); sys.exit(0)
g = int(sys.argv[1]); T0 = time.time()
os.makedirs(f"{W}/code", exist_ok=True); shutil.copy(find("tagger86.py"), f"{W}/code/tagger.py")
os.environ.update(MAXLEN="2048"); os.environ.pop("INIT", None); sys.path.insert(0, f"{W}/code")
import numpy as np, torch, tagger as T
from transformers import AutoTokenizer
def load(backbone, pt):
    tok = AutoTokenizer.from_pretrained(backbone)
    m = T.build_model(backbone); m.load_state_dict({k: v.float() for k, v in torch.load(find(pt), map_location="cpu").items()})
    return tok, T.half_rounded(m).eval().to(T.device())
T.BACKBONE = "jhu-clsp/ettin-encoder-400m"; tokE, mE = load(T.BACKBONE, "t400.pt")
files = sorted(glob.glob(f"{KIN}/**/new6-episodes-*.json", recursive=True))[g::2]
print(f"[{g}] files {[os.path.basename(f) for f in files]}", flush=True)
L = {"t400": {}}; part = 0; n = 0; t0 = time.time()
def flush():
    global part
    for k in L:
        if L[k]: np.savez_compressed(f"{W}/t6-{k}-{g}-{part:02d}.npz", **L[k]); L[k] = {}
    part += 1
for f in files:
    eps = json.load(open(f))
    for e in eps:
        ep = {"sents": e["sents"], "labels": [None] * len(e["sents"]), "weight": 1.0}
        with torch.no_grad(), torch.autocast("cuda" if torch.cuda.is_available() else "cpu", dtype=torch.float16, enabled=torch.cuda.is_available()):
            T.BACKBONE = "jhu-clsp/ettin-encoder-400m"; P = T.predict(mE, ep, tokE)
            L["t400"][e["k"]] = np.log(np.clip(P.astype(np.float64), 1e-6, 1.0)).astype(np.float16)
        n += 1
        if n % 500 == 0: print(f"[{g}] {n} {(time.time() - t0) / n:.2f} s/ep", flush=True)
        if n % 1500 == 0: flush()
        if time.time() - T0 > STOP: break
    del eps
    if time.time() - T0 > STOP: print(f"[{g}] stopping at {n} (time)", flush=True); break
flush(); print(f"[{g}] done {n} in {time.time() - t0:.0f} s", flush=True)
