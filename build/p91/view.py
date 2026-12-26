"""Print a blind batch for judging: item index, show title, numbered lines (* = judge)."""
import json, sys
b = json.load(open(f"build/p84/adj/batch{sys.argv[1]}.json")); a, z = (int(x) for x in (sys.argv[2:4] or (0, len(b))))
for i, r in enumerate(b[a:z], a):
    print(f"\n#{i} [{r['show_title'][:80]}]")
    for l in r["lines"]: print(f"{'*' if l['judge'] else ' '}{l['n']} {l['text']}")
