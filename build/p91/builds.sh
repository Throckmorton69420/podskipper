#!/bin/zsh
cd /Users/shashankpandya/Developer/podskipper || exit 1
build/p93/ui.sh p95d testAccessibleSecondReaderRow - ; 
Scripts/device-build.sh > build/p91/logs/device-build.out 2>&1; echo "== device build rc=$? $(tail -1 build/p91/logs/device-build.out | cut -c1-160)"
Scripts/mac-build.sh > build/p91/logs/mac-build.out 2>&1; echo "== mac build rc=$? $(tail -1 build/p91/logs/mac-build.out | cut -c1-160)"
echo "== builds complete $(date '+%m-%d %T')"
