#!/usr/bin/env python3
"""Added-ads training set, round 1 (PLAN, 1 Jan 2027): one surveyed episode of each show in added-pool.json, fetched as the app gets it and under another client name;
the stretches that differ are the added breaks. Usable by pilot24's rule (replaced ≤ 40%, one stretch ≥ 8 s). Keeps the app-style copy on the SSD, drops the others.
→ build/p98/added-set.json (resumable). One download at a time.
    python3 -I Tools/ReaderData/detach.py build/p98/added_get.log ~/Developer/pk-ml/bin/python -I -u build/p98/added_get.py"""
import collections, hashlib, json, os, random, shutil, subprocess, sys
exec(open("/Users/shashankpandya/Developer/podskipper/build/p98/refill.py").read().split("if __name__")[0])
SSD = "/Volumes/Samsung PSSD T9 Media"; assert os.path.ismount(SSD)
P = SSD + "/PodSkipper/p98/added/"; os.makedirs(P, exist_ok=True); O = R + "added-set.json"; LIMIT = int(sys.argv[1]) if len(sys.argv) > 1 else 10 ** 6
APP = "PodSkipper/401 CFNetwork/3860.300.31 Darwin/27.3.0"; URL = {}
for f in ("scale.jsonl", "scale2.jsonl"):
    for r in map(json.loads, open(R + f)):
        if r.get("url"): URL[r["feed"]] = {**URL.get(r["feed"], {}), **{k: v for k, v in r.items() if v}}
pool = json.load(open(R + "added-pool.json")); random.Random(29).shuffle(pool); out = json.load(open(O)) if os.path.exists(O) else []; have = {x["feed"] for x in out}
def get(url, ua, p):
    ok = subprocess.run(["curl", "-sSL", "--proto", "=http,https", "--proto-redir", "=http,https", "--max-filesize", "400000000", "--retry", "2", "--max-time", "900", "-o", p, *(["-A", ua] if ua else ["-H", "User-Agent:"]), "--", url], capture_output=True).returncode == 0
    return frames(open(p, "rb").read()) if ok and os.path.exists(p) else []
for r in pool[:LIMIT]:
    if r["feed"] in have: continue
    if shutil.disk_usage(SSD).free < 150e9: sys.exit("== added_get FAILED: less than 150 GB left on the SSD")
    u = URL[r["feed"]]; k = hashlib.sha256(u["url"].encode()).hexdigest()[:20]; a = f"{P}{k}.mp3"; row = dict(k=k, feed=r["feed"], show=r["show"], title=u.get("title") or "", genre=r["genre"], net=r["net"], kind=r["kind"], url=u["url"], usable=False, why="")
    try:
        A = get(u["url"], APP, a)
        for ua, x in ((None, "none"), ("FileCheck/1.0", "check")) if r["kind"] == "clean copy" else (("FileCheck/1.0", "check"), (None, "none")):
            b = f"{P}{k}.{x}"; B = get(u["url"], ua, b) if len(A) >= 1000 else []
            if os.path.exists(b): os.remove(b)
            if len(A) < 1000 or len(B) < 1000: row["why"] = "no MP3 frames"; continue
            g = gaps(A, B); sec = len(A) * 1152 / A[0][3]
            if not g: row["why"] = "nothing in common (encoded anew)"; continue
            big = [[round(s, 2), round(e, 2)] for s, e, _ in g[1] if e - s >= 8]; share = sum(e - s for s, e, _ in g[1]) / sec
            row |= dict(client=x, seconds=round(sec, 1), matched=round(g[0], 3), share=round(share, 3), breaks=big, usable=bool(big) and share <= .4)
            row["why"] = "" if row["usable"] else ("same ads both times" if not big else "too little in common")
            if row["usable"]: break
    except Exception as ex: row["why"] = f"{type(ex).__name__}: {ex}"[:120]
    if not row["usable"] and os.path.exists(a): os.remove(a)
    out.append(row); json.dump(out, open(O + ".tmp", "w")); os.replace(O + ".tmp", O)
    if len(out) % 20 == 0 or LIMIT < 50: print(len(out), "tried", sum(x["usable"] for x in out), "usable, added min", round(sum(e - s for x in out if x["usable"] for s, e in x["breaks"]) / 60), "| last:", r["net"], r["show"][:30], row["why"] or "ok", flush=True)
if len(out) >= len(pool): print("== added_get done:", sum(x["usable"] for x in out), "usable of", len(out), dict(collections.Counter(x["why"] for x in out if not x["usable"])), "| added min", round(sum(e - s for x in out if x["usable"] for s, e in x["breaks"]) / 60), "| hours", round(sum(x["seconds"] for x in out if x["usable"]) / 3600))
