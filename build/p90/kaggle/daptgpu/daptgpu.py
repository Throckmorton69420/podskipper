#!/usr/bin/env python3
"""Pass 90 P3, the GPU twin of dapt.py — the same DAPT of Ettin-400M (masked LM 30 % with exactly K = 614 positions,
AdamW β 0.9/0.98 wd 0.01, lr 1e-4, warm-up 2 % → constant → linear decay over the last 20 %, global batch 128 windows
of 2,048 tokens, held-out MLM loss on 1,024 windows before/after) on Kaggle's 2×T4 with DDP, fp16 autocast + a gradient
scaler (T4 has no bf16). Why: A's TPU queue has run past 24 h before; B's GPU hours are otherwise idle this week.
The T4s see fewer tokens in one session, so the total step count is set from the measured step time to finish the
decay inside BUDGET_H (WSD); dapt-400m/ is saved like dapt.py's, so ft.py takes either.
  1. sizing on GPU 0 alone: per-GPU batch 8 / 4 / 2 with gradient checkpointing, 3 steps each, out-of-memory caught;
  2. DAPT on both GPUs at the fastest size that fits.
Without CUDA (a Mac or B's CPU image): the same code on the CPU with gloo, 2 processes, Ettin-17M, a few steps (smoke).
Data: dataset p90-dapt-a (dapt-a-*.npy, uint16 [n, 2048] windows, shuffled; build/p90/p3/). Env KIN/W override paths."""
import glob, json, os, sys, time, traceback
W = os.environ.get("W", "/kaggle/working"); KIN = os.environ.get("KIN", "/kaggle/input"); R = {"t0": time.time()}
BUDGET = float(os.environ.get("BUDGET_H", "8.3")) * 3600; L = 2048; K = 614; GLOBAL = 128; LR = 1e-4; MASK_ID = 50284
import numpy as np, torch
import torch.distributed as dist
import torch.multiprocessing as mp

CUDA = torch.cuda.is_available()
NAME = "jhu-clsp/ettin-encoder-400m" if CUDA else "jhu-clsp/ettin-encoder-17m"


def save():
    json.dump(R, open(f"{W}/dapt.json", "w"), indent=1, default=str)


def say(*a):
    s = time.strftime("%H:%M:%S ") + " ".join(str(x) for x in a); print(s, flush=True)
    with open(f"{W}/dapt.log", "a") as f: f.write(s + "\n")


def shards():
    return [np.load(f, mmap_mode="r") for f in sorted(glob.glob(f"{KIN}/**/dapt-a-*.npy", recursive=True))]


def window(arrs, i):
    for a in arrs:
        if i < len(a): return np.asarray(a[i], dtype=np.int64)
        i -= len(a)
    raise IndexError(i)


def masked(rng, ids):
    """ids [B, L] → (inputs, positions [B, K], targets [B, K]); never masks [CLS]/[SEP] (first/last). As dapt.py."""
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


class MLM(torch.nn.Module):
    """The loss as a module's forward, so DDP's gradient sync runs (it hooks the wrapped forward)."""
    def __init__(self, m):
        super().__init__(); self.m = m

    def forward(self, inp, pos, tgt):
        return mlm_loss(self.m, inp, pos, tgt)


def autocast():
    return torch.autocast("cuda", dtype=torch.float16) if CUDA else torch.autocast("cpu", enabled=False)


def load(dev, gc):
    from transformers import AutoModelForMaskedLM
    m = AutoModelForMaskedLM.from_pretrained(NAME, attn_implementation="sdpa").to(dev).train()
    if gc: m.gradient_checkpointing_enable(gradient_checkpointing_kwargs={"use_reentrant": False})
    return m


def optimizer(m):
    dec = [p for n, p in m.named_parameters() if p.ndim >= 2 and "norm" not in n]
    nodec = [p for n, p in m.named_parameters() if not (p.ndim >= 2 and "norm" not in n)]
    return torch.optim.AdamW([{"params": dec, "weight_decay": 0.01}, {"params": nodec, "weight_decay": 0.0}],
                             lr=LR, betas=(0.9, 0.98), eps=1e-6)


def probe(bs, gc):
    """One size on GPU 0, in its own process (so no memory is held afterwards): tokens per second over steps 2–4."""
    import subprocess
    r = subprocess.run([sys.executable, __file__, "size", str(bs), str(gc)], capture_output=True, text=True, timeout=1800)
    last = [l for l in r.stdout.splitlines() if l.startswith("{")]
    return json.loads(last[-1]) if last else {"bs": bs, "gc": gc, "error": (r.stdout + r.stderr)[-600:]}


def size_child(bs, gc):
    dev = torch.device("cuda:0"); rng = np.random.default_rng(5); arrs = shards()
    try:
        m = load(dev, gc); opt = optimizer(m); scaler = torch.amp.GradScaler("cuda"); times = []
        for s in range(4):
            ts = time.time()
            ids = np.stack([window(arrs, int(q)) for q in rng.integers(0, 10_000, bs)])
            inp, pos, tgt = masked(rng, ids)
            with autocast():
                loss = mlm_loss(m, inp.to(dev), pos.to(dev), tgt.to(dev))
            scaler.scale(loss).backward(); scaler.step(opt); scaler.update(); opt.zero_grad(set_to_none=True)
            torch.cuda.synchronize(); times.append(time.time() - ts)
        med = float(np.median(times[1:]))
        r = {"bs": bs, "gc": gc, "step_s": round(med, 3), "tok_per_s": round(bs * L / med),
             "mem_gb": round(torch.cuda.max_memory_allocated(0) / 2 ** 30, 2), "loss": round(float(loss), 3)}
    except torch.OutOfMemoryError:
        r = {"bs": bs, "gc": gc, "oom": True}
    print(json.dumps(r), flush=True)


def sizing():
    """The fastest (batch, checkpointing) whose single-GPU peak leaves ≥ 3 GB of the T4's 14.6 GB for DDP and the
    CUDA context (v1 OOMed at bs 8 / 9.5 GB alone)."""
    best = None
    for bs, gc in ((2, 0), (4, 0), (4, 1), (8, 1)):
        r = probe(bs, gc); R[f"size-{bs}-{gc}"] = r; save(); say("sizing", r)
        if "tok_per_s" in r and r["mem_gb"] <= 11.5 and (best is None or r["tok_per_s"] > best["tok_per_s"]): best = r
    return best


def worker(rank, cfg):
    try:
        _worker(rank, cfg)
    except Exception:
        with open(f"{W}/worker-error-{rank}.txt", "w") as fh: fh.write(traceback.format_exc())
        raise


def _worker(rank, cfg):
    world = cfg["world"]
    os.environ.update(MASTER_ADDR="127.0.0.1", MASTER_PORT="29511")
    dist.init_process_group("nccl" if CUDA else "gloo", rank=rank, world_size=world)
    dev = torch.device(f"cuda:{rank}") if CUDA else torch.device("cpu")
    if CUDA: torch.cuda.set_device(dev)
    torch.manual_seed(90)
    m = load(dev, cfg["gc"])
    ddp = torch.nn.parallel.DistributedDataParallel(MLM(m), device_ids=[rank] if CUDA else None, gradient_as_bucket_view=True)
    opt = optimizer(m); scaler = torch.amp.GradScaler("cuda", enabled=CUDA)
    arrs = shards(); N = sum(len(a) for a in arrs); HOLD = cfg["hold"]; bs = cfg["bs"]
    accum = max(1, GLOBAL // (bs * world)) if CUDA else 1; per_step = bs * world * accum
    rng = np.random.default_rng(1000 + rank)
    order = np.random.default_rng(90).permutation(N - HOLD)

    def held_loss():
        m.eval(); tot = torch.zeros((), device=dev); n = 0
        with torch.no_grad():
            for i in range(rank * bs, HOLD, world * bs):
                ids = np.stack([window(arrs, N - HOLD + j) for j in range(i, min(i + bs, HOLD))])
                if len(ids) < bs: break
                inp, pos, tgt = masked(np.random.default_rng(7 + i), ids)
                with autocast():
                    tot += mlm_loss(m, inp.to(dev), pos.to(dev), tgt.to(dev)).float(); n += 1
        cnt = torch.tensor([float(n)], device=dev); dist.all_reduce(tot); dist.all_reduce(cnt)
        m.train(); return float(tot) / max(1.0, float(cnt))

    def step(cursor, lr):
        for g in opt.param_groups: g["lr"] = lr
        for a in range(accum):
            j0 = cursor + (a * world + rank) * bs
            ids = np.stack([window(arrs, int(order[(j0 + q) % len(order)])) for q in range(bs)])
            inp, pos, tgt = masked(rng, ids)
            ctx = ddp.no_sync() if a < accum - 1 else torch.enable_grad()
            with ctx:
                with autocast():
                    loss = ddp(inp.to(dev), pos.to(dev), tgt.to(dev)) / accum
                scaler.scale(loss).backward()
        scaler.unscale_(opt); torch.nn.utils.clip_grad_norm_(m.parameters(), 1.0)
        scaler.step(opt); scaler.update(); opt.zero_grad(set_to_none=True)
        return float(loss.detach()) * accum

    h0 = held_loss()
    if rank == 0: say("held-out MLM loss before", round(h0, 4), "accum", accum, "per step", per_step, "windows")
    # The first steps set the pace; the total is what fits in the budget (WSD: warm-up 2 %, decay over the last 20 %).
    t_start = time.time(); probe = cfg.get("total") or 0; cursor = 0; log = []; times = []; s = 0
    total = probe or 10 ** 9; warm = decay_from = None
    while s < total:
        if warm is None:
            lr = LR * (s + 1) / 20                                            # provisional warm-up until total is known
        elif s < warm: lr = LR * (s + 1) / warm
        elif s < decay_from: lr = LR
        else: lr = LR * max(0.0, (total - s) / max(1, total - decay_from))
        ts = time.time(); lv = step(cursor, lr); cursor += per_step; times.append(time.time() - ts)
        if warm is None and (len(times) == 6 or probe):
            if not probe:
                per = float(np.median(times[1:]))
                left = BUDGET - (time.time() - R_T0) - cfg["reserve"]
                total = max(s + 2, min((N - HOLD) // per_step, s + 1 + int(left / per)))
            warm, decay_from = max(1, int(0.02 * total)), int(0.8 * total)
            if rank == 0: say("total steps", total, "at", round(float(np.median(times[1:] or times)), 2), "s/step")
        if rank == 0 and (s % 25 == 0 or s == total - 1 or not CUDA):
            log.append((s, round(lv, 4), round(times[-1], 2), round(scaler.get_scale(), 1) if CUDA else None))
            say(f"step {s}/{total} loss {lv:.4f} {times[-1]:.2f}s lr {lr:.2e} scale {scaler.get_scale() if CUDA else '-'}")
        s += 1
        if time.time() - R_T0 > BUDGET - 600 and s < total:
            if rank == 0: say("budget reached at step", s, "of", total)
            break
    h1 = held_loss()
    res = {"bs": bs, "gc": cfg["gc"], "world": world, "accum": accum, "steps_done": s, "steps_planned": total,
           "step_s": round(float(np.median(times[1:] or times)), 3), "tokens_seen": s * per_step * L,
           "tok_per_s": round(per_step * L / float(np.median(times[1:] or times))), "held_before": h0, "held_after": h1,
           "train_s": round(time.time() - t_start), "log": log[-60:]}
    if rank == 0:
        sd = {k: v.detach().cpu().clone() for k, v in m.state_dict().items()}
        m.save_pretrained(f"{W}/dapt-400m", state_dict=sd, safe_serialization=False)
        json.dump(res, open(cfg["out"], "w"), default=str)
        say("held-out MLM loss after", round(h1, 4), "saved dapt-400m")
    dist.barrier(); dist.destroy_process_group()


R_T0 = R["t0"]


if __name__ == "__main__":
    if sys.argv[1:2] == ["size"]:
        size_child(int(sys.argv[2]), int(sys.argv[3])); sys.exit(0)
    os.environ.setdefault("PYTORCH_CUDA_ALLOC_CONF", "expandable_segments:True")
    os.makedirs(W, exist_ok=True)
    R["cuda"] = CUDA; R["gpus"] = torch.cuda.device_count() if CUDA else 0; R["torch"] = torch.__version__; save()
    arrs = shards(); R["windows"] = sum(len(a) for a in arrs); save(); say("windows", R["windows"], "gpus", R["gpus"])
    if CUDA:
        best = sizing()
        if best is None:
            R["stopped"] = "no size fits"; save(); sys.exit(0)
        cfg = {"world": R["gpus"], "bs": best["bs"], "gc": best["gc"], "hold": 1024, "reserve": 1200, "out": f"{W}/dapt-run.json"}
    else:
        cfg = {"world": 2, "bs": 1, "gc": 0, "hold": 4, "reserve": 0, "total": 6, "out": f"{W}/dapt-run.json"}
    say("DAPT", cfg)
    try:
        mp.spawn(worker, args=(cfg,), nprocs=cfg["world"], join=True)
        R["dapt"] = json.load(open(cfg["out"]))
    except Exception:
        errs = "".join(open(p).read()[-1500:] for p in sorted(glob.glob(f"{W}/worker-error-*.txt"))[:1])
        R["dapt"] = {"error": (errs or traceback.format_exc())[-2400:]}
    R["total_s"] = round(time.time() - R["t0"]); save()
    say("done", {k: v for k, v in R["dapt"].items() if k != "log"})
