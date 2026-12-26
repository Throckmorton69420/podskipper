"""Round 2 sizing: how much of the stage-1/1b corpus do S3b and T400 dispute? Reads the lab8 span labels
(t6-s3b, t6-t400s, t6-span: float16 log-probs per sentence) from a sample of files. Disputed sentence (PLAN Amendment 16 Dec):
argmax-skip differs (ad+promo p >= .5) or the pair's skip probability is in 0.2-0.8. Reports, per episode, the share with
any disputed run >= MINRUN sentences, and disputed runs per episode."""
import glob, json, os, sys
import numpy as np
LAB = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/labout"
files = sorted(glob.glob(f"{LAB}/l8-*/**/t6-t400s-*.npz", recursive=True)); rng = np.random.default_rng(1)
pick = [files[i] for i in sorted(rng.choice(len(files), int(os.environ.get("N", "8")), replace=False))]
n = 0; ep = {m: 0 for m in (1, 2, 4)}; runs = {m: 0 for m in (1, 2, 4)}; sents = dis = 0; flagged = 0
sk = lambda L: np.exp(L.astype(np.float64))[:, [1, 3]].sum(1)
for f in pick:
    T = np.load(f); Sf = np.load(f.replace("t400s", "s3b")); A = np.load(f.replace("t400s", "span"))
    for k in T.files:
        a, b = A[k]; t = T[k]; s = Sf[k][a:b]
        if len(s) != len(t): continue
        pt, ps = sk(t), sk(s); L = 0.5 * (t.astype(np.float64) + s.astype(np.float64)); L -= L.max(1, keepdims=True); P = np.exp(L); P /= P.sum(1, keepdims=True); pp = P[:, [1, 3]].sum(1)
        d = ((pt >= .5) != (ps >= .5)) | ((pp > .2) & (pp < .8)); n += 1; sents += len(d); dis += d.sum(); flagged += pp.max() >= .5
        e = np.flatnonzero(np.diff(np.r_[0, d.astype(int), 0])); ln = e[1::2] - e[::2]
        for m in ep: c = int((ln >= m).sum()); runs[m] += c; ep[m] += c > 0
print(json.dumps({"files": len(files), "sampled": len(pick), "episodes": n, "sentences": sents, "disputed %": round(100 * dis / sents, 3), "flagged ep %": round(100 * flagged / n, 1),
                  "ep % with disputed run>=m": {m: round(100 * v / n, 1) for m, v in ep.items()}, "runs per ep": {m: round(v / n, 3) for m, v in runs.items()}}))
