"""How confident is the pair where it says ad on lab8 spans? Share of pair-ad sentences (skip>=.5) by probability band, podcasts vs eval v9;
and the share of episodes whose only pair-ad runs (>=4 sentences) stay under p .9."""
import glob, json
import numpy as np
LAB = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/labout"; P85 = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p85"
def pair(t, s):
    L = .5 * (t.astype(np.float64) + s.astype(np.float64)); L -= L.max(1, keepdims=True); P = np.exp(L); return (P / P.sum(1, keepdims=True))[:, [1, 3]].sum(1)
def rep(name, it):
    al = []; eps = weak = strong = 0
    for t, s in it:
        p = pair(t, s); al.append(p[p >= .5]); e = np.flatnonzero(np.diff(np.r_[0, (p >= .5).astype(int), 0])); r = [p[i:j].mean() for i, j in zip(e[::2], e[1::2]) if j - i >= 4]; eps += 1
        if r: weak += max(r) < .9; strong += max(r) >= .9
    a = np.concatenate(al); h = np.histogram(a, [.5, .7, .9, .97, 1.001])[0]
    print(name, "episodes", eps, "pair-ad sentences", len(a), "share in p bands .5-.7/.7-.9/.9-.97/.97+:", (100 * h / len(a)).round(1), f"| episodes with a sure ad run {100*strong/eps:.1f} %, only doubtful ad runs {100*weak/eps:.1f} %", flush=True)
g = lambda n: np.load(sorted(glob.glob(f"{P85}/{n}out/*/*-logp.npz"))[0]); t, s = g("t400"), g("s3b"); rep("eval v9", ((t[k], s[k]) for k in t.files))
def it():
    for f in sorted(glob.glob(f"{LAB}/l8-*/**/t6-t400s-*.npz", recursive=True))[::20]:
        T = np.load(f); S = np.load(f.replace("t400s", "s3b")); A = np.load(f.replace("t400s", "span"))
        for k in T.files: yield T[k], S[k][A[k][0]:A[k][1]]
rep("lab8 spans", it())
