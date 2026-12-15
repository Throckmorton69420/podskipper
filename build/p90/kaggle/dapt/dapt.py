#!/usr/bin/env python3
"""Pass 90 P3 — DAPT of Ettin-400M on every usable SPoRC transcript (build/p90/READER-PLAN.md), on Kaggle's TPU v5e-8.
One session does all of it, so a TPU start (A queued > 24 h for one) is never spent on a smoke alone:
  1. setup: a torch_xla that imports with its torch (the CPU image needs a pin; reported);
  2. parity: Ettin-400M MLM forward on a real window, XLA vs CPU fp32 (max |Δp|, token cos) — "highest" and "default";
  3. sizing: per-chip batch 8 / 4 (+ gradient checkpointing) for 6 steps each, data-parallel on all chips; the fastest
     that runs is used;
  4. DAPT: masked LM (30 %: 80 % [MASK], 10 % random, 10 % kept; exactly K = 614 predicted positions per window so every
     shape is static), AdamW (β 0.9/0.98, wd 0.01), lr 1e-4 warm-up 2 % → constant → linear decay over the last 20 %
     (WSD: a later session can extend from the pre-decay checkpoint), global batch 128 windows (262,144 tokens),
     bf16 autocast, over the dataset's windows once (or until BUDGET_H), held-out MLM loss on 1,024 windows before/after;
  5. saves dapt-400m/ (save_pretrained: the encoder + MLM head; AutoModel loads the encoder) + pre-decay checkpoint.
On a machine without a TPU it runs 1–3 on the CPU at a tiny size and stops (a code smoke; Kaggle B gets the CPU image).
Data: dataset p90-dapt-a (dapt-a-*.npy, uint16 [n, 2048] windows [CLS] … [SEP], shuffled; build/p90/p3/)."""
import glob, json, os, subprocess, sys, time, traceback
W = "/kaggle/working"; KIN = "/kaggle/input"; R = {"t0": time.time()}
BUDGET = float(os.environ.get("BUDGET_H", "8.4")) * 3600; NAME = "jhu-clsp/ettin-encoder-400m"; L = 2048; K = 614
GLOBAL = 128; LR = float(os.environ.get("LR", "1e-4")); MASK_ID = 50284
def save():
    json.dump(R, open(f"{W}/dapt.json", "w"), indent=1, default=str)
def say(*a):
    s = time.strftime("%H:%M:%S ") + " ".join(str(x) for x in a); print(s, flush=True)
    with open(f"{W}/dapt.log", "a") as f: f.write(s + "\n")


def _ok():
    r = subprocess.run([sys.executable, "-c", "import torch, torch_xla, torch_xla.core.xla_model; print(torch.__version__, torch_xla.__version__)"], capture_output=True, text=True)
    return r.returncode == 0, (r.stdout + r.stderr)[-600:]


def _pip(*a):
    r = subprocess.run([sys.executable, "-m", "pip", "install", "-q", *a], capture_output=True, text=True)
    return (r.stdout + r.stderr)[-800:]


def _drop_vision():
    """torchvision/torchaudio are built for the image's torch; after the pin transformers' optional imports load them
    and die (15 Dec B smoke: _torchaudio.abi3.so undefined symbol torch_library_impl). Nothing here needs them."""
    r = subprocess.run([sys.executable, "-m", "pip", "uninstall", "-y", "torchvision", "torchaudio"], capture_output=True, text=True)
    return (r.stdout + r.stderr)[-300:]


def setup():
    """Kaggle's TPU image (Python 3.13) shipped a torch_xla whose _XLAC doesn't match its torch (15 Dec: undefined
    symbol c10::TensorImpl::is_non_overlapping_and_dense_custom). Pin torch (CPU wheel) to torch_xla's version."""
    import importlib.metadata as md
    def ver(p):
        try: return md.version(p)
        except Exception: return None
    R["preinstalled"] = {p: ver(p) for p in ("torch", "torch_xla", "libtpu", "jax", "jaxlib", "transformers")}
    ok, msg = _ok(); R["setup"] = [("as shipped", ok, msg)]
    if ok: return
    CPU = ["--index-url", "https://download.pytorch.org/whl/cpu", "--extra-index-url", "https://pypi.org/simple"]
    xv = (ver("torch_xla") or "").split("+")[0]
    if xv:
        mm = ".".join(xv.split(".")[:2])
        R["setup"].append(("pin torch to torch_xla " + xv, _pip(f"torch=={mm}.*", *CPU)))
        R["setup"].append(("drop vision/audio", _drop_vision()))
        ok, msg = _ok(); R["setup"].append(("after pin", ok, msg))
        if ok: return
    R["setup"].append(("latest torch_xla[tpu]", _pip("-U", "torch_xla[tpu]", "-f", "https://storage.googleapis.com/libtpu-releases/index.html")))
    xv = ver("torch_xla").split("+")[0]; mm = ".".join(xv.split(".")[:2])
    R["setup"].append(("pin torch to torch_xla " + xv, _pip(f"torch=={mm}.*", *CPU)))
    R["setup"].append(("drop vision/audio", _drop_vision()))
    ok, msg = _ok(); R["setup"].append(("after latest", ok, msg))
    if not ok:
        save(); print(json.dumps(R, indent=1, default=str)); sys.exit(1)



if sys.argv[1:2] not in (["parity"], ["worker"]):
    setup(); save(); say("setup", R["setup"][-1][:2])
import numpy as np, torch
import torch_xla, torch_xla.core.xla_model as xm, torch_xla.runtime as xr
DEVICE = getattr(torch_xla, "device", None) or xm.xla_device
SYNC = getattr(torch_xla, "sync", None) or xm.mark_step


def shards():
    fs = sorted(glob.glob(f"{KIN}/**/dapt-a-*.npy", recursive=True))
    return [np.load(f, mmap_mode="r") for f in fs]


def window(arrs, i):
    for a in arrs:
        if i < len(a): return np.asarray(a[i], dtype=np.int64)
        i -= len(a)
    raise IndexError(i)


def masked(rng, ids):
    """ids [B, L] → (inputs, positions [B, K], targets [B, K]); never masks [CLS]/[SEP] (first/last)."""
    B = ids.shape[0]; pos = np.stack([np.sort(rng.choice(np.arange(1, L - 1), K, replace=False)) for _ in range(B)])
    tgt = np.take_along_axis(ids, pos, 1); inp = ids.copy(); u = rng.random((B, K))
    rnd = rng.integers(0, 50280, (B, K))
    val = np.where(u < 0.8, MASK_ID, np.where(u < 0.9, rnd, tgt))
    np.put_along_axis(inp, pos, val, 1)
    return torch.from_numpy(inp), torch.from_numpy(pos), torch.from_numpy(tgt)


def mlm_loss(m, inp, pos, tgt):
    h = m.model(input_ids=inp, attention_mask=torch.ones_like(inp)).last_hidden_state
    hk = torch.gather(h, 1, pos.unsqueeze(-1).expand(-1, -1, h.shape[-1]))
    logits = m.decoder(m.head(hk))
    return torch.nn.functional.cross_entropy(logits.float().reshape(-1, logits.shape[-1]), tgt.reshape(-1))


def autocast(dev):
    try:
        return torch_xla.amp.autocast(dev, dtype=torch.bfloat16)
    except Exception:
        import contextlib; return contextlib.nullcontext()


def parity():
    from transformers import AutoModelForMaskedLM
    arrs = shards(); ids = torch.from_numpy(window(arrs, 0)[None]); mask = torch.ones_like(ids)
    m = AutoModelForMaskedLM.from_pretrained(NAME, attn_implementation="sdpa").float().eval()
    with torch.no_grad():
        o = m(input_ids=ids, attention_mask=mask, output_hidden_states=True)
    ref_lp = torch.log_softmax(o.logits.double(), -1); ref_h = o.hidden_states[-1][0].double()
    dev = DEVICE(); mx = m.to(dev); R["xla_device_type"] = xr.device_type()
    for prec in ("highest", "default"):
        try: torch_xla._XLAC._xla_set_mat_mul_precision(prec)
        except Exception as ex: R[f"parity-{prec}-precision-error"] = str(ex)[:200]
        t = time.time()
        with torch.no_grad():
            ox = mx(input_ids=ids.to(dev), attention_mask=mask.to(dev), output_hidden_states=True)
            lp = torch.log_softmax(ox.logits.double().cpu(), -1); h = ox.hidden_states[-1][0].double().cpu()
        cos = (h * ref_h).sum(-1) / (h.norm(dim=-1) * ref_h.norm(dim=-1))
        R[f"parity-{prec}"] = {"first_s": round(time.time() - t, 1), "max_abs_dp": float((lp.exp() - ref_lp.exp()).abs().max()),
                               "argmax_agree": float((lp.argmax(-1) == ref_lp.argmax(-1)).double().mean()),
                               "min_tok_cos": float(cos.min()), "mean_tok_cos": float(cos.mean())}
        say("parity", prec, R[f"parity-{prec}"]); save()


def worker(index, cfg):
    try:
        _worker(index, cfg)
    except Exception:
        with open(f"{W}/worker-error-{index}.txt", "w") as fh: fh.write(traceback.format_exc())
        raise


def _worker(index, cfg):
    """One replica. cfg: bs (per chip), gc, steps (0 = the whole run), out (json path)."""
    from transformers import AutoModelForMaskedLM
    dev = DEVICE(); world = xr.world_size(); rank = xr.global_ordinal(); rng = np.random.default_rng(1000 + rank)
    m = AutoModelForMaskedLM.from_pretrained(cfg.get("init", NAME), attn_implementation="sdpa").to(dev).train()
    if cfg["gc"]: m.gradient_checkpointing_enable()
    dec = [p for n, p in m.named_parameters() if p.ndim >= 2 and "norm" not in n]
    nodec = [p for n, p in m.named_parameters() if not (p.ndim >= 2 and "norm" not in n)]
    opt = torch.optim.AdamW([{"params": dec, "weight_decay": 0.01}, {"params": nodec, "weight_decay": 0.0}], lr=LR, betas=(0.9, 0.98), eps=1e-6)
    arrs = shards(); N = sum(len(a) for a in arrs); HOLD = cfg.get("hold", 1024); bs = cfg["bs"]
    accum = cfg.get("accum") or max(1, GLOBAL // (bs * world)); per_step = bs * world * accum
    total = cfg.get("total") or cfg["steps"] or (N - HOLD) // per_step
    warm, decay_from = max(1, int(0.02 * total)), int(0.8 * total)
    def lr_at(s):
        if s < warm: return LR * (s + 1) / warm
        if s < decay_from: return LR
        return LR * max(0.0, (total - s) / max(1, total - decay_from))
    def held_loss():
        m.eval(); tot = 0.0; n = 0
        with torch.no_grad():
            for i in range(rank * bs, HOLD, world * bs):
                ids = np.stack([window(arrs, N - HOLD + j) for j in range(i, min(i + bs, HOLD))])
                if len(ids) < bs: break
                inp, pos, tgt = masked(np.random.default_rng(7 + i), ids)
                with autocast(dev):
                    l = mlm_loss(m, inp.to(dev), pos.to(dev), tgt.to(dev))
                tot = tot + l.detach(); n += 1
            v = xm.all_reduce(xm.REDUCE_SUM, tot) / max(1, n * world)
        SYNC(); m.train(); return float(v.cpu())
    t0 = time.time(); times = []; log = []
    h0 = held_loss() if not cfg["steps"] else None
    if rank == 0 and h0 is not None: say("held-out MLM loss before", round(h0, 4))
    order = np.random.default_rng(90).permutation(N - HOLD)          # same on every replica; each takes its slice
    cursor = 0; pre_decay_saved = False; s = 0
    for s in range(total):
        for g in opt.param_groups: g["lr"] = lr_at(s)
        ts = time.time()
        for a in range(accum):
            j0 = cursor + (a * world + rank) * bs
            ids = np.stack([window(arrs, int(order[(j0 + q) % len(order)])) for q in range(bs)])
            inp, pos, tgt = masked(rng, ids)
            with autocast(dev):
                loss = mlm_loss(m, inp.to(dev), pos.to(dev), tgt.to(dev)) / accum
            loss.backward()
        cursor += per_step
        xm.reduce_gradients(opt) if hasattr(xm, "reduce_gradients") else None
        torch.nn.utils.clip_grad_norm_(m.parameters(), 1.0)
        opt.step(); opt.zero_grad(set_to_none=True); SYNC()
        if s % 25 == 0 or cfg["steps"]:
            lv = float(loss.detach().cpu()) * accum; times.append(time.time() - ts)
            if rank == 0:
                log.append((s, round(lv, 4), round(times[-1], 2)))
                say(f"bs {bs} gc {cfg['gc']} step {s}/{total} loss {lv:.4f} {times[-1]:.2f}s lr {lr_at(s):.2e}")
        else:
            times.append(time.time() - ts)
        if not cfg["steps"]:
            if s == decay_from and not pre_decay_saved:
                xm.rendezvous("pre"); 
                if rank == 0: save_hf(m, f"{W}/dapt-400m-predecay")
                pre_decay_saved = True
            if time.time() - R_T0 > BUDGET and s < total - 1:
                if rank == 0: say("budget reached at step", s, "of", total)
                break
    res = {"bs": bs, "gc": cfg["gc"], "world": world, "accum": accum, "steps_done": s + 1, "steps_planned": total,
           "step_s": round(float(np.median(times[2:])) if len(times) > 3 else times[-1], 3), "first_s": round(times[0], 1),
           "tok_per_s": round(per_step * L / (float(np.median(times[2:])) if len(times) > 3 else times[-1])), "log": log[-40:]}
    if not cfg["steps"]:
        res["held_before"] = h0; res["held_after"] = held_loss(); res["tokens_seen"] = (s + 1) * per_step * L
        xm.rendezvous("final")
        if rank == 0:
            save_hf(m, f"{W}/dapt-400m")
            say("held-out MLM loss after", round(res["held_after"], 4), "saved dapt-400m")
    if rank == 0: json.dump(res, open(cfg["out"], "w"), default=str)


def save_hf(m, path):
    """save_pretrained from device tensors fails ("invalid python storage"): hand it CPU copies."""
    sd = {k: v.detach().cpu().clone() for k, v in m.state_dict().items()}
    m.save_pretrained(path, state_dict=sd, safe_serialization=False)


R_T0 = R["t0"]


def spawn(cfg):
    import torch_xla.distributed.xla_multiprocessing as xmp
    try:
        if os.path.exists(cfg["out"]): os.remove(cfg["out"])
        xmp.spawn(worker, args=(cfg,))
        return json.load(open(cfg["out"]))
    except Exception:
        errs = "".join(open(p).read()[-1500:] for p in sorted(glob.glob(f"{W}/worker-error-*.txt"))[:1])
        return {"error": (errs or traceback.format_exc())[-2400:]}


if __name__ == "__main__":
    if sys.argv[1:] == ["parity"]:
        try: parity()
        except Exception: R["parity-error"] = traceback.format_exc()[-1500:]
        save(); sys.exit(0)
    pr = subprocess.run([sys.executable, __file__, "parity"], capture_output=True, text=True, timeout=3600)
    R.update({k: v for k, v in json.load(open(f"{W}/dapt.json")).items() if k.startswith(("parity", "xla_"))})
    R["parity-tail"] = (pr.stdout + pr.stderr)[-800:]; save()
    tpu = R.get("xla_device_type") == "TPU"; say("device type", R.get("xla_device_type"))
    best = None
    for bs, gc in ((8, 0), (4, 0), (8, 1), (4, 1)) if tpu else ():
        r = spawn({"bs": bs, "gc": gc, "steps": 6, "out": f"{W}/size-{bs}-{gc}.json"})
        R[f"size-{bs}-{gc}"] = r; save(); say("sizing", bs, gc, {k: v for k, v in r.items() if k != "log"} if "error" not in r else r["error"][-400:])
        if "error" not in r and (best is None or r["tok_per_s"] > best["tok_per_s"]): best = r
        if best and best["bs"] == 8 and best["gc"] == 0: break
    if not tpu:
        # No TPU (B's CPU image): exercise the training, held-out and both save paths with Ettin-17M in one process.
        os.environ["CPU_NUM_DEVICES"] = "1"; small = "jhu-clsp/ettin-encoder-17m"
        for key, cfg in (("size-smoke", {"bs": 1, "gc": 0, "steps": 3, "accum": 1, "init": small}),
                         ("dapt-smoke", {"bs": 1, "gc": 0, "steps": 0, "total": 6, "hold": 4, "accum": 1, "init": small})):
            r = spawn(dict(cfg, out=f"{W}/{key}.json")); R[key] = r; save()
            say(key, {k: v for k, v in r.items() if k != "log"} if "error" not in r else r["error"][-600:])
        R["stopped"] = "no TPU (CPU smoke with Ettin-17M)"; R["total_s"] = round(time.time() - R["t0"]); save(); sys.exit(0)
    if best is None:
        R["stopped"] = "no TPU" if not tpu else "no size ran"; R["total_s"] = round(time.time() - R["t0"]); save(); sys.exit(0)
    say("DAPT with", best["bs"], best["gc"], "est", round(best["tok_per_s"]), "tok/s")
    R["dapt"] = spawn({"bs": best["bs"], "gc": best["gc"], "steps": 0, "out": f"{W}/dapt-run.json"})
    R["total_s"] = round(time.time() - R["t0"]); save(); say("done", {k: v for k, v in R["dapt"].items() if k != "log"})
