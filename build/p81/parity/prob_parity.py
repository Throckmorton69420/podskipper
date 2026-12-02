"""Swift (LAB_TAGDUMP, CPU) vs Python (tagger.predict, CPU fp32, float16-rounded weights) probabilities on benchmark episodes."""
import json, sys, subprocess, os, time
import numpy as np
os.environ.update(BACKBONE="jhu-clsp/ettin-encoder-68m", MAXLEN="2048", ATTN=os.environ.get("ATTN", "banded"), HF_HUB_OFFLINE="1")
sys.path.insert(0, "Tools/DetectionLab"); sys.path.insert(0, "Tools/ReaderData")
import tagger as T, multigenre_bench as MB, torch
W = sys.argv[1]; BIN = sys.argv[2]; PT = sys.argv[3]; N = int(sys.argv[4]) if len(sys.argv) > 4 else 4
tok = __import__("transformers").AutoTokenizer.from_pretrained(T.BACKBONE)
m = T.build_model(T.BACKBONE); m.load_state_dict(torch.load(PT, map_location="cpu")); m = T.half_rounded(m).eval()
eps = MB.load("build/p68/multigenre-clean-episodes.json")[:N]
worst = 0; tot_sw = 0; tot_min = 0
for e in eps:
    tx = f"build/p75/mgrows/clean-{MB.h(e['guid'])[:16]}.tx.json"
    out = f"build/p81/parity/dump-{MB.h(e['guid'])[:8]}.json"
    t = time.time()
    r = subprocess.run([BIN, tx, "", "", ""], env=dict(os.environ, LAB_TAGGER=W, LAB_TAGDUMP=out), capture_output=True, text=True)
    sw_s = time.time() - t
    rows = np.array(json.load(open(out)))
    tx_s = json.load(open(tx))
    ep = {"sents": [{"text": s["text"], "start": s["start"], "end": s["end"]} for s in tx_s], "labels": [None] * len(tx_s), "weight": 1.0}
    t = time.time(); P = T.predict(m, ep, tok); py_s = time.time() - t
    d = np.abs(rows[:, 2:] - P).max(); worst = max(worst, d)
    mins = tx_s[-1]["end"] / 60; tot_sw += sw_s; tot_min += mins
    print(f"{len(tx_s)} sentences, {mins:.0f} min: max |Δp| {d:.2e}; swift {sw_s:.1f} s ({r.stdout.strip()}), python cpu {py_s:.1f} s", flush=True)
print(f"WORST max |Δp| {worst:.2e}; swift {60 * tot_sw / tot_min:.1f} s per hour of audio (incl. load)")
