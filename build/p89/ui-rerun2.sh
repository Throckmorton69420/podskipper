#!/bin/zsh
# Pass 89e: UI tests on the 27.3 simulators with S4's eval grid (evalx $1) paused meanwhile — the grid's load starved
# the simulator app (memory ui-tests-under-lab-load) — and resumed after, whatever happens. ui-one.sh also pauses the
# Mac labeller. Each further argument is "<test> <ipad|iphone> <tag>"; with none, the two rerun-4 tests.
#   zsh build/p89/ui-rerun2.sh <evalx pid> ["testX iphone tag" …] > build/p89/ui-rerun2.log 2>&1
cd /Users/shashankpandya/Developer/podskipper || exit 1
EVAL=$1; shift
SPECS=("$@"); (( ${#SPECS} )) || SPECS=("testPassTwelve iphone p89e4-iphone-twelve" "testVideoPlayer ipad p89e4-ipad-video")
[ -n "$EVAL" ] && kill -STOP $EVAL && echo "== paused evalx $EVAL $(date '+%T')"
trap '[ -n "$EVAL" ] && kill -CONT $EVAL && echo "== resumed evalx $EVAL $(date +%T)"' EXIT
for spec in $SPECS; do
  zsh build/p89/ui-one.sh ${=spec}
done
echo "== ui-rerun2 done $(date '+%T')"
