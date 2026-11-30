#!/usr/bin/env python3
"""Pass 76 Phase C pilot (pre-registered in build/p76/architecture-decision.md): a trained episode-level context layer
(stage 2) over the frozen shipped finalv4 pair. Two configs, S2-GRU and S2-TCN, one run each.

    s2_pilot.py pool      build the train/val pool (sb58 + sb65, held out, minus finalv4's stage-2 episodes) → Gate L input
    s2_pilot.py run       Gate 0, features, train both configs, score both multi-genre benchmarks → build/p76/s2/result.json

Features live on the SSD (FEAT), not the Mac's disk. Cuts come from the app's Swift detector (LAB_TAGPROBS)."""
import hashlib, json, math, os, random, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
import numpy as np

ROOT = "/Users/shashankpandya/Developer/podskipper"
os.environ.setdefault("HOLD_TEST", "1"); os.environ.setdefault("HOLD_MULTIGENRE", "1"); os.environ.setdefault("PU", "1")
os.environ.setdefault("PU_ANCHOR", "0.1")
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab"); sys.path.insert(0, f"{ROOT}/Tools/ReaderData")
sys.path.insert(0, f"{ROOT}/build/p72"); sys.path.insert(0, f"{ROOT}/build/p75")
import tagger as T  # noqa: E402
import multigenre_bench as MB  # noqa: E402
import frontier  # noqa: E402

OUT = f"{ROOT}/build/p76/s2"
FEAT = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p76-s2"
POOLDIR = f"{OUT}/pool"
W4 = f"{ROOT}/build/p68/finalv4"
V4 = f"{W4}/TaggerWeights-1.bin:{W4}/TaggerWeights-2.bin"
SEG = f"{ROOT}/build/p68/lab-segments"
ROWS = f"{ROOT}/build/p75/mgrows"          # the benchmark transcripts (.tx.json), shared with Pass 75
SB = os.path.expanduser("~/Developer/pk-data")
BENCHES = {"clean": ("build/p68/multigenre-clean-episodes.json", "build/p68/mg-clean-cuts/finalv4.json"),
           "p67": ("build/p67/multigenre-episodes.json", "build/p67/mg-cuts/finalv4.json")}
LABELS = T.LABELS
IN = 12 + 512 + T.NFEAT
SEED = 76


def key(guid):
    return hashlib.sha256(guid.encode()).hexdigest()[:20]


# ------------------------------------------------------------------ pool

def stage2_sponsorblock_guids():
    """The SponsorBlock episodes finalv4's stage 2 trained on (its own environment, build/p68/chain-v4.sh / p72 S2)."""
    D = "/Volumes/Samsung PSSD T9 Media/PodSkipper/data/pk-data/sporc66"
    ext = f"{ROOT}/build/p66/distill/sbprobs:{ROOT}/build/p66/distill/sporcprobs:{D}/probs"
    env = dict(os.environ, GOLD_SOFT_W="0", EXT_W="0.25", SOFT_EXT_LIMIT="300", PU="0",
               SOFT=f"{ROOT}/build/p66/ens4/probs:{ROOT}/build/p66/silver/probs:{ext}",
               EXTERNAL=f"{SB}/sb58/episodes.json,{SB}/sb65/episodes.json,{D}/episodes.json")
    code = ("import json,sys; sys.path.insert(0,'Tools/DetectionLab'); import reader_distill as rd;"
            "print(json.dumps([e['guid'] for e in rd.external_episodes()]))")
    r = subprocess.run([sys.executable, "-I", "-c", code], cwd=ROOT, env=env, capture_output=True, text=True, check=True)
    guids = json.loads(r.stdout.strip().splitlines()[-1])
    return {g for g in guids if g.startswith("sponsorblock:")}, len(guids)


def build_pool():
    import reader_distill as rd
    os.environ["EXTERNAL"] = f"{SB}/sb58/episodes.json,{SB}/sb65/episodes.json"
    eps = rd.external_episodes()
    used, n_s2 = stage2_sponsorblock_guids()
    pool = [e for e in eps if e["guid"] not in used]
    seen, uniq = set(), []
    for e in pool:
        if e["guid"] not in seen:
            seen.add(e["guid"]); uniq.append(e)
    os.makedirs(POOLDIR, exist_ok=True)
    keep = ["guid", "key", "show", "title", "genre", "source", "license", "sents", "labels"]
    json.dump([{k: e.get(k) for k in keep} | {"_U": e.get("_U")} for e in uniq], open(f"{POOLDIR}/episodes.json", "w"))
    with open(f"{POOLDIR}/batch-input.jsonl", "w") as f:
        for e in uniq:
            f.write(json.dumps({"custom_id": f"{e['guid']}|0|0"}) + "\n")
    info = {"external after hold-outs": len(eps), "finalv4 stage-2 externals": n_s2,
            "of them SponsorBlock (dropped)": len(used), "pool": len(uniq),
            "shows": len({rd.show_key(e["show"]) for e in uniq})}
    json.dump(info, open(f"{POOLDIR}/info.json", "w"), indent=1)
    print(json.dumps(info, indent=1))


# ------------------------------------------------------------------ features

def load_readers():
    import torch
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(T.BACKBONE)
    dev = T.device()
    ms = []
    for n in (1, 2):
        m = T.build_model(T.BACKBONE)
        m.load_state_dict(torch.load(f"{W4}/model-{n}.pt", map_location="cpu"))
        ms.append(T.half_rounded(m).eval().to(dev))
    return tok, dev, ms


def features(models, tok, sents):
    """Per sentence: both readers' centre-window logits (12), pooled vectors (512) and side features (22)."""
    ep = {"sents": sents, "labels": [None] * len(sents), "weight": 1.0}
    Ps, Vs = [], []
    for m in models:
        P, V = T.predict(m, ep, tok, with_vectors=True)
        Ps.append(P); Vs.append(V)
    logit = np.log(np.clip(np.concatenate(Ps, 1), 1e-6, 1.0))
    x = np.concatenate([logit, Vs[0], Vs[1], ep["_side"]], 1).astype(np.float16)
    pair = (Ps[0] + Ps[1]) / 2
    return x, pair


def featurise(models, tok, items, tag, log):
    os.makedirs(f"{FEAT}/{tag}", exist_ok=True)
    t0 = time.time()
    for i, (guid, sents) in enumerate(items):
        path = f"{FEAT}/{tag}/{key(guid)}.npz"
        if os.path.exists(path):
            continue
        x, pair = features(models, tok, sents)
        np.savez(path + ".part.npz", x=x, pair=pair.astype(np.float32))
        os.replace(path + ".part.npz", path)
        if i % 100 == 0:
            log(f"   {tag}: {i + 1}/{len(items)} ({time.time() - t0:.0f} s)")


# ------------------------------------------------------------------ stage 2

def build(kind):
    import torch, torch.nn as nn

    class S2(nn.Module):
        def __init__(self):
            super().__init__()
            self.norm = nn.LayerNorm(IN)
            self.inp = nn.Sequential(nn.Linear(IN, 64), nn.GELU(), nn.Dropout(0.2))
            if kind == "gru":
                self.seq = nn.GRU(64, 64, num_layers=2, batch_first=True, bidirectional=True, dropout=0.1)
                self.head = nn.Linear(128, len(LABELS))
            else:
                self.convs = nn.ModuleList([nn.Conv1d(64, 64, 3, padding=d, dilation=d) for d in (1, 2, 4, 8, 16)])
                self.head = nn.Linear(64, len(LABELS))
            nn.init.zeros_(self.head.weight); nn.init.zeros_(self.head.bias)   # starts as exactly the base pair

        def forward(self, x, base_logit):
            h = self.inp(self.norm(x))                                         # [1, n, 64]
            if kind == "gru":
                h, _ = self.seq(h)
            else:
                z = h.transpose(1, 2)
                for c in self.convs:
                    z = z + torch.nn.functional.gelu(c(z))
                h = z.transpose(1, 2)
            return base_logit + self.head(h)
    return S2()


def episode_tensors(path, labels, U, dev):
    import torch
    d = np.load(path)
    x = torch.from_numpy(d["x"].astype(np.float32)).unsqueeze(0).to(dev)
    base = torch.from_numpy(np.log(np.clip(d["pair"], 1e-6, 1.0))).unsqueeze(0).to(dev)
    if labels is None:
        return x, base, None, None, None
    y = torch.tensor([-100 if l is None else LABELS.index(l) for l in labels], dtype=torch.long, device=dev)
    w = torch.tensor([0.0 if l is None else (1.0 if l == "C" else 2.0) for l in labels], device=dev)
    allow = None
    if U:
        m = torch.zeros((len(labels), len(LABELS)), dtype=torch.bool, device=dev)
        for i, l in enumerate(labels):
            if l == "C":
                m[i, 0] = True
                for k in U: m[i, LABELS.index(k)] = True
        allow = m
    return x, base, y, w, allow


def loss_of(logits, y, w, allow):
    import torch
    keep = y != -100
    if not keep.any():
        return None
    logp = torch.log_softmax(logits[0], 1)
    ce = -logp[keep].gather(1, y[keep].unsqueeze(1)).squeeze(1)
    if allow is not None:
        marg = -torch.logsumexp(logp.masked_fill(~allow, -1e9), 1) + 0.1 * (-logp[:, 0])
        ce = torch.where(allow.any(1)[keep], marg[keep], ce)
    return (ce * w[keep]).sum() / w[keep].sum().clamp(min=1e-6)


def train(kind, train_eps, val_eps, log):
    import torch
    torch.manual_seed(SEED); random.seed(SEED)
    dev = torch.device("cpu")      # tiny model; MPS is slower for per-episode GRUs
    model = build(kind).to(dev)
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=0.01)
    best, best_state, bad, t0 = math.inf, None, 0, time.time()
    for epoch in range(12):
        model.train(); random.shuffle(train_eps); run = []
        for path, labels, U in train_eps:
            x, base, y, w, allow = episode_tensors(path, labels, U, dev)
            loss = loss_of(model(x, base), y, w, allow)
            if loss is None: continue
            opt.zero_grad(); loss.backward(); torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0); opt.step()
            run.append(loss.item())
        model.eval(); vl, vn = 0.0, 0
        with torch.no_grad():
            for path, labels, U in val_eps:
                x, base, y, w, allow = episode_tensors(path, labels, U, dev)
                l = loss_of(model(x, base), y, w, allow)
                if l is not None: vl += l.item(); vn += 1
        vl /= max(1, vn)
        log(f"   {kind} epoch {epoch + 1}: train {np.mean(run):.4f} val {vl:.4f} ({time.time() - t0:.0f} s)")
        if vl < best - 1e-4:
            best, bad = vl, 0
            best_state = {k: v.detach().clone() for k, v in model.state_dict().items()}
        else:
            bad += 1
            if bad >= 2: break
    model.load_state_dict(best_state); model.eval()
    torch.save(best_state, f"{OUT}/s2-{kind}.pt")
    return model, {"best val loss": round(best, 5), "epochs run": epoch + 1, "seconds": round(time.time() - t0),
                   "params": sum(p.numel() for p in model.parameters())}


def predict(model, path):
    import torch
    x, base, *_ = episode_tensors(path, None, None, torch.device("cpu"))
    with torch.no_grad():
        return torch.softmax(model(x, base)[0], 1).numpy()


# ------------------------------------------------------------------ scoring

def swift_cuts(tx, rows):
    os.makedirs(f"{OUT}/tmp", exist_ok=True)
    path = f"{OUT}/tmp/{os.getpid()}-{random.random():.12f}.json"
    json.dump(rows, open(path, "w"))
    r = subprocess.run([SEG, tx, "", "", ""], env=dict(os.environ, LAB_TAGGER=V4, LAB_TAGPROBS=path),
                       capture_output=True, text=True)
    os.remove(path)
    return [list(c) for c in frontier.parse_cuts(r.stdout)]


def rows(sents, P):
    return [[s["start"], s["end"]] + [float(v) for v in p] for s, p in zip(sents, P)]


def main():
    mode = sys.argv[1]
    os.makedirs(OUT, exist_ok=True)
    if mode == "pool":
        return build_pool()
    logf = open(f"{OUT}/run.log", "a")
    def log(s):
        print(s, flush=True); logf.write(s + "\n"); logf.flush()
    t0 = time.time()
    rep = {"pool": json.load(open(f"{POOLDIR}/info.json"))}
    tok, dev, models = load_readers()
    log(f"== readers loaded on {dev}")
    bench = {}
    for b, (epath, _) in BENCHES.items():
        eps = MB.load(f"{ROOT}/{epath}")
        bench[b] = [(e, [{"text": s["text"], "start": s["start"], "end": s["end"]} for s in e["sents"]]) for e in eps]
        featurise(models, tok, [(e["guid"], s) for e, s in bench[b]], f"bench-{b}", log)
    # ---- Gate 0: the Python finalv4 pair reproduces the cached Swift cuts
    rep["gate0"] = {}
    for b, (epath, cpath) in BENCHES.items():
        cached = json.load(open(f"{ROOT}/{cpath}"))
        def job(x):
            e, s = x
            pair = np.load(f"{FEAT}/bench-{b}/{key(e['guid'])}.npz")["pair"]
            return e["guid"], swift_cuts(f"{ROWS}/{b}-{MB.h(e['guid'])[:16]}.tx.json", rows(s, pair))
        with ThreadPoolExecutor(6) as ex:
            got = dict(ex.map(job, bench[b]))
        same = sum(got[g] == [list(c) for c in cached[g]] for g in cached)
        rep["gate0"][b] = f"{same}/{len(cached)}"
        json.dump(got, open(f"{OUT}/mg-{b}-base.json", "w"))
    log(f"== gate 0 {rep['gate0']} ({time.time() - t0:.0f} s)")
    if any(int(v.split("/")[0]) < int(v.split("/")[1]) for v in rep["gate0"].values()):
        json.dump(rep, open(f"{OUT}/result.json", "w"), indent=1)
        raise SystemExit("GATE 0 FAILED: the Python finalv4 pair does not reproduce the Swift cuts — pilot invalid")
    # ---- pool features
    pool = json.load(open(f"{POOLDIR}/episodes.json"))
    featurise(models, tok, [(e["guid"], e["sents"]) for e in pool], "pool", log)
    import reader_distill as rd
    val_shows = {s for s in {rd.show_key(e["show"]) for e in pool} if int(hashlib.sha256(s.encode()).hexdigest(), 16) % 100 < 15}
    tr, va = [], []
    for e in pool:
        item = (f"{FEAT}/pool/{key(e['guid'])}.npz", e["labels"], e.get("_U"))
        (va if rd.show_key(e["show"]) in val_shows else tr).append(item)
    rep["split"] = {"train episodes": len(tr), "val episodes": len(va), "val shows": len(val_shows)}
    # caveat measured: the base's sponsor-sentence recall on the pool vs the clean benchmark (argmax ≠ C on A rows)
    def recall(items):
        hit = tot = 0
        for path, labels, _ in items:
            pair = np.load(path)["pair"]
            for l, p in zip(labels, pair):
                if l == "A": tot += 1; hit += int(p.argmax() != 0)
        return round(100 * hit / max(1, tot), 2)
    rep["base A-sentence recall"] = {"pool val": recall(va),
                                     "clean bench": recall([(f"{FEAT}/bench-clean/{key(e['guid'])}.npz", e["labels"], None)
                                                            for e, _ in bench["clean"]])}
    log(f"== split {rep['split']} recall {rep['base A-sentence recall']}")
    # ---- train and score both configs
    sys.path.insert(0, f"{ROOT}/build/p72")
    import clinical as CL
    for kind in ("gru", "tcn"):
        model, info = train(kind, list(tr), list(va), log)
        t1 = time.time(); n_sent = 0
        for b in BENCHES:
            def job(x):
                e, s = x
                P = predict(model, f"{FEAT}/bench-{b}/{key(e['guid'])}.npz")
                return e["guid"], swift_cuts(f"{ROWS}/{b}-{MB.h(e['guid'])[:16]}.tx.json", rows(s, P))
            with ThreadPoolExecutor(6) as ex:
                got = dict(ex.map(job, bench[b]))
            json.dump(got, open(f"{OUT}/mg-{b}-{kind}.json", "w"))
            n_sent += sum(len(s) for _, s in bench[b])
        info["stage-2 + detector seconds for both benchmarks"] = round(time.time() - t1)
        rep[f"S2-{kind}"] = info
        log(f"== {kind} trained and scored ({time.time() - t0:.0f} s)")
    for b, (epath, cpath) in BENCHES.items():
        CL.MG_EPS = epath
        m, ncom = CL.mg_scope({"finalv4": cpath, "base (python)": f"build/p76/s2/mg-{b}-base.json",
                               "S2-gru": f"build/p76/s2/mg-{b}-gru.json", "S2-tcn": f"build/p76/s2/mg-{b}-tcn.json"})
        hrs = sum(s[-1]["end"] for _, s in bench[b]) / 3600
        rep[b] = {"episodes": ncom, "hours": round(hrs, 1)}
        for k, v in m.items():
            s = v["seconds"]
            rep[b][k] = {"sens": round(100 * s["sens"], 2), "spec": round(100 * s["spec"], 3), "ppv": round(100 * s["ppv"], 2),
                         "lr+": round(s["lr+"], 1), "lr-": round(s["lr-"], 3), "show s cut": round(s["fp"], 1),
                         "sponsor s cut": round(s["tp"], 1)}
    c4, p4 = rep["clean"]["finalv4"], rep["p67"]["finalv4"]
    rep["bars"] = {}
    for k in ("S2-gru", "S2-tcn"):
        c, p = rep["clean"][k], rep["p67"][k]
        rep["bars"][k] = {"C1": bool(c["sens"] > 80.75 and c["show s cut"] <= c4["show s cut"]),
                          "C2": bool(p["sens"] > p4["sens"] and p["show s cut"] <= p4["show s cut"] + 0.30 * rep["p67"]["hours"]),
                          "C3": "not measurable in Python (needs the Swift port)"}
        rep["bars"][k]["PASS C1+C2"] = rep["bars"][k]["C1"] and rep["bars"][k]["C2"]
    rep["seconds"] = round(time.time() - t0)
    json.dump(rep, open(f"{OUT}/result.json", "w"), indent=1)
    log(json.dumps(rep, indent=1))


if __name__ == "__main__":
    main()
