#!/bin/zsh
# Pass 90 P5: the 408,889 audited stage-1 episodes (build/p88/stage1, 75 shards) to account A, for TPU labelling.
~/Developer/pk-ml/bin/kaggle datasets create -p "/Volumes/Samsung PSSD T9 Media/PodSkipper/p90/kaggle-stage1-a" 2>&1 | tail -3
echo "== upload done $(date)"
