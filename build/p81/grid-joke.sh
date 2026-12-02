#!/bin/zsh
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python
T="v81b@LAB_LEADFLOOR=0.5,LAB_SURE=0.9,LAB_JOKELEN=90"
until grep -q "== grid-all done" build/p81/grid-all.log 2>/dev/null; do sleep 60; done
for c in w2b finalv4 s1b; do $PY -I build/p81/evalv2.py cuts "$T" $c || echo "== FAILED $T $c"; done
echo "== grid-joke base readers done"
until grep -q "== .* student done" build/p81/student.log 2>/dev/null; do sleep 120; done
for c in student student+v4; do $PY -I build/p81/evalv2.py cuts "$T" $c || echo "== FAILED $T $c"; done
echo "== grid-joke done"
