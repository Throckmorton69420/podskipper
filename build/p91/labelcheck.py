"""Are the lab8 teacher labels sane? Per Kaggle file: non-finite rows, class shares (argmax) of T400-span vs S3b on the same span, disagreement;
the same disagreement on eval v9 (T400 and S3b's own T4 predictions, whole episodes) as the yardstick."""
import glob, os, sys, collections
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; LAB = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/labout"; P85 = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p85"
C = "CASNIO"
def stats(pairs):
    n = nf = dis = 0; ct = np.zeros(6); cs = np.zeros(6); conf = np.zeros((6, 6)); low = 0; skd = 0
    for t, s in pairs:
        t = t.astype(np.float64); s = s.astype(np.float64); bad = ~np.isfinite(t).all(1) | ~np.isfinite(s).all(1); nf += bad.sum(); t, s = t[~bad], s[~bad]
        at, as_ = t.argmax(1), s.argmax(1); n += len(t); np.add.at(conf, (at, as_), 1); low += (np.abs(np.exp(t).sum(1) - 1) > .05).sum()
        skd += ((np.exp(t)[:, [1, 3]].sum(1) >= .5) != (np.exp(s)[:, [1, 3]].sum(1) >= .5)).sum()
    return n, nf, low, skd, conf
def show(name, r):
    n, nf, low, skd, conf = r
    print(f"{name[-46:]:46} n {n:7d} nonfinite {nf} badsum {low} | T400 share " + " ".join(f"{c}{100*v/n:.2f}" for c, v in zip(C, conf.sum(1))) + " | S3b " + " ".join(f"{c}{100*v/n:.2f}" for c, v in zip(C, conf.sum(0)))
          + f" | argmax differ {100*(1-np.trace(conf)/n):.2f} % skip differ {100*skd/n:.2f} %", flush=True); return conf
g = lambda n: np.load(sorted(glob.glob(f"{P85}/{n}out/*/*-logp.npz"))[0])
t, s = g("t400"), g("s3b"); print(show("eval v9", stats((t[k], s[k]) for k in list(t.files)[::3])).astype(int))
files = sorted(glob.glob(f"{LAB}/l8-*/**/t6-t400s-*.npz", recursive=True)); tot = np.zeros((6, 6))
for f in files[::int(os.environ.get("EVERY", "32"))]:
    T = np.load(f); S = np.load(f.replace("t400s", "s3b")); A = np.load(f.replace("t400s", "span"))
    tot += show(f.replace(LAB, ""), stats((T[k], S[k][A[k][0]:A[k][1]]) for k in list(T.files)[::3]))
print(tot.astype(int))
