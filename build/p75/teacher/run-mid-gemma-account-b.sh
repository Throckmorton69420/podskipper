#!/bin/zsh
# Pass 75 (launched Pass 76, 30 Nov): teacher A of the mid-episode batch, Gemma-4-31B QAT on Kaggle account B
# (~/.kaggle-b, user ionisger), GPU T4 x2: the FIRST 4,400 windows, at most 2 sessions of 9 h answering.
# Never re-pushed when queued (ALERT line with the notebook URL). Resumable: answered windows are kept.
# Pass 77: re-runnable as a follower — a run already QUEUED/RUNNING/COMPLETE on Kaggle is followed (no second push) and
# the quota gate is skipped; at the end the fail-closed merge (build/p77/merge_mid_gemma.py) runs.
#   start:  cd ~/Developer/podskipper && ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p75/teacher/mid-gemma-b-kaggle.log zsh build/p75/teacher/run-mid-gemma-account-b.sh
set -uo pipefail
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY="$HOME/Developer/pk-ml/bin/python"
K="$HOME/Developer/pk-ml/bin/kaggle"
T="build/p75/teacher"
st=$(HOME="$HOME/.kaggle-b" "$K" kernels status ionisger/podskipper-run-mid-gemma-b-b 2>&1 | tr 'A-Z' 'a-z')
case "$st" in
  *running*|*queued*|*complete*) echo "== $(date +%T) mid-gemma-b already on Kaggle (${st##*.}); following/collecting it, no quota gate" ;;
  *)
    left=$(HOME="$HOME/.kaggle-b" "$K" quota 2>/dev/null | awk '$1=="GPU"{gsub("h","",$3); print $3}')
    if [ -z "$left" ] || [ "${left%.*}" -lt 21 ]; then echo "== $(date +%T) account B has ${left:-?} GPU-h left (needs ≥ 21)"; exit 1; fi ;;
esac
mkdir -p "$T/mid-gemma-b"
[ -f "$T/mid-gemma-b/batch-input.jsonl" ] || head -n 4400 "$T/mid/batch-input.jsonl" > "$T/mid-gemma-b/batch-input.jsonl"
echo "== mid-gemma-b $(date +%T) on account B: $(wc -l < "$T/mid-gemma-b/batch-input.jsonl") windows"
"$PY" -I -u Tools/ReaderData/kaggle_auto.py batch --name mid-gemma-b --kaggle-home "$HOME/.kaggle-b" --hours 9.0 --restarts 0 \
  --max-sessions 2 --max-idle 1 --repo google/gemma-4-31B-it-qat-q4_0-gguf --pattern gemma-4-31B_q4_0-it.gguf \
  --input "$T/mid-gemma-b/batch-input.jsonl" || exit 1
echo "== mid-gemma-b done $(date +%T); fail-closed merge:"
"$PY" -I build/p77/merge_mid_gemma.py merge --labels
echo "== mid-gemma-b script end $(date +%T) (merge exit $?)"
