#!/bin/zsh
# Pass 89e: the T400+S3b pair (best separation measured: ΔPR +0.070 [0.034, 0.123] vs S3b) through eval v9's cost
# path, as cand-eval.sh does for a single reader: cut grid under the shipped decoder (v83b, b −2…+4), its b −1/+2 cuts
# under v83 too (the pool's two tags), then its new disputed regions into the adjudication pool as blind batches.
# Judging those batches (rubric build/p84/adj/RUBRIC.md) comes before `evalv9.py` is read for the pair.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; N="t400+s3b"
until grep -q "== mini-once done" build/p89/logs/mini-once.log 2>/dev/null; do sleep 10; done
echo "== pair grid start $(date '+%T')"
G=$($PY -c "print(','.join(str(-2+0.25*i) for i in range(25)))")
EVAL_THREADS=7 $PY -I build/p83/evalx.py cuts "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5" "$N" $G || { echo "== grid FAILED"; exit 1; }
echo "== grid done v83b $(date '+%T')"
EVAL_THREADS=7 $PY -I build/p83/evalx.py cuts "v83@LAB_TAILFLOOR=0.3" "$N" -1.0,2.0 || { echo "== grid FAILED v83"; exit 1; }
echo "== grid done v83 $(date '+%T')"
cp build/p84/pool.json build/p89/pool-before-pair.json
$PY -I build/p84/pool_v9.py extend "$N" || { echo "== pool FAILED"; exit 1; }
echo "== pair pool done $(date '+%T')"
