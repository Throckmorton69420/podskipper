#!/bin/zsh
# Pass 88: convert + time Ettin 150M and 400M (base weights: latency/memory proxy; agreement vs their own fp32 forward).
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python
for s in 150m 400m; do
  echo "== convert $s $(date)"; $PY -I build/p88/ane/bench.py convert $s 2>&1 | grep -E "^$s|Error|error|Killed" || exit 1
done
echo "== bench $(date)"; $PY -I build/p88/ane/bench.py all 150m 400m 2>&1 | grep -E "^\{|missing|Error"
mv build/p88/ane/bench.json build/p88/ane/bench-big.json; echo "== bench-big done $(date)"
