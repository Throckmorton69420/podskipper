#!/usr/bin/env python3
"""Pass 81: a trained Ettin/ModernBERT tagger (tagger.py state dict) in the app's reader format (SentenceTagger.swift).

    export_modern.py <weights.pt> <out-dir> [name]      → <name>.bin (+ <name>.emb.bin)  (name: TaggerWeights)

"PSTG", version 1, header length, JSON header, float16 tensors, then the tokenizer as JSON. Same container as
tagger.py's ELECTRA export; the header's config says arch "modernbert" and names the part file that carries the token
embedding table (51.6 MB) — together they are 137 MB, and GitHub refuses a single file over 100 MB. Tensors as the
Python tagger names them without "enc."; the tokenizer = byte-level BPE vocabulary by id, merges in rank order, and the
added tokens (content, id, special) that are split out before the BPE."""
import json, os, struct, sys, glob
import numpy as np

BACKBONE = "jhu-clsp/ettin-encoder-68m"


def write_pstg(path, header, tensors, tail=b""):
    blob, infos = bytearray(), []
    for name, arr in tensors:
        a = np.asarray(arr, dtype=np.float32).astype("<f2")
        infos.append({"name": name, "shape": list(a.shape), "offset": len(blob)})
        blob += a.tobytes()
    header = dict(header, tensors=infos, vocab_offset=len(blob), vocab_length=len(tail))
    blob += tail
    hj = json.dumps(header).encode("utf-8")
    hj += b" " * ((-len(hj)) % 4)
    with open(path + ".part", "wb") as f:
        f.write(b"PSTG"); f.write(struct.pack("<II", 1, len(hj))); f.write(hj); f.write(bytes(blob))
    os.replace(path + ".part", path)
    print(f"   wrote {path} ({os.path.getsize(path) / 1e6:.1f} MB)")


def export(weights, out_dir, name="TaggerWeights", show_bias=0.0, blend_weight=None):
    import torch
    sd = torch.load(weights, map_location="cpu")
    snap = glob.glob(os.path.expanduser(
        "~/.cache/huggingface/hub/models--jhu-clsp--ettin-encoder-68m/snapshots/*/config.json"))
    cfg = json.load(open(snap[0]))
    tj = json.load(open(os.path.join(os.path.dirname(snap[0]), "tokenizer.json")))
    if not tj["model"]["vocab"]:
        raise SystemExit("tokenizer.json has no vocabulary")
    vocab = [None] * (max(tj["model"]["vocab"].values()) + 1)
    for t, i in tj["model"]["vocab"].items():
        vocab[i] = t
    added = [[a["content"], a["id"], bool(a["special"])] for a in tj["added_tokens"]]
    merges = [m if isinstance(m, str) else " ".join(m) for m in tj["model"]["merges"]]
    tokenizer = json.dumps({"vocab": vocab, "merges": merges, "added": added}).encode("utf-8")
    H = sd["mid.weight"].shape[1] - 22
    assert H == cfg["hidden_size"]
    config = {"arch": "modernbert", "vocab_size": cfg["vocab_size"], "hidden": H, "layers": cfg["num_hidden_layers"],
              "heads": cfg["num_attention_heads"], "intermediate": cfg["intermediate_size"],
              "max_pos": cfg["max_position_embeddings"], "emb_size": H, "ln_eps": cfg["norm_eps"], "nfeat": 22,
              "mid": sd["mid.weight"].shape[0], "sent_cap": 96, "maxlen": 2048, "cls_id": cfg["cls_token_id"],
              "sep_id": cfg["sep_token_id"], "unk_id": 50280, "global_every": cfg["global_attn_every_n_layers"],
              "local_window": cfg["local_attention"], "rope_global": cfg["global_rope_theta"],
              "rope_local": cfg["local_rope_theta"] or cfg["global_rope_theta"], "show_bias": float(show_bias)}
    if blend_weight is not None:
        config["blend_weight"] = float(blend_weight)
    assert cfg["hidden_activation"] == "gelu" and not cfg["attention_bias"] and not cfg["mlp_bias"] and not cfg["norm_bias"]
    main, emb = [], []
    for k, v in sd.items():
        n = k[4:] if k.startswith("enc.") else k
        (emb if n == "embeddings.tok_embeddings.weight" else main).append((n, v.float().numpy()))
    assert len(emb) == 1
    os.makedirs(out_dir, exist_ok=True)
    part = f"{name}.emb.bin"
    write_pstg(os.path.join(out_dir, part), {"config": config, "part_of": f"{name}.bin"}, emb)
    write_pstg(os.path.join(out_dir, f"{name}.bin"), {"config": config, "parts": [part]}, main, tokenizer)


if __name__ == "__main__":
    import argparse
    a = argparse.ArgumentParser()
    a.add_argument("weights"); a.add_argument("out_dir"); a.add_argument("--name", default="TaggerWeights")
    a.add_argument("--show-bias", type=float, default=0.0); a.add_argument("--blend-weight", type=float)
    x = a.parse_args()
    export(x.weights, x.out_dir, x.name, x.show_bias, x.blend_weight)
