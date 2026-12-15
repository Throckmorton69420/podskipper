#!/bin/zsh
# Pass 89: one UI test on one simulator, with the Mac labeller paused (SIGSTOP) for the run and resumed after,
# whatever happens (lab load starves the simulator app: memory ui-tests-under-lab-load).
#   zsh build/p89/ui-one.sh <testName> <ipad|iphone> <tag>   → build/test-<tag>.log
cd /Users/shashankpandya/Developer/podskipper || exit 1
TEST=$1; DEV=$2; TAG=$3
case $DEV in
  ipad) SIM=A64F7C4E-3141-46D5-B0F3-53075815313B ;;
  iphone) SIM=4244A908-1D13-466F-98A0-ECD414C93650 ;;
  *) echo "device: ipad or iphone"; exit 2 ;;
esac
P=($(pgrep -f "stage1/label_cm.py")); [ ${#P} -gt 0 ] && kill -STOP $P && echo "paused $P"
trap '[ ${#P} -gt 0 ] && kill -CONT $P && echo "resumed $P"' EXIT
xcodebuild test IPHONEOS_DEPLOYMENT_TARGET=27.0 -project PodSkipper.xcodeproj -scheme PodSkipperScreens -destination "id=$SIM" \
  -derivedDataPath build/DerivedData -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:PodSkipperUITests/ScreenshotTests/$TEST > build/test-$TAG.log 2>&1
rc=$?
grep -E "error:|Test Case .* (passed|failed)|XCTAssert|failed \(" build/test-$TAG.log | head -12 | cut -c1-220
echo "== $TAG rc=$rc $(date '+%T')"
