#!/usr/bin/env python3
"""Pass 89e: print a blind adjudication batch (build/p84/adj/batchN.json) compactly for judging under RUBRIC.md —
judged lines marked '>>', context lines '  '. No system names are in the file. Usage: judge_view.py N [start] [count]"""
import json, sys
n = int(sys.argv[1]); a = int(sys.argv[2]) if len(sys.argv) > 2 else 0; k = int(sys.argv[3]) if len(sys.argv) > 3 else 10**6
b = json.load(open(f"/Users/shashankpandya/Developer/podskipper/build/p84/adj/batch{n}.json"))
for j, r in enumerate(b[a:a + k], start=a):
    print(f"#{j} {r['id']}  [{r['show_title'][:70]}]")
    for l in r["lines"]:
        print(f"  {'>>' if l['judge'] else '  '} {l['n']}: {l['text']}")
