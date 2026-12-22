#!/bin/zsh
# How long PodSkipper takes to open on a simulator's own library, and whether that is inside the budget.
#   Scripts/launch-check.sh <simulator id> [budget in ms]      without a budget it only reports
# Budget (Pass 93, debug build, iPhone 16 Pro simulator, 74 shows and 5,916 episodes): 3200. Measured 2,975 ms, spread 82 ms.
# Uses the last UI-test build (scheme PodSkipperScreens). Run it with nothing else working: a busy Mac makes it slower.
cd "$(dirname "$0")/.." || exit 1
RUN=$(ls -t "${DD:-build/DerivedData}"/Build/Products/PodSkipperScreens*.xctestrun 2>/dev/null | head -1)
[ -n "$RUN" ] || { echo "No UI-test build yet"; exit 1; }
# A simulator that has just started keeps the Mac busy for minutes: wait for quiet, five minutes at most.
quiet() { local l; l=$(sysctl -n vm.loadavg | awk '{print int($2)}'); [ "$l" -lt "${QUIET_LOAD:-12}" ]; }
xcrun simctl bootstatus "$1" -b > /dev/null 2>&1
for _ in {1..30}; do quiet && break; sleep 10; done
echo "Mac's load when it began: $(sysctl -n vm.loadavg | awk '{print $2}')"
MODE=build/ui-mode.txt; [ -f $MODE ] && cp $MODE $MODE.kept
trap '[ -f $MODE.kept ] && mv $MODE.kept $MODE || rm -f $MODE' EXIT
echo "LAB_PERF=1" > $MODE
LOG=$(mktemp)
xcodebuild test-without-building -xctestrun "$RUN" -destination "id=$1" -collect-test-diagnostics never \
  -only-testing:PodSkipperUITests/ResponsivenessLabUITests/testPass58PerfLaunch > "$LOG" 2>&1 || { grep -E "error:" "$LOG" | head -5; exit 1; }
# From each launch to the app being up, by the test's own log: Xcode's launch metric is missing on some libraries, and on the
# same run it reads about 0.13 s more. The first launch warms the simulator up and isn't counted.
python3 - "$LOG" "${2:-0}" <<'PY'
import re, sys
each, began = [], None
for at, what in re.findall(r't = +([\d.]+)s +(Launch com|Wait for com)', open(sys.argv[1], errors='replace').read()):
    if what == 'Launch com': began = float(at)
    elif began is not None: each.append(round((float(at) - began) * 1000)); began = None
each = each[1:]
if len(each) < 3: sys.exit('Fewer than three launches in the log')
ms, budget = sum(each) / len(each), float(sys.argv[2])
print(f'Launch: {ms:.0f} ms on average {each}' + (f', budget {budget:.0f} ms' if budget else ''))
sys.exit(1 if budget and ms > budget else 0)
PY
