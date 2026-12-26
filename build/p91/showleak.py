"""How many eval-v9 shows have SPoRC episodes in training? The show-key filter compares 'YouTube @<channel id>' with podcast names and never matches.
Here: a trained podcast's name (>= 11 letters/digits after normalising) contained in an eval episode's title. A lower bound (titles without the show's name are missed)."""
import collections, glob, json, os, re, sys
ROOT = "/Users/shashankpandya/Developer/podskipper"
for p in ("Tools/DetectionLab", "Tools/ReaderData", "build/p83", "build/p81"): sys.path.insert(0, f"{ROOT}/{p}")
import evalx, sporc_scale as SS
n = lambda s: re.sub(r"[^a-z0-9]", "", (s or "").lower())
names = collections.defaultdict(lambda: [collections.Counter(), ""]); 
for f in sorted(glob.glob(f"{SS.OUT}/selection*.json")):
    b = os.path.basename(f)
    if "rss" in b: continue
    for e in json.load(open(f)):
        if isinstance(e, dict) and len(n(e.get("show"))) >= 11: x = names[n(e["show"])]; x[0][b] += 1; x[1] = e["show"]
ev = evalx.episodes(); hit = collections.defaultdict(set); eps = collections.Counter()
for e in ev:
    t = n(e["title"])
    for i in range(len(t)):
        for L in range(11, min(60, len(t) - i) + 1):
            if t[i:i + L] in names: hit[t[i:i + L]].add(e["show"])
shows = {s for v in hit.values() for s in v}
print(len(names), "trained podcast names;", len(hit), "appear in eval titles, covering", len(shows), "of 239 eval channels")
for k, v in sorted(hit.items(), key=lambda kv: -sum(names[kv[0]][0].values()))[:25]: print(names[k][1][:50], dict(names[k][0]), len(v))
json.dump({names[k][1]: {"channels": sorted(v), "episodes": dict(names[k][0])} for k, v in hit.items()}, open(f"{ROOT}/build/p91/showleak.json", "w"), indent=0)
