#!/bin/zsh
# Pass 91: training windows for every stage-1 shard the T400+S3b pair has labelled (Mac NE label-ne.sh, B's lab7,
# any later labeller), built as labels land: soft targets = the pair's log-average (build/p86/s5_prep.py soft) and
# windows in the student env (build/p78/ettin_items.py) → SSD p91/items/items-2048-t6-<g>.npz, exactly S5a's recipe
# (build/p89/s5a-data.sh) with the pair as teacher, on the full t6-episodes-<g>.json records (new6 = their k+sents). A shard counts as labelled when both cover ≥ 99 % of it.
# Loops every 20 min until every shard is built; resumable.
#   python3 -I Tools/ReaderData/detach.py build/p91/logs/r1-data.log zsh build/p91/r1-data.sh
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; LAB="$SSD/p88/labout"
OUT="$SSD/p91/items"; SOFT="$SSD/p91/soft-t6-t400"; mkdir -p "$OUT" "$SOFT"
source build/p81/student-env.sh; unset ITEMS_CACHE
while true; do
  left=0
  for g in $(seq 0 74); do
    [ -f "$OUT/items-2048-t6-$g.npz" ] && continue
    left=$((left + 1))
    K="$SSD/p88/kdata/new6-episodes-$g.json"; EP="$SSD/p88/t6/t6-episodes-$g.json"   # same episodes; t6 has guids
    [ -f "$K" -a -f "$EP" ] || continue
    $PY -I build/p89/have_labels.py "$LAB" t400 "$K" >/dev/null && $PY -I build/p89/have_labels.py "$LAB" s3b "$K" >/dev/null || continue
    echo "== shard $g: soft + windows $(date '+%m-%d %T')"
    $PY -I build/p86/s5_prep.py soft "$SOFT" "$LAB/**/t6-t400-*.npz" "$LAB/**/t6-s3b-*.npz" "$EP" "P91 T400+S3b log-average" || exit 1
    SOFT="$SOFT" EXTERNAL="$EP" $PY -I -u build/p78/ettin_items.py "$OUT/.items-2048-t6-$g.npz" || exit 1
    mv "$OUT/.items-2048-t6-$g.npz" "$OUT/items-2048-t6-$g.npz"
    echo "== shard $g built $(date '+%m-%d %T')"; left=$((left - 1))
  done
  [ $left -eq 0 ] && break
  sleep 1200
done
echo "== r1-data done $(date)"
