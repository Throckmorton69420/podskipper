#!/usr/bin/env python3
"""Pass 89e: what share of a stage-1 shard's episodes have one teacher's log-probs anywhere under SSD p88/labout — the
Mac's t6-<model>-mac-<part>.npz and a Kaggle slot's <slot>/<owner>/t6-<model>-<rank>-<part>.npz (named by GPU rank, not
by shard, so only the episode keys say which shard a file covers). Exit 0 when the share reaches the threshold.
    have_labels.py <labout dir> <model: e150|s3b|t400> <new6-episodes-g.json> [threshold, default 0.99]"""
import glob, json, sys
import numpy as np

labout, model, shard = sys.argv[1:4]
need = float(sys.argv[4]) if len(sys.argv) > 4 else 0.99
want = {e["k"] for e in json.load(open(shard))}
have = set()
for f in glob.glob(f"{labout}/**/t6-{model}-*.npz", recursive=True):   # dot-named partial files don't match
    have.update(k for k in np.load(f).files if k in want)
share = len(have) / max(1, len(want))
print(f"{model}: {len(have)}/{len(want)} episodes labelled ({share:.3f})")
sys.exit(0 if share >= need else 1)
