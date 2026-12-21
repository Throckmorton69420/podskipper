#!/bin/zsh
# Pass 93 baseline: the whole hosted unit suite at HEAD on the iPhone 16 Pro 27.3 simulator, plus a warning count.
cd /Users/shashankpandya/Developer/podskipper || exit 1
SIM=4244A908-1D13-466F-98A0-ECD414C93650
xcodebuild test IPHONEOS_DEPLOYMENT_TARGET=27.0 -collect-test-diagnostics never -project PodSkipper.xcodeproj -scheme PodSkipperTests \
  -destination "id=$SIM" -derivedDataPath build/DerivedData -parallel-testing-enabled NO \
  -resultBundlePath "build/p93/unit-$(date +%H%M%S).xcresult" > build/p93/unit-full.log 2>&1
rc=$?
grep -E "^\s+Executed .* tests" build/p93/unit-full.log | tail -1
grep -E "error:|failed \(" build/p93/unit-full.log | head -20
echo "warnings (unique): $(grep -E ': warning: ' build/p93/unit-full.log | sort -u | wc -l)"
echo "== unit-full rc=$rc $(date)"
