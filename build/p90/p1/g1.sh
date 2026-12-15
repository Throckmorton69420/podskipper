#!/bin/zsh
# Pass 90 G1 (build/p90/READER-PLAN.md): is the Neural Engine T400 the T400 that passed? All 941 eval-v9 episodes:
#  1. label_cm.py t400 on CPU_AND_NE with t400/ne16v4.mlpackage (convert_ne.py; encoder on the NE, pooling + head on
#     the CPU in fp32, as the app will run it) → SSD p90/g1/tg1-t400-mac-*.npz
#  2. merged → SSD p85/t400neout/mac/t400ne-logp.npz (a p85cands candidate, "t400ne"; pair "t400ne+s3b")
#  3. agreement with T400's own T4 predictions (t400-logp.npz): max |Δp|, argmax flips, s/episode
#  4. diag.py t400+s3b t400ne+s3b (NBOOT 2000): G1 holds if |ΔPR-AUC| ≤ 0.01 (percentage points) and no window was
#     non-finite. (The token gate, min cos ≥ 0.99 on the reference window, passed: tokdiag-t400-ne16v4.json.)
#   python3 -I Tools/ReaderData/detach.py build/p90/logs/g1.log zsh build/p90/p1/g1.sh
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=/Users/shashankpandya/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; W="$SSD/p90/g1"
mkdir -p "$W" "$SSD/p85/t400neout/mac"
echo "== g1 start $(date '+%F %T')"
[ -f "$W/bench941.json" ] || $PY -I - "$SSD/p84/s2data/bench.json" "$W/bench941.json" <<'PYEOF'
import json, sys
b = json.load(open(sys.argv[1]))
json.dump([{"k": e["key"], "sents": e["sents"]} for e in b], open(sys.argv[2], "w"))
PYEOF
PKG=ne16v4.mlpackage $PY -I -u build/p88/stage1/label_cm.py "$W" t400 "$W/bench941.json" --cu CPU_AND_NE --gen g1 --flush 50 || { echo "== label FAILED"; exit 1; }
$PY -I - "$W" "$SSD/p85/t400neout/mac/t400ne-logp.npz" "$SSD/p85/t400out/throck/t400-logp.npz" <<'PYEOF'
import glob, json, sys
import numpy as np
mac = {}
for f in sorted(glob.glob(f"{sys.argv[1]}/tg1-t400-mac-*.npz")):
    z = np.load(f); mac.update({k: z[k] for k in z.files})
np.savez_compressed(sys.argv[2], **mac)
t4 = np.load(sys.argv[3]); d, flips, rows, worst = 0.0, 0, 0, []
for k, v in mac.items():
    a, b = np.exp(v.astype(np.float64)), np.exp(t4[k].astype(np.float64))
    assert a.shape == b.shape, (k, a.shape, b.shape)
    dk = float(np.abs(a - b).max()); d = max(d, dk); worst.append((dk, k))
    flips += int((a.argmax(1) != b.argmax(1)).sum()); rows += len(a)
worst.sort(reverse=True)
out = {"episodes": len(mac), "sentences": rows, "max_abs_dp": round(d, 5), "argmax_flips": flips,
       "flip_rate": round(flips / max(rows, 1), 6), "worst5": [(round(x, 4), k) for x, k in worst[:5]]}
json.dump(out, open("build/p90/p1/g1-agreement.json", "w"), indent=1); print(json.dumps(out))
PYEOF
NBOOT=2000 OUT=build/p90/p1/diag-g1.json $PY -I -u build/p85/diag.py t400+s3b t400ne+s3b s3b || { echo "== diag FAILED"; exit 1; }
echo "== g1 done $(date '+%F %T')"
