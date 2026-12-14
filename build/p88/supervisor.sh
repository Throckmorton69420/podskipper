#!/bin/zsh
# Pass 89: one detached supervisor for every long Reader job, so nothing depends on the chat staying open.
# Every 5 min: each local job (pid file from detach.py) is alive or finished; a job that died unfinished is restarted
# (all are resumable), at most 3 times per job, with an ALERT. Every 15 min: Kaggle status of every kernel listed in
# build/p88/supervisor-kernels.txt ("<owner/slug> <HOME>"), one CHANGE line per status change. Disk / swap checks.
# Every 30 min a STATUS line (shards built, labelled, Kaggle states). ALERT lines also raise a macOS notification.
#   Tools/ReaderData/detach.py build/p88/logs/supervisor.log zsh build/p88/supervisor.sh
# In-session: Monitor on `tail -F build/p88/logs/supervisor.log | grep -E "ALERT|CHANGE|DONE|STATUS"`.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin; setopt nullglob
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python; K=~/Developer/pk-ml/bin/kaggle; SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper"
ts() { date '+%m-%d %T'; }
alert() { echo "$(ts) ALERT $*"; osascript -e "display notification \"$*\" with title \"PodSkipper lab\"" >/dev/null 2>&1; }
typeset -A RESTARTS LAST
# name | log | finished marker (grep -E) | restart command (empty = do not restart; report only)
JOBS=(
  "label-loop|build/p88/logs/label-mac.log|label-loop done|zsh build/p88/stage1/label-loop.sh"
  "build-all|build/p88/logs/build-all.log|build-all done|zsh build/p88/stage1/build-all.sh"
  "after-t400|build/p88/logs/after-t400.log|after-t400 done|"
  "t400-eval|build/p88/logs/after-t400-eval.log|== t400 eval|"
)
alive() { local p; p=$(cat "$1.pid" 2>/dev/null) || return 1; [ -n "$p" ] && kill -0 "$p" 2>/dev/null; }
check_jobs() {
  local j name log fin cmd
  for j in $JOBS; do
    IFS='|' read -r name log fin cmd <<< "$j"
    [ -f "$log" ] || continue
    if grep -qE "$fin" "$log"; then
      [ "${LAST[$name]:-}" = done ] || { echo "$(ts) DONE $name"; LAST[$name]=done; }; continue
    fi
    alive "$log" && { LAST[$name]=alive; continue; }
    if [ -z "$cmd" ]; then
      [ "${LAST[$name]:-}" = dead ] || { alert "$name died unfinished (no auto-restart): tail $log"; LAST[$name]=dead; }; continue
    fi
    if (( ${RESTARTS[$name]:-0} >= 3 )); then
      [ "${LAST[$name]:-}" = gaveup ] || { alert "$name died 3 times; left stopped: tail $log"; LAST[$name]=gaveup; }; continue
    fi
    RESTARTS[$name]=$(( ${RESTARTS[$name]:-0} + 1 ))
    alert "$name died unfinished; restart ${RESTARTS[$name]}/3 (last lines: $(tail -2 "$log" | tr '\n' ' ' | cut -c1-160))"
    $PY Tools/ReaderData/detach.py "$log" ${=cmd}
  done
}
typeset -A KST
check_kaggle() {
  local slug home st
  [ -f build/p88/supervisor-kernels.txt ] || return
  while read -r slug home; do
    [[ -z "$slug" || "$slug" == \#* ]] && continue
    st=$(HOME=$home $K kernels status "$slug" 2>&1 | tail -1 | sed -E 's/.*KernelWorkerStatus\.([A-Z_]+).*/\1/')
    [[ "$st" == *denied* || "$st" == *rror* ]] && st="?($st)"; st=${st:0:60}
    if [ "${KST[$slug]:-}" != "$st" ]; then
      echo "$(ts) CHANGE kaggle $slug ${KST[$slug]:-start} -> $st"
      [[ "$st" == ERROR || "$st" == CANCEL* ]] && alert "kaggle $slug $st"
      KST[$slug]=$st
    fi
  done < build/p88/supervisor-kernels.txt
}
check_disk() {
  local s i sw
  s=$(df -g "$SSD" 2>/dev/null | awk 'NR==2{print $4}'); i=$(df -g / | awk 'NR==2{print $4}')
  [ -z "$s" ] && alert "SSD not mounted"
  edge ssd "$([ -n "$s" ] && (( s < 50 )) && echo 1)" "SSD free ${s} GB"
  edge internal "$( (( i < 10 )) && echo 1)" "internal free ${i} GB"
  # Swap is not given back eagerly, so the alert is the kernel's own pressure level (2 warn, 4 critical) or swap
  # nearly full; each fires once when it starts and once more if it clears and comes back.
  sw=$(sysctl -n vm.swapusage | sed -E 's/.*used = ([0-9.]+)M.*/\1/'); sw=${sw%.*}
  pl=$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null || echo 1)
  edge pressure "$( (( pl >= 2 )) && echo 1)" "memory pressure level $pl (swap ${sw} MB)"
  edge swap "$( (( sw > 8600 )) && echo 1)" "swap ${sw} MB used of $(sysctl -n vm.swapusage | sed -E 's/total = ([0-9.]+)M.*/\1/')"
}
typeset -A EDGE
edge() {  # edge <key> <1 when the condition holds> <message>
  if [ "$2" = 1 ]; then [ "${EDGE[$1]:-}" = 1 ] || { alert "$3"; EDGE[$1]=1; }
  else [ "${EDGE[$1]:-}" = 1 ] && echo "$(ts) CLEARED $1"; EDGE[$1]=0; fi
}
status() {
  local built labelled kst=""
  built=$(ls "$SSD/p88/kdata" 2>/dev/null | grep -c '^new6-episodes-'); local -a d; d=("$SSD"/p88/labout/*/done-*(N)); labelled=${#d}
  for k in ${(k)KST}; do kst+="$k=${KST[$k]} "; done
  echo "$(ts) STATUS shards built $built/75, labelled $labelled; $(tail -1 build/p88/logs/label-cm-s3b.log 2>/dev/null | cut -c1-60); $kst"
}
echo "$(ts) supervisor start (pid $$)"
n=0
while true; do
  check_jobs; check_disk
  (( n % 3 == 0 )) && check_kaggle
  (( n % 6 == 0 )) && status
  n=$(( n + 1 )); sleep 300
done
