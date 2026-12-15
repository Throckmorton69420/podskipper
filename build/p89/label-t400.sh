#!/bin/zsh
# Pass 89e: stage-1 labels for S5a with the decided teacher, T400 + S3b (build/p89/RESULT-t400.md, PREREG-t400 §2):
# T400 on the Mac's GPU (Core ML band package, build/p89/t400-coreml.sh) for shards 0…LAST in plan order, and S3b on the
# Neural Engine at the same time for any shard whose S3b labels aren't already on the SSD (the Mac's or a Kaggle slot's;
# build/p89/have_labels.py). done-t400-<g> once both cover ≥ 99 % of the shard. Resumable (label_cm.py skips episodes
# it has already written).
# Start only after S4 clears S5-PLAN gate 1 and t400-coreml.sh's parity passes, and after stopping label-loop.sh
# (e150 + S3b): one GPU, one Neural Engine.
#   python3 -I Tools/ReaderData/detach.py build/p89/logs/label-t400.log zsh build/p89/label-t400.sh [last shard, 19]
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
LAST=${1:-19}
PY=~/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; LAB="$SSD/p88/labout"; OUT="$LAB/mac"
LG=build/p88/stage1/ledger; mkdir -p "$OUT" $LG build/p89/logs
[ -d "$SSD/p88/ane/t400/fp16band.mlpackage" ] || { echo "== no T400 package: run build/p89/t400-coreml.sh first"; exit 2; }
# 145 = 128 + SIGSTOP: a test run paused the labeller (ui-one.sh, unit-full.sh); then its own log decides.
fin() { grep -q "^$1 done " "build/p89/logs/label-t400-$1.log" && ! grep -q Traceback "build/p89/logs/label-t400-$1.log"; }
for g in $(seq 0 $LAST); do
  [ -f "$OUT/done-t400-$g" ] && continue
  K="$SSD/p88/kdata/new6-episodes-$g.json"
  until [ -f "$K" ]; do sleep 120; done
  echo "mac-t400 $(date '+%m-%d %T')" > $LG/mac-t400-$g
  echo "== shard $g $(date '+%m-%d %T')"
  $PY -I -u build/p88/stage1/label_cm.py "$OUT" t400 "$K" > build/p89/logs/label-t400-t400.log 2>&1 & T=$!
  S=""
  if ! $PY -I build/p89/have_labels.py "$LAB" s3b "$K"; then
    $PY -I -u build/p88/stage1/label_cm.py "$OUT" s3b "$K" > build/p89/logs/label-t400-s3b.log 2>&1 & S=$!
  fi
  wait $T; rt=$?; rs=0
  [ -n "$S" ] && { wait $S; rs=$?; [ $rs -eq 145 ] && fin s3b && rs=0; }
  [ $rt -eq 145 ] && fin t400 && rt=0
  grep -hE " done |Error|Traceback" build/p89/logs/label-t400-t400.log build/p89/logs/label-t400-s3b.log 2>/dev/null | tail -3
  [ $rt -eq 0 ] && [ $rs -eq 0 ] || { echo "== labelling failed on shard $g (t400 $rt, s3b $rs)"; exit 1; }
  $PY -I build/p89/have_labels.py "$LAB" t400 "$K" && $PY -I build/p89/have_labels.py "$LAB" s3b "$K" \
    || { echo "== shard $g is short of labels"; exit 1; }
  touch "$OUT/done-t400-$g"
done
echo "== label-t400 done $(date)"
