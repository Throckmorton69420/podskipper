cd /Users/shashankpandya/Developer/podskipper; W="/Volumes/Samsung PSSD T9 Media/PodSkipper/p95"; K="/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/kdata"
build/p95/ng scan "$W/podq.bin" "$W/podm.bin" "$W/podm.keys" "$K"/new6-episodes-*.json && echo "== pod scan done $(date '+%T')" || echo "== pod scan FAILED"
