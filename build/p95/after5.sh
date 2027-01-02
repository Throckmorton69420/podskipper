#!/bin/zsh
# after5.sh [name] [driver log] [driver pid]: the mechanical part of judging stu5 (rule: build/p91/PLAN.md, 28 Dec 17:50), unattended. Decides nothing.
#   waits for "== round 2, second step complete" → judge.py (G3a) → podcast-set predictions on the Mac's GPU → for each G3a passer: g3.sh grid + pool (blind batches)
#   Left for the reader of this log: judging build/p84/adj/batch<N>.json blind, g3.sh cost, rss2.py cuts/pool/report.
#   python3 -I Tools/ReaderData/detach.py build/p95/after5.log zsh build/p95/after5.sh
cd /Users/shashankpandya/Developer/podskipper || exit 1
N=${1:-stu5}; LOG=${2:-build/p95/r3drive.log}; P=${3:-45443}; PY=$HOME/Developer/pk-ml/bin/python; S="/Volumes/Samsung PSSD T9 Media/PodSkipper"
say() { echo "$(date '+%m-%d %T') $*" }
while ! grep -q "== round 2, second step complete" $LOG; do kill -0 $P 2>/dev/null || { sleep 20; grep -q "== round 2, second step complete" $LOG && break; say "== after5 FAILED: the driver ended without a finished student"; exit 1; }; sleep 60; done
[ -d "$S" ] || { say "== after5 FAILED: the SSD isn't mounted"; exit 1; }
say "judge $N"; $PY build/p95/judge.py $N > build/p95/judge-$N.txt 2>&1; grep -q "== judge done" build/p95/judge-$N.txt || { tail -5 build/p95/judge-$N.txt; say "== after5 FAILED: judge"; exit 1; }
cat build/p95/judge-$N.txt; say "== judge $N done"
if [ ! -s "$S/p91/rss2/out/mac/$N-rss-logp.npz" ]; then
  I=build/p91/rss2stu/in; W=$(ls "$S/p85/${N}out/"*/$N.pt | head -1); for l in $I/stu*.pt(N@); do rm "$l"; done; ln -s "$W" $I/$N.pt      # links only
  $PY -u build/p91/rss2stu/run.py 2>&1 | grep -E "done|Error|episodes"; [ -s build/p91/rss2stu/out/$N-rss-logp.npz ] && cp build/p91/rss2stu/out/$N-rss-logp.npz "$S/p91/rss2/out/mac/" && say "== podcast predictions $N done" || say "== podcast predictions $N FAILED"
fi
for c in $N "$N+s3b" "$N+t400+s3b"; do
  awk -v c="$c" '$1==c' build/p95/judge-$N.txt | grep -q "  pass" || { say "$c: no G3a pass, no cost path"; continue; }
  zsh build/p91/g3.sh grid "$c"; zsh build/p91/g3.sh pool "$c"
done
say "== after5 complete"
