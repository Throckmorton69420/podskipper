#!/bin/zsh
# Pass 75 (launched Pass 76, 30 Nov, on his go-ahead; quota reset 28 Nov): teacher A of the mid-episode batch (build/p75/teacher/mid, 6,648 windows),
# Gemma-4-31B QAT on Kaggle account B (~/.kaggle-b, user ionisger), GPU T4 x2: the FIRST 4,400 windows, at most 2 sessions
# of 9 h answering (+~1 h setup each; -t 36,000 s). Est. 4,400 × 14.8 s ≈ 18.1 h + 2 h setup ≈ 20 GPU-h of B's 30.
# Never re-pushed when queued (ALERT line with the notebook URL). Resumable: answered windows are kept.
#   start:  cd ~/Developer/podskipper && ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p75/teacher/mid-gemma-b-kaggle.log zsh build/p75/teacher/run-mid-gemma-account-b.sh
#   watch:  tail -f build/p75/teacher/mid-gemma-b-kaggle.log     (also build/p65/kaggle/kaggle_auto-kaggle-b.log)
cd /Users/shashankpandya/Developer/podskipper
PY=~/Developer/pk-ml/bin/python
T=build/p75/teacher
left=$(HOME="$HOME/.kaggle-b" ~/Developer/pk-ml/bin/kaggle quota 2>/dev/null | awk '$1=="GPU"{gsub("h","",$3); print $3}')
if [ -z "$left" ] || [ "${left%.*}" -lt 21 ]; then
  echo "== $(date +%T) account B has ${left:-?} GPU-h left (needs ≥ 21) — check kaggle quota (the next reset is the refreshAt it prints)"; exit 1
fi
mkdir -p $T/mid-gemma-b
[ -f $T/mid-gemma-b/batch-input.jsonl ] || head -n 4400 $T/mid/batch-input.jsonl > $T/mid-gemma-b/batch-input.jsonl
echo "== mid-gemma-b $(date +%T) on account B ($left GPU-h left): $(wc -l < $T/mid-gemma-b/batch-input.jsonl) windows"
$PY -I -u Tools/ReaderData/kaggle_auto.py batch --name mid-gemma-b --kaggle-home "$HOME/.kaggle-b" --hours 9.0 --restarts 0 \
  --max-sessions 2 --max-idle 1 --repo google/gemma-4-31B-it-qat-q4_0-gguf --pattern gemma-4-31B_q4_0-it.gguf \
  --input $T/mid-gemma-b/batch-input.jsonl || exit 1
echo "== mid-gemma-b done $(date +%T)"
