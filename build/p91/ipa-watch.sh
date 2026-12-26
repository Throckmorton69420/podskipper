#!/bin/zsh
# ipa-watch.sh <run id> <owner/repo>: one line when the GitHub build ends (unauthenticated, every 2 min).
for i in {1..45}; do L=$(curl -s "https://api.github.com/repos/$2/actions/runs/$1" | python3 -I -c "import json,sys; r=json.load(sys.stdin); print(r.get('status'), r.get('conclusion'))" 2>/dev/null)
 case "$L" in completed*) echo "== IPA run $1 $L"; exit 0;; esac; sleep 120; done; echo "== IPA run $1 FAILED to finish in 90 min: $L"
