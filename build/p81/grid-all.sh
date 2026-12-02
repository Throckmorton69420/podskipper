#!/bin/zsh
# Eval-v2 grids, one queue (crash-fixed binaries): base = HEAD detector + the completeShortReads fix; v81 = Pass 81 detector.
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python
for tag in base "v81@LAB_LEADFLOOR=0.5" "v81@LAB_LEADFLOOR=0.5,LAB_SURE=0.9"; do
  for c in finalv4 w2b s1b; do $PY -I build/p81/evalv2.py cuts "$tag" $c || echo "== FAILED $tag $c"; done
done
echo "== grid-all done"
