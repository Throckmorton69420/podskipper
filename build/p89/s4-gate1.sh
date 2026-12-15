#!/bin/zsh
# Pass 89e: S5-PLAN gate 1 — S4 vs S3b on eval v9 (diag.py: PR-AUC, Sens@Spec99.8, show-cluster bootstrap 2000).
# Proceed to S5 unless ΔPR-AUC(S4 − S3b)'s CI lower bound < −0.05. Then the same with the most influential show
# dropped (S5-PLAN's primary-measure check, reported).
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python
echo "== gate1 start $(date '+%T')"
NBOOT=2000 OUT=build/p89/diag-s4-vs-s3b.json $PY -I -u build/p85/diag.py s3b s4 || { echo "== diag FAILED"; exit 1; }
echo "== gate1 diag done $(date '+%T')"
