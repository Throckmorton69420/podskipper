#!/bin/zsh
cd /Users/shashankpandya/Developer/podskipper || exit 1
for c in finalv4 w2b s1b; do ~/Developer/pk-ml/bin/python -I build/p81/evalv2.py cuts head $c || exit 1; done
echo "== grid-base done"
