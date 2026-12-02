#!/bin/zsh
# Pass 81: put a trained Ettin reader into the app: Resources/Detection/TaggerWeights.bin (+ .emb.bin) at its chosen
# show bias, the ELECTRA pair removed, ReaderAnchor regenerated from the Swift reader itself.
#   ship.sh <weights.pt> <show bias>
set -euo pipefail
cd /Users/shashankpandya/Developer/podskipper
PT="$1"; B="$2"; R=Resources/Detection
HF_HUB_OFFLINE=1 ~/Developer/pk-ml/bin/python -I build/p81/export_modern.py "$PT" "$R" --show-bias "$B"
rm -f "$R/TaggerWeights-2.bin" "$R/TaggerWeights-3.bin" "$R/TaggerWeights-4.bin"
Tools/DetectionLab/lab.sh build-segments "$PWD/build/p81/bin/lab-segments-ship" "$PWD" > build/p81/ship-build.log 2>&1 || { tail -20 build/p81/ship-build.log; exit 1; }
ANCHOR_BIN="$PWD/build/p81/bin/lab-segments-ship" HF_HUB_OFFLINE=1 ~/Developer/pk-ml/bin/python -I Tools/DetectionLab/tagger.py \
  anchor "$R" "$R/TaggerWeights.bin" 2>&1 | grep "anchor:"
ls -la "$R"
