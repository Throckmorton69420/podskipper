#!/bin/zsh
# Pass 89: the whole hosted unit suite on the iPhone 16 Pro simulator (lab checks skipped: no build/lab-tests.txt),
# with the Mac labeller paused (SIGSTOP) for the duration and resumed after, whatever happens.
cd /Users/shashankpandya/Developer/podskipper || exit 1
SIM=A445E4D5-AF9E-486E-A1D8-5D069BBCEA49
P=($(pgrep -f "stage1/label_cm.py")); [ ${#P} -gt 0 ] && kill -STOP $P && echo "paused $P"
trap '[ ${#P} -gt 0 ] && kill -CONT $P && echo "resumed $P"' EXIT
xcodebuild test -collect-test-diagnostics never -project PodSkipper.xcodeproj -scheme PodSkipperTests \
  -destination "id=$SIM" -derivedDataPath build/DerivedData -parallel-testing-enabled NO \
  -resultBundlePath "build/unit-p89-$(date +%H%M%S).xcresult" > build/p89/unit-full.log 2>&1
rc=$?
grep -E "^\s+Executed .* tests" build/p89/unit-full.log | tail -1
grep -E "error:|failed \(" build/p89/unit-full.log | head -20
echo "== unit-full rc=$rc $(date)"
