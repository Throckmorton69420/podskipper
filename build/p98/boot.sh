#!/bin/zsh
# boot.sh: starts both simulators. Short of memory, `launchd_sim` often doesn't answer in time ("could not bind to session", ~16 s) and `bootstatus` would
# then wait for ever: a failed start is asked for again at once (12 tries); a started one gets 240 s to be ready.
for s in 4244A908-1D13-466F-98A0-ECD414C93650 A64F7C4E-3141-46D5-B0F3-53075815313B; do
  ok=0
  for try in 1 2 3 4 5 6 7 8 9 10 11 12; do
    e=$(xcrun simctl boot $s 2>&1); r=$?
    if [ $r != 0 ] && ! echo "$e" | grep -q "current state: Booted"; then echo "simulator $s: start $try: $(echo "$e" | tail -1 | cut -c1-110)"; sleep 3; continue; fi
    if perl -e 'alarm 240; exec @ARGV' xcrun simctl bootstatus $s >/dev/null 2>&1; then ok=1; break; fi
    echo "simulator $s: start $try not ready in 240 s"; xcrun simctl shutdown $s 2>/dev/null
  done
  [ $ok = 1 ] || { echo "== simulator $s FAILED to start"; exit 1; }
  echo "simulator $s ready $(date +%T)"
done
