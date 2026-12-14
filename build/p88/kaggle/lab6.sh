#!/bin/zsh
# Pass 88 stage 1: one Kaggle account labels the next 4 unlabelled selection-5 shards (e150 + S3b, lab6.py = lab5.py
# on new6 shards; 2×T4, ~1.5 s/ep per GPU ⇒ ~24k episodes in ~5.5 h). Claims shards in build/p88/stage1/ledger so the
# Mac's label-loop.sh skips them; skips shards the Mac has started or finished. Dataset <owner>/p88-l6data-<slot>,
# kernel <owner>/p88-lab6-<slot> (a kernel slug equal to its dataset's gives 409 — Pass 87). Then watches the run
# (watch1.sh) and puts the output in SSD p88/labout/<owner>-<slot>.
#   lab6.sh <owner> <home> <slot> [after-log pattern]   e.g. lab6.sh throck ~ a1 "== p87-t400 " (waits for that line
#                                                        in build/p87/logs/watch-t400.log first: the account is busy)
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
OWN=$1; H=$2; SLOT=$3; AFTER=${4:-}; AFTERLOG=${5:-build/p87/logs/watch-t400.log}
K=~/Developer/pk-ml/bin/kaggle; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"; LG=build/p88/stage1/ledger; MAC="$SSD/p88/labout/mac"
mkdir -p $LG
if [ -n "$AFTER" ]; then echo "== waiting for '$AFTER' in $AFTERLOG $(date)"; until grep -q "$AFTER" $AFTERLOG; do sleep 300; done; fi
# pick 4 shards: built, not labelled, not claimed, not started by the Mac (plan order = value order)
PICK=()
while IFS=$'\t' read -r g tr sh start n; do
  [ ${#PICK[@]} -ge 4 ] && break
  [ -f "$SSD/p88/kdata/new6-episodes-$g.json" ] || continue
  [ -f "$MAC/done-$g" -o -f $LG/claim-$g -o -f $LG/mac-$g ] && continue
  PICK+=($g)
done < build/p88/stage1/shards.tsv
[ ${#PICK[@]} -eq 0 ] && { echo "== nothing to label"; exit 0; }
for g in $PICK; do echo "$OWN-$SLOT $(date '+%m-%d %T')" > $LG/claim-$g; done
echo "== $OWN/$SLOT claims shards ${PICK[*]} $(date)"
D="$SSD/p88/kaggle/l6data-$SLOT"; mkdir -p "$D"
for f in e150.pt s3b.pt tagger86.py; do ln -f "$SSD/p86/lab5a/$f" "$D/$f"; done
for g in $PICK; do ln -f "$SSD/p88/kdata/new6-episodes-$g.json" "$D/"; done
echo "{\"title\": \"p88-l6data-$SLOT\", \"id\": \"$OWN/p88-l6data-$SLOT\", \"licenses\": [{\"name\": \"CC0-1.0\"}]}" > "$D/dataset-metadata.json"
du -sh "$D"
echo "== upload $(date)"; HOME=$H $K datasets create -p "$D" -q 2>&1 | tail -2
for i in $(seq 1 90); do st=$(HOME=$H $K datasets status $OWN/p88-l6data-$SLOT 2>&1 | tail -1); [[ "$st" == *ready* ]] && break; sleep 60; done
echo "dataset: $st"; [[ "$st" == *ready* ]] || exit 1
KD=build/p88/kaggle/lab6-$SLOT; mkdir -p $KD; cp build/p88/kaggle/lab6/lab6.py $KD/
echo "{\"id\": \"$OWN/p88-lab6-$SLOT\", \"title\": \"p88-lab6-$SLOT\", \"code_file\": \"lab6.py\", \"language\": \"python\", \"kernel_type\": \"script\", \"is_private\": \"true\", \"enable_gpu\": \"true\", \"enable_tpu\": \"false\", \"enable_internet\": \"true\", \"machine_shape\": \"NvidiaTeslaT4\", \"dataset_sources\": [\"$OWN/p88-l6data-$SLOT\"], \"competition_sources\": [], \"kernel_sources\": []}" > $KD/kernel-metadata.json
echo "== push $(date)"; (cd $KD && HOME=$H $K kernels push -p . 2>&1 | tail -1)
build/p85/kaggle/watch1.sh $OWN $H p88-lab6-$SLOT "$SSD/p88/labout/$SLOT"
echo "== lab6 $SLOT finished $(date)"
