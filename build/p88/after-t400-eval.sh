#!/bin/zsh
# Pass 89: when the T400 watcher has downloaded t400-logp.npz, run the pre-registered comparison (PREREG-t400.md):
# diag.py with e150 as reference, NBOOT 2000, plus leave-one-show-out robustness from diag's own output.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; D="/Volumes/Samsung PSSD T9 Media/PodSkipper/p85/t400out"
W=$(cat build/p87/logs/watch-t400.log.pid)
# (N): no zsh "no matches found" error while the output doesn't exist yet.
have() { local f=("$D"/*/*-logp.npz(N)); (( ${#f} )); }
# The watcher exits once it has downloaded the output (COMPLETE, ERROR or cancelled).
until have || ! kill -0 $W 2>/dev/null; do sleep 300; done
sleep 30
ls "$D"/*/ 2>/dev/null
if ! have; then echo "== t400 eval: no logp (session ended early or error) $(date)"; exit 2; fi
cat "$D"/*/t400.json 2>/dev/null
NBOOT=2000 OUT=build/p88/diag-t400.json $PY -I -u build/p85/diag.py e150 t400 s3b e150+s3b t400+s3b t400+e150+s3b
echo "== t400 eval done $(date)"
