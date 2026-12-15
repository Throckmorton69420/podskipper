#!/usr/bin/env python3
"""Pass 90: a trained Ettin tagger whose ENCODER runs as a Core ML model (convert_ne.py) → the app's reader file.

    export_neural_reader.py <weights.pt> <size: 400m> <out dir> <name> <encoder model dir name> [--show-bias B]

Same "PSTG" container as build/p81/export_modern.py, but only the head (mid/out) and the tokenizer: the config says
`encoder: "coreml"` and names the compiled model beside the file (`encoder_model`, e.g. ReaderT400.mlmodelc), which
SentenceTagger runs through NeuralReaderEncoder. `show_bias` is the operating point the app reads at while this reader
is in the ensemble (R1, T400 + S3b: +0.25, build/p89/RESULT-s4.md)."""
import argparse, glob, json, os, sys
sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p81")
from export_modern import write_pstg

a = argparse.ArgumentParser()
a.add_argument("weights"); a.add_argument("size"); a.add_argument("out_dir"); a.add_argument("name"); a.add_argument("model_name")
a.add_argument("--show-bias", type=float, default=0.25)
x = a.parse_args()
import torch
sd = torch.load(x.weights, map_location="cpu")
snap = glob.glob(os.path.expanduser(f"~/.cache/huggingface/hub/models--jhu-clsp--ettin-encoder-{x.size}/snapshots/*/config.json"))
cfg = json.load(open(snap[0])); tj = json.load(open(os.path.join(os.path.dirname(snap[0]), "tokenizer.json")))
vocab = [None] * (max(tj["model"]["vocab"].values()) + 1)
for t, i in tj["model"]["vocab"].items(): vocab[i] = t
added = [[t["content"], t["id"], bool(t["special"])] for t in tj["added_tokens"]]
merges = [m if isinstance(m, str) else " ".join(m) for m in tj["model"]["merges"]]
tokenizer = json.dumps({"vocab": vocab, "merges": merges, "added": added}).encode("utf-8")
H = sd["mid.weight"].shape[1] - 22
assert H == cfg["hidden_size"], (H, cfg["hidden_size"])
config = {"arch": "modernbert", "vocab_size": cfg["vocab_size"], "hidden": H, "layers": cfg["num_hidden_layers"],
          "heads": cfg["num_attention_heads"], "intermediate": cfg["intermediate_size"], "max_pos": cfg["max_position_embeddings"],
          "emb_size": H, "ln_eps": cfg["norm_eps"], "nfeat": 22, "mid": sd["mid.weight"].shape[0], "sent_cap": 96, "maxlen": 2048,
          "cls_id": cfg["cls_token_id"], "sep_id": cfg["sep_token_id"], "unk_id": 50280, "pad_id": cfg["pad_token_id"],
          "global_every": cfg["global_attn_every_n_layers"], "local_window": cfg["local_attention"],
          "rope_global": cfg["global_rope_theta"], "rope_local": cfg["local_rope_theta"] or cfg["global_rope_theta"],
          "show_bias": float(x.show_bias), "encoder": "coreml", "encoder_model": x.model_name}
head = [(k, sd[k].float().numpy()) for k in ("mid.weight", "mid.bias", "out.weight", "out.bias")]
os.makedirs(x.out_dir, exist_ok=True)
write_pstg(os.path.join(x.out_dir, f"{x.name}.bin"), {"config": config}, head, tokenizer)
