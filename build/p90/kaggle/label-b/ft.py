#!/usr/bin/env python3
"""Pass 90 G2/P4 — the Reader's fine-tune (tagger86, T400's exact recipe) on Kaggle's TPU v5e-8.

T400 (build/p87/kaggle/t400) trained Ettin-400M on items-2048-student.npz (75,041 windows) for 9,939 steps at global
batch 8 (1.0595 epochs), AdamW wd 0.01, lr 3e-5 encoder / 1e-3 head, 6 % warm-up then linear decay, clip 1.0, PU loss
(anchor 0.1), soft targets (weight 1), lead weight 3 — 11 h on 2×T4. Here the same model code (the dataset's tagger.py)
and the same loss, written without data-dependent shapes: every window padded to 2,048 tokens and 1,280 sentence rows,
one window per chip, eight chips = global batch 8; bf16 autocast for the encoder (fp16 + scaler on the T4s), pooling and
loss in fp32. Runs (RUNS, in order): base = Ettin-400M (the control: same pipeline, so G2 compares inits only), dapt =
the p90-dapt kernel's dapt-400m. Each run predicts the 941 eval-v9 episodes exactly as tagger.predict does (centre
window per sentence, weights rounded to fp16) → <run>-logp.npz for build/p85/diag.py, and saves <run>.pt (fp16).
On a machine without a TPU: a code smoke with Ettin-17M, 4 steps, 3 episodes.

LABEL=name:corpus:checkpoint instead labels every stage-1 shard (new6-episodes-<g>.json among the inputs) with
<checkpoint>.pt (an earlier run's output, attached as a kernel source): four windows per call at fixed shapes, each
sentence from its centre window as tagger.predict does, chips taking every eighth shard → t6-<name>-k<g>.npz
(episode key → [sentences, 6] float16 log-probs, the labout contract of build/p89/have_labels.py)."""
import glob, json, os, subprocess, sys, time, traceback
W = "/kaggle/working"; KIN = "/kaggle/input"; TMP = "/kaggle/tmp"; R = {"t0": time.time()}
BUDGET = float(os.environ.get("BUDGET_H", "8.6")) * 3600
ROWS = 1280; L = 2048
LABEL = os.environ.get("LABEL", "smoke:s3b:smoke")
def save():
    json.dump(R, open(f"{W}/ft.json", "w"), indent=1, default=str)
def say(*a):
    s = time.strftime("%H:%M:%S ") + " ".join(str(x) for x in a); print(s, flush=True)
    with open(f"{W}/ft.log", "a") as f: f.write(s + "\n")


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




if sys.argv[1:2] != ["worker"]:
    setup(); save(); say("setup", R["setup"][-1][:2])
import numpy as np, torch
import torch_xla, torch_xla.core.xla_model as xm, torch_xla.runtime as xr
DEVICE = getattr(torch_xla, "device", None) or xm.xla_device
SYNC = getattr(torch_xla, "sync", None) or xm.mark_step


def find(name, d=False):
    for p in glob.glob(f"{KIN}/**/{name}", recursive=True):
        if os.path.isdir(p) == d: return p
    return None


def tagger_module(backbone):
    """The dataset's tagger.py with the corpus's training signature, fixed shapes and stock SDPA attention."""
    meta = json.loads(bytes(np.load(f"{CORPUS_DIR}/meta.npy")).decode())
    for k, v in meta["sig"].items():
        if v and k not in ("BACKBONE",): os.environ[k] = v
    os.environ.update(BACKBONE=backbone, MAXLEN="2048", LR="3e-5", HEAD_LR="1e-3", TPAD=str(L), ROWPAD=str(ROWS), AMP="0", ATTN="", BUCKET="0",
                      HF_HUB_OFFLINE="0")
    os.environ.pop("INIT", None)
    import importlib.util
    spec = importlib.util.spec_from_file_location("tagger", find("tagger.py")); T = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(T)
    return T


def autocast(dev):
    try:
        return torch_xla.amp.autocast(dev, dtype=torch.bfloat16)
    except Exception:
        import contextlib; return contextlib.nullcontext()


def batch_loss(T, model, batch, pad, dev):
    """tagger.batch_loss's value with no boolean indexing: masked sums over the padded rows (weight 0, label -100)."""
    ids, mask, spans, side, labs, wts = T.collate(batch, pad, dev)
    with autocast(dev):
        logits = model(ids, mask, spans, side)
    logits = logits.float(); n = logits.shape[0]
    keep = (labs != -100).float(); safe = labs.clamp(min=0)
    ce = torch.nn.functional.cross_entropy(logits, safe, reduction="none")
    logp = torch.log_softmax(logits, dim=1)
    if T.PU:
        rows = [T.allow_mask(x) if "allow" in x else np.zeros((len(x["labels"]), len(T.LABELS)), dtype=bool) for x in batch]
        extra = n - sum(len(r) for r in rows)
        if extra: rows.append(np.zeros((extra, len(T.LABELS)), dtype=bool))
        m = torch.from_numpy(np.concatenate(rows)).to(dev)
        marg = -torch.logsumexp(logp.masked_fill(~m, -1e9), dim=1) + T.PU_ANCHOR * (-logp[:, 0])
        ce = torch.where(m.any(1), marg, ce)
    if T.FOCAL > 0:
        ce = ce * (1 - torch.exp(-ce.detach())) ** T.FOCAL
    w = wts * keep
    loss = (ce * w).sum() / w.sum().clamp(min=1e-6)
    soft = T.collate_soft(batch, dev)
    if soft is not None and T.SOFT_W > 0:
        target, sw = soft
        kl = (target * (target.log() - logp)).sum(1)
        loss = loss + T.SOFT_W * (kl * sw).sum() / sw.sum().clamp(min=1e-6)
    return loss


def predict(T, model, ep, tok, dev):
    """tagger.predict, one window per call (fixed shapes)."""
    sid = T.encode_episode(ep, tok); wins = T.windows(sid, T.MAXLEN - 2); centre = T.centre_window(wins, sid)
    cls, sep, pad = tok.cls_token_id, tok.sep_token_id, tok.pad_token_id
    P = np.zeros((len(sid), len(T.LABELS)), dtype=np.float32)
    with torch.no_grad():
        for w, (a, b) in enumerate(wins):
            ids, mask, spans, side, _, _ = T.collate([T.window_item(ep, a, b, cls, sep)], pad, dev)
            with autocast(dev):
                logits = model(ids, mask, spans, side)
            probs = torch.softmax(logits.float(), dim=1).cpu().numpy()
            for k, si in enumerate(range(a, b)):
                if centre[si] == w: P[si] = probs[k]
    return P


def worker(index, cfg):
    try:
        _worker(index, cfg)
    except Exception:
        with open(f"{W}/worker-error-{index}.txt", "w") as fh: fh.write(traceback.format_exc())
        raise


def _worker(index, cfg):
    dev = DEVICE(); world = xr.world_size(); rank = xr.global_ordinal()
    global CORPUS_DIR
    CORPUS_DIR = cfg["corpus_dir"]
    T = tagger_module(cfg["backbone"])
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(cfg["tokenizer"])
    torch.manual_seed(87); np.random.seed(87)                       # the same head on every replica
    model = T.build_model(cfg["backbone"]).to(dev).train()
    z = {k: np.load(f"{CORPUS_DIR}/{k}.npy", mmap_mode="r") for k in KEYS}
    items = T.unpack_items(z); N = len(items); pad = tok.pad_token_id
    total = cfg["total"]; warm = max(1, int(0.06 * total))
    enc = list(model.enc.parameters()); head = list(model.mid.parameters()) + list(model.out.parameters())
    opt = torch.optim.AdamW([{"params": enc, "lr": T.LR}, {"params": head, "lr": T.HEAD_LR}], weight_decay=0.01)
    sched = torch.optim.lr_scheduler.LambdaLR(opt, lambda s: min(1.0, (s + 1) / warm) * max(0.0, (total - s) / max(1, total - warm)))
    rng = np.random.default_rng(87); order = np.concatenate([rng.permutation(N) for _ in range(total * world // N + 2)])
    t0 = time.time(); times = []; log = []; run = 0.0
    for s in range(total):
        ts = time.time()
        loss = batch_loss(T, model, [items[int(order[s * world + rank])]], pad, dev)
        loss.backward()
        xm.reduce_gradients(opt)
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        opt.step(); sched.step(); opt.zero_grad(set_to_none=True); SYNC()
        times.append(time.time() - ts)
        if s % 200 == 0 or s == total - 1 or cfg.get("smoke"):
            lv = float(xm.all_reduce(xm.REDUCE_SUM, loss.detach()).cpu()) / world
            run = lv if s == 0 else 0.9 * run + 0.1 * lv
            if rank == 0:
                log.append((s, round(lv, 4))); say(f"{cfg['name']} step {s}/{total} loss {lv:.4f} run {run:.4f} {times[-1]:.2f}s")
        if time.time() - R_T0 > BUDGET - cfg["reserve"] and s < total - 1:
            if rank == 0: say(cfg["name"], "budget reached at step", s)
            break
    res = {"name": cfg["name"], "steps_done": s + 1, "total": total, "step_s": round(float(np.median(times[3:] or times)), 3),
           "first_s": round(times[0], 1), "train_s": round(time.time() - t0), "log": log}
    xm.rendezvous("trained")
    if rank == 0:
        torch.save({k: v.detach().cpu().half() for k, v in model.state_dict().items()}, f"{W}/{cfg['name']}.pt")
    model = T.half_rounded(model).eval()
    bench = json.load(open(find("bench.json")))[:cfg.get("bench_n") or None][rank::world]; out = {}; tp = time.time()
    for row in bench:
        ep = {"sents": row["sents"], "labels": [None] * len(row["sents"]), "weight": 1.0}
        out[row["key"]] = np.log(np.clip(predict(T, model, ep, tok, dev).astype(np.float64), 1e-6, 1.0)).astype(np.float32)
    np.savez_compressed(f"{TMP}/{cfg['name']}-logp-{rank}.npz", **out)
    xm.rendezvous("predicted")
    if rank == 0:
        allp = {}
        for r in range(world): allp.update(dict(np.load(f"{TMP}/{cfg['name']}-logp-{r}.npz")))
        np.savez_compressed(f"{W}/{cfg['name']}-logp.npz", **allp)
        res["predict_s"] = round(time.time() - tp); res["episodes"] = len(allp)
        json.dump(res, open(cfg["out"], "w"), default=str)


def label_worker(index, cfg):
    try:
        _label_worker(index, cfg)
    except Exception:
        with open(f"{W}/worker-error-{index}.txt", "w") as fh: fh.write(traceback.format_exc())
        raise


def _label_worker(index, cfg):
    dev = DEVICE(); world = xr.world_size(); rank = xr.global_ordinal()
    global CORPUS_DIR
    CORPUS_DIR = cfg["corpus_dir"]
    T = tagger_module(cfg["backbone"])
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(cfg["tokenizer"])
    model = T.build_model(cfg["backbone"])
    sd = torch.load(cfg["checkpoint"], map_location="cpu")
    model.load_state_dict({k: v.float() for k, v in sd.items()})
    model = T.half_rounded(model.to(dev)).eval()
    cls, sep, pad = tok.cls_token_id, tok.sep_token_id, tok.pad_token_id
    B = cfg["batch"]; done = []; stats = {"episodes": 0, "windows": 0, "calls": 0, "shapes": set()}

    def block(rows):
        """Log-probs of a block of episodes: their windows four to a call, each sentence from its centre window."""
        metas, jobs = [], []
        for ei, row in enumerate(rows):
            ep = {"sents": row["sents"], "labels": [None] * len(row["sents"]), "weight": 1.0}
            sid = T.encode_episode(ep, tok); wins = T.windows(sid, T.MAXLEN - 2)
            metas.append((T.centre_window(wins, sid), np.zeros((len(sid), len(T.LABELS)), dtype=np.float32)))
            jobs += [(ei, w, a, b, T.window_item(ep, a, b, cls, sep)) for w, (a, b) in enumerate(wins)]
        with torch.no_grad():
            for j in range(0, len(jobs), B):
                chunk = jobs[j:j + B]; items = [c[4] for c in chunk]
                items += [items[0]] * (B - len(items))                      # a fixed batch: repeat the first window
                ids, mask, spans, side, _, _ = T.collate(items, pad, dev)
                stats["shapes"].add((tuple(ids.shape), tuple(spans.shape)))
                with autocast(dev):
                    logits = model(ids, mask, spans, side)
                probs = torch.softmax(logits.float(), dim=1).cpu().numpy(); r = 0
                for ei, w, a, b, it in chunk:
                    n = len(it["spans"]); assert n == b - a, (n, a, b)
                    centre, P = metas[ei]
                    for k, si in enumerate(range(a, b)):
                        if centre[si] == w: P[si] = probs[r + k]
                    r += n
                stats["calls"] += 1
        stats["episodes"] += len(rows); stats["windows"] += len(jobs)
        return {row["k"]: np.log(np.clip(m[1].astype(np.float64), 1e-6, 1.0)).astype(np.float16) for row, m in zip(rows, metas)}

    t0 = time.time()
    for path in cfg["shards"][rank::world]:
        if time.time() - R_T0 > BUDGET - cfg["reserve"]:
            break
        g = os.path.basename(path).split("-")[-1].split(".")[0]
        rows = json.load(open(path))[:cfg.get("eps_n") or None]; out = {}
        for k in range(0, len(rows), 64):
            out.update(block(rows[k:k + 64]))
        np.savez_compressed(f"{W}/t6-{cfg['name']}-k{g}.npz", **out); done.append(g)
        if rank == 0 or cfg.get("smoke"):
            say(f"rank {rank} shard {g}: {len(out)} episodes, {stats['windows']} windows, {stats['calls']} calls, "
                f"{(time.time() - t0) / max(1, stats['episodes']):.3f} s/episode")
        del rows, out
    json.dump({"rank": rank, "done": done, **{k: (sorted(v) if isinstance(v, set) else v) for k, v in stats.items()},
               "s": round(time.time() - t0)}, open(f"{TMP}/label-{rank}.json", "w"), default=str)
    xm.rendezvous("labelled")
    if rank == 0:
        parts = [json.load(open(f"{TMP}/label-{r}.json")) for r in range(world)]
        json.dump({"name": cfg["name"], "shards": sorted(g for p in parts for g in p["done"]),
                   "episodes": sum(p["episodes"] for p in parts), "windows": sum(p["windows"] for p in parts),
                   "shapes": sorted({str(x) for p in parts for x in p["shapes"]}), "s": max(p["s"] for p in parts),
                   "of": len(cfg["shards"])}, open(cfg["out"], "w"))


R_T0 = R["t0"]


def spawn(cfg, fn=None):
    import torch_xla.distributed.xla_multiprocessing as xmp
    try:
        if os.path.exists(cfg["out"]): os.remove(cfg["out"])
        xmp.spawn(fn or worker, args=(cfg,))
        return json.load(open(cfg["out"]))
    except Exception:
        errs = "".join(open(p).read()[-1500:] for p in sorted(glob.glob(f"{W}/worker-error-*.txt"))[:1])
        return {"error": (errs or traceback.format_exc())[-2400:]}


KEYS = ["ids", "ids_off", "sent_off", "spans", "labels", "weights", "side", "has_soft", "soft", "softw", "has_allow", "allow"]


def unpack_corpus(corpus):
    """→ TMP/<corpus>/<key>.npy. t400: items-2048-student.npz (T400's 75,041 windows). s3b: S3b's 376k windows exactly
    as build/p85/kaggle/s3b-ionisger merged them (student + t2 with e150's soft overrides, then every t4 part)."""
    d = f"{TMP}/{corpus}"; os.makedirs(d, exist_ok=True)
    if os.path.exists(f"{d}/meta.npy"): return d
    parts = [(find("items-2048-student.npz"), None)]
    if corpus == "s3b":
        parts = [(find("items-2048-student.npz"), find("soft-student-e150.npy")), (find("items-2048-t2.npz"), find("soft-t2-e150.npy"))]
        parts += [(g, None) for g in sorted(glob.glob(f"{KIN}/**/items-2048-t4-*.npz", recursive=True))]
    meta = None; acc = {k: [] for k in KEYS}; off = {"ids_off": 0, "sent_off": 0}; info = []
    for path, soft in parts:
        z = np.load(path, allow_pickle=True)
        if meta is None: meta = z["meta"]
        info.append((os.path.basename(path), len(z["ids_off"]) - 1, os.path.basename(soft) if soft else None))
        for k in KEYS:
            a = z[k]
            if k == "soft" and soft is not None:
                a = np.load(soft).astype(np.float32); assert a.shape == z["soft"].shape, (a.shape, z["soft"].shape)
            if k in off:
                a = (a if not acc[k] else a[1:]) + off[k]; off[k] = int(a[-1])
            acc[k].append(a)
        del z
    for k in KEYS:
        np.save(f"{d}/{k}.npy", np.concatenate(acc[k])); acc[k] = None
    np.save(f"{d}/meta.npy", meta); R[f"corpus-{corpus}"] = info; save()
    say("corpus", corpus, [i[:2] for i in info])
    return d


CORPUS_DIR = None


if __name__ == "__main__":
    dev_type = xr.device_type(); R["xla_device_type"] = dev_type; tpu = dev_type == "TPU"; say("device type", dev_type); save()
    base = "jhu-clsp/ettin-encoder-400m"
    if LABEL:
        name, corpus, ckpt = LABEL.split(":")
        shards = sorted(glob.glob(f"{KIN}/**/new6-episodes-*.json", recursive=True),
                        key=lambda p: int(os.path.basename(p).split("-")[-1].split(".")[0]))
        if not tpu: os.environ["CPU_NUM_DEVICES"] = "1"
        cfg = {"name": name, "backbone": base if tpu else "jhu-clsp/ettin-encoder-17m", "corpus_dir": unpack_corpus(corpus),
               "checkpoint": find(f"{ckpt}.pt"), "shards": shards, "batch": 4, "reserve": 900, "out": f"{W}/{name}-label.json"}
        cfg["tokenizer"] = cfg["backbone"]
        if not tpu: cfg.update(eps_n=20, smoke=1)
        say("label", name, "with", cfg["checkpoint"], len(shards), "shards")
        r = spawn(cfg, label_worker); R[f"label-{name}"] = r; R["total_s"] = round(time.time() - R["t0"]); save()
        say("label", r if "error" not in r else r["error"][-800:]); say("done"); sys.exit(0)
    # RUNS: name:init:corpus:steps, in order. init base | dapt (p90-dapt's dapt-400m); corpus t400 | s3b.
    spec = os.environ.get("RUNS", "base:base:t400:9939,dapt:dapt:t400:9939")
    runs = []
    if not tpu:
        os.environ["CPU_NUM_DEVICES"] = "1"
        runs = [("smoke", "jhu-clsp/ettin-encoder-17m", os.environ.get("SMOKE_CORPUS", "t400"), 4, {"bench_n": 3, "smoke": 1})]
    else:
        for r in spec.split(","):
            name, init, corpus, steps = r.split(":")
            bb = base if init == "base" else find("dapt-400m", True)
            if not bb: R[f"{name}-missing"] = "no dapt-400m among the inputs"; say(name, "skipped: no dapt-400m input"); continue
            runs.append((name, bb, corpus, int(steps), {}))
    for i, (name, bb, corpus, steps, extra) in enumerate(runs):
        reserve = 1800 + 3600 * (len(runs) - 1 - i)            # keep time for predictions and the later runs
        cfg = dict({"name": name, "backbone": bb, "tokenizer": base if tpu else bb, "total": steps, "reserve": reserve,
                    "corpus_dir": unpack_corpus(corpus), "out": f"{W}/{name}-run.json"}, **extra)
        r = spawn(cfg); R[name] = r; save()
        say(name, {k: v for k, v in r.items() if k != "log"} if "error" not in r else r["error"][-800:])
    R["total_s"] = round(time.time() - R["t0"]); save(); say("done")
