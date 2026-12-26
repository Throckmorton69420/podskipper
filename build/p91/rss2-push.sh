#!/bin/zsh
# rss-push.sh <A|B|C> <student kernel slug>: score the held-out podcast set with s3b, t400 and that student on its own account.
cd /Users/shashankpandya/Developer/podskipper; typeset -A O H; O=(A throck B ionisger C pandscar); H=(A /Users/shashankpandya B /Users/shashankpandya/.kaggle-b C /Users/shashankpandya/.kaggle-c)
a=$1; o=$O[$a]; K=~/Developer/pk-ml/bin/kaggle; S="/Volumes/Samsung PSSD T9 Media/PodSkipper/p91/rss2"; D="$S/data-$o"; mkdir -p "$D"
ln -f "$S/data/rss-episodes.json" "$D/"; echo "{\"title\": \"p91-rssj\", \"id\": \"$o/p91-rssj\", \"licenses\": [{\"name\": \"CC0-1.0\"}]}" > "$D/dataset-metadata.json"
HOME=$H[$a] $K datasets create -p "$D" 2>&1 | tail -1
until HOME=$H[$a] $K datasets status $o/p91-rssj 2>&1 | grep -q ready; do sleep 20; done
P=build/p91/kaggle/push/p91-rssj-pred-$o; mkdir -p $P; cp build/p91/kaggle/rss/rss.py $P/
echo "{\"id\": \"$o/p91-rssj-pred\", \"title\": \"p91-rssj-pred\", \"code_file\": \"rss.py\", \"language\": \"python\", \"kernel_type\": \"script\", \"is_private\": \"true\", \"enable_gpu\": \"true\", \"enable_tpu\": \"false\", \"enable_internet\": \"true\", \"machine_shape\": \"NvidiaTeslaT4\", \"dataset_sources\": [\"$o/p91-rssj\", \"$o/p91-teachers\"], \"competition_sources\": [], \"kernel_sources\": [\"$o/$2\"]}" > $P/kernel-metadata.json
HOME=$H[$a] $K kernels push -p $P 2>&1 | tail -2
