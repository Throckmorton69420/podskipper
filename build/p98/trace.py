#!/usr/bin/env python3
"""Runs the lab detector on one probe episode and prints everything it says.  trace.py <show prefix> [LAB_X=…]"""
import json, os, subprocess, sys, tempfile, numpy as np
R = "/Users/shashankpandya/Developer/podskipper/build/"; sys.path[:0] = [R + "p83", R + "p81"]; import evalx, evalv2 as V
base, env = V.env_of("v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5"); k = [str(r["n"]) for r in json.load(open(R + "p98/probe40.json")) if r["show"].startswith(sys.argv[1])][0]
S = {e["k"]: e["sents"] for e in json.load(open(R + "p98/probe/in/rss-episodes.json"))}[k]; Z = [np.load(R + f"p98/probe/out/{n}-rss-logp.npz") for n in ("s3b", "t400")]; P = V.softmax_b(sum(z[k].astype(float) for z in Z) / 2, .25)
f = tempfile.NamedTemporaryFile("w", suffix=".json", delete=False); json.dump([[s["start"], s["end"]] + [float(v) for v in p] for s, p in zip(S, P)], f); f.close()
r = subprocess.run([V.binary(base), R + f"p98/probe/tx/{k}.json", "", "", ""], env=dict(os.environ, LAB_TAGGER=V.V4, LAB_TAGPROBS=f.name, **env, **dict(x.split("=", 1) for x in sys.argv[2:])), capture_output=True, text=True)
print(V.binary(base)); print(r.stdout[-6000:]); print("--- stderr"); print(r.stderr[-4000:])
