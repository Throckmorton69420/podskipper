#!/usr/bin/env python3
"""The shipped pair's predictions (S3b + T400, Mac GPU) on the transcribed added-ads episodes, needed to leave the shows' own promotion out of the labels (PLAN 29 Dec 09:00).
One file per episode and reader: SSD p98/added-pair/<reader>/<k>.npy (log-probs, CASNIO), same code and rounding as probe/run.py. One reader in memory at a time; drops it and waits while the
Mac is in use (no start before 10 min without input, stops at input) or build/p91/hold-mac exists. Ends when both transcribers have ended and nothing is left. Resumable.
    python3 -I Tools/ReaderData/detach.py build/p98/added_pair.log ~/Developer/pk-ml/bin/python -u build/p98/added_pair.py"""
import gc, glob, json, os, re, shutil, subprocess, sys, time
B = "/Users/shashankpandya/Developer/podskipper/build/"; SSD = "/Volumes/Samsung PSSD T9 Media"; assert os.path.ismount(SSD)
D = SSD + "/PodSkipper/p98/"; KIN = B + "p98/probe/in/"; W = D + "added-pair/"; os.makedirs(W + "code", exist_ok=True); shutil.copy(KIN + "tagger86.py", W + "code/tagger.py")
os.environ.update(MAXLEN="2048"); os.environ.pop("INIT", None); sys.path[:0] = [W + "code", B + "p98"]
import numpy as np, torch, tagger as T
from transformers import AutoTokenizer
from appsents import app_sentences
def idle():
    if os.path.exists(B + "p91/label-always"): return 1e9   # 31 Dec 12:28: this work takes priority over the Mac's smoothness
    try: return int(re.search(r'"HIDIdleTime" = (\d+)', subprocess.run(["ioreg", "-c", "IOHIDSystem", "-r", "-k", "HIDIdleTime", "-d", "1"], capture_output=True, text=True, timeout=20).stdout)[1]) / 1e9
    except Exception: return 0
held = lambda: os.path.exists(B + "p91/hold-mac")
ended = lambda: all(f"== added_tx{s} done" in open(B + f"p98/added_tx{s}.log").read() for s in ("", "2"))
def todo(name):
    return [k for k in sorted(os.path.basename(p)[:-5] for p in glob.glob(D + "added/*.json")) if not os.path.exists(f"{W}{name}/{k}.npy")]
READERS = (("s3b", "jhu-clsp/ettin-encoder-68m"), ("t400", "jhu-clsp/ettin-encoder-400m")); n = 0; waiting = False
while True:
    e = ended(); left = {name: todo(name) for name, _ in READERS}
    if not any(left.values()):
        if e: break
        time.sleep(60); continue
    if held() or idle() < 600:
        if not waiting: print("waiting: the Mac is in use", time.strftime("%H:%M"), flush=True); waiting = True
        time.sleep(30); continue
    waiting = False
    if not e and max(map(len, left.values())) < 40: time.sleep(60); continue   # loading a reader for a few episodes isn't worth it
    for name, bb in READERS:
        if not left[name]: continue
        os.makedirs(W + name, exist_ok=True); T.BACKBONE = bb; tok = AutoTokenizer.from_pretrained(bb); m = T.build_model(bb); t = time.time(); lines = did = 0
        m.load_state_dict({k: v.float() for k, v in torch.load(KIN + name + ".pt", map_location="cpu").items()}); m = T.half_rounded(m).eval().to(T.device())
        for k in left[name]:
            if held() or idle() < 30: print("stopped: the Mac is in use", time.strftime("%H:%M"), flush=True); break
            s = app_sentences(json.load(open(f"{D}added/{k}.json")))
            with torch.no_grad(): P = T.predict(m, {"sents": s, "labels": [None] * len(s), "weight": 1.0}, tok)
            np.save(f"{W}{name}/{k}.tmp.npy", np.log(np.clip(P.astype(np.float64), 1e-6, 1.0)).astype(np.float32)); os.replace(f"{W}{name}/{k}.tmp.npy", f"{W}{name}/{k}.npy"); did += 1; lines += len(s)
        print(name, did, "episodes", lines, "lines", round(time.time() - t), "s", time.strftime("%H:%M"), flush=True); del m; gc.collect(); torch.mps.empty_cache()
print("== added_pair done:", {name: len(glob.glob(f"{W}{name}/*.npy")) for name, _ in READERS})
