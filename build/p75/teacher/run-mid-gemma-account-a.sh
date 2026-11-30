#!/bin/zsh
# Pass 75 (launched Pass 76, 30 Nov): Gemma-4-31B QAT on account A for the mid batch's windows AFTER the first 4,400
# (account B's share): 2,248 windows, one session of up to 10 h. Pass 77: re-runnable as a follower — if the Kaggle run
# is already QUEUED/RUNNING/COMPLETE, kaggle_auto.py follows/collects it (no second push) and the quota gate is skipped;
# the merge is fail-closed (build/p77/merge_mid_gemma.py: exact 2,248 + 4,400 = 6,648, 0 duplicate custom_ids) — Pass 76's
# unconditional `cat` would have written a truncated mid-gemma-all.jsonl if A finished before B.
#   start:  cd ~/Developer/podskipper && ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p75/teacher/mid-gemma-a-kaggle.log zsh build/p75/teacher/run-mid-gemma-account-a.sh
set -uo pipefail
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY="$HOME/Developer/pk-ml/bin/python"
K="$HOME/Developer/pk-ml/bin/kaggle"
T="build/p75/teacher"
st=$("$K" kernels status throck/podskipper-run-mid-gemma-a-b 2>&1 | tr 'A-Z' 'a-z')
case "$st" in
  *running*|*queued*|*complete*) echo "== $(date +%T) mid-gemma-a already on Kaggle (${st##*.}); following/collecting it, no quota gate" ;;
  *)
    left=$("$K" quota 2>/dev/null | awk '$1=="GPU"{gsub("h","",$3); print $3}')
    if [ -z "$left" ] || [ "${left%.*}" -lt 11 ]; then echo "== $(date +%T) account A has ${left:-?} GPU-h left (needs ≥ 11)"; exit 1; fi ;;
esac
mkdir -p "$T/mid-gemma-a"
[ -f "$T/mid-gemma-a/batch-input.jsonl" ] || tail -n +4401 "$T/mid/batch-input.jsonl" > "$T/mid-gemma-a/batch-input.jsonl"
echo "== mid-gemma-a $(date +%T) on account A: $(wc -l < "$T/mid-gemma-a/batch-input.jsonl") windows"
"$PY" -I -u Tools/ReaderData/kaggle_auto.py batch --name mid-gemma-a --hours 10.0 --restarts 0 --max-sessions 1 --max-idle 1 \
  --repo google/gemma-4-31B-it-qat-q4_0-gguf --pattern gemma-4-31B_q4_0-it.gguf \
  --input "$T/mid-gemma-a/batch-input.jsonl" || exit 1
echo "== mid-gemma-a done $(date +%T); fail-closed merge (writes only at exactly 6,648 / 0 dups):"
"$PY" -I build/p77/merge_mid_gemma.py merge --labels
rc=$?
if [ "$rc" -eq 3 ]; then
  echo "== B's share not complete yet: merge deferred to the B / B-on-A waiter; partial preview instead:"
  "$PY" -I build/p77/merge_mid_gemma.py preview || echo "== preview failed (exit $?)"
fi
echo "== mid-gemma-a script end $(date +%T) (merge exit $rc)"
