#!/usr/bin/env python3
"""Pass 81: W2b-ensemble teacher over a show-diverse sporc66 slice, for distilling into one Ettin student.

    teacher.py select N          one episode per show (hashed order), round-robin over genres, after HOLD_TEST and
                                 HOLD_MULTIGENRE → SSD p81/sporc-teacher-episodes.json
    teacher.py ettin [LIMIT]     S1b (float16-rounded, banded attention) log-probs → SSD p81/teacher/ettin/<key>.npy
    teacher.py pair [LIMIT]      finalv4 pair probabilities (ELECTRA, MAXLEN 512) → SSD p81/teacher/pair/<key>.npy
    teacher.py combine           W2b = softmax(0.5·log p_S1b + 0.5·log p_pair) rows → SSD p81/soft/<key_of>.json
                                 (reader_distill's SOFT format: [start, end, C, A, S, N, I, O])

ettin and pair are resumable (skip episodes already written) and run one after another in their own processes
(tagger.py reads BACKBONE/MAXLEN at import)."""
import hashlib, json, os, sys, time
import numpy as np

ROOT = "/Users/shashankpandya/Developer/podskipper"
SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p81"
EPS = f"{SSD}/sporc-teacher-episodes.json"
S1B = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p80/s1b.pt"
W4 = f"{ROOT}/build/p68/finalv4"
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab")


def log(s):
    print(time.strftime("%H:%M:%S ") + s, flush=True)


def key(guid):
    return hashlib.sha256(guid.encode()).hexdigest()[:20]


def select(n):
    import glob, collections
    os.environ.update(HOLD_TEST="1", HOLD_MULTIGENRE="1")
    import reader_distill as rd
    files = sorted(glob.glob(os.path.expanduser("~/Developer/pk-data/sporc66/episodes*.json")))
    os.environ["EXTERNAL"] = ",".join(files)
    eps = rd.external_episodes()
    by_show = collections.defaultdict(list)
    for e in eps:
        if len(e["sents"]) >= 40:
            by_show[rd.show_key(e["show"])].append(e)
    h = lambda s: hashlib.sha256(s.encode()).hexdigest()
    by_genre = collections.defaultdict(list)
    for s in sorted(by_show, key=h):
        e = min(by_show[s], key=lambda x: h(x["guid"]))
        by_genre[e.get("genre") or "Other"].append(e)
    out, i = [], 0
    while len(out) < n and any(i < len(v) for v in by_genre.values()):
        for g in sorted(by_genre):
            if i < len(by_genre[g]) and len(out) < n:
                out.append(by_genre[g][i])
        i += 1
    keep = ["guid", "key", "show", "title", "genre", "source", "license", "sents", "labels"]
    os.makedirs(SSD, exist_ok=True)
    json.dump([{k: e.get(k) for k in keep} for e in out], open(EPS + ".part", "w"))
    os.replace(EPS + ".part", EPS)
    log(f"selected {len(out)} episodes from {len(by_show)} shows: "
        + str(collections.Counter(e.get('genre') for e in out).most_common()))


def run(kind, limit):
    import torch
    import tagger as T
    from transformers import AutoTokenizer
    eps = json.load(open(EPS))[:limit]
    out = f"{SSD}/teacher/{kind}"
    os.makedirs(out, exist_ok=True)
    tok = AutoTokenizer.from_pretrained(T.BACKBONE)
    dev = T.device() if not os.environ.get("TEACHER_CPU") else torch.device("cpu")
    if kind == "ettin":
        assert T.BACKBONE.endswith("ettin-encoder-68m") and T.MAXLEN == 2048 and T.ATTN == "banded"
        paths = [S1B]
    else:
        assert "electra" in T.BACKBONE and T.MAXLEN == 512
        paths = [f"{W4}/model-1.pt", f"{W4}/model-2.pt"]
    models = []
    for p in paths:
        m = T.build_model(T.BACKBONE)
        m.load_state_dict(torch.load(p, map_location="cpu"))
        models.append(T.half_rounded(m).eval().to(dev))
    t0, done = time.time(), 0
    order = list(enumerate(eps))
    if os.environ.get("TEACHER_REVERSE"):
        order.reverse()
    for i, e in order:
        path = f"{out}/{key(e['guid'])}.npy"
        if os.path.exists(path):
            continue
        ep = {"sents": [{"text": s["text"], "start": s["start"], "end": s["end"]} for s in e["sents"]],
              "labels": [None] * len(e["sents"]), "weight": 1.0}
        P = sum(T.predict(m, ep, tok).astype(np.float64) for m in models) / len(models)
        arr = np.log(np.clip(P, 1e-6, 1.0)) if kind == "ettin" else P
        np.save(path + ".part.npy", arr.astype(np.float32))
        os.replace(path + ".part.npy", path)
        done += 1
        if done % 50 == 0:
            r = (time.time() - t0) / done
            left = sum(not os.path.exists(f"{out}/{key(x['guid'])}.npy") for x in eps)
            log(f"{kind}: at {i + 1}/{len(eps)}, {left} left ({r:.2f} s/episode in this process)")
        if done % 200 == 0 and dev.type == "mps":
            torch.mps.empty_cache()
    log(f"{kind}: done ({done} new in {time.time() - t0:.0f} s)")


def combine():
    import reader_distill as rd
    eps = json.load(open(EPS))
    out = f"{SSD}/soft"
    os.makedirs(out, exist_ok=True)
    n, miss = 0, 0
    for e in eps:
        k = key(e["guid"])
        a, b = f"{SSD}/teacher/ettin/{k}.npy", f"{SSD}/teacher/pair/{k}.npy"
        if not (os.path.exists(a) and os.path.exists(b)):
            miss += 1
            continue
        z = 0.5 * np.load(a).astype(np.float64) + 0.5 * np.log(np.clip(np.load(b).astype(np.float64), 1e-6, 1.0))
        z -= z.max(1, keepdims=True)
        p = np.exp(z); p /= p.sum(1, keepdims=True)
        rows = [[s["start"], s["end"]] + [round(float(v), 6) for v in r] for s, r in zip(e["sents"], p)]
        json.dump({"fold": None, "teacher": "W2b S1b+finalv4 a0.5", "rows": rows},
                  open(os.path.join(out, rd.rc.key_of({"guid": e["guid"]}) + ".json"), "w"))
        n += 1
    log(f"combine: {n} soft files, {miss} episodes missing a teacher half")


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "select":
        select(int(sys.argv[2]))
    elif mode in ("ettin", "pair"):
        run(mode, int(sys.argv[2]) if len(sys.argv) > 2 else None)
    elif mode == "combine":
        combine()
