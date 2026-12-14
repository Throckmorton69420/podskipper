#!/usr/bin/env python3
"""Pass 88: where does an fp16 Core ML encoder disagree with float32? Per-token cosine vs ref.npz for one package and
compute unit, the worst positions (with their token), and the agreement of SENTENCE MEANS (what the Reader's head reads:
cumulative-sum pooling over each sentence's tokens, CLS/SEP excluded) using the real window's sentence spans.
    tokdiag.py <pkg> <cu> [backbone]   → one JSON line"""
import json, os, sys
import numpy as np
pkg, cu = sys.argv[1], sys.argv[2]
tok = None
if len(sys.argv) > 3:                                  # before coremltools: loading it after a CPU_ONLY predict segfaulted
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(sys.argv[3])
import coremltools as ct
r = np.load(f"{os.path.dirname(pkg)}/ref.npz"); n = int(r["mask"].sum())
m = ct.models.MLModel(pkg, compute_units=getattr(ct.ComputeUnit, cu))
h = m.predict({"ids": r["ids"], "mask": r["mask"]})["h"][0, :n].astype(np.float64); g = r["h"][0, :n].astype(np.float64)
cos = (h * g).sum(-1) / (np.linalg.norm(h, axis=-1) * np.linalg.norm(g, axis=-1) + 1e-12)
bad = np.where(cos < 0.99)[0]
# sentence-sized spans over the content tokens (1..n-2): 25-token chunks ≈ a podcast sentence
spans = [(a, min(a + 25, n - 1)) for a in range(1, n - 1, 25)]
pc = lambda x: np.stack([x[a:b].mean(0) for a, b in spans])
P, Q = pc(h), pc(g); scos = (P * Q).sum(-1) / (np.linalg.norm(P, axis=-1) * np.linalg.norm(Q, axis=-1))
print(json.dumps({"pkg": pkg.split("/ane/")[-1], "cu": cu, "tokens": n, "bad_tokens": int(len(bad)),
                  "bad_pos": bad[:12].tolist(), "bad_tok": [tok.convert_ids_to_tokens(int(r["ids"][0, i])) for i in bad[:12]] if tok else None,
                  "min_cos_content": round(float(cos[1:n - 1].min()), 5), "min_cos_excl_bad": round(float(np.delete(cos, bad).min()), 5) if len(bad) < n else None,
                  "sent_min_cos": round(float(scos.min()), 6), "sent_mean_cos": round(float(scos.mean()), 7),
                  "norm_ref_bad": [round(float(np.linalg.norm(g[i])), 1) for i in bad[:6]], "norm_ref_median": round(float(np.median(np.linalg.norm(g, axis=-1))), 1)}))
