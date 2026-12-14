#!/bin/zsh
# Pass 88 stage 1: build + leak-audit EVERY selection-5 shard (69 × ≤ 6,000 episodes, 21 tranches) on the Mac's CPU.
# Shard g = (tranche, shard) in plan order. Skips shards already audited, so a rerun resumes. Raw builds are deleted once
# audited (the audited copies are SSD p88/t6 + p88/kdata). Run detached:
#   Tools/ReaderData/detach.py build/p88/logs/build-all.log zsh build/p88/stage1/build-all.sh
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; RAW="$SSD/data/pk-data/sporc66"
$PY -I - <<'PY' > build/p88/stage1/shards.tsv || exit 1
import json, itertools
plan = json.load(open("/Volumes/Samsung PSSD T9 Media/PodSkipper/data/pk-data/sporc66/selection-5.json"))
i = 0
for g, (key, grp) in enumerate(itertools.groupby(plan, key=lambda e: (e["tranche"], e["shard"]))):
    n = len(list(grp)); print(g, key[0], key[1], i, n, sep="\t"); i += n
PY
echo "== $(wc -l < build/p88/stage1/shards.tsv) shards $(date)"
while IFS=$'\t' read -r g tr sh start n; do
  [ -f "$SSD/p88/kdata/new6-episodes-$g.json" ] && continue
  echo "== shard $g (tranche $tr.$sh, plan $start+$n) $(date)"
  nice $PY -I -u Tools/ReaderData/sporc_scale.py build --selection selection-5.json --start $start --n $n --out episodes-5-$g.json || exit 1
  nice $PY -I -u build/p88/stage1/audit.py $g "$RAW/episodes-5-$g.json" 2>&1 | grep -vE "Warning|warn\(" || exit 1
  [ -f "$SSD/p88/kdata/new6-episodes-$g.json" ] && rm -f "$RAW/episodes-5-$g.json"
done < build/p88/stage1/shards.tsv
echo "== build-all done $(date)"
