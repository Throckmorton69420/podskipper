#!/bin/zsh
# The quiet-gap rule on eval v9: lab build v98 with the limit off (0) and on (20), pair at +0.25 and S3b at 0.00.
cd /Users/shashankpandya/Developer/podskipper; PY=~/Developer/pk-ml/bin/python; export EVAL_THREADS=4; T="v98@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5,LAB_QUIETGAP"
for g in 0 20; do P91_AVG=t400+s3b $PY -I build/p83/evalx.py cuts "$T=$g" t400+s3b 0.25 && $PY -I build/p83/evalx.py cuts "$T=$g" s3b 0.0 || { echo "== quiet eval FAILED"; exit 1; }; done; echo "== quiet eval done $(date +%T)"
