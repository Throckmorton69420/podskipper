#!/usr/bin/env python3
"""Pass 89e: wider transcript text (no labels, no system output) around a region, for blind judging. Args: guid:a:b ..."""
import sys
sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p83")
import evalx
want = {}
for arg in sys.argv[1:]:
    g, a, b = arg.rsplit(":", 2); want[g] = (int(a), int(b))
for e in evalx.episodes():
    if e["guid"] in want:
        a, b = want[e["guid"]]; print(f"== {e['guid']} [{e['title'][:60]}]")
        for i in range(max(0, a), min(len(e["sents"]), b + 1)): print(f"  {i}: {e['sents'][i]['text']}")
