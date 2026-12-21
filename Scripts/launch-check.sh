#!/bin/zsh
# How long PodSkipper takes to open on a simulator's own library, and whether that is inside the budget.
#   Scripts/launch-check.sh <simulator id> [budget in ms]      without a budget it only reports
# Uses the last UI-test build (scheme PodSkipperScreens). Run it with nothing else working: a busy Mac makes it slower.
cd "$(dirname "$0")/.." || exit 1
RUN=$(ls -t build/DerivedData/Build/Products/PodSkipperScreens*.xctestrun 2>/dev/null | head -1)
[ -n "$RUN" ] || { echo "No UI-test build yet"; exit 1; }
MODE=build/ui-mode.txt; [ -f $MODE ] && cp $MODE $MODE.kept
trap '[ -f $MODE.kept ] && mv $MODE.kept $MODE || rm -f $MODE' EXIT
echo "LAB_PERF=1" > $MODE
LOG=$(mktemp)
xcodebuild test-without-building -xctestrun "$RUN" -destination "id=$1" -collect-test-diagnostics never \
  -only-testing:PodSkipperUITests/ResponsivenessLabUITests/testPass58PerfLaunch > "$LOG" 2>&1 || { grep -E "error:" "$LOG" | head -5; exit 1; }
python3 - "$LOG" "${2:-0}" <<'PY'
import re, sys
line = next((l for l in open(sys.argv[1], errors='replace') if 'measured [' in l and 'average' in l), None)
if not line: sys.exit('No launch measurement in the log')
ms = float(re.search(r'average: ([0-9.]+)', line)[1]) * 1000
each = [round(float(x) * 1000) for x in re.search(r'values: \[([^\]]*)\]', line)[1].split(',')]
budget = float(sys.argv[2])
print(f'Launch: {ms:.0f} ms on average {each}' + (f', budget {budget:.0f} ms' if budget else ''))
sys.exit(1 if budget and ms > budget else 0)
PY
