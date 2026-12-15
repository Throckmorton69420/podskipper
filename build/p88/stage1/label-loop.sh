#!/bin/zsh
# Pass 88 stage 1: the Mac labels audited shards in plan order with Core ML (label_cm.py): e150 on the GPU and S3b on
# the Neural Engine at once, 1.44 s/ep for both (MPS label_mac.py: 2.68 s/ep on the same 30 eps; Core ML vs MPS max
# |Δp| 0.0046). LABELLER=mps falls back to label_mac.py. Shard-level
# ledger in build/p88/stage1/ledger/: claim-<g> = a Kaggle job took shard g (lab6 push), mac-<g> = the Mac is on it,
# done-<g> (in the label output folder) = labelled. The Mac skips claimed shards; Kaggle preparation (lab6.sh) skips
# shards the Mac has started. Waits for build-all.sh to write each shard. Resumable.
#   Tools/ReaderData/detach.py build/p88/logs/label-mac.log zsh build/p88/stage1/label-loop.sh
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u -o pipefail
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; OUT="$SSD/p88/labout/mac"; LG=build/p88/stage1/ledger
mkdir -p "$OUT" $LG
until [ -f build/p88/stage1/shards.tsv ]; do sleep 60; done
while IFS=$'\t' read -r g tr sh start n; do
  [ -f "$OUT/done-$g" ] && continue
  [ -f $LG/claim-$g ] && { echo "== shard $g claimed by $(cat $LG/claim-$g), skip"; continue; }
  until [ -f "$SSD/p88/kdata/new6-episodes-$g.json" ]; do sleep 120; done
  [ -f $LG/claim-$g ] && { echo "== shard $g claimed meanwhile, skip"; continue; }
  echo "mac $(date '+%m-%d %T')" > $LG/mac-$g
  echo "== label shard $g (tranche $tr) $(date)"
  K="$SSD/p88/kdata/new6-episodes-$g.json"
  if [ "${LABELLER:-coreml}" = mps ]; then
    $PY -I -u build/p88/stage1/label_mac.py "$OUT" "$K" 2>&1 | grep --line-buffered -E "00 |done|Error|error|device"
    [ ${pipestatus[1]} -eq 0 ] || { echo "== label_mac failed on shard $g"; exit 1; }
  else
    $PY -I -u build/p88/stage1/label_cm.py "$OUT" e150 "$K" > "build/p88/logs/label-cm-e150.log" 2>&1 & E=$!
    $PY -I -u build/p88/stage1/label_cm.py "$OUT" s3b "$K" > "build/p88/logs/label-cm-s3b.log" 2>&1 & S=$!
    wait $E; re=$?; wait $S; rs=$?
    # 145 = 128 + SIGSTOP (17 on macOS): a test run paused the labellers (build/p89/ui-one.sh, unit-full.sh) and zsh
    # keeps that status even after they carry on and finish (shard 1, 14 Dec). Then the labeller's own log decides.
    fin() { grep -q "^$1 done " "build/p88/logs/label-cm-$1.log" && ! grep -q Traceback "build/p88/logs/label-cm-$1.log"; }
    [ $re -eq 145 ] && fin e150 && re=0; [ $rs -eq 145 ] && fin s3b && rs=0
    grep -hE "done|Error|Traceback" build/p88/logs/label-cm-e150.log build/p88/logs/label-cm-s3b.log | tail -4
    [ $re -eq 0 ] && [ $rs -eq 0 ] || { echo "== label_cm failed on shard $g (e150 $re, s3b $rs)"; exit 1; }
  fi
  touch "$OUT/done-$g"
done < build/p88/stage1/shards.tsv
echo "== label-loop done $(date)"
