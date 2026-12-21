#!/bin/zsh
# Pass 92: wait for the three p92-q4-think sessions (leftover ~1 h each), fetch their outputs, release the driver holds.
cd /Users/shashankpandya/Developer/podskipper || exit 1
K=~/Developer/pk-ml/bin/kaggle; OUT="/Volumes/Samsung PSSD T9 Media/PodSkipper/p92/q4think"; ts() { date '+%m-%d %T'; }
typeset -A H; H=(A /Users/shashankpandya B /Users/shashankpandya/.kaggle-b C /Users/shashankpandya/.kaggle-c)
typeset -A O; O=(A throck B ionisger C pandscar)
left=(A B C); t0=$(date +%s)
while (( ${#left} )) && (( $(date +%s) - t0 < 3*3600 )); do
  sleep 300; still=()
  for a in $left; do s=$(HOME=$H[$a] $K kernels status $O[$a]/p92-q4-think 2>&1)
    if [[ "$s" == *RUNNING* || "$s" == *QUEUED* ]]; then still+=$a; continue; fi
    echo "$(ts) $a: ${s:0:120}"; mkdir -p "$OUT/$a"; HOME=$H[$a] $K kernels output $O[$a]/p92-q4-think -p "$OUT/$a" 2>&1 | tail -1
    rm -f build/p91/hold-$a; done
  left=($still); done
rm -f build/p91/hold-A build/p91/hold-B build/p91/hold-C
echo "== q4think collected $(ts) (left: $left)"
