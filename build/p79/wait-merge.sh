#!/bin/zsh
# Pass 79: wait for the mid-gemma-b-on-a follower (PID given) to exit, then merge every Account A answer on disk.
#   start: ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p79/wait-merge.log zsh build/p79/wait-merge.sh 44304
cd ~/Developer/podskipper || exit 1
PID="${1:?follower pid}"
echo "== $(date +%T) waiting for follower $PID"
while kill -0 "$PID" 2>/dev/null; do sleep 120; done
echo "== $(date +%T) follower exited; output:"
ls -la build/p77/mid-gemma-b-on-a/
"$HOME/Developer/pk-ml/bin/python" -I build/p79/merge_mid_avail.py
echo "== $(date +%T) MERGE_EXIT=$?"
