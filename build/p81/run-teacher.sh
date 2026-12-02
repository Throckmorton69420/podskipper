#!/bin/zsh
# Pass 81: W2b teacher over 6,000 sporc66 episodes (one per show). Ettin S1b on MPS (forward) while the finalv4 pair runs
# on CPU (reverse); after Ettin the pair finishes forward on MPS; then combine → SSD p81/soft/. Resumable: rerun.
#   start: ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p81/teacher.log zsh build/p81/run-teacher.sh
set -uo pipefail
cd /Users/shashankpandya/Developer/podskipper || exit 1
LOCK="$PWD/build/p65/reader_run.lock"
if ! mkdir "$LOCK" 2>/dev/null; then echo "== $(date +%T) lock held by $(cat "$LOCK/pid" 2>/dev/null) — not starting"; exit 1; fi
echo $$ > "$LOCK/pid"; echo "p81: W2b teacher over sporc66" > "$LOCK/what"
trap 'rm -rf "$LOCK"; kill $(jobs -p) 2>/dev/null' EXIT
PY="$HOME/Developer/pk-ml/bin/python"
export HF_HUB_OFFLINE=1 PYTORCH_MPS_HIGH_WATERMARK_RATIO=0.7 PYTORCH_MPS_LOW_WATERMARK_RATIO=0.5
N=6000
F="Loading\|UNEXPECTED\|^-\|Key \|Notes\|LOAD\|^$"
TEACHER_CPU=1 TEACHER_REVERSE=1 OMP_NUM_THREADS=3 "$PY" -I -u build/p81/teacher.py pair $N 2>&1 | grep --line-buffered -v "$F" | sed -u 's/^/[pair-cpu] /' &
CPU=$!
BACKBONE=jhu-clsp/ettin-encoder-68m MAXLEN=2048 ATTN=banded "$PY" -I -u build/p81/teacher.py ettin $N 2>&1 | grep --line-buffered -v "$F" || exit 1
echo "== $(date +%T) ettin done; pair forward on MPS"
"$PY" -I -u build/p81/teacher.py pair $N 2>&1 | grep --line-buffered -v "$F"
kill $CPU 2>/dev/null; wait $CPU 2>/dev/null
"$PY" -I -u build/p81/teacher.py pair $N 2>&1 | grep --line-buffered -v "$F"
"$PY" -I -u build/p81/teacher.py combine || exit 1
echo "== $(date +%T) teacher done"
