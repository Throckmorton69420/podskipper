#!/bin/zsh
# Pass 91 round 2 item 1, unattended: the Qwen4 fusion retest on 240 more eval-v9 episodes (build/p90/q4/subset-r2.json),
# same config as the 15 Dec run (thinking off). Waits for account A's GPU quota (>= 4 h, refresh Sat 19 Dec 00:00 UTC),
# versions throck/p90-q4-batch with the r2 batch, runs throck/p90-q4-teacher (the driver skips A while it runs), fetches,
# collects into build/p90/p7/reads/q4-35b, then score.py check/pool and fuse.py cuts/pool on all 400 episodes
# (P7_SUBSET=subset-400.json). Judging the pooled regions and the reports stay for the session.
#   python3 -I Tools/ReaderData/detach.py build/p91/logs/q4-r2.log zsh build/p91/q4-r2.sh
cd /Users/shashankpandya/Developer/podskipper || exit 1
K=~/Developer/pk-ml/bin/kaggle; PY=~/Developer/pk-ml/bin/python; Q=build/p90/q4; OUT="/Volumes/Samsung PSSD T9 Media/PodSkipper/p90/q4out-r2"
ts() { date '+%m-%d %T'; }
HOLD=build/p91/hold-A; touch $HOLD; trap 'rm -f $HOLD' EXIT   # the driver leaves account A alone until this ends
until h=$($K quota 2>/dev/null | awk '/^GPU/{gsub("h","",$3); print $3}'); [[ -n "$h" ]] && (( h >= 4.0 )); do sleep 1800; done
echo "== A has ${h} h $(ts); uploading r2 batch"
$K datasets version -p $Q/data-r2 -m "r2: 240 more eval-v9 episodes" -r zip 2>&1 | tail -2; sleep 300
$K kernels push -p $Q/kernel 2>&1 | tail -2; echo "== pushed $(ts)"
while :; do sleep 1800; s=$($K kernels status throck/p90-q4-teacher 2>&1); echo "$(ts) $s" | cut -c1-160
  [[ "$s" == *COMPLETE* ]] && { rm -f $HOLD; break; }; [[ "$s" == *ERROR* || "$s" == *CANCEL* ]] && { echo "== q4-r2 FAILED $(ts)"; exit 1; }; done
mkdir -p "$OUT" && $K kernels output throck/p90-q4-teacher -p "$OUT" 2>&1 | tail -1
cd $Q && $PY -c "import sys; sys.argv=['q4teacher.py','collect','$OUT/batch-output.jsonl']; import q4teacher as T; T.SUBSET='subset-r2.json'; T.collect(sys.argv[2])" && cd - >/dev/null
export P7_SUBSET=$PWD/$Q/subset-400.json
$PY -u build/p90/p7/score.py check q4-35b && $PY -u build/p90/p7/score.py pool q4-35b && $PY -u $Q/fuse.py cuts q4-35b && $PY -u $Q/fuse.py pool q4-35b && echo "== q4-r2 ready to judge $(ts)"
