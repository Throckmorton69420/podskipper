cd /Users/shashankpandya/Developer/podskipper; W="/Volumes/Samsung PSSD T9 Media/PodSkipper/p95"; K="/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/kdata"
build/p95/ng scan "$W/q.bin" "$W/all.bin" "$W/all.keys" "$K"/new6-episodes-*.json && echo "== phrase scan done $(date '+%T')" || echo "== phrase scan FAILED"
