#!/usr/bin/env python3
"""Pass 91 round 2 item 1 (PLAN.md "Amendment 16 Dec"): 240 more eval-v9 episodes for the Qwen4 fusion retest.
The first 160 (build/p90/p7/subset.json) are one per show from shows[:160] of generalist.py's seed-90 shuffle. These
240: one from each of the remaining 79 shows, then a second, different episode from shows in the same shuffled order
until 240. Writes build/p90/q4/subset-r2.json (240) and build/p90/q4/subset-400.json (all 400, same record form)."""
import hashlib, json, random, sys
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p84"); sys.path.insert(0, f"{ROOT}/build/p83"); sys.path.insert(0, f"{ROOT}/build/p81")
import evalv9 as E9
BENCH = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p90/g1/bench941.json"
first = json.load(open(f"{ROOT}/build/p90/p7/subset.json"))["episodes"]; used = {e["guid"] for e in first}
eps = E9.episodes_v9(); sents = {e["k"]: e["sents"] for e in json.load(open(BENCH))}
by_show = {}
for e in eps: by_show.setdefault(e["show"], []).append(e)
rng = random.Random(90); shows = sorted(by_show); rng.shuffle(shows)
r2 = random.Random(91); order = shows[160:] + shows[:160] + shows
picked = []
for s in order:
    if len(picked) == 240: break
    pool = [e for e in sorted(by_show[s], key=lambda x: x["guid"]) if e["guid"] not in used]
    if not pool: continue
    e = r2.choice(pool); used.add(e["guid"]); k = hashlib.sha256(e["guid"].encode()).hexdigest()[:20]
    picked.append({"guid": e["guid"], "k": k, "show": s, "title": e.get("title", e["guid"]),
                   "transcript": [{"text": x["text"], "start": float(x["start"]), "end": float(x["end"])} for x in sents[k]]})
json.dump({"episodes": picked}, open(f"{ROOT}/build/p90/q4/subset-r2.json", "w"))
json.dump({"episodes": first + picked}, open(f"{ROOT}/build/p90/q4/subset-400.json", "w"))
h = sum(p["transcript"][-1]["end"] for p in picked) / 3600
print(f"{len(picked)} new episodes, {len({p['show'] for p in picked})} shows, {h:.1f} h; 400 total")
