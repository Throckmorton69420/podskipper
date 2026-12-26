#!/bin/zsh
# ne-g1.sh <stu>: G1 for a round-1/2 student, as build/p90/p1/g1.sh did for T400. Rule (26 Dec 06:10, before any number): all 941 eval-v9 episodes read by the student on the
# Neural Engine (ne16v4); holds if no window is non-finite and |ΔPR-AUC| ≤ 0.01 between the trio with both large readers on the Neural Engine and the trio on the T4s.
# Before it, 3 episodes Swift vs Python with the encoder on the CPU (max |Δp| ≤ 1e-3 at b +0.25, T400 had 6.5e-5).
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
N=$1; PY=/Users/shashankpandya/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; W="$SSD/p91/g1-$N"; mkdir -p "$W" "$SSD/p85/${N}neout/mac"
echo "== ne-g1 $N start $(date '+%m-%d %T')"
PARITY_MODEL=$N $PY -u build/p90/p1/swift_parity.py "$SSD/p91/readers/ReaderT400B.bin" build/p83/bin/lab-segments-v90 3 || { echo "== ne-g1 FAILED parity"; exit 1; }
echo "== parity done $(date '+%m-%d %T')"
PKG=ne16v4.mlpackage $PY -I -u build/p88/stage1/label_cm.py "$W" $N "$SSD/p90/g1/bench941.json" --cu CPU_AND_NE --gen g1 --flush 50 || { echo "== ne-g1 FAILED label"; exit 1; }
$PY -I - "$W" "$SSD/p85/${N}neout/mac/${N}ne-logp.npz" "$SSD/p85/${N}out/throck/${N}-logp.npz" $N <<'PYEOF'
import glob, json, os, sys
import numpy as np
mac = {}; n = sys.argv[4]
for f in sorted(glob.glob(f"{sys.argv[1]}/tg1-{n}-mac-*.npz")):
    z = np.load(f); mac.update({k: z[k] for k in z.files})
np.savez_compressed(sys.argv[2], **mac)
ref = sys.argv[3] if os.path.exists(sys.argv[3]) else glob.glob(os.path.dirname(os.path.dirname(sys.argv[3])) + f"/*/{n}-logp.npz")[0]
t4 = np.load(ref); d, flips, rows, worst = 0.0, 0, 0, []
for k, v in mac.items():
    a, b = np.exp(v.astype(np.float64)), np.exp(t4[k].astype(np.float64)); assert a.shape == b.shape, (k, a.shape, b.shape)
    dk = float(np.abs(a - b).max()); worst.append((dk, k)); flips += int((a.argmax(1) != b.argmax(1)).sum()); rows += len(a)
worst.sort(reverse=True)
out = {"episodes": len(mac), "sentences": rows, "max_abs_dp": round(worst[0][0], 5), "argmax_flips": flips, "flip_rate": round(flips / max(rows, 1), 6), "worst5": [(round(x, 4), k) for x, k in worst[:5]]}
json.dump(out, open(f"build/p91/g1-agreement-{n}.json", "w"), indent=1); print(json.dumps(out))
PYEOF
P91_AVG=$N+t400+s3b,${N}ne+t400ne+s3b NBOOT=200 OUT=build/p91/diag-g1-$N.json $PY -I -u build/p85/diag.py $N+t400+s3b ${N}ne+t400ne+s3b || { echo "== ne-g1 FAILED diag"; exit 1; }
echo "== ne-g1 $N done $(date '+%m-%d %T')"
