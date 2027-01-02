#!/bin/zsh
# Ends at the first event after it starts (new milestone or error line, new diagnostics export, ended job, no labelling progress for 90 min) and says which. No expiry.
cd /Users/shashankpandya/Developer/podskipper; D="$HOME/Library/Mobile Documents/com~apple~CloudDocs"; L=(build/p95/r3drive.log build/p95/after5.log build/p98/added_get.log build/p98/added_tx.log build/p98/added_get2.log build/p98/added_tx2.log build/p98/added_pair.log)
ev() { grep -hE "== [a-z]|ERROR|FAILED|Traceback|Killed|MemoryError" $L | grep -vE "== mac labels: batch [0-9]+ (done|starts)"; }   # a finished batch is routine; a stall or an error is not
ex() { ls "$D/Downloads" "$D/PodSkipper" 2>/dev/null | grep -iE diagnostics | sort; }
n=$(ev | wc -l); e0=$(ex)
while true; do
  [ $(ev | wc -l) -gt $n ] && { for f in $L; do tail -3 $f | cut -c1-220; done; exit 0; }
  e=$(ex); [ "$e" != "$e0" ] && [ -n "$(comm -13 <(echo "$e0") <(echo "$e"))" ] && { echo "NEW EXPORT: $(comm -13 <(echo "$e0") <(echo "$e"))"; exit 0; }
  for p in $(grep -q 'second step complete' build/p95/r3drive.log || cat build/p95/r3drive.log.pid) $(grep -q '== after5 ' build/p95/after5.log || cat build/p95/after5.log.pid) $(for j in get tx get2 tx2 pair; do grep -q "== added_$j " build/p98/added_$j.log || { cat build/p98/added_$j.log.pid; echo; }; done) $(cat build/p90/logs/supervisor.log.pid); do   # mac_label.py ended 1 Jan 22:48, its batches done
    kill -0 $p 2>/dev/null || { echo "PROCESS ENDED: $p"; exit 0; }; done
  g=$(ls -t "/Volumes/Samsung PSSD T9 Media/PodSkipper/p95/lab/"M-mac-*/log 2>/dev/null | head -1)
  [ -n "$g" ] && kill -0 $(grep -oE '"child": [1-9][0-9]*' build/p95/mac-claim.json | grep -oE '[0-9]+') 2>/dev/null && [ $(( $(date +%s) - $(stat -f %m "$g" build/p95/mac_label.log | sort -n | tail -1) )) -gt 5400 ] && { echo "NO PROGRESS for 90 min: $g"; exit 0; }
  sleep 30
done
