#!/bin/zsh
# Pass 91: one account's GPU hours → T400 labels for the stage-1 shards given (their S3b labels must exist): dataset
# <owner>/p91-l7data-<tag> (shards + t400.pt + tagger86.py), kernel <owner>/p91-lab7-<tag> (lab7.py, STOP_H sized to the
# account's remaining quota), followed to the end; output → SSD p88/labout/<tag>/<owner>.
#   push-label.sh <owner> <home> <tag> <shard>…     e.g. push-label.sh pandscar ~/.kaggle-c c 1 2 7
# The quota (STOP_H) is read again right before each push attempt.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
K=/Users/shashankpandya/Developer/pk-ml/bin/kaggle; PY=/Users/shashankpandya/Developer/pk-ml/bin/python
OWN=$1; export HOME=$2; TAG=$3; shift 3
S="/Volumes/Samsung PSSD T9 Media/PodSkipper"; D="$S/p91/l7data-$TAG"
mkdir -p "$D"; for g in "$@"; do ln -f "$S/p88/kdata/new6-episodes-$g.json" "$D/"; done
ln -f "$S/p85/t400out/throck/t400.pt" "$D/t400.pt"; ln -f "$S/p86/lab5a/tagger86.py" "$D/tagger86.py"
echo "{\"title\": \"p91-l7data-$TAG\", \"id\": \"$OWN/p91-l7data-$TAG\", \"licenses\": [{\"name\": \"CC0-1.0\"}]}" > "$D/dataset-metadata.json"
echo "== upload shards $* $(date '+%m-%d %T')"
$K datasets create -p "$D" 2>&1 | tail -2
until $K datasets status $OWN/p91-l7data-$TAG 2>&1 | grep -q ready; do sleep 60; done
echo "== data ready $(date '+%m-%d %T')"
left=$($K quota 2>&1 | awk '$1=="GPU"{print $3}' | tr -d h)
stop=$(python3 -c "print(round(max(1.0, min(11.3, float('$left') - 0.7)), 2))")
W=build/p91/kaggle/lab7/push-$TAG; rm -rf $W; mkdir -p $W
sed "s#ionisger/p91-lab7#$OWN/p91-lab7-$TAG#; s#ionisger/p91-l7data-b#$OWN/p91-l7data-$TAG#; s#\"p91-lab7\"#\"p91-lab7-$TAG\"#" build/p91/kaggle/lab7/kernel-metadata.json > $W/kernel-metadata.json
{ echo "import os; os.environ.setdefault('STOP_H', '$stop')"; cat build/p91/kaggle/lab7/lab7.py; } > $W/lab7.py
echo "== push $OWN/p91-lab7-$TAG (GPU left ${left} h, STOP_H $stop) $(date '+%m-%d %T')"
# a new account may not run notebooks for a while ("too new"): retry every 30 min
until left=$($K quota 2>&1 | awk '$1=="GPU"{print $3}' | tr -d h); stop=$(python3 -c "print(round(max(1.0, min(11.3, float('$left') - 0.7)), 2))"); \
      { echo "import os; os.environ.setdefault('STOP_H', '$stop')"; cat build/p91/kaggle/lab7/lab7.py; } > $W/lab7.py; \
      out=$($K kernels push -p $W 2>&1); echo "$out" | tail -1; echo "$out" | grep -q "successfully pushed"; do
  echo "$out" | grep -qi "too new" || { echo "== push failed"; exit 1; }; sleep 1800
done
sleep 120
while true; do
  st=$($K kernels status $OWN/p91-lab7-$TAG 2>&1 | tail -1)
  case "$st" in *COMPLETE*|*ERROR*|*CANCEL*) break;; esac
  sleep 600
done
echo "== lab7-$TAG $st $(date '+%m-%d %T')"
mkdir -p "$S/p88/labout/$TAG/$OWN"; $K kernels output $OWN/p91-lab7-$TAG -p "$S/p88/labout/$TAG/$OWN" 2>&1 | tail -1
for g in "$@"; do $PY -I build/p89/have_labels.py "$S/p88/labout" t400 "$S/p88/kdata/new6-episodes-$g.json" 0; done
echo "== lab7-$TAG done $(date '+%m-%d %T')"
