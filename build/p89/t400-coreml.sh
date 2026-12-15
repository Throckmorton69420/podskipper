#!/bin/zsh
# Pass 89e: T400 — S5's teacher with S3b (build/p89/RESULT-t400.md) — on the Mac's GPU for stage-1 labelling.
#  1. Core ML package: Ettin-400M with T400's encoder weights, band-aware attention, fp16
#     → SSD p88/ane/t400/fp16band.mlpackage (bench.py convert, as e150's package was made).
#  2. Parity: label_cm.py t400 on the first 30 eval-v9 episodes vs T400's own T4 predictions (t400-logp.npz, the ones
#     PREREG-t400 was decided on): max |Δp| ≤ 0.01 and decision flips reported, as test_stage1.py's labeller check; s/ep.
# Run after S4 clears S5-PLAN gate 1, with the simulators idle:
#   python3 -I Tools/ReaderData/detach.py build/p89/logs/t400-coreml.log zsh build/p89/t400-coreml.sh
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=/Users/shashankpandya/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"
PT="$SSD/p85/t400out/throck/t400.pt"; PK="$SSD/p88/ane/t400/fp16band.mlpackage"; W="$SSD/p89/t400par"
echo "== t400-coreml start $(date '+%F %T')"
if [ ! -d "$PK" ]; then
  OUTNAME=t400 BAND=1 FP16_ONLY=1 $PY -I -u build/p88/ane/bench.py convert 400m "$PT" || { echo "== convert failed"; exit 1; }
fi
mkdir -p "$W"
$PY -I - "$SSD/p84/s2data/bench.json" "$W/bench30.json" <<'EOF'
import json, sys
b = json.load(open(sys.argv[1]))[:30]
json.dump([{"k": e["key"], "sents": e["sents"]} for e in b], open(sys.argv[2], "w"))
EOF
$PY -I -u build/p88/stage1/label_cm.py "$W" t400 "$W/bench30.json" --gen par || { echo "== label_cm t400 failed"; exit 1; }
$PY -I - "$W" "$SSD/p85/t400out/throck/t400-logp.npz" <<'EOF'
import glob, json, sys
import numpy as np
mac = {}
for f in sorted(glob.glob(f"{sys.argv[1]}/tpar-t400-mac-*.npz")):
    z = np.load(f); mac.update({k: z[k] for k in z.files})
t4 = np.load(sys.argv[2])
d, flips, rows = 0.0, 0, 0
for k, v in mac.items():
    a, b = np.exp(v.astype(np.float64)), np.exp(t4[k].astype(np.float64))
    assert a.shape == b.shape, (k, a.shape, b.shape)
    d = max(d, float(np.abs(a - b).max())); flips += int((a.argmax(1) != b.argmax(1)).sum()); rows += len(a)
ok = len(mac) == 30 and d <= 0.01
print(json.dumps({"episodes": len(mac), "sentences": rows, "max_abs_dp": round(d, 5), "argmax_flips": flips, "pass": ok}))
print("== parity", "PASS" if ok else "FAIL")
EOF
echo "== t400-coreml done $(date '+%F %T')"
