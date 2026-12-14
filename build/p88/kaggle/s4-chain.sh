#!/bin/zsh
# Pass 88: S4 on any account (build/p87/s4-next.sh generalised by owner): pushes session 1 from a per-owner copy of
# build/p86/kaggle/s4 (dataset_sources moved to the owner's copies), watches it, and while a session leaves s4.ckpt
# uploads <own>/p86-s4-ckpt<n>, attaches it and pushes the next (≤ 3 sessions). On s4.pt: links SSD p85/s4out/<own>
# and runs cand-eval.sh + his 11 (reported only).   s4-chain.sh <owner> <home>
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
set -u
cd /Users/shashankpandya/Developer/podskipper || exit 1
OWN=$1; H=$2; P86="/Volumes/Samsung PSSD T9 Media/PodSkipper/p86"; P85="/Volumes/Samsung PSSD T9 Media/PodSkipper/p85"
K=~/Developer/pk-ml/bin/kaggle; L=build/p88/logs; KD=build/p88/kaggle/s4-$OWN
mkdir -p $KD; cp build/p86/kaggle/s4/s4.py $KD/
~/Developer/pk-ml/bin/python -I - "$KD/kernel-metadata.json" "$OWN" <<'PY'
import json, sys
p, own = sys.argv[1], sys.argv[2]; m = json.load(open("build/p86/kaggle/s4/kernel-metadata.json"))
m["id"] = f"{own}/p86-s4"; m["dataset_sources"] = [f"{own}/" + d.split("/")[1] for d in m["dataset_sources"] if "ckpt" not in d]
json.dump(m, open(p, "w")); print(m["id"], m["dataset_sources"])
PY
n=1
echo "== push s4 session 1 on $OWN $(date)"; (cd $KD && HOME=$H $K kernels push -p . 2>&1 | tail -1)
while true; do
  OUT="$P86/s4out$n/$OWN"
  build/p85/kaggle/watch1.sh $OWN $H p86-s4 "$P86/s4out$n" > $L/watch-s4-$OWN-$n.log 2>&1
  tail -2 $L/watch-s4-$OWN-$n.log; ls -la "$OUT"
  if ls "$OUT"/s4.pt >/dev/null 2>&1; then break; fi
  if ! ls "$OUT"/s4.ckpt >/dev/null 2>&1; then echo "== session $n left neither s4.pt nor s4.ckpt: stop"; exit 1; fi
  [ $n -ge 3 ] && { echo "== 3 sessions and no s4.pt: stop"; exit 1; }
  C="$P86/s4ckpt$n-$OWN"; mkdir -p "$C"; cp "$OUT"/s4.ckpt "$OUT"/s4-plan.json "$C"/
  echo "{\"title\": \"p86-s4-ckpt$n\", \"id\": \"$OWN/p86-s4-ckpt$n\", \"licenses\": [{\"name\": \"CC0-1.0\"}]}" > "$C/dataset-metadata.json"
  echo "== upload checkpoint $n $(date)"; HOME=$H $K datasets create -p "$C" -q 2>&1 | tail -2
  for i in $(seq 1 60); do st=$(HOME=$H $K datasets status $OWN/p86-s4-ckpt$n 2>&1 | tail -1); [[ "$st" == *ready* ]] && break; sleep 60; done
  echo "dataset: $st"
  ~/Developer/pk-ml/bin/python -I - "$KD/kernel-metadata.json" "$OWN/p86-s4-ckpt$n" <<'PY'
import json, sys
p, ds = sys.argv[1], sys.argv[2]; m = json.load(open(p))
m["dataset_sources"] = [d for d in m["dataset_sources"] if "p86-s4-ckpt" not in d] + [ds]
json.dump(m, open(p, "w")); print(m["dataset_sources"])
PY
  n=$((n + 1)); echo "== push s4 session $n on $OWN $(date)"; (cd $KD && HOME=$H $K kernels push -p . 2>&1 | tail -1)
done
echo "== S4 trained on $OWN ($n sessions) $(date)"
mkdir -p "$P85/s4out"; ln -sfn "$OUT" "$P85/s4out/$OWN"
zsh build/p85/cand-eval.sh s4 $OWN > $L/eval-s4.log 2>&1; tail -3 $L/eval-s4.log
build/p85/test11.sh s4 "$P85/export-s4/TaggerWeights.bin" -0.75 -0.5 -0.25 0 0.25 0.5 > $L/test11-s4.log 2>&1
echo "== s4 eval done $(date)"
