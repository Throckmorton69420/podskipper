#!/bin/zsh
# Pass 89e: resume S4's eval grid (evalx PID $1, paused so the UI tests aren't starved) once the UI rerun ends.
cd /Users/shashankpandya/Developer/podskipper || exit 1
until grep -q "ui-rerun done" build/p89/ui-rerun.log 2>/dev/null; do sleep 20; done
kill -CONT $1 && echo "== resumed evalx $1 $(date '+%T')"
