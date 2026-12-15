#!/bin/zsh
# Pass 91: stage-1 teacher labels on the Mac's Neural Engine, nonstop: T400 (ne16v4.mlpackage, the G1-faithful NE
# package, exactly as build/p90/p1/g1.sh ran it) plus S3b (NE) where a shard lacks S3b's. Shard order: 0, then 74 down to 8 (Kaggle's lab8 sessions take shards upward; a ledger claim keeps them apart)
# in plan order; 0–7 go to Kaggle T4s (B: 3–6, C: 0 1 2 7; build/p91/push-label.sh). done-t400-<g> once both cover ≥ 99 %. Resumable (label_cm.py
# skips episodes it has written). One NE job set at a time; the Mac's GPU stays free for P7.
#   python3 -I Tools/ReaderData/detach.py build/p91/logs/label-ne.log zsh build/p91/label-ne.sh
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; LAB="$SSD/p88/labout"; OUT="$LAB/mac"
mkdir -p "$OUT" build/p91/logs
for g in 0 $(seq 74 -1 8); do
  [ -f "$OUT/done-t400-$g" ] && continue
  K="$SSD/p88/kdata/new6-episodes-$g.json"
  [ -f "$K" ] || { echo "== shard $g not built, skipped"; continue; }
  [ -f build/p88/stage1/ledger/l8-$g ] && continue          # a Kaggle lab8 session took it (build/p91/driver.py)
  echo "mac-t400 $(date '+%m-%d %T')" > build/p88/stage1/ledger/mac-t400-$g
  echo "== shard $g $(date '+%m-%d %T')"
  PKG=ne16v4.mlpackage $PY -I -u build/p88/stage1/label_cm.py "$OUT" t400 "$K" --cu CPU_AND_NE > build/p91/logs/label-ne-t400.log 2>&1 & T=$!
  S=""
  $PY -I build/p89/have_labels.py "$LAB" s3b "$K" >/dev/null || {
    $PY -I -u build/p88/stage1/label_cm.py "$OUT" s3b "$K" --cu CPU_AND_NE > build/p91/logs/label-ne-s3b.log 2>&1 & S=$!; }
  wait $T; rt=$?; rs=0; [ -n "$S" ] && { wait $S; rs=$?; }
  grep -hE " done |Error|Traceback" build/p91/logs/label-ne-t400.log build/p91/logs/label-ne-s3b.log 2>/dev/null | tail -3
  if $PY -I build/p89/have_labels.py "$LAB" t400 "$K" && $PY -I build/p89/have_labels.py "$LAB" s3b "$K"; then
    touch "$OUT/done-t400-$g"; echo "== shard $g labelled $(date '+%m-%d %T')"
  else
    echo "== shard $g short of labels (t400 $rt, s3b $rs) $(date '+%m-%d %T')"; [ $rt -ne 0 -a $rt -ne 145 ] && exit 1
  fi
done
echo "== label-ne done $(date)"
