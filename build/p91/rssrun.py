"""rssrun.py <batch> i:a:b …  lines a…b of region i as running text, a line number every few words"""
import json, sys
b = json.load(open(f"build/p91/rss/batch-{sys.argv[1]}.json"))
for q in sys.argv[2:]:
    i, a, z = map(int, q.split(":")); o = []; w = 99
    for l in b[i]["lines"]:
        if a <= l["n"] <= z:
            t = l["text"][:140]
            if w >= 6: o.append(f"[{l['n']}]"); w = 0
            o.append(t); w += len(t.split())
    print(f"#{i}", " ".join(o))
