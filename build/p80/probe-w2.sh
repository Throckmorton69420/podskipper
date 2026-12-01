#!/bin/zsh
# Pass 80: the pre-launch probe — Wave 2's exact env + INIT, PROBE=60 optimiser steps over the real shuffled windows,
# swap/process/step-time rows (build/p78/ettin_probe.py, unchanged) → build/p80/probe-w2.{log,json}. Own checkpoint path.
cd /Users/shashankpandya/Developer/podskipper || exit 1
LOCK="$PWD/build/p65/reader_run.lock"
if ! mkdir "$LOCK" 2>/dev/null; then echo "lock held by $(cat "$LOCK/pid" 2>/dev/null) — not starting"; exit 1; fi
echo $$ > "$LOCK/pid"; echo "p80 W2 probe" > "$LOCK/what"
trap 'rm -rf "$LOCK"' EXIT
export LOG_EVERY=10
source build/p80/w2-env.sh
export INIT="$PWD/build/p77/ettin/stage1.pt" PROBE=60 CKPT="$SSD/probe.ckpt" CKPT_EVERY=30
rm -f "$CKPT"
"$HOME/Developer/pk-ml/bin/python" -I -u build/p78/ettin_probe.py build/p80/probe-w2.json 2>&1 \
  | grep --line-buffered -v "Loading weights\|UNEXPECTED\|Notes\|^- \|Key \|^--\|head\.\|decoder\.\|LOAD REPORT\|^$" \
  | tee build/p80/probe-w2.log
rm -f "$CKPT"
