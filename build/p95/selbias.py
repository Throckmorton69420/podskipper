"""Round 1 targets: how often is a training sentence's 'ad' mass there only because S3b, which chose the window, says so? (lab8 spans, every 16th file)"""
import glob
import numpy as np
LAB = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/labout"; sk = lambda z: np.exp(z - np.logaddexp.reduce(z, 1, keepdims=True))[:, [1, 3]].sum(1); c = np.zeros(8); ep = np.zeros(5)
for f in sorted(glob.glob(f"{LAB}/l8-*/**/t6-t400s-*.npz", recursive=True))[::16]:
    T = np.load(f); S = np.load(f.replace("t400s", "s3b")); A = np.load(f.replace("t400s", "span"))
    for k in T.files:
        t = T[k].astype(np.float64); s = S[k][A[k][0]:A[k][1]].astype(np.float64); pt, ps, pp = sk(t), sk(s), sk((t + s) / 2); pos = pp >= .5
        c += [len(t), pos.sum(), (pos & (pt < .5)).sum(), (pos & (ps < .5)).sum(), pp.sum(), pp[(pt < .5)].sum(), pp[(pt < .5) & (ps >= .5)].sum(), ((pp > .1) & (pt < .1)).sum()]
        ep += [1, (ps >= .5).any(), (pt >= .5).any(), ((ps >= .5) & (pt < .5)).sum() >= 4, ((pt >= .5) & (ps < .5)).sum() >= 4]
print(f"{int(ep[0])} episodes, {int(c[0])} sentences; target ad ≥ .5: {int(c[1])}, of them T400 says show {100*c[2]/c[1]:.1f} %, S3b says show {100*c[3]/c[1]:.1f} %")
print(f"ad probability mass in targets {c[4]:.0f}; on sentences T400 calls show {100*c[5]/c[4]:.1f} %; of which S3b-only calls {100*c[6]/c[4]:.1f} %; sentences with target > .1 while T400 < .1: {100*c[7]/c[0]:.2f} %")
print(f"episodes: S3b sees an ad {100*ep[1]/ep[0]:.1f} %, T400 sees one {100*ep[2]/ep[0]:.1f} %, ≥4 S3b-only sentences {100*ep[3]/ep[0]:.1f} %, ≥4 T400-only {100*ep[4]/ep[0]:.1f} %")
