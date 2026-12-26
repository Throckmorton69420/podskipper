#!/bin/zsh
# After stu1's Neural Engine check: the user's 11 test episodes with the pair and R2, one episode at a time on the Neural Engine (on the CPU each reader process holds ~5 GB; three at once filled the swap, 26 Dec).
cd /Users/shashankpandya/Developer/podskipper || exit 1
until grep -qE "== ne-g1 (stu1 done|FAILED)" build/p91/logs/ne-g1-stu1.log; do sleep 30; done
S="/Volumes/Samsung PSSD T9 Media/PodSkipper"; A="$S/p90/readers/ReaderT400.bin"; B="$S/p91/readers/ReaderT400B.bin"; W=$PWD/Resources/Detection/TaggerWeights.bin
for x in "pair=$W:$A" "trio=$W:$A:$B"; do n=${x%%=*}
  WORKERS=1 LAB_SEGMENTS=$PWD/build/p83/bin/lab-segments-v95 ~/Developer/pk-ml/bin/python -I Tools/ReaderData/test_cuts.py build/p91/test11/$n.json test "reader:$x" > build/p91/test11/$n.log 2>&1 && echo "== t11 $n done $(date '+%T')" || echo "== t11 $n FAILED"
done; echo "== t11 complete $(date '+%m-%d %T')"
