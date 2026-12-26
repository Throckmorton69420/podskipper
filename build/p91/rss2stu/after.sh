#!/bin/zsh
# after.sh <pid>…: wait for those jobs, then stu2's podcast predictions on the Mac's GPU (one memory-heavy job at a time).
cd /Users/shashankpandya/Developer/podskipper || exit 1
for p in $@; do while kill -0 $p 2>/dev/null; do sleep 20; done; done
echo "== rss2stu start $(date '+%m-%d %T')"; ~/Developer/pk-ml/bin/python -u build/p91/rss2stu/run.py && echo "== rss2stu done $(date '+%m-%d %T')" || echo "== rss2stu FAILED"
