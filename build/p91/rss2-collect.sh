#!/bin/zsh
# rss-collect.sh <HOME> <owner> <one expected file>: podcast-set predictions → p91/rss2/out/<owner>
cd /Users/shashankpandya/Developer/podskipper; source build/p91/kwait.sh; S="/Volumes/Samsung PSSD T9 Media/PodSkipper/p91/rss2/out/$2"
echo "$(date '+%m-%d %T') rss $2: $(kwait $1 $2/p91-rssj-pred 60)"; kfetch $1 $2/p91-rssj-pred "$S" $3 && echo "== rss $2 fetched $(date '+%T'): $(ls "$S" | tr '\n' ' ')" || echo "== rss $2 FAILED"
