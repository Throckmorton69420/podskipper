#!/bin/zsh
# Pass 91: every account gets the teachers (t400.pt, s3b.pt, tagger86.py → <owner>/p91-teachers); B and C get all 75
# stage-1 shards (→ <owner>/p91-stage1; A has them as throck/p90-stage1), so any account can label any shard.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
K=/Users/shashankpandya/Developer/pk-ml/bin/kaggle; S="/Volumes/Samsung PSSD T9 Media/PodSkipper"
up() { echo "== $2 $(date '+%m-%d %T')"; HOME=$1 $K datasets create -p "$3" 2>&1 | tail -1; }
up /Users/shashankpandya throck/p91-teachers "$S/p91/teachers-throck"
up /Users/shashankpandya/.kaggle-b ionisger/p91-teachers "$S/p91/teachers-ionisger"
up /Users/shashankpandya/.kaggle-c pandscar/p91-teachers "$S/p91/teachers-pandscar"
up /Users/shashankpandya/.kaggle-b ionisger/p91-stage1 "$S/p91/stage1-ionisger"
up /Users/shashankpandya/.kaggle-c pandscar/p91-stage1 "$S/p91/stage1-pandscar"
echo "== upload-all done $(date '+%m-%d %T')"
