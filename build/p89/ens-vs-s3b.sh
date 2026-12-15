#!/bin/zsh
# Pass 89e: after gate 1 — the best measured scorer is the t400+s3b pair (PR 99.496). Distilling it into 68M (S4's
# route) lost more than its lead, so the remaining route to its separation is running T400 next to S3b on the device.
# Measure that pair (and T400 alone) against the shipped S3b on eval v9, same instrument as gate 1.
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python
echo "== ens start $(date '+%T')"
NBOOT=2000 OUT=build/p89/diag-ens-vs-s3b.json $PY -I -u build/p85/diag.py s3b t400+s3b t400 || { echo "== diag FAILED"; exit 1; }
echo "== ens diag done $(date '+%T')"
