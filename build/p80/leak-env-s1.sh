#!/bin/zsh
# Pass 80: the exact corpus env of build/p77/ettin/stage1.pt (P78 run-ettin.sh), for the fail-closed leakcheck before W1.
cd /Users/shashankpandya/Developer/podskipper || exit 1
P="$HOME/Developer/pk-data"
export HOLD_TEST=1 HOLD_MULTIGENRE=1 PU=1 PU_ANCHOR=0.1 WEAK_OVER_SHOW=1 WEAK_W=0.5 VECLIB_MAXIMUM_THREADS=1 HF_HUB_OFFLINE=1
export WEAK="$PWD/build/p73/weak/ends-agree.json,$PWD/build/p70/weak/patterns-agree.json"
export EXTERNAL="$P/sb58/episodes.json,$P/sb65/episodes.json,$P/sb66/episodes.json,$PWD/build/p69/weak/patterns-episodes.json"
export BACKBONE=jhu-clsp/ettin-encoder-68m MAXLEN=2048
exec "$HOME/Developer/pk-ml/bin/python" -I -u Tools/DetectionLab/reader_distill.py leakcheck build/phone-1029/results.json
