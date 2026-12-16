#!/bin/zsh
# Pass 91: training windows for every stage-1/1b shard once labelled (build/p91/prep.py: pair where T400 read the episode,
# one S3b-labelled stretch otherwise) (Mac NE label-ne.sh, B's lab7,
# any later labeller), built as labels land: soft targets = the pair's log-average (build/p86/s5_prep.py soft) and
# windows in the student env (build/p78/ettin_items.py) → SSD p91/items/items-2048-t6-<g>.npz, exactly S5a's recipe
# (build/p89/s5a-data.sh) with the pair as teacher, on the full t6-episodes-<g>.json records (new6 = their k+sents). A shard counts as labelled when both cover ≥ 99 % of it.
# Loops every 20 min until every shard is built; resumable.
#   python3 -I Tools/ReaderData/detach.py build/p91/logs/r1-data.log zsh build/p91/r1-data.sh
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
source build/p81/student-env.sh; unset ITEMS_CACHE      # first: it sets SSD (→ p80), SOFT and EXTERNAL for its own use
PY=~/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; LAB="$SSD/p88/labout"
OUT="$SSD/p91/items"; P91SOFT="$SSD/p91/soft-t6-t400"; mkdir -p "$OUT" "$P91SOFT" "$SSD/p91/prep"
while true; do
  left=0
  for g in $(seq 0 299); do
    K="$SSD/p88/kdata/new6-episodes-$g.json"; EP="$SSD/p88/t6/t6-episodes-$g.json"   # same episodes; t6 has guids
    [ -f "$K" -a -f "$EP" ] || continue                                                # stage 1: 0–74, stage 1b: 75…
    [ -f "$OUT/items-2048-t6-$g.npz" ] && continue
    left=$((left + 1))
    [ -f "$LAB/ready-$g" ] || continue      # build/p91/driver.py marks a shard labelled (lab8 screen done, Mac or lab7 T400 in full)
    echo "== shard $g: soft + windows $(date '+%m-%d %T')"
    $PY -I build/p91/prep.py "$EP" "$LAB" "$P91SOFT" "$SSD/p91/prep/eps-$g.json" || exit 1
    SOFT="$P91SOFT" EXTERNAL="$SSD/p91/prep/eps-$g.json" $PY -I -u build/p78/ettin_items.py "$OUT/.items-2048-t6-$g.npz" || exit 1
    mv "$OUT/.items-2048-t6-$g.npz" "$OUT/items-2048-t6-$g.npz"
    echo "== shard $g built $(date '+%m-%d %T')"; left=$((left - 1))
  done
  [ $left -eq 0 -a -f build/p91/stage1b-built ] && break
  sleep 1200
done
echo "== r1-data done $(date)"
