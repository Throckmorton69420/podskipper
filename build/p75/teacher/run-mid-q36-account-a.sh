#!/bin/zsh
# Pass 75 (launched Pass 76, 30 Nov, on his go-ahead; quota reset 28 Nov): teacher B of the mid-episode batch, Qwen3.6-35B-A3B on Kaggle account A
# (~/.kaggle, user throck), GPU T4 x2, ALL 6,648 windows in one session of up to 10 h answering (-t 39,600 s).
# Est. 6,648 × 4.8 s ≈ 8.9 h + 1 h setup ≈ 10 GPU-h of A's 30. Then run-mid-gemma-account-a.sh (Gemma's last 2,248).
#   start:  cd ~/Developer/podskipper && ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p75/teacher/mid-q36-kaggle.log zsh build/p75/teacher/run-mid-q36-account-a.sh
#   watch:  tail -f build/p75/teacher/mid-q36-kaggle.log     (also build/p65/kaggle/kaggle_auto.log)
cd /Users/shashankpandya/Developer/podskipper
PY=~/Developer/pk-ml/bin/python
T=build/p75/teacher
left=$(~/Developer/pk-ml/bin/kaggle quota 2>/dev/null | awk '$1=="GPU"{gsub("h","",$3); print $3}')
if [ -z "$left" ] || [ "${left%.*}" -lt 22 ]; then
  echo "== $(date +%T) account A has ${left:-?} GPU-h left (needs ≥ 22 for q36 + the Gemma rest) — check kaggle quota (the next reset is the refreshAt it prints)"; exit 1
fi
mkdir -p $T/mid-q36
[ -f $T/mid-q36/batch-input.jsonl ] || cp $T/mid/batch-input.jsonl $T/mid-q36/
echo "== mid-q36 $(date +%T) on account A ($left GPU-h left): $(wc -l < $T/mid-q36/batch-input.jsonl) windows"
$PY -I -u Tools/ReaderData/kaggle_auto.py batch --name mid-q36 --hours 10.0 --restarts 0 --max-sessions 2 --max-idle 1 \
  --repo unsloth/Qwen3.6-35B-A3B-GGUF --pattern Qwen3.6-35B-A3B-UD-Q4_K_XL.gguf \
  --input $T/mid-q36/batch-input.jsonl || exit 1
echo "== mid-q36 done $(date +%T)"
