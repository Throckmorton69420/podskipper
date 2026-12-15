#!/bin/zsh
# Pass 89e: once the T400+S3b measurement has finished (memory), rerun the iPhone mini player test.
cd /Users/shashankpandya/Developer/podskipper || exit 1
until grep -qE "== ens diag done|== diag FAILED" build/p89/logs/ens-vs-s3b.log; do sleep 10; done
zsh build/p89/ui-rerun2.sh "" "testPass89eMiniPlayerOpensPlayer iphone p89e10-iphone-mini" > build/p89/ui-rerun2.log 2>&1
grep -E "mini player (cover|title|middle)|Test Case .*(passed|failed)" build/test-p89e10-iphone-mini.log
echo "== after-ens-mini done $(date '+%T')"
