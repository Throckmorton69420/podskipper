#!/usr/bin/env python3
"""Pass 91 round 1 — a 400M STUDENT of the T400+S3b pair over the stage-1 episodes (build/p91/PLAN.md). t400.py (Pass 87)
unchanged in method: Ettin-400M data-parallel over both T4s, fp16, gradient checkpointing, DEADLINE-resumable sessions,
then the 941 eval-v9 predictions. Differences: it starts from T400's weights (INIT_NAME=t400.pt, head LR 3e-4), trains
on T400's gold corpus (items-2048-student.npz) plus every stage-1 window labelled by the pair (items-2048-t6-<g>.npz,
soft targets = the T400+S3b log-average), EPOCHS fixed by the driver so the run fits the account's week, SEED per
student, and noisy-student input noise: 10 % of the non-special tokens of every TRAINING window become [MASK]
(predictions see clean text). Session k+1 attaches session k's output (NAME.ckpt + NAME-plan.json) as a kernel source."""
import os
os.environ.setdefault("NAME", "t400")
os.environ.setdefault("EXTRA", "items-2048-t6-*.npz")
os.environ.setdefault("INIT_NAME", "t400.pt")
os.environ.setdefault("BACKBONE", "jhu-clsp/ettin-encoder-400m")
os.environ.setdefault("LR", "3e-5")
os.environ.setdefault("HEAD_LR", "3e-4")
os.environ.setdefault("BUDGET_H", "11.3")
os.environ.setdefault("MAX_EPOCHS", "1.5")
os.environ.setdefault("GRAD_CKPT", "1")
WANT_BACKBONE = os.environ["BACKBONE"]          # the cache signature below would otherwise reset it to 68m
import glob, json, os, shutil, subprocess, sys, time
T0 = time.time()
BUDGET = float(os.environ.get("BUDGET_H", "6.2")) * 3600
W = os.environ.get("KW", "/kaggle/working"); KIN = os.environ.get("KIN", "/kaggle/input")
TMP = os.environ.get("KTMP", "/tmp/s3"); NAME = os.environ.get("NAME", "s3")
EXTRA = os.environ.get("EXTRA", "")                 # S3b: "items-2048-t4-*.npz" (the new SPoRC episodes)
INIT_NAME = os.environ.get("INIT_NAME", "student.pt")
def find(n, required=True):
    g = sorted(glob.glob(f"{KIN}/**/{n}", recursive=True))
    if not g and required: raise SystemExit(f"missing input {n}")
    return g[0] if g else None

if os.environ.get("RANK") is None:          # launcher: one process per GPU
    import torch
    n = int(os.environ.get("NGPU", str(max(1, torch.cuda.device_count()))))
    env = dict(os.environ, WORLD=str(n), MASTER_ADDR="127.0.0.1", MASTER_PORT="29512")
    procs = [subprocess.Popen([sys.executable, __file__], env=dict(env, RANK=str(r))) for r in range(n)]
    codes = [p.wait() for p in procs]; print("exit codes", codes, flush=True); sys.exit(max(codes))

RANK, WORLDN = int(os.environ["RANK"]), int(os.environ["WORLD"])
os.makedirs(f"{W}/code", exist_ok=True); os.makedirs(TMP, exist_ok=True)
log = open(f"{W}/train.log", "a") if RANK == 0 else None
def say(*a):
    if RANK: return
    s = time.strftime("%H:%M:%S ") + " ".join(str(x) for x in a); print(s, flush=True); log.write(s + "\n"); log.flush()
try:
    import transformers
    from packaging import version
    if version.parse(transformers.__version__) < version.parse("4.48"):
        if RANK == 0: subprocess.run([sys.executable, "-m", "pip", "install", "-q", "transformers>=4.48"], check=True)
        else:
            while not os.path.exists(f"{TMP}/.pip"): time.sleep(5)
except Exception as ex:
    say("transformers check:", ex)
if RANK == 0: open(f"{TMP}/.pip", "w").close()
import numpy as np

# ---- rank 0: merge caches into memory-mappable .npy files
DONE = f"{TMP}/.merged"
KEYS = ["ids", "ids_off", "sent_off", "spans", "labels", "weights", "side", "has_soft", "soft", "softw", "has_allow", "allow"]
if RANK == 0:                                   # every session (KTMP may survive a fresh KW)
    shutil.copy(find("tagger86.py", False) or find("tagger.py"), f"{W}/code/tagger.py")
if RANK == 0 and not os.path.exists(DONE):
    # soft overrides (pure e150, same windows) where present: soft-student-e150.npy (S3b), soft-t2-e150.npy (S3a on)
    parts = [(find("items-2048-student.npz"), None)]          # e150's corpus as is
    for f in filter(None, EXTRA.split(",")):
        for g in sorted(glob.glob(f"{KIN}/**/{f}", recursive=True)): parts.append((g, None))
    meta = None; acc = {k: [] for k in KEYS}; off = {"ids_off": 0, "sent_off": 0}; info = []
    for path, soft in parts:
        z = np.load(path)
        if meta is None: meta = z["meta"]
        nwin = len(z["ids_off"]) - 1; info.append((os.path.basename(path), nwin, os.path.basename(soft) if soft else None))
        for k in KEYS:
            a = z[k]
            if k == "soft" and soft is not None:
                a = np.load(soft).astype(np.float32); assert a.shape == z["soft"].shape, (a.shape, z["soft"].shape)
            if k in off:
                a = (a if not acc[k] else a[1:]) + off[k]; off[k] = int(a[-1])
            acc[k].append(a)
        del z
        say(f"read {info[-1]}")
    for k in KEYS:
        np.save(f"{TMP}/{k}.npy", np.concatenate(acc[k])); acc[k] = None
    np.save(f"{TMP}/meta.npy", meta)
    json.dump(info, open(f"{TMP}/parts.json", "w")); open(DONE, "w").close()
    say(f"merged {[i[:2] for i in info]} → {TMP}")
while not os.path.exists(DONE): time.sleep(5)
# a checkpoint carried over from an earlier session (as an input dataset) resumes that run
if RANK == 0 and not os.path.exists(f"{W}/{NAME}.ckpt") and find(f"{NAME}.ckpt", False):
    shutil.copy(find(f"{NAME}.ckpt"), f"{W}/{NAME}.ckpt"); shutil.copy(find(f"{NAME}-plan.json"), f"{W}/{NAME}-plan.json")
    say("resuming from an earlier session's checkpoint")
while not os.path.exists(f"{W}/code/tagger.py"): time.sleep(1)

meta = json.loads(bytes(np.load(f"{TMP}/meta.npy")).decode())
for k, v in meta["sig"].items():
    if v: os.environ[k] = v
os.environ.update(BACKBONE=WANT_BACKBONE, ITEMS_ANY_BACKBONE="1", ITEMS_CACHE=f"{TMP}/meta.npy",
                  BATCH=os.environ.get("BATCH", "4"), ACCUM="1", AMP=os.environ.get("AMP", "fp16"), TPAD="256", ROWPAD="64", BUCKET="8",
                  LR=os.environ.get("LR", "3e-5"), HEAD_LR=os.environ.get("HEAD_LR", "3e-4"), SEED=os.environ.get("SEED", "91"), LOG_EVERY="500",
                  CKPT=f"{W}/{NAME}.ckpt", CKPT_EVERY=os.environ.get("CKPT_EVERY", "3000"), HF_HUB_OFFLINE="0",
                  DEADLINE=str(T0 + BUDGET - 1500))
# INIT_NAME=none starts from the Ettin-68M base (S3b) instead of a carried-over student
if INIT_NAME == "none": os.environ.pop("INIT", None)
else: os.environ["INIT"] = find(INIT_NAME)
sys.path.insert(0, f"{W}/code")
import torch, torch.distributed as dist
SMOKE = os.environ.get("SMOKE") == "1"          # local CPU check: gloo, few windows, few eval episodes
if not SMOKE: torch.cuda.set_device(RANK)
dist.init_process_group("gloo" if SMOKE else "nccl", rank=RANK, world_size=WORLDN)
import tagger as T
if SMOKE: T.device = lambda: torch.device("cpu")
DEV = "cpu" if SMOKE else "cuda"
assert T.WORLD == WORLDN and T.RANK == RANK

def mm_load(path):
    z = {k: np.load(f"{TMP}/{k}.npy", mmap_mode="r") for k in KEYS}
    items = T.unpack_items(z)
    return items[:int(os.environ.get("MAXWIN", "0")) or len(items)], meta["info"]
T.load_items = mm_load
from transformers import AutoTokenizer
if RANK == 0: tok = AutoTokenizer.from_pretrained(T.BACKBONE)
dist.barrier()
if RANK: tok = AutoTokenizer.from_pretrained(T.BACKBONE)
NOISE = [float(os.environ.get("NOISE", "0.10"))]   # off before predictions
_collate = T.collate
_special = torch.tensor(sorted(set(tok.all_special_ids)), dtype=torch.long)
def _noisy_collate(items, pad, device):
    out = _collate(items, pad, device)
    if NOISE[0] > 0:
        ids = out[0]; sp = _special.to(ids.device)
        hit = (torch.rand(ids.shape, device=ids.device) < NOISE[0]) & ~torch.isin(ids, sp)
        out = (torch.where(hit, torch.full_like(ids, tok.mask_token_id), ids),) + tuple(out[1:])
    return out
T.collate = _noisy_collate
say("noise", NOISE[0], "mask id", tok.mask_token_id, "specials", _special.tolist())
say("torch", torch.__version__, "transformers", transformers.__version__, "ranks", WORLDN, "cpu" if SMOKE else torch.cuda.get_device_name(0))
n_items = int(len(np.load(f"{TMP}/ids_off.npy", mmap_mode="r")) - 1)
n_items = min(n_items, int(os.environ.get("MAXWIN", "0")) or n_items)
steps_per_epoch = -(-n_items // (T.BATCH * WORLDN))
resuming = os.path.exists(T.CKPT)
if os.environ.get("EPOCHS"):
    epochs = float(os.environ["EPOCHS"])
elif resuming:
    epochs = json.load(open(f"{W}/{NAME}-plan.json"))["epochs"]
else:
    T.PROBE, T.EPOCHS = int(os.environ.get("PROBE_STEPS", "150")), 1.0
    t = time.time(); m = T.train_model([], tok, say); probe = time.time() - t; del m
    if not SMOKE: torch.cuda.empty_cache()
    sps = torch.tensor([probe / T.PROBE], device=DEV); dist.all_reduce(sps, op=dist.ReduceOp.MAX); sps = float(sps)
    left = BUDGET - (time.time() - T0) - 1200        # ~20 min for saving + 941 predictions
    epochs = min(float(os.environ.get("MAX_EPOCHS", "2.0")), left / (sps * steps_per_epoch))
    say(f"probe {probe:.0f} s → ≤{sps:.3f} s/step; {n_items} windows, {steps_per_epoch} steps/epoch (global batch {T.BATCH * WORLDN}) → {epochs:.3f} epochs")
ep_t = torch.tensor([epochs], device=DEV, dtype=torch.float64); dist.broadcast(ep_t, 0); epochs = float(ep_t)
if RANK == 0: json.dump({"epochs": epochs}, open(f"{W}/{NAME}-plan.json", "w"))
T.PROBE, T.EPOCHS = 0, epochs
t = time.time(); model = T.train_model([], tok, say); train_s = time.time() - t
if getattr(model, "incomplete", False):
    if RANK == 0:
        say(f"session over: checkpoint {NAME}.ckpt + {NAME}-plan.json in {W}; attach them to the next session")
    dist.barrier(); dist.destroy_process_group(); sys.exit(0)
if RANK == 0:
    torch.save({k: v.detach().cpu().half() for k, v in model.state_dict().items()}, f"{W}/{NAME}.pt")
    say(f"trained {train_s:.0f} s; saved {NAME}.pt")
NOISE[0] = 0.0
model = T.half_rounded(model.float()).eval()
bench = json.load(open(find("bench.json")))[:int(os.environ.get("BENCH_N", "0")) or None][RANK::WORLDN]; L = {}
for row in bench:
    ep = {"sents": row["sents"], "labels": [None] * len(row["sents"]), "weight": 1.0}
    L[row["key"]] = np.log(np.clip(T.predict(model, ep, tok).astype(np.float64), 1e-6, 1.0)).astype(np.float32)
np.savez_compressed(f"{TMP}/logp-{RANK}.npz", **L)
dist.barrier()
if RANK == 0:
    for r in range(WORLDN): L.update(dict(np.load(f"{TMP}/logp-{r}.npz")))
    np.savez_compressed(f"{W}/{NAME}-logp.npz", **L)
    json.dump({"epochs": epochs, "train s": train_s, "batch": T.BATCH, "world": WORLDN, "lr": T.LR, "head_lr": T.HEAD_LR,
               "windows": n_items, "parts": json.load(open(f"{TMP}/parts.json")), "total s": time.time() - T0},
              open(f"{W}/{NAME}.json", "w"), indent=1)
    say(f"predicted {len(L)} eval episodes; total {time.time() - T0:.0f} s")
dist.destroy_process_group()
