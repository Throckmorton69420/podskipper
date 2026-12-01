#!/usr/bin/env python3
"""Pass 79: ATTN=banded with batches of B > 1 (predict()'s 16-window chunks). Pass 78's banded attention passed 5-D
(B, H, blocks, ...) tensors to SDPA; MPS raises "view size is not compatible" for any B > 1 (the stage1.pt scoring crash,
build/p78/ettin.log). Checks, on CPU and (when present) MPS, with real Ettin-68M weights:
  1. a padded batch of 3 windows (2,048 / 1,500 / 333 tokens) runs, and each window's hidden states equal the same
     window run alone (B = 1) — to within stock SDPA's own batched-vs-alone gap (x2, floor 1e-4);
  2. banded agrees with stock SDPA on that batch to within 2x the SDPA-vs-eager fp32 gap (as Pass 78's B = 2 CPU test);
  3. the tagger's predict() over a 3-window episode gives the same probabilities with banded and stock SDPA.
    HF_HUB_OFFLINE=1 ~/Developer/pk-ml/bin/python -I build/p79/test_tagger_banded_batch.py"""
import os
import sys

os.environ.setdefault("HF_HUB_OFFLINE", "1")
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab")
import torch  # noqa: E402
from transformers import AutoTokenizer  # noqa: E402

import tagger as T  # noqa: E402

ETTIN = "jhu-clsp/ettin-encoder-68m"
TOK = AutoTokenizer.from_pretrained(ETTIN)
LENS = [2048, 1500, 333]
DEVICES = ["cpu"] + (["mps"] if torch.backends.mps.is_available() else [])
T.register_banded_attention()
from transformers import AttentionInterface  # noqa: E402
_BANDED = AttentionInterface._global_mapping["banded_sdpa"]
SEEN = []


def _counting(module, query, *a, **kw):
    SEEN.append((query.shape[0], kw.get("sliding_window")))
    return _BANDED(module, query, *a, **kw)
AttentionInterface.register("banded_sdpa", _counting)


def encoder(impl, dev):
    T.CTX, T.ATTN, T.INIT = 0, "", ""
    torch.manual_seed(0)
    m = T.build_model(ETTIN).eval().to(dev)
    m.enc.config._attn_implementation = impl
    return m


def batch(dev):
    g = torch.Generator().manual_seed(7)
    ids = torch.full((len(LENS), max(LENS)), TOK.pad_token_id, dtype=torch.long)
    mask = torch.zeros_like(ids)
    for b, L in enumerate(LENS):
        ids[b, :L] = torch.randint(1000, 40000, (L,), generator=g); mask[b, :L] = 1
    return ids.to(dev), mask.to(dev)


def hidden(m, ids, mask):
    with torch.no_grad():
        return m.enc(input_ids=ids, attention_mask=mask).last_hidden_state.float().cpu()


def batched_vs_alone(m, ids, mask):
    hb = hidden(m, ids, mask)
    gap = 0.0
    for b, L in enumerate(LENS):
        ha = hidden(m, ids[b:b + 1, :L], mask[b:b + 1, :L])
        gap = max(gap, (hb[b, :L] - ha[0]).abs().max().item())
    return hb, gap


def test_banded_batch_runs_and_matches_each_window_alone():
    for dev in DEVICES:
        ids, mask = batch(dev)
        _, ref = batched_vs_alone(encoder("sdpa", dev), ids, mask)
        SEEN.clear()
        hb, got = batched_vs_alone(encoder("banded_sdpa", dev), ids, mask)
        assert sum(1 for b, w in SEEN if b == len(LENS) and w) == 12, SEEN   # Ettin's 12 local layers, banded at B = 3
        assert hb.shape == (len(LENS), max(LENS), 512)
        print(f"   {dev}: banded batched-vs-alone {got:.2e} (sdpa {ref:.2e})")
        assert got <= max(2 * ref, 1e-4), (dev, got, ref)


def test_banded_batch_agrees_with_stock_attention():
    for dev in DEVICES:
        ids, mask = batch(dev)
        h = {impl: hidden(encoder(impl, dev), ids, mask) for impl in ("sdpa", "eager", "banded_sdpa")}

        def gap(a, b):
            return max((h[a][k, :L] - h[b][k, :L]).abs().max().item() for k, L in enumerate(LENS))
        ref, got = gap("sdpa", "eager"), gap("sdpa", "banded_sdpa")
        print(f"   {dev}: banded-vs-sdpa {got:.2e} (sdpa-vs-eager {ref:.2e})")
        assert got <= max(2 * ref, 1e-4), (dev, got, ref)


def test_predict_with_banded_matches_stock():
    words = "the show today our sponsor code offer back episode listen guys great support link free trial".split()
    sents, t = [], 0.0
    for i in range(420):
        text = " ".join(words[(i * 7 + j) % len(words)] for j in range(5 + i % 9)) + "."
        sents.append({"text": text, "start": t, "end": t + 4.0}); t += 4.5
    ep = {"sents": sents, "labels": [None] * len(sents), "weight": 1.0}
    T.MAXLEN = 1024
    dev = DEVICES[-1]
    try:
        p = {impl: T.predict(encoder(impl, dev), ep, TOK) for impl in ("sdpa", "banded_sdpa")}
    finally:
        T.MAXLEN = int(T.E("MAXLEN", "512"))
    assert len(T.windows(T.encode_episode(ep, TOK), 1022)) >= 3          # several windows → B > 1 in one chunk
    d = abs(p["sdpa"] - p["banded_sdpa"]).max()
    print(f"   {dev}: predict |Δp| {d:.2e}")
    assert d < 1e-3, d


if __name__ == "__main__":
    for name, fn in list(globals().items()):
        if name.startswith("test_"):
            fn(); print("ok", name)
