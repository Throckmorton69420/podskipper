"""Queries from the podcast domain: the 60 blind-judged disputed runs (dispute-batch/out) + the held-out podcast set → pod.json/pod.bin/podq.bin"""
import json, os, subprocess
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; W = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p95"
b = json.load(open(f"{ROOT}/build/p91/dispute-batch.json")); out = [{"k": "D|" + x["id"], "sents": [{"text": l["text"]} for l in x["lines"]]} for x in b]
r = json.load(open("/Volumes/Samsung PSSD T9 Media/PodSkipper/p91/rss/data/rss-episodes.json")); out += [{"k": "R|" + e["k"], "sents": [{"text": s["text"]} for s in e["sents"]]} for e in r]
json.dump(out, open(f"{W}/pod.json", "w")); subprocess.run([f"{ROOT}/build/p95/ng", "emit", f"{W}/pod.json", f"{W}/pod.bin", f"{W}/pod.keys"], check=True)
x = np.fromfile(f"{W}/pod.bin", dtype=[("h", "<u8"), ("e", "<u4"), ("s", "<u4")]); u = np.unique(x["h"]); u.tofile(f"{W}/podq.bin"); print(len(out), len(x), len(u))
