#!/usr/bin/env python3
"""Pass 77 Track 1 (pre-registered in build/p77/architecture-decision.md §3): stage 2 over frozen finalv4 at equal show cut.

    s2_calib.py calib tcn|gru            Step 2A: val-only b_show calibration of build/p76/s2/s2-<kind>.pt, then score once
    s2_calib.py retrain                  Step 2B: one S2-TCN retrain (PROMO_W 1, base-logit noise/dropout), calibrate, score once

Val target = finalv4's show seconds cut on the pool's 204 val episodes (mg_scope definition, Swift detector).
b_show = smallest value in [-4, 8] (14 bisection steps) whose val show s cut <= the target. Benchmarks are read
only by the final single scoring call. Results → build/p77/s2cal/result-<name>.json."""
import hashlib, json, math, os, random, sys, time
from concurrent.futures import ThreadPoolExecutor
import numpy as np

ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p76")
import s2_pilot as S  # noqa: E402  (sets HOLD_TEST/HOLD_MULTIGENRE/PU defaults, sys.path, FEAT)
sys.path.insert(0, f"{ROOT}/build/p72")
import clinical as CL  # noqa: E402

OUT = f"{ROOT}/build/p77/s2cal"
VALROWS = f"{ROOT}/build/p77/valrows"
BARS = {"clean": (80.75, 569.9), "p67": (86.68, 1542.2)}
LO, HI, STEPS = -4.0, 8.0, 14
WALL_CAP = 25 * 60


def log(s):
    print(time.strftime("%H:%M:%S ") + s, flush=True)


def val_episodes():
    import reader_distill as rd
    pool = json.load(open(f"{S.POOLDIR}/episodes.json"))
    val_shows = {s for s in {rd.show_key(e["show"]) for e in pool}
                 if int(hashlib.sha256(s.encode()).hexdigest(), 16) % 100 < 15}
    tr = [e for e in pool if rd.show_key(e["show"]) not in val_shows]
    va = [e for e in pool if rd.show_key(e["show"]) in val_shows]
    return tr, va, len(val_shows)


def val_tx(e):
    os.makedirs(VALROWS, exist_ok=True)
    p = f"{VALROWS}/{S.key(e['guid'])}.tx.json"
    if not os.path.exists(p):
        json.dump([{"text": s["text"], "start": s["start"], "end": s["end"], "words": []} for s in e["sents"]], open(p, "w"))
    return p


def cuts_for(items, probs_by_guid):
    """items: [(guid, tx path, sents)] → {guid: cuts} via the Swift detector."""
    def job(x):
        g, tx, sents = x
        return g, S.swift_cuts(tx, S.rows(sents, probs_by_guid[g]))
    with ThreadPoolExecutor(6) as ex:
        return dict(ex.map(job, items))


def scope(eps_path_rel, cut_sets):
    """mg_scope over a benchmark-format episodes file (path relative to ROOT) and {name: cuts dict}."""
    os.makedirs(f"{OUT}/tmp", exist_ok=True)
    specs = {}
    for n, cuts in cut_sets.items():
        p = f"{OUT}/tmp/{n}-{os.getpid()}.json"
        json.dump(cuts, open(p, "w"))
        specs[n] = os.path.relpath(p, ROOT)
    CL.MG_EPS = eps_path_rel
    m, ncom = CL.mg_scope(specs)
    for p in specs.values():
        os.remove(os.path.join(ROOT, p))
    return {n: {"sens": round(100 * v["seconds"]["sens"], 2), "spec": round(100 * v["seconds"]["spec"], 3),
                "ppv": round(100 * v["seconds"]["ppv"], 2), "lr+": round(v["seconds"]["lr+"], 1),
                "lr-": round(v["seconds"]["lr-"], 3), "show s cut": round(v["seconds"]["fp"], 1),
                "sponsor s cut": round(v["seconds"]["tp"], 1)} for n, v in m.items()}, ncom


def logits_of(model, path):
    import torch
    x, base, *_ = S.episode_tensors(path, None, None, torch.device("cpu"))
    with torch.no_grad():
        return model(x, base)[0].numpy().astype(np.float64)


def softmax_b(L, b):
    z = L.copy(); z[:, 0] += b
    z -= z.max(1, keepdims=True); p = np.exp(z)
    return p / p.sum(1, keepdims=True)


def calibrate(name, model, va):
    os.makedirs(OUT, exist_ok=True)
    vfile = f"{OUT}/val-episodes.json"
    if not os.path.exists(vfile):
        json.dump([{"guid": e["guid"], "sents": e["sents"], "labels": e["labels"]} for e in va], open(vfile, "w"))
    vrel = os.path.relpath(vfile, ROOT)
    items = [(e["guid"], val_tx(e), e["sents"]) for e in va]
    paths = {e["guid"]: f"{S.FEAT}/pool/{S.key(e['guid'])}.npz" for e in va}
    tfile = f"{OUT}/val-target.json"
    if os.path.exists(tfile):
        target = json.load(open(tfile))
    else:
        base_cuts = cuts_for(items, {g: np.load(p)["pair"] for g, p in paths.items()})
        m, n = scope(vrel, {"finalv4": base_cuts})
        target = {"finalv4 val": m["finalv4"], "episodes": n}
        json.dump(target, open(tfile, "w"), indent=1)
    tgt = target["finalv4 val"]["show s cut"]
    log(f"{name}: val target finalv4 show s cut {tgt} on {target['episodes']} val episodes (sens {target['finalv4 val']['sens']})")
    L = {g: logits_of(model, p) for g, p in paths.items()}
    trace = []

    def fp(b):
        cuts = cuts_for(items, {g: softmax_b(l, b) for g, l in L.items()})
        m, _ = scope(vrel, {"s2": cuts})
        trace.append({"b": round(b, 4), **m["s2"]})
        log(f"   b {b:+.4f}: val show s cut {m['s2']['show s cut']} sens {m['s2']['sens']}")
        return m["s2"]["show s cut"]
    lo, hi = LO, HI
    f_lo, f_hi = fp(lo), fp(hi)
    if f_hi > tgt:
        raise SystemExit(f"{name}: even b={HI} cuts {f_hi} > target {tgt} — calibration impossible in range")
    if f_lo <= tgt:
        hi = lo
    else:
        for _ in range(STEPS):
            mid = (lo + hi) / 2
            if fp(mid) <= tgt:
                hi = mid
            else:
                lo = mid
    chosen = [t for t in trace if t["b"] == round(hi, 4)][-1]
    return hi, tgt, chosen, trace


def score(name, model, b):
    out = {}
    for bench, (epath, cpath) in S.BENCHES.items():
        import multigenre_bench as MB
        eps = MB.load(f"{ROOT}/{epath}")
        items = [(e["guid"], f"{S.ROWS}/{bench}-{MB.h(e['guid'])[:16]}.tx.json",
                  [{"start": s["start"], "end": s["end"]} for s in e["sents"]]) for e in eps]
        probs = {e["guid"]: softmax_b(logits_of(model, f"{S.FEAT}/bench-{bench}/{S.key(e['guid'])}.npz"), b) for e in eps}
        cuts = cuts_for(items, probs)
        json.dump(cuts, open(f"{OUT}/mg-{bench}-{name}.json", "w"))
        m, n = scope(epath, {"finalv4": json.load(open(f"{ROOT}/{cpath}")), name: cuts})
        out[bench] = {"episodes": n, **m}
    s_c, s_p = out["clean"][name], out["p67"][name]
    bars = {"C1": bool(s_c["sens"] > BARS["clean"][0] and s_c["show s cut"] <= BARS["clean"][1]),
            "C2": bool(s_p["sens"] > BARS["p67"][0] and s_p["show s cut"] <= BARS["p67"][1])}
    bars["PASS C1+C2"] = bars["C1"] and bars["C2"]
    return out, bars


def load_saved(kind):
    import torch
    m = S.build(kind)
    m.load_state_dict(torch.load(f"{ROOT}/build/p76/s2/s2-{kind}.pt", map_location="cpu"))
    return m.eval()


def retrain(tr, va):
    """Step 2B: S2-TCN, PROMO_W 1, train-time Gaussian noise σ=1 on base log-probs and the 12 reader-logit features,
    reader-logit features zeroed with p=0.2 per episode. Same optimiser, split, early stopping as Pass 76."""
    import torch
    torch.manual_seed(S.SEED); random.seed(S.SEED)
    dev = torch.device("cpu")
    model = S.build("tcn").to(dev)
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=0.01)
    tr_items = [(f"{S.FEAT}/pool/{S.key(e['guid'])}.npz", e["labels"], e.get("_U")) for e in tr]
    va_items = [(f"{S.FEAT}/pool/{S.key(e['guid'])}.npz", e["labels"], e.get("_U")) for e in va]
    best, best_state, bad, t0, capped = math.inf, None, 0, time.time(), False
    for epoch in range(12):
        model.train(); random.shuffle(tr_items); run = []
        for path, labels, U in tr_items:
            x, base, y, w, allow = S.episode_tensors(path, labels, U, dev)
            w = (w > 0).float()                                           # PROMO_W 1
            base = base + torch.randn_like(base)                          # σ = 1 on the residual base
            x = x.clone()
            if random.random() < 0.2:
                x[..., :12] = 0.0                                         # reader-logit dropout
            else:
                x[..., :12] = x[..., :12] + torch.randn_like(x[..., :12])
            loss = S.loss_of(model(x, base), y, w, allow)
            if loss is None:
                continue
            opt.zero_grad(); loss.backward(); torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0); opt.step()
            run.append(loss.item())
            if time.time() - t0 > WALL_CAP:
                capped = True
                break
        model.eval(); vl, vn = 0.0, 0
        with torch.no_grad():
            for path, labels, U in va_items:
                x, base, y, w, allow = S.episode_tensors(path, labels, U, dev)
                l = S.loss_of(model(x, base), y, (w > 0).float(), allow)
                if l is not None:
                    vl += l.item(); vn += 1
        vl /= max(1, vn)
        log(f"   tcn-p77 epoch {epoch + 1}: train {np.mean(run):.4f} val {vl:.4f} ({time.time() - t0:.0f} s)")
        if vl < best - 1e-4:
            best, bad = vl, 0
            best_state = {k: v.detach().clone() for k, v in model.state_dict().items()}
        else:
            bad += 1
        if capped or bad >= 2:
            break
    model.load_state_dict(best_state); model.eval()
    torch.save(best_state, f"{OUT}/s2-tcn-p77.pt")
    return model, {"best val loss": round(best, 5), "epochs run": epoch + 1, "seconds": round(time.time() - t0),
                   "hit 25-min cap": capped}


def main():
    os.makedirs(OUT, exist_ok=True)
    mode = sys.argv[1]
    tr, va, nvs = val_episodes()
    log(f"split: {len(tr)} train / {len(va)} val episodes, {nvs} val shows")
    t0 = time.time()
    rep = {"split": {"train": len(tr), "val": len(va), "val shows": nvs}}
    if mode == "calib":
        kind = sys.argv[2]
        name = f"S2-{kind}-cal"
        model = load_saved(kind)
    elif mode == "retrain":
        name = "S2-tcn-p77-cal"
        model, info = retrain(tr, va)
        rep["train"] = info
        if info["hit 25-min cap"]:
            log("CIRCUIT BREAKER: retrain hit the 25-min wall-clock cap")
    else:
        raise SystemExit(__doc__)
    b, tgt, chosen, trace = calibrate(name, model, va)
    rep.update({"b_show": round(b, 4), "val target show s cut": tgt, "val at b_show": chosen, "trace": trace})
    log(f"{name}: b_show {b:+.4f} (val show s cut {chosen['show s cut']} <= {tgt}); scoring once on clean + p67")
    res, bars = score(name, model, b)
    rep.update({"benchmarks": res, "bars": bars, "seconds": round(time.time() - t0)})
    json.dump(rep, open(f"{OUT}/result-{name}.json", "w"), indent=1)
    for bench in ("clean", "p67"):
        for n, v in res[bench].items():
            if n != "episodes":
                log(f"{bench:5} {n:16} sens {v['sens']:6.2f} spec {v['spec']:7.3f} ppv {v['ppv']:6.2f} "
                    f"lr+ {v['lr+']:6.1f} lr- {v['lr-']:.3f} show s cut {v['show s cut']:8.1f}")
    log(f"{name}: bars {bars}")


if __name__ == "__main__":
    main()
