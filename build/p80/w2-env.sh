# Pass 80 Wave 2 env (pre-registered, build/p80/architecture-decision.md §4) — sourced by run-w2.sh, probe-w2.sh and the
# fail-closed leakcheck so all three see exactly the same corpus. zsh; quotes every SSD path (it has spaces).
P="$HOME/Developer/pk-data"
SSD="/Volumes/Samsung PSSD T9 Media/PodSkipper/p80"
export HOLD_TEST=1 HOLD_MULTIGENRE=1 PU=1 PU_ANCHOR=0.1 WEAK_OVER_SHOW=1 WEAK_W=0.5 VECLIB_MAXIMUM_THREADS=1 HF_HUB_OFFLINE=1
export WEAK="$PWD/build/p73/weak/ends-agree.json,$PWD/build/p70/weak/patterns-agree.json,$PWD/build/p80/weak/mid-core.json"
export EXTERNAL="$P/sb58/episodes.json,$P/sb65/episodes.json,$P/sb66/episodes.json,$PWD/build/p69/weak/patterns-episodes.json,$SSD/sporc-mid-episodes.json"
export BACKBONE=jhu-clsp/ettin-encoder-68m MAXLEN=2048 PRE_EPOCHS=0.5 SEEDS=17 LR=2e-5 HEAD_LR=2e-4
export LEAD_W=3 LEAD_REACH=3
export BATCH=1 ACCUM=2 ATTN=banded AMP=0 TPAD=256 ROWPAD=64 BUCKET=8 EMPTY_CACHE=10 GRAD_CKPT=0 LOG_EVERY=${LOG_EVERY:-100}
export ITEMS_CACHE="$SSD/items-2048-w2.npz"
export PYTORCH_MPS_HIGH_WATERMARK_RATIO=0.7 PYTORCH_MPS_LOW_WATERMARK_RATIO=0.5
