#!/bin/zsh
# Pass 92: the tail of q4-r2.sh after its 19 Dec stop (the 240 new episodes had no tx files; written 20 Dec from subset-400).
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; Q=build/p90/q4; ts() { date '+%m-%d %T'; }
export P7_SUBSET=$PWD/$Q/subset-400.json
$PY -u build/p90/p7/score.py check q4-35b && $PY -u build/p90/p7/score.py pool q4-35b && $PY -u $Q/fuse.py cuts q4-35b && $PY -u $Q/fuse.py pool q4-35b && echo "== q4-r2 ready to judge $(ts)" || echo "== q4-r2b FAILED $(ts)"
