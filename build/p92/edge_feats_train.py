#!/usr/bin/env python3
"""Pass 92 item B: edge_feats.py's boundary features for the SponsorBlock episodes that are NOT in eval v9 (sb58/65/66
episodes.json with local audio) — the acoustic boundary stage's training set. Writes their sentence files to SSD
p92/txtrain/<key>.json and features to p92/edgefeats/<key>.npy; the list to build/p92/edge-train-episodes.json."""
import json, os, sys, time
from concurrent.futures import ProcessPoolExecutor
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p92")
import edge_feats as F
TX = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p92/txtrain"
if __name__ == "__main__":
    for p in ("build/p84", "build/p83", "build/p81"): sys.path.insert(0, f"{ROOT}/{p}")
    import evalv9 as E9
    ev = {e["guid"] for e in E9.episodes_v9()}; evshows = {e["show"] for e in E9.episodes_v9()}
    os.makedirs(TX, exist_ok=True); os.makedirs(F.OUT, exist_ok=True)
    eps, seen = [], set()
    for d in ("sb66", "sb65", "sb58"):
        for e in json.load(open(os.path.expanduser(f"~/Developer/pk-data/{d}/episodes.json"))):
            vid = e["guid"].split(":", 1)[1]
            if e["guid"] in ev or e["show"] in evshows or e["guid"] in seen or vid not in F.AUD: continue
            seen.add(e["guid"]); txp = f"{TX}/{e['key']}.json"
            if not os.path.exists(txp):
                json.dump([{"text": "", "start": s["start"], "end": s["end"]} for s in e["sents"]], open(txp, "w"))
            eps.append({"key": e["key"], "guid": e["guid"], "show": e["show"], "tx": txp, "labels": e["labels"]})
    json.dump(eps, open(f"{ROOT}/build/p92/edge-train-episodes.json", "w"))
    print(f"{len(eps)} training episodes on {len({e['show'] for e in eps})} shows (eval guids and eval shows excluded)", flush=True)
    t0 = time.time()
    with ProcessPoolExecutor(int(sys.argv[1]) if len(sys.argv) > 1 else 4) as ex:
        for k, (key, msg) in enumerate(ex.map(F.one, [(e["key"], e["guid"].split(":", 1)[1], e["tx"]) for e in eps]), 1):
            if k % 50 == 0 or k == len(eps): print(f"{k}/{len(eps)} {time.time() - t0:.0f} s", flush=True)
    print(f"== edge train feats done {time.strftime('%m-%d %T')}", flush=True)
