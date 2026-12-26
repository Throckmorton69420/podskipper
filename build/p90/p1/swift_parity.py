#!/usr/bin/env python3
"""Pass 90 P1: the app's Neural Engine reader path (Swift: SentenceTagger + NeuralReaderEncoder, LAB_TAGDUMP) against
Python (label_cm.py: tagger86 pooling, side features and head around the same Core ML package), both with the encoder
on the CPU only so the check sees the glue (tokens, windows, pooling, features, head, operating point), not fp16 drift.
    swift_parity.py <reader .bin> <lab-segments binary> [N episodes]
Python's log-probabilities get the reader's show_bias on class 0 (show) and are renormalised, as `combine` does."""
import json, os, subprocess, sys, time
import numpy as np
sys.path.insert(0, "Tools/ReaderData"); import multigenre_bench as MB
SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"; NAME = os.environ.get("PARITY_MODEL", "t400"); OUT = "build/p90/p1/parity" + ("" if NAME == "t400" else f"-{NAME}"); PY = os.path.expanduser("~/Developer/pk-ml/bin/python")
W, BIN = sys.argv[1], sys.argv[2]; N = int(sys.argv[3]) if len(sys.argv) > 3 else 3
eps = MB.load("build/p68/multigenre-clean-episodes.json")[:N]
txs = {MB.h(e["guid"])[:16]: f"build/p75/mgrows/clean-{MB.h(e['guid'])[:16]}.tx.json" for e in eps}
bench = [{"k": k, "sents": [{"text": s["text"], "start": s["start"], "end": s["end"]} for s in json.load(open(t))]} for k, t in txs.items()]
os.makedirs(OUT, exist_ok=True); json.dump(bench, open(f"{OUT}/bench.json", "w"))
t = time.time()
r = subprocess.run([PY, "-I", "build/p88/stage1/label_cm.py", f"{OUT}/py", NAME, f"{OUT}/bench.json", "--cu", "CPU_ONLY", "--gen", "par", "--flush", "1"],
                   env=dict(os.environ, PKG="ne16v4.mlpackage"), capture_output=True, text=True)
print(r.stdout[-400:], r.stderr[-800:] if r.returncode else "", f"python {time.time() - t:.0f} s", flush=True)
import glob
py = {}
for f in sorted(glob.glob(f"{OUT}/py/tpar-{NAME}-mac-*.npz")):
    d = np.load(f, allow_pickle=True); py.update({k: d[k] for k in d.files})
worst = {}
for b in (0.0, 0.25):
    worst[b] = 0
for k, tx in txs.items():
    dump = f"{OUT}/swift-{k[:8]}.json"; t = time.time()
    r = subprocess.run([BIN, tx, "", "", ""], env=dict(os.environ, LAB_TAGGER=W, LAB_TAGDUMP=dump, LAB_NEURAL_UNITS="cpu"), capture_output=True, text=True)
    sw = time.time() - t
    rows = np.array(json.load(open(dump)))
    z = py[k].astype(np.float64)
    line = f"{k[:8]}: {len(rows)} swift rows, {len(z)} python rows, swift {sw:.0f} s ({r.stdout.strip()[-80:]})"
    for b in worst:
        q = z.copy(); q[:, 0] += b; q = np.exp(q - q.max(1, keepdims=True)); q /= q.sum(1, keepdims=True)
        if len(q) == len(rows):
            d = float(np.abs(rows[:, 2:] - q).max()); worst[b] = max(worst[b], d); line += f"; b {b}: max |Δp| {d:.2e}"
    print(line, flush=True)
print("WORST", {b: f"{v:.2e}" for b, v in worst.items()})
