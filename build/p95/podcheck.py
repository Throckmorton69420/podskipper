"""60 blind-judged podcast runs: does the number of OTHER shows (and of other episodes of the same show) saying the run's phrases separate AD from SHOW?"""
import json, re
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; W = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p95"; P = f"{ROOT}/build/p91"
b = {x["id"]: x for x in json.load(open(f"{P}/dispute-batch.json"))}; v = {o["id"]: o["verdict"] for o in json.load(open(f"{P}/dispute-out.json"))}; key = json.load(open(f"{P}/dispute-key.json"))
mp = json.load(open(f"{W}/k2pod.json")); keys = open(f"{W}/podm.keys").read().split(); pod = [mp[k][0] if k in mp else k for k in keys]; q = np.fromfile(f"{W}/podq.bin", "<u8"); m = np.fromfile(f"{W}/podm.bin", "<u4").reshape(-1, 2)
g = open(f"{W}/pod.keys").read().split("\n"); r = np.fromfile(f"{W}/pod.bin", dtype=[("h", "<u8"), ("e", "<u4"), ("s", "<u4")]); o = np.argsort(m[:, 0], kind="stable"); m = m[o]; st = np.searchsorted(m[:, 0], np.arange(len(q) + 1))
rows = []
for ei, k in enumerate(g):
    if not k.startswith("D|"): continue
    i = k[2:]; own = mp[i.split("#")[0]][0]; J = [l["judge"] for l in b[i]["lines"]]; x = r[r["e"] == ei]; best = ep = n3 = n = 0
    for h, s in zip(x["h"], x["s"]):
        if not J[s]: continue
        a = np.searchsorted(q, h); E = m[st[a]:st[a + 1], 1]; sh = {pod[e] for e in E} - {own}; same = sum(pod[e] == own for e in E) - 1; best = max(best, len(sh)); ep = max(ep, same); n3 += len(sh) >= 3; n += 1
    rows.append((v[i], key[i], best, ep, 100 * n3 / max(n, 1), n))
for V in ("AD", "MIXED", "PLUG", "SHOW"):
    z = [x for x in rows if x[0] == V]; print(V, len(z), "| other shows (max):", sorted(x[2] for x in z), "| same-show repeats (max):", sorted(x[3] for x in z), "| % phrases in ≥3 shows:", sorted(round(x[4]) for x in z))
