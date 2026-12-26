#!/usr/bin/env python3
"""Pass 88 stage 1: one built selection-5 shard → training candidates, under Pass 86's rules (build/p86/select5.py):
hold-outs (HOLD_TEST + HOLD_MULTIGENRE via reader_distill.external_episodes; his shows / titles; ≥ 40 sentences;
P76 val shows; anything used by Passes 80–86) and the eval-v8/v9 leak audit (guid, title, show key, 6-gram content
shingles ≥ 15 % of an eval episode). Writes, for global shard <g>:
  SSD p88/t6/t6-episodes-<g>.json   (full Reader episodes; training input)
  SSD p88/kdata/new6-episodes-<g>.json (k + timed sentences; the labellers' input — Kaggle lab6 and label_mac.py)
    audit.py <g> <built episodes file>"""
import collections, glob, hashlib, json, os, re, sys, time
ROOT = "/Users/shashankpandya/Developer/podskipper"; SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"
for p in ("Tools/DetectionLab", "Tools/ReaderData", "build/p83", "build/p81", "build/p77"):
    sys.path.insert(0, f"{ROOT}/{p}")
os.environ.update(HOLD_TEST="1", HOLD_MULTIGENRE="1")
G, SRC = int(sys.argv[1]), sys.argv[2]; os.environ["EXTERNAL"] = SRC
import reader_distill as rd, corpus, sponsorblock_select as sbs, evalx
from ettin_train import val_shows
t0 = time.time(); key = lambda g: hashlib.sha256(g.encode()).hexdigest()[:20]
eps = rd.external_episodes(); vs = val_shows()
CACHE = f"{SSD}/p88/used-guids.json"
if os.path.exists(CACHE):
    used = set(json.load(open(CACHE)))
else:                                   # streamed (t2 alone is 1.7 GB of JSON — ~8 GB as Python objects)
    used = set(); GUID = re.compile(rb'"guid":\s*"([^"]+)"')
    for f in [f"{SSD}/p82/t2-episodes.json", f"{SSD}/p81/sporc-teacher-episodes.json", f"{SSD}/p80/sporc-mid-episodes.json"] \
            + glob.glob(f"{SSD}/p86/t5-episodes-*.json") + glob.glob(f"{SSD}/p85/t4-episodes*.json"):
        with open(f, "rb") as fh:
            tail = b""
            while chunk := fh.read(1 << 26):
                buf = tail + chunk; used |= {m.decode() for m in GUID.findall(buf)}; tail = buf[-200:]
    os.makedirs(os.path.dirname(CACHE), exist_ok=True); json.dump(sorted(used), open(CACHE, "w"))
    print(f"used guids cached: {len(used):,}", flush=True)
# eval v9 shows are "YouTube @<channel id>", so the show-key check below never matched a podcast name (found 25 Dec 2026). By NAME instead: podcasts whose name
# appears in an eval episode's title (build/p91/showleak.py → showleak.json; a lower bound). Applies to shards built from now on; shards 0–92 were built without it.
nk = lambda x: re.sub(r"[^a-z0-9]", "", (x or "").lower()); leak = {nk(x) for x in json.load(open(f"{ROOT}/build/p91/showleak.json"))}
his = {rd.show_key(m["show"]) for m in corpus.load_manifest()["episodes"].values()}
c = collections.Counter(); keep = []
for e in eps:
    if e["guid"] in used: c["already used"] += 1; continue
    if len(e["sents"]) < 40: c["< 40 sentences"] += 1; continue
    if rd.show_key(e["show"]) in his: c["his show"] += 1; continue
    if sbs.HIS_SHOWS.search(e["title"] or ""): c["title names his show"] += 1; continue
    if rd.show_key(e["show"]) in vs: c["P76 val show"] += 1; continue
    if nk(e["show"]) in leak: c["eval-v9 show by name"] += 1; continue
    keep.append(e)
print(f"[{G}] after hold-outs {len(eps)}; skipped {dict(c)}; kept {len(keep)}", flush=True)
W = re.compile(r"[a-z0-9']+")
def shingles(sents):
    w = W.findall(" ".join(s["text"] for s in sents).lower()); out = set()
    for i in range(len(w) - 5):
        h = int.from_bytes(hashlib.blake2b(" ".join(w[i:i + 6]).encode(), digest_size=8).digest(), "little")
        if h % 8 == 0: out.add(h)
    return out
ev = evalx.episodes(); eg = {e["guid"] for e in ev}; et = {rd.norm(e["title"] or "") for e in ev if e.get("title")}
es = {rd.show_key(e["show"]) for e in ev}; idx = collections.defaultdict(list); esz = {}
for e in ev:
    sh = shingles(e["sents"]); esz[e["guid"]] = len(sh)
    for h in sh: idx[h].append(e["guid"])
flag = collections.Counter(); clean = []
for t in keep:
    why = None
    if t["guid"] in eg: why = "guid"
    elif len(rd.norm(t.get("title") or "")) > 12 and rd.norm(t["title"]) in et: why = "title"
    elif rd.show_key(t["show"]) in es: why = "show key"
    else:
        cnt = collections.Counter(x for h in shingles(t["sents"]) for x in idx.get(h, ()))
        if any(n >= 0.15 * max(esz[g], 1) and n >= 20 for g, n in cnt.items()): why = "content"
    if why: flag[why] += 1
    else: clean.append(t)
print(f"[{G}] leak audit: removed {dict(flag) or 'none'}; clean {len(clean)}", flush=True)
os.makedirs(f"{SSD}/p88/t6", exist_ok=True); os.makedirs(f"{SSD}/p88/kdata", exist_ok=True)
tmp = f"{SSD}/p88/t6/.t6-episodes-{G}.json"
json.dump([{k: e.get(k) for k in ("guid", "key", "show", "title", "genre", "source", "license", "sents", "labels")} for e in clean], open(tmp, "w"))
os.replace(tmp, f"{SSD}/p88/t6/t6-episodes-{G}.json")
tmp = f"{SSD}/p88/kdata/.new6-episodes-{G}.json"                # written whole, then renamed: a reader never sees half a file
json.dump([{"k": key(e["guid"]), "sents": [{"text": s["text"], "start": s["start"], "end": s["end"]} for s in e["sents"]]} for e in clean], open(tmp, "w"))
os.replace(tmp, f"{SSD}/p88/kdata/new6-episodes-{G}.json")
print(f"[{G}] shows {len({rd.show_key(e['show']) for e in clean})} sentences {sum(len(e['sents']) for e in clean):,} ({time.time() - t0:.0f} s)")
