#!/bin/zsh
# Pass 77 fallback: account B's (ionisger) mid-gemma-b run has sat QUEUED since 30 Nov 06:26 (Kaggle capacity on that
# account, as on 27 Nov). When account A's mid-gemma-a job ends, this answers as many of B's still-unanswered windows as
# A's leftover quota fits, on ACCOUNT A, under its own notebook slug (throck/podskipper-run-mid-gemma-b-on-a-b) and staging
# dir (build/p77/mid-gemma-b-on-a/). It never touches account B and never cancels anything.
#   start:  cd ~/Developer/podskipper && ~/Developer/pk-ml/bin/python -I Tools/ReaderData/detach.py build/p77/mid-gemma-b-on-a.log zsh build/p77/run-mid-gemma-b-on-a.sh <PID of the mid-gemma-a job>
# Exits 0 (logged) when: the 8 h wait times out, B is RUNNING/COMPLETE with output, or A has < 11 GPU-h.
set -euo pipefail
cd /Users/shashankpandya/Developer/podskipper
PY="$HOME/Developer/pk-ml/bin/python"
K="$HOME/Developer/pk-ml/bin/kaggle"
T="build/p75/teacher"
S="build/p77/mid-gemma-b-on-a"
LOCK="/tmp/mid-gemma-b-on-a.lock"
SECS_PER_WINDOW="14.8"   # Gemma-4-31B QAT on T4 x2, measured Pass 74/75
APID="${1:-}"

if [ -f "$LOCK" ] && kill -0 "$(cat "$LOCK")" 2>/dev/null; then echo "== $(date +%T) another copy runs (PID $(cat "$LOCK"))"; exit 0; fi
echo "$$" > "$LOCK"
trap 'rm -f "$LOCK"' EXIT

if [ -n "$APID" ] && kill -0 "$APID" 2>/dev/null; then
  echo "== $(date +%T) waiting for the mid-gemma-a job (PID $APID), 60 s polls, 8 h cap"
  waited=0
  while kill -0 "$APID" 2>/dev/null; do
    sleep 60; waited=$((waited + 60))
    if [ "$waited" -ge 28800 ]; then echo "== $(date +%T) mid-gemma-a still running after 8 h; exiting without launching"; exit 0; fi
  done
else
  echo "== $(date +%T) mid-gemma-a job ${APID:-?} not running; no wait"
fi

bst=$(HOME="$HOME/.kaggle-b" "$K" kernels status ionisger/podskipper-run-mid-gemma-b-b 2>&1 | tr 'A-Z' 'a-z' || true)
bout=0
[ -s "$T/mid-gemma-b/batch-output.jsonl" ] && bout=$(wc -l < "$T/mid-gemma-b/batch-output.jsonl" | tr -d ' ')
echo "== $(date +%T) account B mid-gemma-b: ${bst##*.} (${bout} answers on disk)"
case "$bst" in
  *running*) echo "== B is RUNNING: leaving B's share to B; exit"; exit 0 ;;
  *complete*) if [ "$bout" -gt 0 ]; then echo "== B is COMPLETE with output; exit"; exit 0; fi ;;
esac

left=$("$K" quota 2>/dev/null | awk '$1=="GPU"{gsub("h","",$3); print $3}' || true)
if [ -z "$left" ] || [ "${left%.*}" -lt 11 ]; then
  echo "== $(date +%T) account A has ${left:-?} GPU-h left (< 11): not launching. B's share waits for B or A's reset (refreshAt in kaggle quota)"; exit 0
fi
# answering hours = A's leftover − 1.2 h buffer − 1 h setup (kaggle_auto adds the setup hour to -t), at most 10
hours=$(awk -v l="$left" 'BEGIN{h=l-2.2; if (h>10) h=10; printf "%.1f", h}')
n=$(awk -v h="$hours" -v s="$SECS_PER_WINDOW" 'BEGIN{printf "%d", h*3600/s}')
mkdir -p "$S"
if [ ! -f "$S/batch-input.jsonl" ]; then
  "$PY" -I - "$T/mid-gemma-b/batch-input.jsonl" "$T/mid-gemma-b/batch-output.jsonl" "$S/batch-input.jsonl" "$n" <<'PYEOF'
import json, os, sys
src, ans, dst, n = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
done = set()
if os.path.exists(ans):
    for line in open(ans):
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if (row.get("response") or {}).get("status_code") == 200:
            done.add(row["custom_id"])
rows = [l for l in open(src) if l.strip() and json.loads(l)["custom_id"] not in done][:n]
with open(dst + ".tmp", "w") as f:
    f.writelines(rows)
os.replace(dst + ".tmp", dst)
print(f"staged {len(rows)} of B's unanswered windows (cap {n})")
PYEOF
fi
echo "== $(date +%T) launching mid-gemma-b-on-a on account A ($left GPU-h left, --hours $hours): $(wc -l < "$S/batch-input.jsonl" | tr -d ' ') windows"
echo "== Account B's queued run would answer these windows again. The Kaggle CLI cannot cancel a run; to stop it (his call):"
echo "   kaggle.com (signed in as ionisger) → Your Work → podskipper-run-mid-gemma-b-b → Versions → ⋯ → Stop,"
echo "   and stop its follower:  ~/Developer/pk-ml/bin/python -I Tools/ReaderData/kaggle_auto.py stop --kaggle-home \"\$HOME/.kaggle-b\""
"$PY" -I -u Tools/ReaderData/kaggle_auto.py batch --name mid-gemma-b-on-a --kaggle-home "$HOME" --hours "$hours" --restarts 0 \
  --max-sessions 1 --max-idle 1 --repo google/gemma-4-31B-it-qat-q4_0-gguf --pattern gemma-4-31B_q4_0-it.gguf \
  --input "$S/batch-input.jsonl"
echo "== mid-gemma-b-on-a done $(date +%T); fail-closed merge:"
rc=0
"$PY" -I build/p77/merge_mid_gemma.py merge --labels || rc=$?
echo "== script end $(date +%T) (merge exit $rc; 3 = B's share still incomplete, nothing written)"
