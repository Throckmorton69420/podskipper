#!/bin/zsh
# after-restart.sh: starts every round-2 / added-ads job on the Mac that isn't running and isn't finished (2 Jan 2027). Safe to run twice: a live job is left alone. All jobs are resumable.
# Kaggle training doesn't need this; r3drive.py only hands it from one session to the next.
#   zsh build/p98/after-restart.sh
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin; cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=$HOME/Developer/pk-ml/bin/python; SSD="/Volumes/Samsung PSSD T9 Media"
for i in {1..30}; do mount | grep -qF "on $SSD (" && break; sleep 4; done; mount | grep -qF "on $SSD (" || { echo "FAILED: the SSD isn't mounted"; exit 1; }
# A pid file can name another program after a restart, so the command line has to match too.
live() { local p; p=$(cat "$1.pid" 2>/dev/null); [ -n "$p" ] && ps -p "$p" -o command= 2>/dev/null | grep -qF -- "$2"; }
job() {  # job <log> <finished marker> <script, as in its command line> <command…>
  local log=$1 fin=$2 key=$3; shift 3
  grep -qF -- "$fin" "$log" 2>/dev/null && { echo "finished  $key"; return; }
  live "$log" "$key" && { echo "running   $key ($(cat "$log.pid"))"; return; }
  rm -f "$log.pid"; $PY -I Tools/ReaderData/detach.py "$log" "$@"; sleep 3
  live "$log" "$key" && echo "STARTED   $key ($(cat "$log.pid"))" || echo "FAILED    $key: $(tail -1 "$log" | cut -c1-200)"
}
live build/p98/added_get.log added_get.py || rm -f build/p98/added_get.log.pid   # added_tx.py waits while this pid exists
job build/p90/logs/supervisor.log "== never" build/p90/supervisor.sh zsh build/p90/supervisor.sh
job build/p95/r3drive.log "== round 2, second step complete" build/p95/r3drive.py $PY -u build/p95/r3drive.py
job build/p95/after5.log "== after5 complete" build/p95/after5.sh zsh build/p95/after5.sh stu5 build/p95/r3drive.log "$(cat build/p95/r3drive.log.pid)"
job build/p98/added_tx.log "== added_tx done" "build/p98/added_tx.py" $PY -I -u build/p98/added_tx.py
job build/p98/added_get2.log "== added_get2 done" build/p98/added_get2.py $PY -I -u build/p98/added_get2.py
job build/p98/added_tx2.log "== added_tx2 done" "build/p98/added_tx.py 2" $PY -I -u build/p98/added_tx.py 2
job build/p98/added_pair.log "== added_pair done" build/p98/added_pair.py $PY -u build/p98/added_pair.py
