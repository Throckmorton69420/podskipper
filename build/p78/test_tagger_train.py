#!/usr/bin/env python3
"""Pass 78: tagger.train_model's survivable-training options (AMP/TPAD/ROWPAD/BUCKET/ACCUM/CKPT) — off by default they
train bit-identically to the Pass 77 loop (git HEAD e18259c), a checkpoint + resume reproduces an uninterrupted run
exactly, padding changes no loss, a foreign checkpoint fails closed, and bucketing covers every window once.
CPU only, tiny random ELECTRA, cached electra-small tokenizer (offline).
    HF_HUB_OFFLINE=1 ~/Developer/pk-ml/bin/python -I build/p78/test_tagger_train.py"""
import copy
import importlib.util
import os
import random
import subprocess
import sys
import tempfile

os.environ.setdefault("HF_HUB_OFFLINE", "1")
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab")
import numpy as np  # noqa: E402
import torch  # noqa: E402
from transformers import AutoTokenizer, ElectraConfig, ElectraModel  # noqa: E402

import tagger as T  # noqa: E402

TMP = tempfile.mkdtemp(prefix="p78-tagger-")
TOK = AutoTokenizer.from_pretrained("google/electra-small-discriminator")
CPU = torch.device("cpu")


def tiny_backbone():
    path = os.path.join(TMP, "tiny-electra")
    if not os.path.exists(path):
        torch.manual_seed(0)
        cfg = ElectraConfig(vocab_size=TOK.vocab_size, embedding_size=16, hidden_size=16, num_hidden_layers=1,
                            num_attention_heads=2, intermediate_size=32, max_position_embeddings=128)
        ElectraModel(cfg).save_pretrained(path)
    return path


def old_tagger():
    src = subprocess.run(["git", "-C", ROOT, "show", "e18259c:Tools/DetectionLab/tagger.py"], capture_output=True,
                         text=True, check=True).stdout
    path = os.path.join(TMP, "tagger_p77.py")
    open(path, "w").write(src)
    spec = importlib.util.spec_from_file_location("tagger_p77", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


WORDS = "the show today our sponsor code offer back episode listen guys great support link free trial".split()


def episodes(n=6, seed=3):
    rng = random.Random(seed)
    out = []
    for k in range(n):
        sents, labels, t = [], [], 0.0
        for i in range(rng.randint(12, 30)):
            text = " ".join(rng.choice(WORDS) for _ in range(rng.randint(3, 12))) + "."
            sents.append({"text": text, "start": t, "end": t + 4.0}); t += 4.5
            labels.append(rng.choice(["C", "C", "C", "A", None]))
        ep = {"key": f"e{k}", "title": f"t{k}", "show": f"s{k % 3}", "sents": sents, "labels": labels, "weight": 1.0}
        if k % 2:
            ep["_U"] = ["O", "I"]
        if k == 4:
            ep["soft"] = [[0.7, 0.2, 0.02, 0.03, 0.03, 0.02] if i % 3 == 0 else None for i in range(len(sents))]
        out.append(ep)
    return out


def configure(mod, **kw):
    base = dict(BACKBONE=tiny_backbone(), MAXLEN=64, BATCH=2, EPOCHS=2.0, SEED=11, LR=1e-3, HEAD_LR=1e-3, PU=True,
                SWA=0.0, INIT="", CTX=0)
    if mod is T:
        base.update(AMP="0", TPAD=0, ROWPAD=0, BUCKET=0, GRAD_CKPT=False, ACCUM=1, EMPTY_CACHE=0, LOG_EVERY=10 ** 9,
                    CKPT="", CKPT_EVERY=0, PROBE=0, LEAN=False, ITEMS_CACHE="", ATTN="")
    base.update(kw)
    for k, v in base.items():
        setattr(mod, k, v)
    mod.device = lambda: CPU


def train(mod, **kw):
    configure(mod, **kw)
    m = mod.train_model(copy.deepcopy(episodes()), TOK, log=lambda *a: None)
    return {k: v.detach().clone() for k, v in m.state_dict().items()}


def same(a, b):
    return a.keys() == b.keys() and all(torch.equal(a[k], b[k]) for k in a)


def test_defaults_train_exactly_like_pass77():
    assert same(train(old_tagger()), train(T))


def test_checkpoint_resume_is_exact():
    full = train(T)
    ck = os.path.join(TMP, "resume.ckpt")
    train(T, CKPT=ck, CKPT_EVERY=1, PROBE=5)                # stops after 5 steps, checkpoint at step 5
    assert os.path.exists(ck)
    resumed = train(T, CKPT=ck, CKPT_EVERY=1, PROBE=0)      # picks up at step 5 and finishes
    assert not os.path.exists(ck), "the checkpoint is removed once training ends"
    assert same(full, resumed)


def test_resume_with_bucket_and_accum_is_exact():
    kw = dict(BUCKET=2, ACCUM=2, BATCH=1, TPAD=16, ROWPAD=8)
    full = train(T, **kw)
    ck = os.path.join(TMP, "resume2.ckpt")
    train(T, CKPT=ck, CKPT_EVERY=2, PROBE=4, **kw)
    assert same(full, train(T, CKPT=ck, CKPT_EVERY=2, **kw))


def test_lean_drops_episode_caches_and_trains_identically():
    ref = train(T)
    configure(T, LEAN=True)
    eps = copy.deepcopy(episodes())
    m = T.train_model(eps, TOK, log=lambda *a: None)
    assert all("_ids" not in e and "sents" not in e for e in eps)
    assert same(ref, {k: v.detach().clone() for k, v in m.state_dict().items()})
    configure(T)


def test_packed_window_cache_trains_identically():
    ref = train(T)
    path = os.path.join(TMP, "items.npz")
    configure(T)
    T.save_items(T.build_items(copy.deepcopy(episodes()), TOK), path, {"n": 1})
    items, info = T.load_items(path)
    assert info == {"n": 1} and len(items) > 0 and any("soft" in x for x in items) and any("allow" in x for x in items)
    configure(T, ITEMS_CACHE=path)
    m = T.train_model([], TOK, log=lambda *a: None)
    assert same(ref, {k: v.detach().clone() for k, v in m.state_dict().items()})
    os.environ["PROMO_W"] = "3"
    try:
        T.load_items(path)
    except SystemExit as e:
        assert "other settings" in str(e)
    else:
        raise AssertionError("a window cache built under other settings was used")
    finally:
        del os.environ["PROMO_W"]
    configure(T)


def test_banded_local_attention_is_the_same_function():
    """Ettin-68M (real weights, CPU): ATTN=banded vs stock SDPA on a padded 2-window batch of 700 and 461 tokens (T padded
    to 768: band edges and fully padded query blocks). Ettin amplifies fp32 rounding from layer 13 on (stock SDPA vs stock
    eager already differ by ~1e-2 there), so the yardstick is that gap: banded must sit within 2x of it on the hidden
    states and the tagger's logits, encoder gradient within 1e-3 relative L2 — and within 1e-4 of SDPA before the amplifying layers."""
    ettin = "jhu-clsp/ettin-encoder-68m"
    tok = AutoTokenizer.from_pretrained(ettin)
    g = torch.Generator().manual_seed(5)
    lens = [700, 461]
    ids = torch.full((2, 768), tok.pad_token_id, dtype=torch.long)
    mask = torch.zeros((2, 768), dtype=torch.long)
    for b, L in enumerate(lens):
        ids[b, :L] = torch.randint(1000, 40000, (L,), generator=g); mask[b, :L] = 1
    spans = torch.tensor([[0, 1, 40], [0, 300, 699], [1, 1, 200], [1, 400, 460]])
    side = torch.rand((4, T.NFEAT), generator=g)
    T.register_banded_attention()
    outs = {}
    for impl in ("sdpa", "eager", "banded_sdpa"):
        configure(T, BACKBONE=ettin)
        torch.manual_seed(0)
        m = T.build_model(ettin).eval()
        m.enc.config._attn_implementation = impl
        mids = []
        hook = m.enc.layers[12].register_forward_hook(lambda mod, i, o: mids.append((o[0] if isinstance(o, tuple) else o).detach()))
        logits = m(ids, mask, spans, side)
        hook.remove()
        logits.sum().backward()
        h = m.enc(input_ids=ids, attention_mask=mask).last_hidden_state.detach()
        grad = torch.cat([q.grad.flatten() for q in m.enc.parameters() if q.grad is not None])
        outs[impl] = (h, logits.detach(), grad, mids[0])

    def gap(a, b, i):
        x, y = outs[a][i], outs[b][i]
        if i in (0, 3):
            return max((x[k, :L] - y[k, :L]).abs().max().item() for k, L in enumerate(lens))
        return (x - y).abs().max().item()
    for i, name in enumerate(("hidden", "logits")):
        ref, got = gap("sdpa", "eager", i), gap("sdpa", "banded_sdpa", i)
        assert got <= max(2 * ref, 1e-5), (name, got, ref)
    g0, g1 = outs["sdpa"][2], outs["banded_sdpa"][2]
    assert ((g0 - g1).norm() / g0.norm()).item() < 1e-3          # measured 1.5e-4 (SDPA vs eager 5e-5)
    assert gap("sdpa", "banded_sdpa", 3) < 1e-4, gap("sdpa", "banded_sdpa", 3)
    configure(T)


def test_foreign_checkpoint_fails_closed():
    ck = os.path.join(TMP, "foreign.ckpt")
    train(T, CKPT=ck, CKPT_EVERY=1, PROBE=2)
    try:
        train(T, CKPT=ck, CKPT_EVERY=1, LR=5e-4)
    except SystemExit as e:
        assert "another run" in str(e)
    else:
        raise AssertionError("a checkpoint from another configuration was resumed")
    os.remove(ck)


def test_padding_changes_no_loss():
    configure(T)
    torch.manual_seed(0)
    model = T.build_model(T.BACKBONE).eval()
    eps = copy.deepcopy(episodes())
    items = []
    for ep in eps:
        sid = T.encode_episode(ep, TOK)
        items += [T.window_item(ep, a, b, TOK.cls_token_id, TOK.sep_token_id) for a, b in T.windows(sid, T.MAXLEN - 2)]
    batches = [items[i:i + 3] for i in range(0, len(items), 3)]
    assert any("soft" in x for b in batches for x in b) and any("allow" in x for b in batches for x in b)
    with torch.no_grad():
        plain = [T.batch_loss(model, b, TOK.pad_token_id, CPU).item() for b in batches]
        T.TPAD, T.ROWPAD = 32, 16
        padded = [T.batch_loss(model, b, TOK.pad_token_id, CPU).item() for b in batches]
        n_rows = T.collate(batches[0], TOK.pad_token_id, CPU)[2].shape[0]
        T.TPAD, T.ROWPAD = 0, 0
    assert n_rows % 16 == 0
    assert np.allclose(plain, padded, rtol=1e-5, atol=1e-6), (plain, padded)


def test_bucket_plan_covers_each_window_once_sorted_in_chunks():
    configure(T, BUCKET=3, BATCH=2)
    items = [{"ids": [0] * random.Random(i).randint(5, 200)} for i in range(37)]
    order = list(range(37)); random.Random(1).shuffle(order)
    plan = T.batch_plan(order, items)
    flat = [j for b in plan for j in b]
    assert sorted(flat) == list(range(37)) and all(1 <= len(b) <= 2 for b in plan)
    for c in range(0, 37, 6):
        chunk = [b for b in plan if set(b) <= set(order[c:c + 6])]
        assert all(len(items[b[0]]["ids"]) <= len(items[b[-1]]["ids"]) for b in chunk)
    configure(T)


if __name__ == "__main__":
    tests = [v for k, v in sorted(globals().items()) if k.startswith("test_")]
    for t in tests:
        t()
        print("ok", t.__name__, flush=True)
    print(f"{len(tests)}/{len(tests)} passed")
