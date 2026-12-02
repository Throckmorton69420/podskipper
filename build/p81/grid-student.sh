#!/bin/zsh
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python
for tag in "v81b@LAB_LEADFLOOR=0.5,LAB_SURE=0.9,LAB_JOKELEN=90" base; do
  for c in student student+v4; do $PY -I build/p81/evalv2.py cuts "$tag" $c || echo "== FAILED $tag $c"; done
done
echo "== grid-student done"
