"""eval v9 episodes → JSON for ng emit; then unique hashes of all its 8-word phrases → q.bin"""
import json, os, subprocess, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; W = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p95"; os.makedirs(W, exist_ok=True)
sys.path[:0] = [f"{ROOT}/build/p84", f"{ROOT}/build/p83"]
import evalv9 as E9
eps = E9.episodes_v9(); json.dump([{"k": e["guid"], "sents": [{"text": s["text"]} for s in e["sents"]]} for e in eps], open(f"{W}/eval.json", "w"))
json.dump([[e["guid"], e["show"], e["labels"]] for e in eps], open(f"{W}/eval-labels.json", "w"))
subprocess.run([f"{ROOT}/build/p95/ng", "emit", f"{W}/eval.json", f"{W}/eval.bin", f"{W}/eval.keys"], check=True)
r = np.fromfile(f"{W}/eval.bin", dtype=[("h", "<u8"), ("e", "<u4"), ("s", "<u4")]); u = np.unique(r["h"]); u.tofile(f"{W}/q.bin")
print(len(eps), "episodes", len(r), "phrases", len(u), "unique", sum(1 for _ in open(f"{W}/eval.keys")), "keys")
