#!/usr/bin/env python3
"""Pass 88 stage 1: label_mac.py with the ENCODER on Core ML (fp16, one fixed [1, 2048] window) — e150 on the GPU and
S3b on the Neural Engine run as two processes side by side, so the Mac's two accelerators label at once. Everything
after the encoder is the lab5 tagger's own code on the CPU (sentence pooling in fp32, side features, head), through
the same `tagger.predict`. One model per process; output t<gen>-<model>-mac-<part>.npz like label_mac.py (resumable).
    label_cm.py <out dir> <model: e150|s3b|t400> <shard.json>… [--cu CPU_AND_GPU|CPU_AND_NE] [--limit N]
Packages: SSD p88/ane/{e150,s3b}/fp16.mlpackage (bench.py convert with the trained weights); env PKG overrides the
package file name (Pass 90: t400/ne16v4.mlpackage, build/p90/p1/convert_ne.py)."""
import argparse, glob, json, os, sys, time
import numpy as np
SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"; CODE = f"{SSD}/p86/lab5a"; L = 2048
os.environ.update(MAXLEN="2048"); os.environ.pop("INIT", None)
import importlib.util
spec = importlib.util.spec_from_file_location("tagger", f"{CODE}/tagger86.py"); T = importlib.util.module_from_spec(spec); spec.loader.exec_module(T)
import torch, coremltools as ct
from transformers import AutoTokenizer
NONFINITE = [0]
MODELS = {"e150": ("jhu-clsp/ettin-encoder-150m", "e150.pt"), "s3b": ("jhu-clsp/ettin-encoder-68m", "s3b.pt"),
          # Pass 89e: S5's teacher with S3b (build/p89/RESULT-t400.md); band-aware package (build/p89/t400-coreml.sh).
          "t400": ("jhu-clsp/ettin-encoder-400m", f"{SSD}/p85/t400out/throck/t400.pt"),
          "stu1": ("jhu-clsp/ettin-encoder-400m", f"{SSD}/p91/runs/p91-stu1-s4/stu1.pt")}   # 26 Dec: round 1's R2 candidate (build/p91/PLAN.md)
PACKAGE = {"t400": "fp16band.mlpackage"}


def main():
    ap = argparse.ArgumentParser(); ap.add_argument("out"); ap.add_argument("model", choices=MODELS); ap.add_argument("shards", nargs="+")
    ap.add_argument("--cu", default=""); ap.add_argument("--limit", type=int, default=0); ap.add_argument("--gen", default="6")
    ap.add_argument("--flush", type=int, default=500)
    a = ap.parse_args(); os.makedirs(a.out, exist_ok=True)
    cu = a.cu or ("CPU_AND_NE" if a.model == "s3b" else "CPU_AND_GPU")
    bb, pt = MODELS[a.model]; T.BACKBONE = bb; tok = AutoTokenizer.from_pretrained(bb)
    m = T.build_model(bb); m.load_state_dict({k: v.float() for k, v in torch.load(os.path.join(CODE, pt), map_location="cpu").items()})
    m = T.half_rounded(m).eval()
    t0 = time.time(); enc = ct.models.MLModel(f"{SSD}/p88/ane/{a.model}/{os.environ.get('PKG') or PACKAGE.get(a.model, 'fp16.mlpackage')}", compute_units=getattr(ct.ComputeUnit, cu))
    print(f"{a.model} on {cu}: loaded in {time.time() - t0:.0f} s", flush=True)
    pad_id = tok.pad_token_id; T.device = lambda: torch.device("cpu")   # head + pooling on the CPU

    def pooled(ids, mask, spans):
        """Tagger.pooled with the encoder on Core ML, one window per call; pooling as Pass 78 (fp32 cumsum)."""
        n, t = ids.shape; hs = []
        for i in range(n):
            I = np.full((1, L), pad_id, np.int32); M = np.zeros((1, L), np.int32)
            I[0, :t] = ids[i].numpy(); M[0, :t] = mask[i].numpy()
            h1 = enc.predict({"ids": I, "mask": M})["h"][0, :t].astype(np.float32)
            if not np.isfinite(h1).all(): NONFINITE[0] += 1; h1 = np.nan_to_num(h1)   # Pass 90: counted, reported at the end
            hs.append(torch.from_numpy(h1))
        h = torch.stack(hs); cs = torch.cumsum(h, dim=1); cs = torch.cat([torch.zeros_like(cs[:, :1]), cs], dim=1)
        b, s, e = spans[:, 0], spans[:, 1], spans[:, 2]
        return (cs[b, e] - cs[b, s]) / (e - s).clamp(min=1).unsqueeze(1).to(h.dtype)
    m.pooled = pooled

    done = set()
    for f in glob.glob(f"{a.out}/t{a.gen}-{a.model}-mac-*.npz"):
        done |= set(np.load(f).files)
    part = len(glob.glob(f"{a.out}/t{a.gen}-{a.model}-mac-*.npz")); out = {}; n = 0; t0 = time.time()

    def flush():
        nonlocal part, out
        if out:
            tmp = f"{a.out}/.t{a.gen}-{a.model}-mac-{part:03d}.npz"; np.savez_compressed(tmp, **out)
            os.replace(tmp, f"{a.out}/t{a.gen}-{a.model}-mac-{part:03d}.npz"); part += 1; out = {}

    for f in a.shards:
        eps = json.load(open(f))
        for e in eps:
            if e["k"] in done: continue
            ep = {"sents": e["sents"], "labels": [None] * len(e["sents"]), "weight": 1.0}
            with torch.no_grad():
                P = T.predict(m, ep, tok)
            out[e["k"]] = np.log(np.clip(P.astype(np.float64), 1e-6, 1.0)).astype(np.float16)
            n += 1
            if n % 100 == 0: print(f"{a.model} {n} {(time.time() - t0) / n:.2f} s/ep ({os.path.basename(f)})", flush=True)
            if n % a.flush == 0: flush()
            if a.limit and n >= a.limit: break
        del eps
        if a.limit and n >= a.limit: break
    flush(); print(f"{a.model} non-finite windows: {NONFINITE[0]}", flush=True); print(f"{a.model} done {n} in {time.time() - t0:.0f} s ({(time.time() - t0) / max(n, 1):.2f} s/ep)", flush=True)


if __name__ == "__main__":
    main()
