#!/bin/zsh
# 26 Dec: the waiting + scoring half of saturday.sh for C's pushed run, robust to the CLI's 30-min sign-in gap (build/p91/kwait.sh).
cd /Users/shashankpandya/Developer/podskipper || exit 1
source build/p91/kwait.sh; PY=~/Developer/pk-ml/bin/python; Q=build/p92/q4think; OUT="/Volumes/Samsung PSSD T9 Media/PodSkipper/p92/q4think/full"
H=/Users/shashankpandya/.kaggle-c; ts() { date '+%m-%d %T'; }
echo "$(ts) collect-full: waiting for pandscar/p92-q4-think-full"; s=$(kwait $H pandscar/p92-q4-think-full 300); echo "$(ts) q4think kernel $s"
kfetch $H pandscar/p92-q4-think-full "$OUT" batch-output.jsonl || { echo "== q4think-full FAILED $(ts): no output"; exit 1; }
$PY -c "
import json, sys
seen = {}
for f in sys.argv[2:]:
    for l in open(f):
        r = json.loads(l)
        if r.get('response') and r['custom_id'] not in seen: seen[r['custom_id']] = json.dumps(r) + '\\n'
open(sys.argv[1], 'w').writelines(seen.values()); print(len(seen), 'unique windows answered of 535')
" "$OUT/all-output.jsonl" "$OUT/batch-output.jsonl" $Q/kitfull-C/earlier-dry.jsonl
export Q4_NAME=q4think
$PY -u build/p90/q4/q4teacher.py collect "$OUT/all-output.jsonl" && $PY -u build/p90/p7/score.py check q4think \
  && $PY -u build/p90/p7/score.py pool q4think && $PY -u build/p90/q4/fuse.py cuts q4think && $PY -u build/p90/q4/fuse.py pool q4think \
  && echo "== q4think-full ready to judge $(ts)" || echo "== q4think-full FAILED $(ts) (collect/score)"
