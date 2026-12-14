#!/bin/zsh
# Pass 88: mirror S4's B-only inputs to account A (no GPU quota), so S4 can run on whichever account starts.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
K=~/Developer/pk-ml/bin/kaggle; P="/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/kaggle"
for d in a-s3bdata a-s4data; do
  echo "== upload $d $(date)"; HOME=/Users/shashankpandya $K datasets create -p "$P/$d" -q 2>&1 | tail -2
done
for s in p85-s3b-data p86-s4-data; do
  for i in $(seq 1 90); do st=$(HOME=/Users/shashankpandya $K datasets status throck/$s 2>&1 | tail -1); [[ "$st" == *ready* ]] && break; sleep 60; done
  echo "throck/$s: $st $(date)"
done
echo "== upload-s4-to-a done $(date)"
