#!/usr/bin/env python3
"""Quiet-gap rule (PLAN 2 Jan 2027): eval v9, limit on (20) against off (0), fixed operating points; lists every episode that changes."""
import json, os, sys
os.environ.setdefault("EVAL_GRID_MIN", "-2"); sys.argv = ["x"]; R = "/Users/shashankpandya/Developer/podskipper/build/"; sys.path.insert(0, R + "p84")
import evalv9 as E
V = E.V; T = "v98@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5,LAB_QUIETGAP="; eps = E.episodes_v9(); show = {e["guid"]: e["show"] for e in eps}; ok = True; V.NBOOT = 2000
for c, b in (("t400+s3b", .25), ("s3b", 0.)):
    X = {g: V.load_tallies(T + g, c, eps)[b] for g in ("0", "20")}; m = {g: V.metrics(x) for g, x in X.items()}; d = V.boot(X["0"], X["20"], eps, seed=98)["cost s/h"]
    C = {g: json.load(open(V.cut_path(T + g, c, b))) for g in X}; old = json.load(open(V.cut_path("v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5", c, b)))
    ch = [k for k in C["0"] if C["0"][k] != C["20"][k]]; ok &= d["delta"] <= .1
    print(f"{c} b {b:+.2f}: cost {m['0']['cost s/h']:.3f} → {m['20']['cost s/h']:.3f}, Δ {d['delta']:+.3f} {d['ci95']}; episodes changed {len(ch)}; v83b and v98 without the limit differ on {sum(old[k] != C['0'][k] for k in old)}")
    for k in ch: print("   ", show[k][:36], "| gone", [x for x in C["0"][k] if x not in C["20"][k]], "| new", [x for x in C["20"][k] if x not in C["0"][k]])
print("== quiet rule", "PASSES on eval v9" if ok else "FAILS on eval v9")
