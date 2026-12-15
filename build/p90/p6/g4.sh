#!/bin/zsh
# Pass 90 P6 gate G4 (written before any number): Ettin-1B as a Neural-Engine-faithful Core ML encoder (convert_ne.py,
# the same scaling as T400's ne16v4) must run a 2,048-token window in ≤ 1.5 s on the Mac's Neural Engine, with no token
# below 0.99 cosine vs float32. Base weights (no fine-tune): timing and fp16 range only. Waits for P7's reads (GPU/memory).
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; A="/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/ane"
until grep -q "== done" build/p90/logs/p7-q35-4b.log 2>/dev/null; do sleep 60; done
echo "== g4 convert $(date '+%F %T')"
OUTNAME=1b PKG=ne16v4.mlpackage $PY -I -u build/p90/p1/convert_ne.py 1b || { echo "== convert FAILED"; exit 1; }
echo "== g4 bench $(date '+%F %T')"
$PY -I build/p88/ane/bench.py run "$A/1b/ne16v4.mlpackage" CPU_AND_NE | tee build/p90/p6/g4-1b.json
echo "== g4 done $(date '+%F %T')"
