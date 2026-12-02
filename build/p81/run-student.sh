#!/bin/zsh
# Pass 81 student: S1b fine-tuned on W2's labelled corpus + W2b soft targets over 6,000 sporc66 shows; then benchmark
# predictions and eval-v2 grids. Resumable (rerun the same detach command).
#   start: ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p81/student.log zsh build/p81/run-student.sh
set -uo pipefail
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY="$HOME/Developer/pk-ml/bin/python"
until grep -q "== .* teacher done" build/p81/teacher.log 2>/dev/null; do sleep 120; done
LOCK="$PWD/build/p65/reader_run.lock"
until mkdir "$LOCK" 2>/dev/null; do sleep 60; done
echo $$ > "$LOCK/pid"; echo "p81: student" > "$LOCK/what"
trap 'rm -rf "$LOCK"; kill $(jobs -p) 2>/dev/null' EXIT
source build/p81/student-env.sh
FILTER="Loading weights\|UNEXPECTED\|Notes\|^- \|Key \|^--\|head\.\|decoder\.\|LOAD REPORT\|^$\|Token indices"
if [ ! -f "$SSD81/sporc-teacher-train.json" ]; then
  "$PY" -I - <<'P' || exit 1
import json
S = "/Volumes/Samsung PSSD T9 Media/PodSkipper"
mid = {e["guid"] for e in json.load(open(f"{S}/p80/sporc-mid-episodes.json"))}
t = json.load(open(f"{S}/p81/sporc-teacher-episodes.json"))
keep = [e for e in t if e["guid"] not in mid]
json.dump(keep, open(f"{S}/p81/sporc-teacher-train.json.part", "w"))
import os; os.replace(f"{S}/p81/sporc-teacher-train.json.part", f"{S}/p81/sporc-teacher-train.json")
print(f"== teacher episodes {len(t)}, in the mid set {len(t) - len(keep)}, kept {len(keep)}")
P
fi
echo "== $(date +%T) gate L (fail-closed)"
"$PY" -I -u Tools/DetectionLab/reader_distill.py leakcheck build/phone-1029/results.json > build/p81/leakcheck-student.txt 2>&1 \
  || { echo "== LEAK or error — aborted"; tail -n 20 build/p81/leakcheck-student.txt; exit 1; }
tail -n 13 build/p81/leakcheck-student.txt
if [ ! -f "$ITEMS_CACHE" ]; then
  echo "== $(date +%T) building $ITEMS_CACHE"
  "$PY" -I -u build/p78/ettin_items.py "$ITEMS_CACHE" 2>&1 | grep --line-buffered -v "$FILTER"
  [ -f "$ITEMS_CACHE" ] || { echo "== items failed"; exit 1; }
fi
export INIT="/Volumes/Samsung PSSD T9 Media/PodSkipper/p80/s1b.pt" CKPT="$SSD81/student.ckpt" CKPT_EVERY=500
OUTPT="$SSD81/student.pt"
LOG="$PWD/build/p81/student.log"
attempt=0
while [ ! -f "$OUTPT" ]; do
  attempt=$((attempt + 1))
  if [ $attempt -gt 4 ]; then echo "== $(date +%T) training failed 4 times — stopping (checkpoint kept: $CKPT)"; exit 1; fi
  echo "== $(date +%T) training student, attempt $attempt$([ -f "$CKPT" ] && echo ' (resuming from checkpoint)')"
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
echo "== $(date +%T) predicting the 313 benchmark episodes"
"$PY" -I -u build/p81/student_score.py "$OUTPT" 2>&1 | grep --line-buffered -v "$FILTER" || exit 1
rm -rf "$LOCK"
until grep -q "== grid-all done" build/p81/grid-all.log 2>/dev/null; do sleep 60; done
for tag in base "v81@LAB_LEADFLOOR=0.5" "v81@LAB_LEADFLOOR=0.5,LAB_SURE=0.9"; do for c in student student+v4; do
  "$PY" -I build/p81/evalv2.py cuts "$tag" $c || exit 1
done; done
echo "== $(date +%T) student done"
