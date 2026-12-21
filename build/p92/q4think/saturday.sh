#!/bin/zsh
# Pass 92: the thinking-on Qwen4 rematch, unattended. After the 26 Dec 00:00 UTC quota refresh, waits for the first of
# the B/C students to finish (the driver then has nothing else for that account), holds the account, pushes
# <owner>/p92-q4-think-full (prebuilt llama-server, the 45 dry-run answers carried forward, 490 windows ≈ 4.6 h on 2×T4),
# collects it, releases the hold, and runs collect → score.py check/pool → fuse.py cuts/pool on the 160 episodes.
# Ends at "== q4think-full ready to judge" (blind batches in build/p84/adj) or "== q4think-full FAILED".
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; K=~/Developer/pk-ml/bin/kaggle; Q=build/p92/q4think
OUT="/Volumes/Samsung PSSD T9 Media/PodSkipper/p92/q4think/full"; ts() { date '+%m-%d %T'; }
typeset -A H O S; H=(B /Users/shashankpandya/.kaggle-b C /Users/shashankpandya/.kaggle-c); O=(B ionisger C pandscar); S=(B stu3 C stu1)
start=$(date -j -u -f '%Y-%m-%d %H:%M' '2026-12-26 00:05' +%s); stop=$(date -j -u -f '%Y-%m-%d %H:%M' '2026-12-29 00:00' +%s)
echo "$(ts) waiting for the quota refresh and a finished B/C student"
acct=""
while [[ -z $acct ]]; do
  (( $(date +%s) > stop )) && { echo "== q4think-full FAILED $(ts): no B/C student finished by 29 Dec"; exit 1; }
  if (( $(date +%s) >= start )); then
    for a in B C; do
      stage=$($PY -c "import json;print(json.load(open('build/p91/driver-state.json')).get('$S[$a]',{}).get('stage'))" 2>/dev/null)
      [[ $stage == done || $stage == failed ]] && [[ ! -e build/p91/hold-$a ]] && { acct=$a; break; }
    done
  fi
  [[ -z $acct ]] && sleep 600
done
touch build/p91/hold-$acct; slug=$O[$acct]/p92-q4-think-full
echo "$(ts) $acct: $S[$acct] finished; kit $(HOME=$H[$acct] $K datasets status $O[$acct]/p92-q4-think-full-kit 2>&1 | tail -1)"
for i in 1 2 3; do
  out=$(HOME=$H[$acct] $K kernels push -p $Q/kernfull-$acct 2>&1); echo "$(ts) push: ${out:0:200}"
  [[ $out == *successfully* ]] && break; sleep 900
done
[[ $out == *successfully* ]] || { rm -f build/p91/hold-$acct; echo "== q4think-full FAILED $(ts): push refused"; exit 1; }
sleep 600
while true; do
  s=$(HOME=$H[$acct] $K kernels status $slug 2>&1)
  [[ $s == *RUNNING* || $s == *QUEUED* ]] || break
  sleep 900
done
echo "$(ts) $acct: ${s:0:140}"; mkdir -p "$OUT"
HOME=$H[$acct] $K kernels output $slug -p "$OUT" 2>&1 | tail -1
rm -f build/p91/hold-$acct
[[ -s "$OUT/batch-output.jsonl" ]] || { echo "== q4think-full FAILED $(ts): no output"; exit 1; }
$PY -c "
import json, sys
seen = {}
for f in sys.argv[2:]:
    for l in open(f):
        r = json.loads(l)
        if r.get('response') and r['custom_id'] not in seen: seen[r['custom_id']] = json.dumps(r) + '\\n'
open(sys.argv[1], 'w').writelines(seen.values()); print(len(seen), 'unique windows answered of 535')
" "$OUT/all-output.jsonl" "$OUT/batch-output.jsonl" $Q/kitfull-$acct/earlier-dry.jsonl
export Q4_NAME=q4think
$PY -u build/p90/q4/q4teacher.py collect "$OUT/all-output.jsonl" && $PY -u build/p90/p7/score.py check q4think \
  && $PY -u build/p90/p7/score.py pool q4think && $PY -u build/p90/q4/fuse.py cuts q4think && $PY -u build/p90/q4/fuse.py pool q4think \
  && echo "== q4think-full ready to judge $(ts)" || echo "== q4think-full FAILED $(ts) (collect/score)"
