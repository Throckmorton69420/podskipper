"""Gold repair, PREPARED ONLY (runs if stu4 wins, PLAN.md "Round 2 rule"): the gold corpus's three SPoRC sources as shard 900 in both shapes the chain reads
(new6 = k + sents for lab9, t6 = guid for prep2.py). Label with lab9 and SPAN=100000 (T400 reads whole episodes), then prep2.py + ettin_items.py; the SponsorBlock
sources (clean lines, human marks) stay as they are, rebuilt without these three files in EXTERNAL."""
import collections, hashlib, json
S = "/Volumes/Samsung PSSD T9 Media/PodSkipper"; key = lambda g: hashlib.sha256(g.encode()).hexdigest()[:20]; seen, out, c = set(), [], collections.Counter()
for f in ("build/p69/weak/patterns-episodes.json", f"{S}/p80/sporc-mid-episodes.json", f"{S}/p81/sporc-teacher-train.json"):
    for e in json.load(open(f)):
        if e["guid"] in seen: c["same guid twice"] += 1; continue
        if e["guid"].startswith("sponsorblock:"): c["not SPoRC"] += 1; continue
        seen.add(e["guid"]); out.append(dict(e, labels=[None] * len(e["sents"]))); c[f.split("/")[-1]] += 1
json.dump(out, open(f"{S}/p95/t6-episodes-900.json", "w")); json.dump([{"k": key(e["guid"]), "sents": e["sents"]} for e in out], open(f"{S}/p95/new6-episodes-900.json", "w"))
print(dict(c), len(out), "episodes", sum(len(e["sents"]) for e in out), "lines", round(sum(e["sents"][-1]["end"] for e in out) / 3600), "h")
