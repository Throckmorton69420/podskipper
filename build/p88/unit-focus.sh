#!/bin/zsh
# Pass 89: build for testing on the iPhone 16 Pro simulator, then run the focused Home/finished classes.
cd /Users/shashankpandya/Developer/podskipper || exit 1
SIM=4244A908-1D13-466F-98A0-ECD414C93650
xcodebuild build-for-testing IPHONEOS_DEPLOYMENT_TARGET=27.0 -project PodSkipper.xcodeproj -scheme PodSkipperTests -destination "id=$SIM" \
  -derivedDataPath build/DerivedData -quiet > build/p88/logs/build-tests.log 2>&1
rc=$?; echo "== build-for-testing rc=$rc $(date)"
[ $rc -eq 0 ] || { grep -E "error:" build/p88/logs/build-tests.log | head -20; exit $rc; }
xcodebuild test-without-building IPHONEOS_DEPLOYMENT_TARGET=27.0 -project PodSkipper.xcodeproj -scheme PodSkipperTests -destination "id=$SIM" \
  -derivedDataPath build/DerivedData -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:PodSkipperTests/Pass89ContinuePlayingTests -only-testing:PodSkipperTests/Pass58HomeTests \
  -only-testing:PodSkipperTests/Pass70Tests > build/p88/logs/unit-focus.log 2>&1
rc=$?; grep -E "Executed|error|failed|passed \(" build/p88/logs/unit-focus.log | tail -25; echo "== unit-focus rc=$rc $(date)"
