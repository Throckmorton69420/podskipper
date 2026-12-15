#!/bin/zsh
# Pass 90 P3: upload the DAPT probe bucket (2.4 GB, 4 shards) as a PRIVATE dataset to both Kaggle accounts.
K=~/Developer/pk-ml/bin/kaggle
echo "== upload A $(date '+%T')"; $K datasets create -p "/Volumes/Samsung PSSD T9 Media/PodSkipper/p90/kaggle-dapt-a" -q 2>&1 | tail -2
echo "== upload B $(date '+%T')"; HOME=~/.kaggle-b $K datasets create -p "/Volumes/Samsung PSSD T9 Media/PodSkipper/p90/kaggle-dapt-a-b" -q 2>&1 | tail -2
echo "== upload done $(date '+%T')"
