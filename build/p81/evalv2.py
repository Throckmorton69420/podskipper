#!/usr/bin/env python3
"""Pass 81 — Reader evaluation v2 (pre-registered in build/p81/eval-v2.md before any candidate was scored with it).

Why: P77–P80 picked one operating point per reader on Pass 76's 204 "val" episodes, which are ~in-sample for finalv4
(val Sens 92.25 vs 80.28 clean), and then demanded show seconds ≤ finalv4's to the tenth of a second. v2 uses only
the 313 channel-held-out benchmark episodes (clean 113 + p67 200; 198 shows, 314 h), the app's Swift detector, and
picks each reader's operating point OUT OF SAMPLE by 5-fold show-clustered cross-fitting:
  iso   b on the other 4 folds = the b whose show s/h there is closest to (not above) finalv4-shipped's (b 0);
  cost  b on the other 4 folds = argmin (ads heard s/h + 2 × show cut s/h)  (his 2:1 weighting, Pass 44);
then scores the held fold. Uncertainty: 2,000 show-cluster bootstrap resamples of paired per-episode tallies.

    evalv2.py cuts <binary-tag> <candidate> [b,…]    Swift cuts over the b grid (cached, resumable)
    evalv2.py report <binary-tag> <candidate>…       cross-fitted table + bootstrap → build/p81/evalv2/<tag>-report.json
Candidates: finalv4 | s1b | w2b | student | student+v4 (see LOGITS)."""
import hashlib, json, os, random, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
import numpy as np

ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/Tools/ReaderData")
sys.path.insert(0, f"{ROOT}/build/p68")
import multigenre_bench as MB  # noqa: E402
import frontier  # noqa: E402

OUT = f"{ROOT}/build/p81/evalv2"
FEAT = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p76-s2"
ROWS = f"{ROOT}/build/p75/mgrows"
V4 = f"{ROOT}/build/p68/finalv4/TaggerWeights-1.bin:{ROOT}/build/p68/finalv4/TaggerWeights-2.bin"
BENCHES = {"clean": "build/p68/multigenre-clean-episodes.json", "p67": "build/p67/multigenre-episodes.json"}
GRID = [round(-3 + 0.25 * i, 2) for i in range(29)]          # −3 … +4
LAMBDA = 2.0
K = 5
NBOOT = 2000


def log(s):
    print(time.strftime("%H:%M:%S ") + s, flush=True)


def key(guid):
    return hashlib.sha256(guid.encode()).hexdigest()[:20]


def episodes():
    out = []
    for bench, p in BENCHES.items():
        for e in MB.load(f"{ROOT}/{p}"):
            out.append(dict(e, bench=bench, tx=f"{ROWS}/{bench}-{MB.h(e['guid'])[:16]}.tx.json"))
    return out


_cache = {}


def npz(path):
    if path not in _cache:
        _cache[path] = dict(np.load(path))
    return _cache[path]


def pair_logp(e):
    p = np.load(f"{FEAT}/bench-{e['bench']}/{key(e['guid'])}.npz")["pair"].astype(np.float64)
    return np.log(np.clip(p, 1e-6, 1.0))


def logits_file(path, e):
    return npz(path)[f"{FEAT}/bench-{e['bench']}/{key(e['guid'])}.npz".replace("/", "|")].astype(np.float64)


S1B = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p80/s1b-logp.npz"
E150 = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p82/e150/e150-logp.npz"
STUDENT = os.environ.get("STUDENT_LOGP", "/Volumes/Samsung PSSD T9 Media/PodSkipper/p81/student-logp.npz")
LOGITS = {
    "finalv4": pair_logp,
    "s1b": lambda e: logits_file(S1B, e),
    "w2b": lambda e: 0.5 * logits_file(S1B, e) + 0.5 * pair_logp(e),
    "student": lambda e: logits_file(STUDENT, e),
    "e150": lambda e: logits_file(E150, e),            # Pass 82: Ettin-150M, Kaggle A p82-ettin150
    "student+v4": lambda e: 0.5 * logits_file(STUDENT, e) + 0.5 * pair_logp(e),
}


def softmax_b(L, b):
    z = L.copy(); z[:, 0] += b
    z -= z.max(1, keepdims=True); p = np.exp(z)
    return p / p.sum(1, keepdims=True)


def binary(tag):
    return f"{ROOT}/build/p81/bin/lab-segments-{tag}"


def swift_cuts(tag, tx, rows, env_extra):
    os.makedirs(f"{OUT}/tmp", exist_ok=True)
    path = f"{OUT}/tmp/{os.getpid()}-{random.random():.12f}.json"
    json.dump(rows, open(path, "w"))
    r = subprocess.run([binary(tag), tx, "", "", ""], env=dict(os.environ, LAB_TAGGER=V4, LAB_TAGPROBS=path, **env_extra),
                       capture_output=True, text=True)
    os.remove(path)
    if r.returncode != 0:
        raise RuntimeError(f"lab-segments failed on {tx}: {r.stderr[-400:]}")
    return [list(c) for c in frontier.parse_cuts(r.stdout)]


def env_of(tag):
    """Binary tags may carry lab env after '@': 'head@LAB_LEADSHOW=0.6'."""
    base, _, rest = tag.partition("@")
    env = dict(kv.split("=", 1) for kv in rest.split(",") if kv)
    return base, env


def cut_path(tag, cand, b):
    return f"{OUT}/cuts/{tag}/{cand}/{b:+.2f}.json"


def make_cuts(tag, cand, grid):
    base, env = env_of(tag)
    eps = episodes()
    L = {e["guid"]: LOGITS[cand](e) for e in eps}
    for b in grid:
        p = cut_path(tag, cand, b)
        if os.path.exists(p):
            continue
        t0 = time.time()

        def job(e):
            P = softmax_b(L[e["guid"]], b)
            rows = [[s["start"], s["end"]] + [float(v) for v in r] for s, r in zip(e["sents"], P)]
            return e["guid"], swift_cuts(base, e["tx"], rows, env)
        with ThreadPoolExecutor(int(os.environ.get("EVAL_THREADS", "6"))) as ex:
            cuts = dict(ex.map(job, eps))
        os.makedirs(os.path.dirname(p), exist_ok=True)
        json.dump(cuts, open(p + ".part", "w")); os.replace(p + ".part", p)
        log(f"{tag} {cand} b {b:+.2f}: {len(cuts)} episodes in {time.time() - t0:.0f} s")


# ------------------------------------------------------------------ tallies (mg_scope's definitions, per episode)

def union(ivs):
    out = []
    for a, b in sorted(ivs):
        if out and a <= out[-1][1]:
            out[-1][1] = max(out[-1][1], b)
        else:
            out.append([a, b])
    return out


def cover(a, b, ivs):
    return sum(max(0.0, min(b, y) - max(a, x)) for x, y in ivs)


def tallies(eps, cuts_by):
    """[n, 4]: A seconds, A seconds cut (any cut), show (C) seconds, show seconds cut (ad/crossPromo cuts); + hours."""
    T = np.zeros((len(eps), 5))
    for i, e in enumerate(eps):
        cuts = cuts_by[e["guid"]]
        all_ivs = union([(c[0], c[1]) for c in cuts])
        ad_ivs = union([(c[0], c[1]) for c in cuts if c[2] in ("ad", "crossPromo")])
        for s, l in zip(e["sents"], e["labels"]):
            a, b = s["start"], s["end"]
            if b <= a or l is None:
                continue
            if l == "A":
                T[i, 0] += b - a; T[i, 1] += cover(a, b, all_ivs)
            elif l == "C":
                T[i, 2] += b - a; T[i, 3] += cover(a, b, ad_ivs)
        T[i, 4] = e["sents"][-1]["end"] / 3600
    return T


def metrics(T):
    A, Acut, C, Ccut, H = T.sum(0)
    heard = (A - Acut) / H
    cut = Ccut / H
    return {"sens": 100 * Acut / A, "spec": 100 * (1 - Ccut / C), "ppv": 100 * Acut / max(Acut + Ccut, 1e-9),
            "heard s/h": heard, "show cut s/h": cut, "cost s/h": heard + LAMBDA * cut, "show s cut": Ccut}


def folds_of(eps):
    shows = sorted({e["show"] for e in eps}, key=lambda s: hashlib.sha256(s.encode()).hexdigest())
    f = {s: i % K for i, s in enumerate(shows)}
    return np.array([f[e["show"]] for e in eps])


def load_tallies(tag, cand, eps):
    out = {}
    for b in GRID:
        p = cut_path(tag, cand, b)
        if os.path.exists(p):
            out[b] = tallies(eps, json.load(open(p)))
    return out


def crossfit(Tb, ref_T, fold, rule):
    """Per held fold: b chosen on the other folds by `rule`; returns (per-episode tallies at the chosen b's, picks)."""
    n = len(fold)
    out = np.zeros((n, 5)); picks = []
    for f in range(K):
        tr, te = fold != f, fold == f
        if rule == "iso":
            target = metrics(ref_T[tr])["show cut s/h"]
            ok = [b for b in Tb if metrics(Tb[b][tr])["show cut s/h"] <= target + 1e-9]
            b = min(ok) if ok else max(Tb)
        else:
            b = min(Tb, key=lambda x: metrics(Tb[x][tr])["cost s/h"])
        out[te] = Tb[b][te]; picks.append(b)
    return out, picks


def boot(Ta, Tb, eps, seed=81):
    """Show-cluster bootstrap of (b − a) for sens, show cut s/h, heard s/h, cost s/h → mean and 95 % CI."""
    shows = sorted({e["show"] for e in eps})
    idx = {s: [i for i, e in enumerate(eps) if e["show"] == s] for s in shows}
    rng = np.random.default_rng(seed)
    keys = ["sens", "show cut s/h", "heard s/h", "cost s/h"]
    D = {k: [] for k in keys}
    for _ in range(NBOOT):
        pick = np.concatenate([idx[shows[j]] for j in rng.integers(0, len(shows), len(shows))])
        ma, mb = metrics(Ta[pick]), metrics(Tb[pick])
        for k in keys:
            D[k].append(mb[k] - ma[k])
    ma, mb = metrics(Ta), metrics(Tb)
    return {k: {"delta": round(mb[k] - ma[k], 3), "ci95": [round(float(np.percentile(D[k], 2.5)), 3),
                                                            round(float(np.percentile(D[k], 97.5)), 3)]} for k in keys}


def rnd(m):
    return {k: round(v, 3) for k, v in m.items()}


def report(tag, cands):
    eps = episodes()
    fold = folds_of(eps)
    bench = np.array([e["bench"] for e in eps])
    T = {c: load_tallies(tag, c, eps) for c in ["finalv4"] + [c for c in cands if c != "finalv4"]}
    ref = T["finalv4"][0.0]
    rep = {"binary": tag, "episodes": len(eps), "shows": len({e['show'] for e in eps}), "lambda": LAMBDA, "K": K,
           "finalv4 shipped (b 0)": {n: rnd(metrics(ref[bench == n] if n != "all" else ref)) for n in ("clean", "p67", "all")},
           "candidates": {}}
    for c, Tb in T.items():
        if not Tb:
            continue
        r = {"grid": sorted(Tb)}
        for rule in ("iso", "cost"):
            X, picks = crossfit(Tb, ref, fold, rule)
            r[rule] = {"b picks": picks,
                       **{n: rnd(metrics(X[bench == n] if n != "all" else X)) for n in ("clean", "p67", "all")},
                       "vs finalv4 shipped (all)": boot(ref, X, eps),
                       "vs finalv4 shipped (clean)": boot(ref[bench == "clean"], X[bench == "clean"],
                                                          [e for e in eps if e["bench"] == "clean"]),
                       "vs finalv4 shipped (p67)": boot(ref[bench == "p67"], X[bench == "p67"],
                                                        [e for e in eps if e["bench"] == "p67"])}
        r["frontier (all)"] = {f"{b:+.2f}": rnd(metrics(Tb[b])) for b in sorted(Tb)}
        rep["candidates"][c] = r
    os.makedirs(OUT, exist_ok=True)
    path = f"{OUT}/{tag.replace('@', '_').replace('=', '-').replace(',', '_')}-report.json"
    json.dump(rep, open(path, "w"), indent=1)
    print(f"\n{tag}: {len(eps)} episodes, {rep['shows']} shows   (→ {os.path.relpath(path, ROOT)})")
    f0 = rep["finalv4 shipped (b 0)"]
    print(f"finalv4 shipped: all Sens {f0['all']['sens']:.2f} cut {f0['all']['show cut s/h']:.2f} s/h heard "
          f"{f0['all']['heard s/h']:.1f} cost {f0['all']['cost s/h']:.1f} | clean {f0['clean']['sens']:.2f}/"
          f"{f0['clean']['show cut s/h']:.2f} | p67 {f0['p67']['sens']:.2f}/{f0['p67']['show cut s/h']:.2f}")
    for c, r in rep["candidates"].items():
        for rule in ("iso", "cost"):
            x = r[rule]; d = x["vs finalv4 shipped (all)"]
            print(f"{c:>11} {rule:>4}: all Sens {x['all']['sens']:.2f} cut {x['all']['show cut s/h']:.2f} heard "
                  f"{x['all']['heard s/h']:.1f} cost {x['all']['cost s/h']:.1f} | clean {x['clean']['sens']:.2f}/"
                  f"{x['clean']['show cut s/h']:.2f} p67 {x['p67']['sens']:.2f}/{x['p67']['show cut s/h']:.2f} | "
                  f"ΔSens {d['sens']['delta']:+.2f} {d['sens']['ci95']} Δcut {d['show cut s/h']['delta']:+.2f} "
                  f"{d['show cut s/h']['ci95']} Δcost {d['cost s/h']['delta']:+.1f} {d['cost s/h']['ci95']} b {x['b picks']}")
    return rep


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "cuts":
        grid = [float(x) for x in sys.argv[4].split(",")] if len(sys.argv) > 4 else GRID
        make_cuts(sys.argv[2], sys.argv[3], grid)
    elif mode == "report":
        report(sys.argv[2], sys.argv[3:])
