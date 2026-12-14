#!/usr/bin/env python3
"""Pass 88 — how big a Reader encoder can ship on the iPhone? Core ML proxy on this Mac (M1 Pro, 16 GB).

For Ettin 68M / 150M / 400M (ModernBERT; one 2,048-token window, the app's unit) the encoder is written in plain ops
(build/p85/ane/probe.py's forward: same weights, precomputed RoPE + banded masks), converted to an ML Program and
compressed three ways — float16, int8 weights (per-channel linear), int4 weights (per-block 32, iOS 18) — then each
package is timed in a FRESH process per compute unit (CPU only / CPU+GPU / CPU+Neural Engine):
  wall s/window (median of 7 after a warm-up) · process CPU s/window (what ReaderPacing and iOS's CPU limit count;
  Neural Engine and GPU time are not CPU time) · load+first-predict s · peak memory footprint · package MB
  · agreement with the float32 PyTorch encoder on a real transcript window (min token cosine, max |Δh|)
  · share of ops the compute plan puts on the Neural Engine (MLComputePlan).
    bench.py convert <68m|150m|400m> [pt]   → SSD p88/ane/<size>/{fp16,int8,int4}.mlpackage + ref.npz
        env OUTNAME=<dir> writes to SSD p88/ane/<dir> (the stage-1 labeller's e150/s3b), FP16_ONLY=1 skips int8/int4
    bench.py run <pkg> <cu>                 → one JSON line (used by `all`)
    bench.py all [sizes…]                   → build/p88/ane/bench.json + bench.md"""
import json, os, resource, subprocess, sys, time
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/ane"
L = 2048; PY = sys.executable
CUS = ("CPU_ONLY", "CPU_AND_GPU", "CPU_AND_NE")


def real_window(tok):
    """A real podcast transcript window (eval-free: an S4 training shard), 2,048 tokens."""
    import glob
    f = sorted(glob.glob("/Volumes/Samsung PSSD T9 Media/PodSkipper/p86/kdata/new5-episodes-0.json"))[0]
    with open(f) as fh:
        head = fh.read(4_000_000)
    i = head.index('"sents"'); j = head.index("]}", i)
    sents = json.loads(head[i + 8: j + 1])
    ids = tok(" ".join(s["text"] for s in sents), add_special_tokens=False)["input_ids"][:L - 2]
    ids = [tok.cls_token_id] + ids + [tok.sep_token_id]
    return np.array(ids + [tok.pad_token_id] * (L - len(ids)), dtype=np.int32)[None], np.array([[1] * len(ids) + [0] * (L - len(ids))], dtype=np.int32)


def convert(size, pt=None):
    import torch, coremltools as ct
    from coremltools.optimize.coreml import OpLinearQuantizerConfig, OptimizationConfig, linear_quantize_weights
    from transformers import AutoModel, AutoTokenizer
    from transformers.masking_utils import create_bidirectional_sliding_window_mask
    name = f"jhu-clsp/ettin-encoder-{size}"; out = f"{SSD}/{os.environ.get('OUTNAME', size)}"; os.makedirs(out, exist_ok=True)
    tok = AutoTokenizer.from_pretrained(name)
    enc = AutoModel.from_pretrained(name, attn_implementation="eager").float().eval()
    if pt:                                                   # the trained Reader's encoder weights (tagger: enc.*)
        sd = {k[4:]: v.float() for k, v in torch.load(pt, map_location="cpu").items() if k.startswith("enc.")}
        print("loaded", pt, enc.load_state_dict(sd, strict=False))
    with torch.no_grad():
        h0 = enc.embeddings(input_ids=torch.zeros(1, L, dtype=torch.long))
        sm = create_bidirectional_sliding_window_mask(config=enc.config, inputs_embeds=h0, attention_mask=torch.ones(1, L, dtype=torch.long))
        sm = torch.zeros(1, 1, L, L).masked_fill(~sm, -1e4) if sm.dtype == torch.bool else sm.clamp(min=-1e4)
        pos = torch.arange(L).unsqueeze(0); rope = {t: enc.rotary_emb(h0, pos, t) for t in set(enc.config.layer_types)}
    half = enc.config.hidden_size // enc.config.num_attention_heads // 2
    rot = lambda x: torch.cat((-x[..., half:], x[..., :half]), dim=-1)

    # Band-aware sliding layers (BAND=1): query block b (64 tokens) attends key blocks b−1…b+1 only (192 keys), the band
    # mask taken from HF's own mask, so it's the same attention without the 2,048² masked work. Valid while the window
    # half-width ≤ 64.
    BS = 64; NB = L // BS; allowed = int((sm[0, 0, L // 2] == 0).sum()); assert allowed <= 2 * BS + 1, allowed
    smp = torch.full((L, L + 2 * BS), -1e4); smp[:, BS:BS + L] = sm[0, 0]
    band = torch.stack([smp[b * BS:(b + 1) * BS, b * BS:(b + 3) * BS] for b in range(NB)])      # [NB, 64, 192]

    class Enc(torch.nn.Module):
        def __init__(s, e):
            super().__init__(); s.e = e; s.register_buffer("slide", sm); s.register_buffer("band", band[None])
            for t, (c, si) in rope.items():
                s.register_buffer(f"cos_{t}", c[:, None].float()); s.register_buffer(f"sin_{t}", si[:, None].float())
            s.nh = e.config.num_attention_heads; s.hd = e.config.hidden_size // s.nh; s.inter = e.config.intermediate_size

        def forward(s, ids, mask):
            e = s.e; pad = (1.0 - mask.float())[:, None, None, :] * -1e4
            h = e.embeddings.norm(e.embeddings.tok_embeddings(ids))
            for lyr in e.layers:
                t = lyr.attention_type; m = pad + (s.slide if t == "sliding_attention" else 0.0)
                x = lyr.attn_norm(h); qkv = lyr.attn.Wqkv(x).view(1, L, 3, s.nh, s.hd)
                q, k, v = qkv[:, :, 0].transpose(1, 2), qkv[:, :, 1].transpose(1, 2), qkv[:, :, 2].transpose(1, 2)
                c, si = getattr(s, f"cos_{t}"), getattr(s, f"sin_{t}")
                q = q * c + rot(q) * si; k = k * c + rot(k) * si
                if BAND and t == "sliding_attention":
                    a = s.banded(q, k, v, mask)
                else:
                    a = torch.softmax(q @ k.transpose(-1, -2) * (s.hd ** -0.5) + m, dim=-1) @ v
                h = h + lyr.attn.Wo(a.transpose(1, 2).reshape(1, L, -1))
                g = lyr.mlp.Wi(lyr.mlp_norm(h)); h = h + lyr.mlp.Wo(lyr.mlp.act(g[..., :s.inter]) * g[..., s.inter:])
            return e.final_norm(h)

        def banded(s, q, k, v, mask):
            nh, hd = s.nh, s.hd
            qb = q.reshape(nh, NB, BS, hd)
            def blocks(x):                                   # [1, nh, L, hd] → [nh, NB, 192, hd] (neighbour key blocks)
                x = torch.nn.functional.pad(x.reshape(nh, L, hd), (0, 0, BS, BS)).reshape(nh, NB + 2, BS, hd)
                return torch.cat([x[:, :NB], x[:, 1:NB + 1], x[:, 2:]], dim=2)
            pm = torch.nn.functional.pad((1.0 - mask.float()) * -1e4, (BS, BS), value=-1e4).reshape(1, NB + 2, BS)
            pm = torch.cat([pm[:, :NB], pm[:, 1:NB + 1], pm[:, 2:]], dim=2)[:, :, None, :]       # [1, NB, 1, 192]
            sc = qb @ blocks(k).transpose(-1, -2) * (hd ** -0.5) + s.band + pm
            return (torch.softmax(sc, dim=-1) @ blocks(v)).reshape(1, nh, L, hd)

    BAND = os.environ.get("BAND") == "1"
    E = Enc(enc).eval(); ids, mask = real_window(tok)
    with torch.no_grad():
        ref = E(torch.from_numpy(ids).long(), torch.from_numpy(mask).long()).numpy()
        hf = enc(input_ids=torch.from_numpy(ids).long(), attention_mask=torch.from_numpy(mask).long()).last_hidden_state.numpy()
        print(f"{size}: plain-ops vs HF max|Δh| {np.abs(hf - ref)[0, :int(mask.sum())].max():.2e}", flush=True)
        if BAND:
            print(f"{size}: band vs HF max|Δh| {np.abs(hf - ref)[0, :int(mask.sum())].max():.2e} (band forward is E)", flush=True)
        tr = torch.jit.trace(E, (torch.from_numpy(ids).long(), torch.from_numpy(mask).long()), strict=False)
    if BAND:
        np.savez(f"{out}/ref.npz", ids=ids, mask=mask, h=hf)           # agreement vs the HF forward itself
    else:
        np.savez(f"{out}/ref.npz", ids=ids, mask=mask, h=ref)
    t = time.time()
    mlm = ct.convert(tr, inputs=[ct.TensorType("ids", shape=(1, L), dtype=np.int32), ct.TensorType("mask", shape=(1, L), dtype=np.int32)],
                     outputs=[ct.TensorType("h")], compute_precision=ct.precision.FLOAT16, minimum_deployment_target=ct.target.iOS18,
                     convert_to="mlprogram")
    if BAND:
        mlm.save(f"{out}/fp16band.mlpackage"); print(f"{size}: fp16band converted in {time.time() - t:.0f} s", flush=True); return
    mlm.save(f"{out}/fp16.mlpackage"); print(f"{size}: fp16 converted in {time.time() - t:.0f} s", flush=True)
    if os.environ.get("FP16_ONLY") == "1": return
    # only the learned weights (linear layers, the embedding table) — not the RoPE tables or the 2,048² mask constants
    only = lambda c: OptimizationConfig(global_config=None, op_type_configs={"linear": c, "gather": c})
    q8 = linear_quantize_weights(mlm, only(OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int8", granularity="per_channel")))
    q8.save(f"{out}/int8.mlpackage"); print(f"{size}: int8 saved", flush=True)
    q4 = linear_quantize_weights(mlm, only(OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int4", granularity="per_block", block_size=32)))
    q4.save(f"{out}/int4.mlpackage"); print(f"{size}: int4 saved", flush=True)


def ne_share(model, cu):
    """Share of compute-plan ops (by estimated cost) assigned to the Neural Engine."""
    try:
        from coremltools.models.compute_plan import MLComputePlan
        import coremltools as ct
        plan = MLComputePlan.load_from_path(model.get_compiled_model_path(), compute_units=getattr(ct.ComputeUnit, cu))
        prog = plan.model_structure.program; tot = ne = 0.0; n = nne = 0
        for fn in prog.functions.values():
            for op in fn.block.operations:
                u = plan.get_compute_device_usage_for_mlprogram_operation(op)
                c = plan.get_estimated_cost_for_mlprogram_operation(op)
                w = c.weight if c else 0.0
                if u is None: continue
                dev = type(u.preferred_compute_device).__name__
                n += 1; tot += w
                if "NeuralEngine" in dev: nne += 1; ne += w
        return {"ops": n, "ne_ops": nne, "ne_cost_share": round(ne / tot, 4) if tot else None}
    except Exception as ex:
        return {"error": str(ex)[:200]}


def run(pkg, cu):
    import coremltools as ct
    d = os.path.dirname(pkg); r = np.load(f"{d}/ref.npz"); feed = {"ids": r["ids"], "mask": r["mask"]}; n = int(r["mask"].sum())
    ru = lambda: resource.getrusage(resource.RUSAGE_SELF)
    t = time.time(); m = ct.models.MLModel(pkg, compute_units=getattr(ct.ComputeUnit, cu)); h = m.predict(feed)["h"]; first = time.time() - t
    walls, cpus = [], []
    for _ in range(7):
        u0 = ru(); t = time.time(); h = m.predict(feed)["h"]; walls.append(time.time() - t); u1 = ru()
        cpus.append((u1.ru_utime - u0.ru_utime) + (u1.ru_stime - u0.ru_stime))
    a, b = h[0, :n].astype(np.float64), r["h"][0, :n].astype(np.float64)
    cos = (a * b).sum(-1) / (np.linalg.norm(a, axis=-1) * np.linalg.norm(b, axis=-1) + 1e-12)
    size_mb = sum(os.path.getsize(os.path.join(p, f)) for p, _, fs in os.walk(pkg) for f in fs) / 2 ** 20
    out = {"pkg": os.path.relpath(pkg, SSD), "cu": cu, "wall_s": round(float(np.median(walls)), 4), "cpu_s": round(float(np.median(cpus)), 4),
           "first_s": round(first, 2), "peak_mb": round(ru().ru_maxrss / 2 ** 20), "pkg_mb": round(size_mb),
           "min_cos": round(float(cos.min()), 5), "mean_cos": round(float(cos.mean()), 6), "max_dh": round(float(np.abs(a - b).max()), 4),
           "plan": ne_share(m, cu) if cu == "CPU_AND_NE" else None}
    print(json.dumps(out), flush=True)


def all_(sizes):
    rows = []
    for size in sizes:
        for q in os.environ.get("QUANTS", "fp16,int8,int4").split(","):
            pkg = f"{SSD}/{size}/{q}.mlpackage"
            if not os.path.exists(pkg): print("missing", pkg); continue
            for cu in CUS:
                p = subprocess.run([PY, "-I", __file__, "run", pkg, cu], capture_output=True, text=True, timeout=3600)
                line = [l for l in p.stdout.splitlines() if l.startswith("{")]
                row = json.loads(line[-1]) if line else {"pkg": f"{size}/{q}", "cu": cu, "error": (p.stderr or "")[-300:]}
                row.update(size=size, quant=q); rows.append(row); print(json.dumps(row), flush=True)
    json.dump(rows, open(f"{ROOT}/build/p88/ane/bench.json", "w"), indent=1)


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "convert": convert(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
    elif cmd == "run": run(sys.argv[2], sys.argv[3])
    elif cmd == "all": all_(sys.argv[2:] or ["68m", "150m", "400m"])
