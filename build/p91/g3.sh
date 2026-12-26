#!/bin/zsh
# Round 1 (25 Dec): a candidate through eval v9's cost path, as build/p89/pair-eval.sh did for the pair.
#   g3.sh grid <cand>   cut grid under the shipped decoder (v83b, b −2…+4) + its −1/+2 cuts under v83 (the pool's two tags)
#   g3.sh pool <cand>   its unjudged disputed regions → build/p84/pool.json + blind batches build/p84/adj/batchN.json
#   g3.sh cost <cand>   evalv9.py vs the T400+S3b pair → build/p84/decision-v9-<cand>.json  (after judging)
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; N=$2; [[ $N == *+* ]] && export P91_AVG=$N
export EVAL_THREADS=${EVAL_THREADS:-4}
case $1 in
grid)
  G=$($PY -c "g=[-2+0.25*i for i in range(25)];print(','.join(map(str,[-1.0,2.0]+g)))")   # the pool's two points first
  $PY -I build/p83/evalx.py cuts "v83@LAB_TAILFLOOR=0.3" "$N" -1.0,2.0 &&
  $PY -I build/p83/evalx.py cuts "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5" "$N" -1.0,2.0 && echo "== pool points $N done" &&
  $PY -I build/p83/evalx.py cuts "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5" "$N" $G && echo "== grid $N done $(date '+%m-%d %T')" || echo "== grid $N FAILED" ;;
pool)
  cp build/p84/pool.json build/p91/pool-before-$N.json
  $PY -I build/p84/pool_v9.py extend "$N" && echo "== pool $N done" || echo "== pool $N FAILED" ;;
cost)
  U=$(echo $N | tr a-z A-Z)B
  EXTRA_SYS="T400+S3BB,$U" EXTRA_REF="T400+S3BB" EVAL_GRID_MIN=-2 V9_SUFFIX=-$N $PY -I build/p84/evalv9.py && echo "== cost $N done" || echo "== cost $N FAILED" ;;
esac
