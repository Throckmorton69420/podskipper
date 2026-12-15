#!/bin/zsh
# Pass 89: S5a's new training windows (build/p89/S5-PLAN.md): stage-1 tranches 1–5 = shards 0–19 (~120 k episodes),
# built exactly as S4's t5 was (build/p87/after-label2.sh): per labelled shard, soft targets from the e150 + S3b
# log-average (build/p86/s5_prep.py soft) and Ettin-68M windows (build/p78/ettin_items.py, student env) →
# SSD p89/s5data/items-2048-t6-<g>.npz (~1.1 GB, ~3 min each). Waits for each shard's labels (Mac label-loop or a
# Kaggle lab6 slot: either writes done-<g> / labout/<owner>-<slot>), skips shards already built: resumable.
#
# Gated by the pre-registered teacher decision (build/p87/PREREG-t400.md §2). Pass 89e: T400's comparison picked
# t400+s3b (build/p89/RESULT-t400.md), labelled by build/p89/label-t400.sh (done-t400-<g>); TEACHER=e150+s3b is kept
# for the old labels. Each teacher's windows and SOFT files go to their own folders. Upload and training are separate
# (S4 gate first, then GPU/TPU time): this only builds the windows.
#   TEACHER=t400+s3b Tools/ReaderData/detach.py build/p89/logs/s5a-data.log zsh build/p89/s5a-data.sh [last shard]
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
case "${TEACHER:-}" in e150+s3b|t400+s3b) ;; *) echo "== TEACHER=${TEACHER:-unset}: e150+s3b or t400+s3b"; exit 2;; esac
G=${TEACHER%%+*}
LAST=${1:-19}
PY=~/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; LAB="$SSD/p88/labout"
Q="$SSD/p89"; SUF=$([ $G = e150 ] && echo "" || echo "-$G"); OUT="$Q/s5data$SUF"; SOFT6="$Q/soft-t6$SUF"
mkdir -p "$OUT" "$SOFT6"
source build/p81/student-env.sh; unset ITEMS_CACHE
labelled() {   # both teachers' log-probs for shard $1 are on the SSD
  [ $G = t400 ] && { [ -f "$LAB/mac/done-t400-$1" ]; return; }
  [ -f "$LAB/mac/done-$1" ] && return 0
  # A Kaggle lab6 slot's files (<slot>/<owner>/t6-<model>-<rank>-<part>.npz) are named by GPU, not by shard, and
  # downloaded only after its run ends; a run that hit STOP_H part-way leaves a shard short — s5_prep reports those
  # episodes as missing (they stay out of S5a). 95 % of the shard's episodes from both teachers will do.
  local K="$SSD/p88/kdata/new6-episodes-$1.json"
  $PY -I build/p89/have_labels.py "$LAB" e150 "$K" 0.95 >/dev/null && $PY -I build/p89/have_labels.py "$LAB" s3b "$K" 0.95 >/dev/null
}
for g in $(seq 0 $LAST); do
  [ -f "$OUT/items-2048-t6-$g.npz" ] && continue
  echo "== shard $g: waiting for labels $(date '+%m-%d %T')"
  until labelled $g; do sleep 600; done
  echo "== shard $g: soft + windows $(date '+%m-%d %T')"
  EP="$SSD/p88/kdata/new6-episodes-$g.json"
  $PY -I build/p86/s5_prep.py soft "$SOFT6" "$LAB/**/t6-$G-*.npz" "$LAB/**/t6-s3b-*.npz" "$EP" "P89 $TEACHER log-average" || exit 1
  SOFT="$SOFT6" EXTERNAL="$EP" $PY -I -u build/p78/ettin_items.py "$OUT/.items-2048-t6-$g.npz" || exit 1
  mv "$OUT/.items-2048-t6-$g.npz" "$OUT/items-2048-t6-$g.npz"
done
ls -la "$OUT"; du -sh "$OUT"
echo "== s5a-data done $(date)"
