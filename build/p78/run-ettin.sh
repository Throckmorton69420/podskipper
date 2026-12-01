#!/bin/zsh
# Pass 78: the pre-registered Pass 77 Track 2 run (build/p77/architecture-decision.md §4 + addendum — same corpus, recipe,
# hold-outs and scorer), made survivable on this 16 GiB Mac (build/p78/architecture-decision.md): fp16 autocast, padded
# shape buckets, MPS memory watermarks, a resumable checkpoint on the SSD every CKPT_EVERY steps, up to 3 automatic
# resumes after a crash, and a stall watchdog (no progress line for 40 min → kill training, resume from the checkpoint).
# Gemma never runs on this Mac (Ettin is a 68 M encoder). Holds build/p65/reader_run.lock.
#   start:  cd ~/Developer/podskipper && ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p78/ettin.log zsh build/p78/run-ettin.sh
#   watch:  grep "step\|==" build/p78/ettin.log | tail -3        result: build/p77/ettin/result.json
set -uo pipefail
cd /Users/shashankpandya/Developer/podskipper || exit 1
LOCK="$PWD/build/p65/reader_run.lock"
if ! mkdir "$LOCK" 2>/dev/null; then echo "== $(date +%T) lock held by $(cat "$LOCK/pid" 2>/dev/null) — not starting"; exit 1; fi
echo $$ > "$LOCK/pid"; echo "p78: Ettin-68M @2048 stage 1 (resumable)" > "$LOCK/what"
trap 'rm -rf "$LOCK"; kill $(jobs -p) 2>/dev/null' EXIT
PY="$HOME/Developer/pk-ml/bin/python"
P="$HOME/Developer/pk-data"
SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper/p78-ettin"
[ -d "$SSD" ] || { echo "== SSD folder missing ($SSD) — not starting"; exit 1; }
export HOLD_TEST=1 HOLD_MULTIGENRE=1 PU=1 PU_ANCHOR=0.1 WEAK_OVER_SHOW=1 WEAK_W=0.5 VECLIB_MAXIMUM_THREADS=1 HF_HUB_OFFLINE=1
export WEAK="$PWD/build/p73/weak/ends-agree.json,$PWD/build/p70/weak/patterns-agree.json"
export EXTERNAL="$P/sb58/episodes.json,$P/sb65/episodes.json,$P/sb66/episodes.json,$PWD/build/p69/weak/patterns-episodes.json"
export BACKBONE=jhu-clsp/ettin-encoder-68m MAXLEN=2048 BATCH=2 PRE_EPOCHS=1 SEEDS=13 LR=5e-5 HEAD_LR=1e-3
# Pass 78 survivability knobs (chosen by build/p78/probe-{A..F}.json → probe E): fp32 as pre-registered, exact banded local
# attention, two windows per optimiser step as one window x 2 accumulated micro-batches (BATCH=2 swapped), padded shape
# buckets, packed window cache (no corpus heap in the training process).
export BATCH=1 ACCUM=2 ATTN=${ATTN:-banded} AMP=${AMP:-0} TPAD=${TPAD:-256} ROWPAD=${ROWPAD:-64} BUCKET=${BUCKET:-8}
export EMPTY_CACHE=${EMPTY_CACHE:-50} GRAD_CKPT=${GRAD_CKPT:-0} LOG_EVERY=${LOG_EVERY:-100}
export ITEMS_CACHE="$SSD/items-2048.npz"
export CKPT="$SSD/stage1.ckpt" CKPT_EVERY=${CKPT_EVERY:-500}
export PYTORCH_MPS_HIGH_WATERMARK_RATIO=${PYTORCH_MPS_HIGH_WATERMARK_RATIO:-0.8} PYTORCH_MPS_LOW_WATERMARK_RATIO=${PYTORCH_MPS_LOW_WATERMARK_RATIO:-0.6}
O="build/p77/ettin"
mkdir -p "$O" build/p78/ettin
FILTER="Loading weights\|UNEXPECTED\|Notes\|^- \|Key \|^--\|head\.\|decoder\.\|LOAD REPORT\|^$"
echo "== $(date +%T) gate L (fail-closed)"
"$PY" -I -u Tools/DetectionLab/reader_distill.py leakcheck build/phone-1029/results.json > build/p78/ettin/leakcheck.txt 2>&1 \
  || { echo "== LEAK or error — aborted"; tail -n 20 build/p78/ettin/leakcheck.txt; exit 1; }
tail -n 13 build/p78/ettin/leakcheck.txt
if [ ! -f "$ITEMS_CACHE" ]; then
  echo "== $(date +%T) building the packed window cache"
  "$PY" -I -u build/p78/ettin_items.py "$ITEMS_CACHE" 2>&1 | grep -v "$FILTER" || exit 1
fi
LOG="$PWD/build/p78/ettin.log"
attempt=0
while [ ! -f "$O/stage1.pt" ]; do
  attempt=$((attempt + 1))
  if [ $attempt -gt 4 ]; then echo "== $(date +%T) training failed 4 times — stopping (checkpoint kept: $CKPT)"; exit 1; fi
  echo "== $(date +%T) training Ettin-68M stage 1, attempt $attempt$([ -f "$CKPT" ] && echo ' (resuming from checkpoint)')"
  "$PY" -I -u build/p78/ettin_train.py "$O/stage1.pt" > >(grep --line-buffered -v "$FILTER") 2>&1 &
  TRAIN=$!
  # stall watchdog: no new line in the log for 40 min (the Pass 77 failure mode) → stop this attempt, resume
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
echo "== $(date +%T) scoring (val-calibrated b_show, then clean + p67 once)"
"$PY" -I -u build/p77/ettin_score.py "$O/stage1.pt" 2>&1 | grep --line-buffered -v "$FILTER" || exit 1
echo "== $(date +%T) done: $O/result.json"
