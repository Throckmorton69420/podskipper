#!/usr/bin/env python3
"""Pass 81: the student (float16-rounded, banded attention, as the app runs it) on the 313 benchmark episodes →
SSD p81/student-logp.npz, keyed as build/p80/w2_score.py keys S1b's (for evalv2.py).   student_score.py <student.pt>"""
import os, sys, time, hashlib
os.environ.update(ATTN="banded", BACKBONE="jhu-clsp/ettin-encoder-68m", MAXLEN="2048")
os.environ.pop("INIT", None)
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab"); sys.path.insert(0, f"{ROOT}/Tools/ReaderData")
import numpy as np, torch
import tagger as T, multigenre_bench as MB
from transformers import AutoTokenizer
FEAT = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p76-s2"
OUT = os.environ.get("STUDENT_LOGP", "/Volumes/Samsung PSSD T9 Media/PodSkipper/p81/student-logp.npz")
BENCHES = {"clean": "build/p68/multigenre-clean-episodes.json", "p67": "build/p67/multigenre-episodes.json"}
tok = AutoTokenizer.from_pretrained(T.BACKBONE)
m = T.build_model(T.BACKBONE); m.load_state_dict(torch.load(sys.argv[1], map_location="cpu"))
m = T.half_rounded(m).eval().to(T.device())
L, t0 = {}, time.time()
for bench, p in BENCHES.items():
    for e in MB.load(f"{ROOT}/{p}"):
        ep = {"sents": [{"text": s["text"], "start": s["start"], "end": s["end"]} for s in e["sents"]], "labels": [None] * len(e["sents"]), "weight": 1.0}
        k = hashlib.sha256(e["guid"].encode()).hexdigest()[:20]
        L[f"{FEAT}/bench-{bench}/{k}.npz".replace("/", "|")] = np.log(np.clip(T.predict(m, ep, tok).astype(np.float64), 1e-6, 1.0))
np.savez_compressed(OUT + ".part.npz", **L); os.replace(OUT + ".part.npz", OUT)
print(f"predicted {len(L)} episodes in {time.time() - t0:.0f} s → {OUT}", flush=True)
