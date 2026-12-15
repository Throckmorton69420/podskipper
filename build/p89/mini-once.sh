#!/bin/zsh
# Pass 89e: one iPhone mini player run, alone on the simulator.
cd /Users/shashankpandya/Developer/podskipper || exit 1
zsh build/p89/ui-rerun2.sh "" "testPass89eMiniPlayerOpensPlayer iphone p89e11-iphone-mini" > build/p89/ui-rerun2.log 2>&1
grep -E "mini player (cover|title|middle)|Test Case .*(passed|failed)|Testing failed|crashed" build/test-p89e11-iphone-mini.log
echo "== mini-once done $(date '+%T')"
