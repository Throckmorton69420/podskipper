#!/usr/bin/env python3
"""Pass 77 Track 2 smoke test (pre-registered, build/p77/architecture-decision.md §4): the shipped tagger head on
jhu-clsp/ettin-encoder-68m at MAXLEN 2048, through tagger.py's own build_model / window_item / collate.

    ettin_smoke.py [batch]      → build/p77/ettin-smoke.json

Checks: tokenizer specials, shapes, finite loss, loss falls over 20 steps on one fixed batch, s/step and tokens/s on
MPS, peak MPS memory, float16-rounded vs float32 probabilities, torch.export of the encoder at 2048 tokens (CPU),
CPU forward latency per 2048-token window (on-device budget proxy), and the exact number of training windows the
Track 2 corpus yields (same environment as Gate L) → hours per epoch."""
import json, math, os, sys, time
os.environ.setdefault("BACKBONE", "jhu-clsp/ettin-encoder-68m")
os.environ.setdefault("MAXLEN", "2048")
for k, v in {"HOLD_TEST": "1", "HOLD_MULTIGENRE": "1", "PU": "1", "PU_ANCHOR": "0.1", "WEAK_OVER_SHOW": "1", "WEAK_W": "0.5"}.items():
    os.environ.setdefault(k, v)
ROOT = "/Users/shashankpandya/Developer/podskipper"
P = os.path.expanduser("~/Developer/pk-data")
os.environ.setdefault("WEAK", f"{ROOT}/build/p73/weak/ends-agree.json,{ROOT}/build/p70/weak/patterns-agree.json")
os.environ.setdefault("EXTERNAL", f"{P}/sb58/episodes.json,{P}/sb65/episodes.json,{P}/sb66/episodes.json,"
                                  f"{ROOT}/build/p69/weak/patterns-episodes.json")
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab")
import numpy as np  # noqa: E402
import torch  # noqa: E402
import tagger as T  # noqa: E402
import reader_distill as rd  # noqa: E402
from transformers import AutoTokenizer  # noqa: E402

BATCH = int(sys.argv[1]) if len(sys.argv) > 1 else 2
rep = {"backbone": T.BACKBONE, "maxlen": T.MAXLEN, "batch": BATCH, "promo_w": T.PROMO_W}


def say(k, v):
    rep[k] = v
    print(f"{k}: {v}", flush=True)


tok = AutoTokenizer.from_pretrained(T.BACKBONE)
say("specials", {"cls": tok.cls_token_id, "sep": tok.sep_token_id, "pad": tok.pad_token_id, "unk": tok.unk_token_id,
                 "vocab": tok.vocab_size})
assert None not in (tok.cls_token_id, tok.sep_token_id, tok.pad_token_id), "tokenizer lacks cls/sep/pad"

t0 = time.time()
eps = rd.external_episodes()
for ep in eps:
    ep["weight"] = 1.0
cls, sep, pad = tok.cls_token_id, tok.sep_token_id, tok.pad_token_id
items, ntok = [], 0
for ep in eps:
    sid = T.encode_episode(ep, tok)
    for a, b in T.windows(sid, T.MAXLEN - 2):
        it = T.window_item(ep, a, b, cls, sep)
        if any(l != -100 for l in it["labels"]):
            items.append(it); ntok += len(it["ids"])
say("corpus", {"episodes": len(eps), "training windows": len(items), "tokens": ntok,
               "mean window tokens": round(ntok / max(1, len(items))), "seconds to tokenise": round(time.time() - t0)})

dev = T.device()
model = T.build_model(T.BACKBONE).to(dev)
say("params M", round(sum(p.numel() for p in model.parameters()) / 1e6, 2))
cfg = model.enc.config
say("encoder", {"type": cfg.model_type, "layers": cfg.num_hidden_layers, "hidden": cfg.hidden_size,
                "max positions": getattr(cfg, "max_position_embeddings", None)})

full = sorted(items, key=lambda x: -len(x["ids"]))[:BATCH]          # the longest windows: worst-case memory
ids, mask, spans, side, labs, wts = T.collate(full, pad, dev)
say("batch shapes", {"ids": list(ids.shape), "sentences": int(spans.shape[0]), "labelled": int((labs != -100).sum())})
opt = torch.optim.AdamW([{"params": model.enc.parameters(), "lr": 1e-4},
                         {"params": list(model.mid.parameters()) + list(model.out.parameters()), "lr": 1e-3}])
model.train(); losses, times = [], []
for step in range(20):
    t1 = time.time()
    logits = model(ids, mask, spans, side)
    keep = labs != -100
    loss = (torch.nn.functional.cross_entropy(logits[keep], labs[keep], reduction="none") * wts[keep]).sum() / wts[keep].sum()
    opt.zero_grad(); loss.backward(); torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0); opt.step()
    if dev.type == "mps":
        torch.mps.synchronize()
    losses.append(round(loss.item(), 4)); times.append(time.time() - t1)
    assert math.isfinite(loss.item()), "non-finite loss"
say("losses", losses)
say("loss falls", bool(losses[-1] < 0.5 * losses[0]))
sps = float(np.median(times[3:]))
say("s/step (median, steps 4-20)", round(sps, 3))
say("tokens/s", round(BATCH * ids.shape[1] / sps))
if dev.type == "mps":
    say("mps driver memory GiB", round(torch.mps.driver_allocated_memory() / 2**30, 2))
steps_epoch = math.ceil(len(items) / BATCH)
say("est. hours per epoch (longest-window timing, upper bound)", round(steps_epoch * sps / 3600, 1))
say("est. hours per epoch (scaled by mean window length)",
    round(steps_epoch * sps * (ntok / len(items)) / ids.shape[1] / 3600, 1))

# float16-rounded vs float32 (the app runs float16 weights)
model.eval()
with torch.no_grad():
    p32 = torch.softmax(model(ids, mask, spans, side), 1).float().cpu()
    m16 = T.half_rounded(model).eval()
    p16 = torch.softmax(m16(ids, mask, spans, side), 1).float().cpu()
say("float16-rounded max |dp|", float((p32 - p16).abs().max()))

# CPU latency per 2048-token window and torch.export of the encoder (export feasibility)
cpu = m16.to("cpu").float().eval()
one = [x.to("cpu") for x in (ids[:1], mask[:1])]
with torch.no_grad():
    cpu.enc(input_ids=one[0], attention_mask=one[1])
    t1 = time.time()
    for _ in range(3):
        cpu.enc(input_ids=one[0], attention_mask=one[1])
lat = (time.time() - t1) / 3
say("CPU s per 2048-token window (M1 Pro, fp32)", round(lat, 2))
say("est. CPU s per episode-hour (≈ 12k tokens/h, 2× overlap)", round(lat * 2 * 12000 / 2048))
try:
    class Enc(torch.nn.Module):
        def __init__(self, e):
            super().__init__(); self.e = e

        def forward(self, i, m):
            return self.e(input_ids=i, attention_mask=m).last_hidden_state
    ex = torch.export.export(Enc(cpu.enc).eval(), (one[0], one[1]))
    say("torch.export encoder @2048", f"ok ({len(ex.graph.nodes)} graph nodes)")
except Exception as e:  # noqa: BLE001
    say("torch.export encoder @2048", f"FAILED: {type(e).__name__}: {str(e)[:300]}")
json.dump(rep, open(f"{ROOT}/build/p77/ettin-smoke.json", "w"), indent=1)
print("wrote build/p77/ettin-smoke.json")
