#!/bin/zsh
# Pass 78: one realistic Ettin-68M probe with the exact Pass 77 corpus env; probe knobs come from the caller's env.
#   zsh build/p78/run-probe.sh <tag>      → build/p78/probe-<tag>.{log,json}
set -uo pipefail
cd /Users/shashankpandya/Developer/podskipper || exit 1
LOCK="$PWD/build/p65/reader_run.lock"
if ! mkdir "$LOCK" 2>/dev/null; then echo "lock held by $(cat "$LOCK/pid" 2>/dev/null) — not starting"; exit 1; fi
echo $$ > "$LOCK/pid"; echo "p78 Ettin probe $1" > "$LOCK/what"
trap 'rm -rf "$LOCK"' EXIT
P="$HOME/Developer/pk-data"
export HOLD_TEST=1 HOLD_MULTIGENRE=1 PU=1 PU_ANCHOR=0.1 WEAK_OVER_SHOW=1 WEAK_W=0.5 VECLIB_MAXIMUM_THREADS=1 HF_HUB_OFFLINE=1
export WEAK="$PWD/build/p73/weak/ends-agree.json,$PWD/build/p70/weak/patterns-agree.json"
export EXTERNAL="$P/sb58/episodes.json,$P/sb65/episodes.json,$P/sb66/episodes.json,$PWD/build/p69/weak/patterns-episodes.json"
export BACKBONE=jhu-clsp/ettin-encoder-68m MAXLEN=${MAXLEN:-2048} BATCH=${BATCH:-2} PRE_EPOCHS=1 SEEDS=13 LR=5e-5 HEAD_LR=1e-3
export PROBE=${PROBE:-100} LOG_EVERY=${LOG_EVERY:-10}
"$HOME/Developer/pk-ml/bin/python" -I -u build/p78/ettin_probe.py "build/p78/probe-$1.json" 2>&1 \
  | grep --line-buffered -v "Loading weights\|UNEXPECTED\|Notes\|^- \|Key \|^--\|head\.\|decoder\.\|LOAD REPORT\|^$" \
  | tee "build/p78/probe-$1.log"
