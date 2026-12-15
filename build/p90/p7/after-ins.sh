#!/bin/zsh
# Pass 90 P7: Bonsai 27B 1-bit (the catalogue's largest general model) on the same 160 episodes, after the Instruct reads.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
until grep -q "== done" build/p90/logs/p7-q35-4b-ins.log 2>/dev/null; do sleep 60; done
~/Developer/pk-ml/bin/python -u build/p90/p7/generalist.py run bonsai-27b
