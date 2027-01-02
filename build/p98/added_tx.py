#!/usr/bin/env python3
"""Transcribes added-set.json's usable app-style copies with the app's own transcriber (Neural Engine) → <k>.json beside them, as fast as added_get.py brings them.
Waits while build/p91/hold-mac exists. Ends when the getter has ended and nothing is left. Resumable.
    python3 -I Tools/ReaderData/detach.py build/p98/added_tx.log ~/Developer/pk-ml/bin/python -I -u build/p98/added_tx.py"""
import json, os, subprocess, sys, time
S = sys.argv[1] if len(sys.argv) > 1 else ""   # "2": round 2 (added-set2.json, added_get2.log)
R = "/Users/shashankpandya/Developer/podskipper/build/"; D = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p98/"; bad = {}; n = 0; aud = spent = 0.0
def getting():
    try: os.kill(int(open(R + "p98/added_get" + S + ".log.pid").read()), 0); return True
    except Exception: return False
while True:
    g = getting(); rows = [r for r in json.load(open(R + "p98/added-set" + S + ".json")) if r["usable"]] if os.path.exists(R + "p98/added-set" + S + ".json") else []
    todo = [r for r in rows if not os.path.exists(f"{D}added/{r['k']}.json") and bad.get(r["k"], 0) < 2]
    if not todo:
        if not g: break
        time.sleep(30); continue
    for r in todo:
        while os.path.exists(R + "p91/hold-mac"): time.sleep(10)
        o = f"{D}added/{r['k']}.json"; t = time.time()
        try: p = subprocess.run([D + "bin/lab-transcribe", o[:-5] + ".mp3", o + ".tmp"], capture_output=True, text=True, timeout=1800); e = p.stdout[-150:] + p.stderr[-150:]
        except subprocess.TimeoutExpired: e = "timeout"
        if os.path.exists(o + ".tmp"): os.replace(o + ".tmp", o); n += 1; aud += r["seconds"] / 3600; spent += time.time() - t
        else: bad[r["k"]] = bad.get(r["k"], 0) + 1; print("no transcript:", r["show"][:30], e.replace("\n", " "), flush=True)
        if n and n % 20 == 0: print(n, "transcribed,", round(aud, 1), "h of audio,", round(spent / aud), "s per hour", flush=True)
print(f"== added_tx{S} done:", sum(os.path.exists(f"{D}added/{r['k']}.json") for r in rows), "of", len(rows), "| given up", sum(v >= 2 for v in bad.values()))
