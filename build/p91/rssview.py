import json, sys
b = json.load(open(f"build/p91/rss/batch-{sys.argv[1]}.json")); a, z = int(sys.argv[2]), int(sys.argv[3])
for i in range(a, min(z, len(b))):
    L = b[i]["lines"]; J = [l for l in L if l["judge"]]; n = len(J); print(f"\n#{i} [{J[0]['n']}-{J[-1]['n']}]")
    keep = {l["n"] for j, l in enumerate(J) if n <= 22 or j < 5 or j >= n - 5 or j % (5 if n < 200 else 12) == 0}; prev = None
    for l in L:
        if l["judge"] and l["n"] not in keep: continue
        print(f"{' ' if l['judge'] else '~'}{l['n']} {l['text'][:105]}")
