#!/usr/bin/env python3
"""Pass 90 P1: where would fp16 overflow in a trained Ettin encoder? fp32 forward of one real 2,048-token window
(bench.py's real_window) with T400's (or any tagger .pt's) encoder weights; per layer: max |residual|, max |x|² mean
inside each norm (what an fp16 variance sees), max |MLP pre-activation|, max |gated product|, max attention logit.
    actdiag.py <size> [pt]  → one JSON line per layer + a summary line"""
import json, sys, importlib.util
import numpy as np, torch
sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p88/ane")
spec = importlib.util.spec_from_file_location("bench", "/Users/shashankpandya/Developer/podskipper/build/p88/ane/bench.py")
bench = importlib.util.module_from_spec(spec); spec.loader.exec_module(bench)
from transformers import AutoModel, AutoTokenizer
size = sys.argv[1]; pt = sys.argv[2] if len(sys.argv) > 2 else None
name = f"jhu-clsp/ettin-encoder-{size}"; tok = AutoTokenizer.from_pretrained(name)
enc = AutoModel.from_pretrained(name, attn_implementation="eager").float().eval()
if pt:
    sd = {k[4:]: v.float() for k, v in torch.load(pt, map_location="cpu").items() if k.startswith("enc.")}
    print("loaded", enc.load_state_dict(sd, strict=False), flush=True)
ids, mask = bench.real_window(tok); n = int(mask.sum())
ids_t, mask_t = torch.from_numpy(ids).long(), torch.from_numpy(mask).long()
rec = {}
def norm_hook(nm):
    def f(mod, inp, out):
        x = inp[0][0, :n].double()
        rec.setdefault(nm, {})
        rec[nm]["in_max"] = float(x.abs().max()); rec[nm]["in_sq_mean_max"] = float((x ** 2).mean(-1).max())
        rec[nm]["in_sq_max"] = float((x ** 2).max()); rec[nm]["argmax_tok"] = int((x ** 2).mean(-1).argmax())
        rec[nm]["out_max"] = float(out[0, :n].abs().max())
    return f
def lin_hook(nm):
    def f(mod, inp, out):
        rec.setdefault(nm, {})["out_max"] = float(out[0, :n].abs().max())
    return f
for i, l in enumerate(enc.layers):
    for nn_, m in (("attn_norm", l.attn_norm), ("mlp_norm", l.mlp_norm)):
        if not isinstance(m, torch.nn.Identity): m.register_forward_hook(norm_hook(f"{i}.{nn_}"))
    l.mlp.Wi.register_forward_hook(lin_hook(f"{i}.Wi")); l.mlp.Wo.register_forward_hook(lin_hook(f"{i}.mlpWo"))
    l.attn.Wqkv.register_forward_hook(lin_hook(f"{i}.Wqkv")); l.attn.Wo.register_forward_hook(lin_hook(f"{i}.attnWo"))
enc.final_norm.register_forward_hook(norm_hook("final_norm"))
with torch.no_grad():
    out = enc(input_ids=ids_t, attention_mask=mask_t, output_hidden_states=True)
hs = out.hidden_states
for i, h in enumerate(hs):
    x = h[0, :n].double(); a = x.abs().max(-1).values
    top = torch.topk(a, 3)
    rec.setdefault(f"hs{i}", {}).update(res_max=float(a.max()), res_top_tok=[tok.convert_ids_to_tokens(int(ids[0, j])) for j in top.indices],
                                        res_top_pos=top.indices.tolist(), res_median=float(a.median()))
for k, v in rec.items(): print(json.dumps({"k": k, **{kk: (round(vv, 2) if isinstance(vv, float) else vv) for kk, vv in v.items()}}))
mx = lambda key: max(v.get(key, 0) for v in rec.values() if isinstance(v.get(key, 0), float))
print(json.dumps({"summary": True, "max_res": mx("res_max"), "max_norm_sq_mean": mx("in_sq_mean_max"), "max_norm_sq": mx("in_sq_max"),
                  "max_lin_out": mx("out_max"), "fp16_max": 65504}))
