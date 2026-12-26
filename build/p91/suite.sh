#!/bin/zsh
# suite.sh <tag>: the whole unit suite; a host silent for 40 s after the start is hung and tried again (build/p94/m2.sh), up to three times.
cd /Users/shashankpandya/Developer/podskipper || exit 1
for try in 1 2 3; do
  T=$1-$try; build/p93/unit.sh $T ALL > build/p91/logs/unit-$T.out 2>&1 & U=$!
  while [ ! -f build/p93/unit-$T/started ] && kill -0 $U 2>/dev/null; do sleep 1; done; sleep 40; hung=0
  for g in 1 2; do grep -q "Test Case.*started" build/p93/unit-$T/$g.log 2>/dev/null || hung=1; done
  if [ $hung = 1 ] && kill -0 $U 2>/dev/null; then sleep 30; for g in 1 2; do grep -q "Test Case.*started" build/p93/unit-$T/$g.log || hung=2; done
    [ $hung = 2 ] && { pkill -P $U xcodebuild; wait $U; echo "try $try hung, ended"; continue; }; fi
  wait $U; rc=$?; grep -E "^group|error:|failed|== unit" build/p91/logs/unit-$T.out | cut -c1-240; echo "== suite $1 try $try rc=$rc"; exit $rc
done
echo "== suite $1 FAILED: hung three times"
