"""Pass 85 candidates for evalv2/evalx/evalv9 (imported by evalx main and evalv9; never imports evalx itself): a Kaggle-scored reader over all 941 episodes,
SSD p85/<name>out/<owner>/<file>-logp.npz (key sha256(guid)[:20])."""
import glob, hashlib, os, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p83"); sys.path.insert(0, f"{ROOT}/build/p81")
import evalv2 as V
SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p85"

def _cand(name):
    def f(e):
        path = sorted(glob.glob(f"{SSD}/{name}out/*/*-logp.npz"))[0]
        return V.npz(path)[hashlib.sha256(e["guid"].encode()).hexdigest()[:20]].astype(np.float64)
    return f

for _n in sorted(os.path.basename(p)[:-3] for p in glob.glob(f"{SSD}/*out") if glob.glob(f"{p}/*/*-logp.npz")):
    V.LOGITS[_n] = _cand(_n)

# Pass 85: log-space averages (teacher candidates)
def _avg(*names, w=None):
    w = w or [1 / len(names)] * len(names)
    return lambda e: sum(wi * V.LOGITS[n](e) for wi, n in zip(w, names))
if "s3" in V.LOGITS:
    V.LOGITS["e150+s3"] = _avg("e150", "s3")
    V.LOGITS["e150+s3+s2"] = _avg("e150", "s3", "s2")
    V.LOGITS["e150+student"] = _avg("e150", "student")
if "s3b" in V.LOGITS:
    V.LOGITS["e150+s3b"] = _avg("e150", "s3b")
    V.LOGITS["e150+s3b+s2"] = _avg("e150", "s3b", "s2")
# Pass 89: T400 teacher combinations (pre-registered in build/p87/PREREG-t400.md §2)
if "t400" in V.LOGITS and "s3b" in V.LOGITS:
    V.LOGITS["t400+s3b"] = _avg("t400", "s3b")
    V.LOGITS["t400+e150+s3b"] = _avg("t400", "e150", "s3b")
# Pass 90 G1: T400 with its encoder on the Mac's Neural Engine (build/p90/p1/convert_ne.py), paired with S3b as R1 ships
if "t400ne" in V.LOGITS and "s3b" in V.LOGITS:
    V.LOGITS["t400ne+s3b"] = _avg("t400ne", "s3b")
# Pass 91: any log-average named in P91_AVG ("a+b,c+d+e", set by build/p91/driver.py), once its members are registered
for _n in filter(None, os.environ.get("P91_AVG", "").split(",")):
    if all(m in V.LOGITS for m in _n.split("+")):
        V.LOGITS[_n] = _avg(*_n.split("+"))
