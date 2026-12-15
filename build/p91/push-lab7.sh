#!/bin/zsh
# Pass 91: B's last GPU hours this week → T400 labels for stage-1 shards 3–6 (S3b's exist). Upload, wait ready, size
# STOP_H to B's remaining quota, push ionisger/p91-lab7, follow it, put its output in SSD p88/labout/b7.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
K=~/Developer/pk-ml/bin/kaggle; export HOME=~/.kaggle-b; S="/Volumes/Samsung PSSD T9 Media/PodSkipper"
echo "== upload $(date '+%m-%d %T')"
$K datasets create -p "$S/p91/l7data-b" 2>&1 | tail -2
until $K datasets status ionisger/p91-l7data-b 2>&1 | grep -q ready; do sleep 60; done
echo "== data ready $(date '+%m-%d %T')"
left=$($K quota 2>&1 | awk '$1=="GPU"{print $3}' | tr -d h)
stop=$(python3 -c "print(round(max(1.0, float('$left') - 0.7), 2))")
W=build/p91/kaggle/lab7/push; rm -rf $W; mkdir -p $W; cp build/p91/kaggle/lab7/kernel-metadata.json $W/
{ echo "import os; os.environ.setdefault('STOP_H', '$stop')"; cat build/p91/kaggle/lab7/lab7.py; } > $W/lab7.py
echo "== push (GPU left ${left} h, STOP_H $stop) $(date '+%m-%d %T')"
$K kernels push -p $W 2>&1 | tail -1
sleep 120
while true; do
  st=$($K kernels status ionisger/p91-lab7 2>&1 | tail -1)
  case "$st" in *COMPLETE*|*ERROR*|*CANCEL*) break;; esac
  sleep 600
done
echo "== lab7 $st $(date '+%m-%d %T')"
mkdir -p "$S/p88/labout/b7/ionisger"; $K kernels output ionisger/p91-lab7 -p "$S/p88/labout/b7/ionisger" 2>&1 | tail -1
for g in 3 4 5 6; do ~/Developer/pk-ml/bin/python -I build/p89/have_labels.py "$S/p88/labout" t400 "$S/p88/kdata/new6-episodes-$g.json" 0; done
echo "== lab7 done $(date '+%m-%d %T')"
