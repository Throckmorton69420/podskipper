#!/bin/zsh
# Pass 91 stage 1b: build + leak-audit selection-6 (102,965 episodes plan.py SEL=selection-6.json left after stage 1)
# as shards 75… of 6,000 in plan order (build/p88/stage1/build-all.sh's steps), then send them to every Kaggle account
# as <owner>/p91-stage1b and touch build/p91/stage1b-built (build/p91/driver.py waits for it). Resumable.
#   python3 -I Tools/ReaderData/detach.py build/p91/logs/build-1b.log zsh build/p91/build-1b.sh
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; K=~/Developer/pk-ml/bin/kaggle; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; RAW="$SSD/data/pk-data/sporc66"
$PY -I -c "
import json; n = len(json.load(open('$RAW/selection-6.json')))
for i in range(0, n, 6000): print(75 + i // 6000, i, min(6000, n - i), sep='\t')" > build/p91/shards-1b.tsv || exit 1
echo "== $(wc -l < build/p91/shards-1b.tsv) shards $(date '+%m-%d %T')"
while IFS=$'\t' read -r g start n; do
  [ -f "$SSD/p88/kdata/new6-episodes-$g.json" ] && continue
  echo "== shard $g (plan $start+$n) $(date '+%m-%d %T')"
  MIN_SENTS=40 nice $PY -I -u Tools/ReaderData/sporc_scale.py build --selection selection-6.json --start $start --n $n --out episodes-6-$g.json || exit 1
  nice $PY -I -u build/p88/stage1/audit.py $g "$RAW/episodes-6-$g.json" 2>&1 | grep -vE "Warning|warn\(" || exit 1
  [ -f "$SSD/p88/kdata/new6-episodes-$g.json" ] && rm -f "$RAW/episodes-6-$g.json"
done < build/p91/shards-1b.tsv
for spec in "throck /Users/shashankpandya" "ionisger /Users/shashankpandya/.kaggle-b" "pandscar /Users/shashankpandya/.kaggle-c"; do
  o=${spec%% *}; h=${spec#* }; D="$SSD/p91/stage1b-$o"; mkdir -p "$D"
  while IFS=$'\t' read -r g start n; do ln -f "$SSD/p88/kdata/new6-episodes-$g.json" "$D/"; done < build/p91/shards-1b.tsv
  echo "{\"title\": \"p91-stage1b\", \"id\": \"$o/p91-stage1b\", \"licenses\": [{\"name\": \"CC0-1.0\"}]}" > "$D/dataset-metadata.json"
  echo "== upload $o/p91-stage1b $(date '+%m-%d %T')"; HOME=$h $K datasets create -p "$D" 2>&1 | tail -1
done
touch build/p91/stage1b-built; echo "== build-1b done $(date '+%m-%d %T')"
