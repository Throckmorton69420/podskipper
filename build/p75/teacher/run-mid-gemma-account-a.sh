#!/bin/zsh
# Pass 75 (launched Pass 76, 30 Nov, on his go-ahead; quota reset 28 Nov): Gemma-4-31B QAT on account A for the mid batch's windows AFTER the first
# 4,400 (account B's share): 2,248 windows, one session of up to 10 h (est. 2,248 × 14.8 s ≈ 9.2 h + 1 h ≈ 10 GPU-h).
# Waits for run-mid-q36-account-a.sh (one account, one job at a time).
#   start:  cd ~/Developer/podskipper && ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p75/teacher/mid-gemma-a-kaggle.log zsh build/p75/teacher/run-mid-gemma-account-a.sh
cd /Users/shashankpandya/Developer/podskipper
PY=~/Developer/pk-ml/bin/python
T=build/p75/teacher
if [ -f $T/mid-q36-kaggle.log.pid ]; then
  W=$(cat $T/mid-q36-kaggle.log.pid); echo "== $(date +%T) waiting for mid-q36 (PID $W)"
  while kill -0 $W 2>/dev/null; do sleep 300; done
fi
left=$(~/Developer/pk-ml/bin/kaggle quota 2>/dev/null | awk '$1=="GPU"{gsub("h","",$3); print $3}')
if [ -z "$left" ] || [ "${left%.*}" -lt 11 ]; then echo "== $(date +%T) account A has ${left:-?} GPU-h left (needs ≥ 11)"; exit 1; fi
mkdir -p $T/mid-gemma-a
[ -f $T/mid-gemma-a/batch-input.jsonl ] || tail -n +4401 $T/mid/batch-input.jsonl > $T/mid-gemma-a/batch-input.jsonl
echo "== mid-gemma-a $(date +%T) on account A ($left GPU-h left): $(wc -l < $T/mid-gemma-a/batch-input.jsonl) windows"
$PY -I -u Tools/ReaderData/kaggle_auto.py batch --name mid-gemma-a --hours 10.0 --restarts 0 --max-sessions 1 --max-idle 1 \
  --repo google/gemma-4-31B-it-qat-q4_0-gguf --pattern gemma-4-31B_q4_0-it.gguf \
  --input $T/mid-gemma-a/batch-input.jsonl || exit 1
# Both Gemma halves → one answers file for `labels` (custom_ids are disjoint by construction)
cat $T/mid-gemma-b/batch-output.jsonl $T/mid-gemma-a/batch-output.jsonl > $T/mid-gemma-all.jsonl
echo "next (after both teachers): $PY -I Tools/ReaderData/sporc_teacher_batch.py labels $T/mid $T/mid-gemma-all.jsonl $T/mid-q36/batch-output.jsonl build/p75/weak/mid-agree.json --show-veto 0.85 --no-veto-patterns mid"
echo "== mid-gemma-a done $(date +%T)"
