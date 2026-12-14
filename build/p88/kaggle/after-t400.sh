#!/bin/zsh
# Pass 88: when T400 leaves account A: if B's S4 has still not started, S4 runs on A (s4-chain.sh; his standing
# instruction: push to both, he cancels the redundant one in the web UI — notified); otherwise A labels the next
# stage-1 shards (lab6.sh).
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
K=~/Developer/pk-ml/bin/kaggle
echo "== waiting for T400 $(date)"; until grep -q "== p87-t400 " build/p87/logs/watch-t400.log; do sleep 300; done
grep "== p87-t400 " build/p87/logs/watch-t400.log | tail -1
st=$(HOME=/Users/shashankpandya/.kaggle-b $K kernels status ionisger/p86-s4 2>&1 | tail -1); echo "B s4: $st"
if [[ "$st" == *QUEUED* ]]; then
  until grep -q "upload-s4-to-a done" build/p88/logs/upload-s4-to-a.log 2>/dev/null; do sleep 120; done
  osascript -e 'display notification "S4 is moving to account A (B still queued). Cancel ionisger/p86-s4 in the web UI if both start." with title "PodSkipper Kaggle"'
  zsh build/p88/kaggle/s4-chain.sh throck /Users/shashankpandya
else
  zsh build/p88/kaggle/lab6.sh throck /Users/shashankpandya a1
fi
echo "== after-t400 done $(date)"
