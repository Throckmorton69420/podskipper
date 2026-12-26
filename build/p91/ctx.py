"""Wider transcript text (no labels) for batch items: ctx.py <batch> i:before:after …  (runs build/p89/judge_context.py)"""
import json, subprocess, sys
b = json.load(open(f"build/p84/adj/batch{sys.argv[1]}.json")); args = []
for spec in sys.argv[2:]:
    i, p, q = map(int, spec.split(":")); g, r = b[i]["id"].rsplit("#", 1); a, z = map(int, r.split("-"))
    args.append(f"{g}:{a - p}:{z + q}")
subprocess.run([sys.executable, "-I", "build/p89/judge_context.py", *args], check=True)
