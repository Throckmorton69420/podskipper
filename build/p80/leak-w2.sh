#!/bin/zsh
# Pass 80: fail-closed leakcheck with Wave 2's exact corpus env → stdout.
cd /Users/shashankpandya/Developer/podskipper || exit 1
source build/p80/w2-env.sh
exec "$HOME/Developer/pk-ml/bin/python" -I -u Tools/DetectionLab/reader_distill.py leakcheck build/phone-1029/results.json
