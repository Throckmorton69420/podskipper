#!/bin/zsh
# Pass 90 P7: Qwen3.5 4B Instruct (6-bit) — the strongest small generalist in his export (Hard 99 % vs the Reader's
# 97 %) — on the same 160 eval-v9 episodes, after G4 frees the Mac (one heavy job at a time).
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
until grep -qE "== g4 done|== convert FAILED" build/p90/logs/g4.log 2>/dev/null; do sleep 60; done
~/Developer/pk-ml/bin/python -u build/p90/p7/generalist.py run q35-4b-ins
