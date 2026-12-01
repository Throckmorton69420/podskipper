#!/bin/zsh
# Pass 80: build Wave 2's packed window cache once, in its own process (build/p78/ettin_items.py, unchanged).
cd /Users/shashankpandya/Developer/podskipper || exit 1
source build/p80/w2-env.sh
[ -f "$ITEMS_CACHE" ] && { echo "== cache exists: $ITEMS_CACHE"; exit 0; }
echo "== $(date +%T) building $ITEMS_CACHE"
"$HOME/Developer/pk-ml/bin/python" -I -u build/p78/ettin_items.py "$ITEMS_CACHE" 2>&1 \
  | grep --line-buffered -v "Loading weights\|UNEXPECTED\|Notes\|^- \|Key \|^--\|head\.\|decoder\.\|LOAD REPORT\|^$"
echo "== $(date +%T) items exit ${pipestatus[1]}"
