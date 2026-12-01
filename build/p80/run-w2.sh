#!/bin/zsh
# Pass 80 Wave 2 (pre-registered, build/p80/architecture-decision.md §4): S1b = build/p77/ettin/stage1.pt fine-tuned
# 0.5 epoch with LEAD_W 3 + mid-episode core labels, then W2a/W2b scored once (build/p80/w2_score.py). Resumable:
# checkpoint on the SSD every 500 steps, up to 4 attempts, stall watchdog (no log line for 40 min → resume). Holds
# build/p65/reader_run.lock. Gemma never runs on this Mac (Ettin is a 68 M encoder).
#   start:  cd ~/Developer/podskipper && ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p80/w2.log zsh build/p80/run-w2.sh
#   watch:  grep "step\|==" build/p80/w2.log | tail -3        result: build/p80/w2-result.json
set -uo pipefail
cd /Users/shashankpandya/Developer/podskipper || exit 1
LOCK="$PWD/build/p65/reader_run.lock"
if ! mkdir "$LOCK" 2>/dev/null; then echo "== $(date +%T) lock held by $(cat "$LOCK/pid" 2>/dev/null) — not starting"; exit 1; fi
echo $$ > "$LOCK/pid"; echo "p80: Ettin S1b fine-tune (LEAD_W 3 + mid-core)" > "$LOCK/what"
trap 'rm -rf "$LOCK"; kill $(jobs -p) 2>/dev/null' EXIT
source build/p80/w2-env.sh
PY="$HOME/Developer/pk-ml/bin/python"
[ -d "$SSD" ] || { echo "== SSD folder missing ($SSD) — not starting"; exit 1; }
export INIT="$PWD/build/p77/ettin/stage1.pt" CKPT="$SSD/s1b.ckpt" CKPT_EVERY=500
OUTPT="$SSD/s1b.pt"
FILTER="Loading weights\|UNEXPECTED\|Notes\|^- \|Key \|^--\|head\.\|decoder\.\|LOAD REPORT\|^$"
echo "== $(date +%T) gate L (fail-closed)"
"$PY" -I -u Tools/DetectionLab/reader_distill.py leakcheck build/phone-1029/results.json > build/p80/leakcheck-w2-run.txt 2>&1 \
  || { echo "== LEAK or error — aborted"; tail -n 20 build/p80/leakcheck-w2-run.txt; exit 1; }
tail -n 13 build/p80/leakcheck-w2-run.txt
[ -f "$ITEMS_CACHE" ] || { echo "== window cache missing ($ITEMS_CACHE) — run build/p80/items-w2.sh first"; exit 1; }
LOG="$PWD/build/p80/w2.log"
attempt=0
while [ ! -f "$OUTPT" ]; do
  attempt=$((attempt + 1))
  if [ $attempt -gt 4 ]; then echo "== $(date +%T) training failed 4 times — stopping (checkpoint kept: $CKPT)"; exit 1; fi
  echo "== $(date +%T) training S1b, attempt $attempt$([ -f "$CKPT" ] && echo ' (resuming from checkpoint)')"
  "$PY" -I -u build/p78/ettin_train.py "$OUTPT" > >(grep --line-buffered -v "$FILTER") 2>&1 &
  TRAIN=$!
  while kill -0 $TRAIN 2>/dev/null; do
    sleep 120
    age=$(( $(date +%s) - $(stat -f %m "$LOG") ))
    if [ $age -gt 2400 ] && kill -0 $TRAIN 2>/dev/null; then
      echo "== $(date +%T) no progress for $((age / 60)) min — stopping attempt $attempt"; kill -TERM $TRAIN; sleep 20; kill -KILL $TRAIN 2>/dev/null
    fi
  done
  wait $TRAIN; rc=$?
  [ $rc -ne 0 ] && echo "== $(date +%T) attempt $attempt ended with exit $rc"
done
unset INIT
echo "== $(date +%T) scoring W2a + W2b (val-calibrated b_show, then clean + p67 once)"
"$PY" -I -u build/p80/w2_score.py "$OUTPT" 2>&1 | grep --line-buffered -v "$FILTER" || exit 1
echo "== $(date +%T) done: build/p80/w2-result.json"
