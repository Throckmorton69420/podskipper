"""Does cross-show phrase repetition add information to the pair on eval v9? Feature per sentence: distinct corpus shows (podcast ids, own show's name excluded)
that say an 8-word phrase ending in it. (1) by label and by the pair's error type; (2) show-held-out logistic model pair logit ± features vs the pair alone,
PR-AUC (ad A vs show C, seconds-weighted) with the show bootstrap. → p95/evalfeat.npz + build/p95/addinfo.json"""
import collections, json, os, re, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; W = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p95"
sys.path[:0] = [f"{ROOT}/build/p84", f"{ROOT}/build/p85", f"{ROOT}/build/p83"]
import evalv9 as E9
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import average_precision_score
V = E9.V; SRC = sys.argv[1] if len(sys.argv) > 1 else "all"
eps = E9.episodes_v9(); q = np.fromfile(f"{W}/q.bin", "<u8"); keys = open(f"{W}/{SRC}.keys").read().split(); mp = json.load(open(f"{W}/k2pod.json"))
nm = lambda t: re.sub(r"[^a-z0-9]", "", (t or "").lower()); pods = {}; ep2 = np.zeros(len(keys), np.int64)
for i, k in enumerate(keys): ep2[i] = pods.setdefault(mp[k][0], len(pods)) if k in mp else -1
m = np.fromfile(f"{W}/{SRC}.bin", "<u4").reshape(-1, 2); pq = np.unique(m[:, 0].astype(np.int64) * (len(pods) + 1) + ep2[m[:, 1]]); shows_per_q = np.bincount(pq // (len(pods) + 1), minlength=len(q))
eps_per_q = np.bincount(m[:, 0], minlength=len(q)); print(len(keys), "episodes", len(pods), "shows; eval phrases said by ≥1/≥3/≥10 shows:", [(shows_per_q >= t).sum() for t in (1, 3, 10)], "of", len(q))
r = np.fromfile(f"{W}/eval.bin", dtype=[("h", "<u8"), ("e", "<u4"), ("s", "<u4")]); d = shows_per_q[np.searchsorted(q, r["h"])]
L = V.LOGITS["t400+s3b"]; F, P, Y, WT, G = [], [], [], [], []; lab = {"A": 1, "C": 0}
off = np.r_[0, np.cumsum([len(e["sents"]) for e in eps])]; mx = np.zeros(off[-1]); np.maximum.at(mx, off[r["e"]] + r["s"], d); med = np.zeros(off[-1])
cnt = np.bincount(off[r["e"]] + r["s"], minlength=off[-1]); hit = np.bincount(off[r["e"]] + r["s"], weights=(d >= 3), minlength=off[-1]); frac = hit / np.maximum(cnt, 1)
for i, e in enumerate(eps):
    a, b = off[i], off[i + 1]; x = np.log1p(mx[a:b]); f = frac[a:b]; ker = lambda v, k: np.convolve(v, np.ones(2 * k + 1) / (2 * k + 1), "same")[:len(v)] if len(v) > 2 * k + 1 else np.full(len(v), v.mean())
    F.append(np.c_[x, f, ker(x, 2), ker(f, 2), ker(x, 6), ker(f, 6)]); z = L(e).astype(np.float64); p = (np.exp(z[:, 1]) + np.exp(z[:, 3])).clip(1e-6, 1 - 1e-6); P.append(np.log(p / (1 - p)))
    Y.append([lab.get(l, -1) for l in e["labels"]]); WT.append([s["end"] - s["start"] for s in e["sents"]]); G += [e["show"]] * (b - a)
F, P, Y, WT, G = np.vstack(F), np.concatenate(P), np.concatenate(Y), np.concatenate(WT), np.array(G); np.savez(f"{W}/evalfeat-{SRC}.npz", F=F, P=P, Y=Y, W=WT, G=G)
print("group                         n     mean shows  ≥3 shows  ≥10 shows (max over the sentence's phrases)")
for n, k in (("ad, pair right", (Y == 1) & (P >= 0)), ("ad, pair missed", (Y == 1) & (P < 0)), ("show, pair right", (Y == 0) & (P < 0)), ("show, pair false alarm", (Y == 0) & (P >= 0))):
    print(f"{n:26} {k.sum():8d} {mx[k].mean():8.2f} {100*(mx[k]>=3).mean():8.2f} % {100*(mx[k]>=10).mean():8.2f} %   within ±6 sentences any ≥3: {100*(F[k][:,5]>0).mean():.1f} %")
ok = Y >= 0; F, P, Y, WT, G = F[ok], P[ok], Y[ok], WT[ok], G[ok]; shows = np.unique(G); rng = np.random.default_rng(95); fold = dict(zip(rng.permutation(shows), np.arange(len(shows)) % 5)); fo = np.array([fold[g] for g in G])
X = {"pair": P[:, None], "pair+repeat": np.c_[P, F, P[:, None] * F[:, 2:4]]}; S = {}
for n, x in X.items():
    s = np.zeros(len(Y))
    for k in range(5):
        tr = fo != k; mu, sd = x[tr].mean(0), x[tr].std(0) + 1e-9; c = LogisticRegression(max_iter=500).fit((x[tr] - mu) / sd, Y[tr], sample_weight=WT[tr]); s[~tr] = c.decision_function((x[~tr] - mu) / sd)
    S[n] = s
S["pair raw"] = P; ref = "pair raw"; ix = {g: np.flatnonzero(G == g) for g in shows}; out = {}
def pr(s, i): return 100 * average_precision_score(Y[i], s[i], sample_weight=WT[i])
def sens(s, sp=99.8):
    neg = Y == 0; o = np.argsort(-s[neg]); cw = np.cumsum(WT[neg][o]) / WT[neg].sum(); t = s[neg][o][np.searchsorted(cw, 1 - sp / 100)]; pos = Y == 1; return 100 * WT[pos][s[pos] > t].sum() / WT[pos].sum()
B = [np.concatenate([ix[g] for g in rng.choice(shows, len(shows))]) for _ in range(100)]; base = [pr(S[ref], b) for b in B]
for n, s in S.items():
    dl = [pr(s, b) - x for b, x in zip(B, base)]; out[n] = dict(pr=pr(s, np.arange(len(Y))), sens998=sens(s), dpr=[float(np.percentile(dl, 2.5)), float(np.percentile(dl, 97.5))]); print(f"{n:14} PR-AUC {out[n]['pr']:.3f}  Δ {out[n]['pr']-out.get(ref, dict(pr=pr(P, np.arange(len(Y)))))['pr']:+.3f} [{out[n]['dpr'][0]:+.3f}, {out[n]['dpr'][1]:+.3f}]  Sens@99.8 {out[n]['sens998']:.2f}")
json.dump(out, open(f"{ROOT}/build/p95/addinfo-{SRC}.json", "w"), indent=1)
