#!/usr/bin/env python3
"""Pass 90 P1: layer-by-layer agreement of a PROBE package (convert_ne.py PROBE=...) with the fp32 HF forward.
    probediag.py <pkg> <cu> <pt>  → per probe: min / mean token cos, tokens < 0.99, max |Δ| / max |ref|"""
import json, os, sys, importlib.util
import numpy as np
pkg, cu, pt = sys.argv[1:4]
import torch
from transformers import AutoModel
spec = importlib.util.spec_from_file_location("b", "/Users/shashankpandya/Developer/podskipper/build/p88/ane/bench.py"); b = importlib.util.module_from_spec(spec); spec.loader.exec_module(b)
enc = AutoModel.from_pretrained("jhu-clsp/ettin-encoder-400m", attn_implementation="eager").float().eval()
enc.load_state_dict({k[4:]: v.float() for k, v in torch.load(pt, map_location="cpu").items() if k.startswith("enc.")}, strict=False)
r = np.load(f"{os.path.dirname(pkg)}/ref.npz"); ids, mask = r["ids"], r["mask"]; n = int(mask.sum())
with torch.no_grad():
    hs = enc(input_ids=torch.from_numpy(ids).long(), attention_mask=torch.from_numpy(mask).long(), output_hidden_states=True).hidden_states
import coremltools as ct
m = ct.models.MLModel(pkg, compute_units=getattr(ct.ComputeUnit, cu)); out = m.predict({"ids": ids, "mask": mask})
def cmp(a, g):
    a, g = a[0, :n].astype(np.float64), g[0, :n].astype(np.float64)
    cos = (a * g).sum(-1) / (np.linalg.norm(a, axis=-1) * np.linalg.norm(g, axis=-1) + 1e-12)
    return {"min_cos": round(float(cos.min()), 5), "mean_cos": round(float(cos.mean()), 6), "bad": int((cos < 0.99).sum()),
            "rel_err": round(float(np.abs(a - g).max() / np.abs(g).max()), 5), "finite": bool(np.isfinite(a).all())}
rows = {}
for k in sorted(out, key=lambda k: (k != "h", int(k[1:]) if k[1:].isdigit() else 0)):
    g = r["h"] if k == "h" else hs[int(k[1:]) + 1].numpy()
    rows[k] = cmp(out[k], g); print(cu, k, json.dumps(rows[k]), flush=True)
