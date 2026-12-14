#!/bin/zsh
# Pass 88: band-aware sliding attention (fp16band) for 68M (S3b weights) and 400M (base), timed like bench-big;
# then the trained e150 / S3b fp16 encoders for the Core ML stage-1 labeller (label_cm.py).
cd /Users/shashankpandya/Developer/podskipper
P=~/Developer/pk-ml/bin/python; W="/Volumes/Samsung PSSD T9 Media/PodSkipper/p86/lab5a"
echo "== band convert $(date)"
BAND=1 nice $P -I build/p88/ane/bench.py convert 68m "$W/s3b.pt" || exit 1
BAND=1 nice $P -I build/p88/ane/bench.py convert 400m || exit 1
echo "== band bench $(date)"
QUANTS=fp16band $P -I build/p88/ane/bench.py all 68m 400m && mv build/p88/ane/bench.json build/p88/ane/bench-band.json
echo "== labeller packages $(date)"
FP16_ONLY=1 OUTNAME=e150 nice $P -I build/p88/ane/bench.py convert 150m "$W/e150.pt" || exit 1
FP16_ONLY=1 OUTNAME=s3b nice $P -I build/p88/ane/bench.py convert 68m "$W/s3b.pt" || exit 1
echo "== band-and-labeller done $(date)"
