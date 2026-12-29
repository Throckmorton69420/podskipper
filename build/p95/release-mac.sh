#!/bin/zsh
# after the trio grid (PID 90358) ends, let r3drive.py build windows on the Mac
while kill -0 90358 2>/dev/null; do sleep 60; done
rm -f /Users/shashankpandya/Developer/podskipper/build/p91/hold-mac; echo "== hold-mac removed $(date)"
