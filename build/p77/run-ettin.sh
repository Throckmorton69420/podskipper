#!/bin/zsh
# Pass 77 Track 2 (pre-registered, build/p77/architecture-decision.md §4 + addendum): Ettin-68M stage-1 Reader at 2,048
# tokens over the Gate-L-checked corpus (minus Pass 76's 46 val shows), then val-calibrated scoring on both multi-genre
# benchmarks. Nothing ships from here; Resources/Detection is never touched. Gemma never runs on this Mac (Ettin is a
# 68 M encoder). One step at a time; holds build/p65/reader_run.lock; 12 h watchdog.
#   start:  cd ~/Developer/podskipper && ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p77/ettin.log zsh build/p77/run-ettin.sh
#   watch:  tail -f build/p77/ettin.log        result: build/p77/ettin/result.json
set -uo pipefail
cd /Users/shashankpandya/Developer/podskipper || exit 1
( sleep 43200; echo "== $(date +%T) 12 h cap reached — stopping"; pkill -TERM -P $$; kill -TERM $$ ) &
WATCHDOG=$!
LOCK="$PWD/build/p65/reader_run.lock"
if ! mkdir "$LOCK" 2>/dev/null; then echo "== $(date +%T) lock held by $(cat "$LOCK/pid" 2>/dev/null) — not starting"; kill "$WATCHDOG"; exit 1; fi
echo $$ > "$LOCK/pid"; echo "p77 track 2: Ettin-68M @2048 stage 1" > "$LOCK/what"
trap 'rm -rf "$LOCK"; kill "$WATCHDOG" 2>/dev/null' EXIT
PY="$HOME/Developer/pk-ml/bin/python"
P="$HOME/Developer/pk-data"
export HOLD_TEST=1 HOLD_MULTIGENRE=1 PU=1 PU_ANCHOR=0.1 WEAK_OVER_SHOW=1 WEAK_W=0.5 VECLIB_MAXIMUM_THREADS=1
export WEAK="$PWD/build/p73/weak/ends-agree.json,$PWD/build/p70/weak/patterns-agree.json"
export EXTERNAL="$P/sb58/episodes.json,$P/sb65/episodes.json,$P/sb66/episodes.json,$PWD/build/p69/weak/patterns-episodes.json"
export BACKBONE=jhu-clsp/ettin-encoder-68m MAXLEN=2048 BATCH=2 PRE_EPOCHS=1 SEEDS=13 LR=5e-5 HEAD_LR=1e-3
O="build/p77/ettin"
mkdir -p "$O"
FILTER="Loading weights\|UNEXPECTED\|Notes\|^- \|Key \|^--\|head\.\|decoder\.\|LOAD REPORT\|^$"
echo "== $(date +%T) gate L (fail-closed)"
"$PY" -I -u Tools/DetectionLab/reader_distill.py leakcheck build/phone-1029/results.json > "$O/leakcheck.txt" 2>&1 \
  || { echo "== LEAK or error — Track 2 aborted"; tail -n 20 "$O/leakcheck.txt"; exit 1; }
tail -n 13 "$O/leakcheck.txt"
if [ ! -f "$O/stage1.pt" ]; then
  echo "== $(date +%T) training Ettin-68M stage 1 (one epoch, ≈ 6.3 h est.)"
  "$PY" -I -u build/p77/ettin_train.py "$O/stage1.pt" 2>&1 | grep --line-buffered -v "$FILTER" || exit 1
fi
echo "== $(date +%T) scoring (val-calibrated b_show, then clean + p67 once)"
"$PY" -I -u build/p77/ettin_score.py "$O/stage1.pt" 2>&1 | grep --line-buffered -v "$FILTER" || exit 1
echo "== $(date +%T) done: $O/result.json"
