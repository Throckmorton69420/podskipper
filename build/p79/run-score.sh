#!/bin/zsh
# Pass 79: leakcheck (fail-closed) then score build/p77/ettin/stage1.pt with the Pass 77 scorer → build/p79/ettin-stage1-result.json
#   start: ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p79/ettin-score.log zsh build/p79/run-score.sh
cd ~/Developer/podskipper || exit 1
PY="$HOME/Developer/pk-ml/bin/python"; P="$HOME/Developer/pk-data"
export HOLD_TEST=1 HOLD_MULTIGENRE=1 PU=1 PU_ANCHOR=0.1 WEAK_OVER_SHOW=1 WEAK_W=0.5 VECLIB_MAXIMUM_THREADS=1 HF_HUB_OFFLINE=1
export WEAK="$PWD/build/p73/weak/ends-agree.json,$PWD/build/p70/weak/patterns-agree.json"
export EXTERNAL="$P/sb58/episodes.json,$P/sb65/episodes.json,$P/sb66/episodes.json,$PWD/build/p69/weak/patterns-episodes.json"
export BACKBONE=jhu-clsp/ettin-encoder-68m MAXLEN=2048 ATTN=banded TPAD=256
export PYTORCH_MPS_HIGH_WATERMARK_RATIO=0.8 PYTORCH_MPS_LOW_WATERMARK_RATIO=0.6
FILTER="Loading weights\|UNEXPECTED\|Notes\|^- \|Key \|^--\|head\.\|decoder\.\|LOAD REPORT\|^$"
echo "== $(date +%T) gate L (fail-closed)"
"$PY" -I -u Tools/DetectionLab/reader_distill.py leakcheck build/phone-1029/results.json > build/p79/score-leakcheck.txt 2>&1 \
  || { echo "== LEAK or error — aborted"; tail -n 20 build/p79/score-leakcheck.txt; exit 1; }
tail -n 4 build/p79/score-leakcheck.txt
echo "== $(date +%T) scoring"
"$PY" -I -u build/p79/ettin_score.py build/p77/ettin/stage1.pt 2>&1 | grep --line-buffered -v "$FILTER"
rc=${pipestatus[1]}
echo "== $(date +%T) SCORE_EXIT=$rc"
exit $rc
