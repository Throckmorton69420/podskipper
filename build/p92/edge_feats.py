#!/usr/bin/env python3
"""Pass 92 item 5, step 2: acoustic features at every sentence boundary of the 941 eval-v9 episodes (their own audio,
sb58/65/66, the files the app transcribed, so the timestamps line up). Per boundary i (before sentence i), from Pass 72's
8 frame features (log energy, flatness, centroid, roll-off, ZCR, low share, presence share, flux; z-scored per episode):
pause; mean energy in the pause (±0.1 s if shorter); min energy within ±1 s; the 3 s before and after (8 means each)
and their differences → 28 numbers. Cached per episode: SSD p92/edgefeats/<key>.npy (n × 28; row 0 unused).
    edge_feats.py [workers]"""
import glob, json, os, sys, tempfile, time
from concurrent.futures import ProcessPoolExecutor
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p72")
import acoustic_probe as AP
OUT = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p92/edgefeats"
AUD = {}
for d in glob.glob(os.path.expanduser("~/Developer/pk-data/sb*/audio")):
    for f in os.listdir(d): AUD.setdefault(os.path.splitext(f)[0], os.path.join(d, f))

def one(job):
    key, vid, txp = job
    out = f"{OUT}/{key}.npy"
    if os.path.exists(out): return key, "cached"
    tx = json.load(open(txp)); n = len(tx)
    fd, tmp = tempfile.mkstemp(suffix=".wav"); os.close(fd)
    x = AP.decode(AUD[vid], tmp)
    ff = AP.frame_features(x)
    t = (np.arange(len(ff)) * AP.HOP + AP.N / 2) / AP.SR
    med = np.median(ff, 0); iqr = np.subtract(*np.percentile(ff, [75, 25], 0)) + 1e-6
    z = (ff - med) / iqr
    def win(a, b):
        i, j = np.searchsorted(t, [a, b]); s = z[i:max(j, i + 1)]
        return s.mean(0) if len(s) else np.zeros(8)
    F = np.zeros((n, 28), dtype=np.float32)
    for i in range(1, n):
        e0, s1 = tx[i - 1]["end"], tx[i]["start"]
        pause = s1 - e0
        a, b = (e0, s1) if pause > 0.2 else ((e0 + s1) / 2 - 0.1, (e0 + s1) / 2 + 0.1)
        gapE = win(a, b)[0]
        ia, ib = np.searchsorted(t, [(e0 + s1) / 2 - 1, (e0 + s1) / 2 + 1])
        dip = z[ia:max(ib, ia + 1), 0].min() if ib > ia else 0.0
        before, after = win(e0 - 3, e0), win(s1, s1 + 3)
        F[i] = np.r_[pause, gapE, dip, gapE - (before[0] + after[0]) / 2, before, after, after - before][:28]
    np.save(out, F)
    return key, f"{n} boundaries, {len(x) / AP.SR / 60:.0f} min"

if __name__ == "__main__":
    for p in ("build/p84", "build/p83", "build/p81"): sys.path.insert(0, f"{ROOT}/{p}")
    import evalv9 as E9
    os.makedirs(OUT, exist_ok=True)
    import hashlib
    jobs = [(e.get("key") or hashlib.sha256(e["guid"].encode()).hexdigest()[:20], e["guid"].split(":", 1)[1], e["tx"])
            for e in E9.episodes_v9()]
    t0, done = time.time(), 0
    with ProcessPoolExecutor(int(sys.argv[1]) if len(sys.argv) > 1 else 5) as ex:
        for key, msg in ex.map(one, jobs):
            done += 1
            if done % 25 == 0 or done == len(jobs): print(f"{done}/{len(jobs)} {time.time() - t0:.0f} s ({key}: {msg})", flush=True)
    print(f"== edge feats done {time.strftime('%m-%d %T')}", flush=True)
