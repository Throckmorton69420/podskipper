#!/bin/zsh
# Pass 91: the Mac NE labeller (label-ne.sh) hit ANE error 47 three times on shard 67 while Bonsai 27B's P7 reads held
# the GPU and ~10 GB of swap (16 Dec 13:25–13:36). Restart it once those reads finish. Detached:
#   python3 -I Tools/ReaderData/detach.py build/p91/logs/after-bonsai-ne.log zsh build/p91/after-bonsai-ne.sh
cd /Users/shashankpandya/Developer/podskipper || exit 1
until grep -q "== done" build/p90/logs/p7-bonsai-27b.log 2>/dev/null; do sleep 120; done
echo "== bonsai done; restarting label-ne $(date '+%m-%d %T')"
exec python3 -I Tools/ReaderData/detach.py build/p91/logs/label-ne.log zsh build/p91/label-ne.sh
