#!/usr/bin/env python3
"""Round 2 (lab9 = lab8 on re-joined lines; outputs r2-*). Pass 91: teacher labels for the whole SPoRC corpus (stage 1 + 1b) on 2×T4, at the cost the corpus allows.
S3b (float16-rounded) reads every episode in full. T400 then reads one 120-sentence span per episode (about one
2,048-token training window): the span with the most ad + self-promo + network-promo mass when S3b sees one there
(any sentence ≥ 0.5), else a span chosen by a seed from the episode's key. Each episode thus yields one window with
the T400+S3b pair's soft targets (build/p91/prep.py), at about a third of T400's whole-episode cost.
Shards from SHARDS (comma list, plan order); GPU g takes every second one. Writes every 1,500 episodes
  t6-s3b-<g>-<part>.npz   float16 log-probs per key over the whole episode (have_labels.py's contract)
  t6-t400s-<g>-<part>.npz float16 log-probs per key over its span; t6-span-<g>-<part>.npz int32 [a, b) per key
and screen-<shard>.json ({episodes, done, flagged}) when a shard finishes. Never starts a shard it can't finish by STOP_H."""
import glob, hashlib, json, os, shutil, subprocess, sys, time
W = os.environ.get("KW", "/kaggle/working"); KIN = os.environ.get("KIN", "/kaggle/input")
STOP = float(os.environ.get("STOP_H", "11.2")) * 3600; SPAN = int(os.environ.get("SPAN", "120")); FLAG = 0.5
def find(n): return sorted(glob.glob(f"{KIN}/**/{n}", recursive=True))[0]
if len(sys.argv) == 1:
    ng = int(os.environ.get("NGPU", "2"))
    procs = [subprocess.Popen([sys.executable, __file__, str(g)], env=dict(os.environ, CUDA_VISIBLE_DEVICES=str(g))) for g in range(ng)]
    print("exit codes", [p.wait() for p in procs], flush=True); sys.exit(0)
g = int(sys.argv[1]); ng = int(os.environ.get("NGPU", "2")); T0 = time.time()
os.makedirs(f"{W}/code", exist_ok=True); shutil.copy(find("tagger86.py"), f"{W}/code/tagger{g}.py")
os.environ.update(MAXLEN="2048"); os.environ.pop("INIT", None); sys.path.insert(0, f"{W}/code")
import importlib, numpy as np, torch
T = importlib.import_module(f"tagger{g}")
from transformers import AutoTokenizer
S_BB, T_BB = "jhu-clsp/ettin-encoder-68m", "jhu-clsp/ettin-encoder-400m"
def load(backbone, pt):
    tok = AutoTokenizer.from_pretrained(backbone)
    m = T.build_model(backbone); m.load_state_dict({k: v.float() for k, v in torch.load(find(pt), map_location="cpu").items()})
    return tok, T.half_rounded(m).eval().to(T.device())
T.BACKBONE = S_BB; tokS, mS = load(S_BB, "s3b.pt")
T.BACKBONE = T_BB; tokT, mT = load(T_BB, "t400.pt")
import re
# ---- build/p95/rejoin.py, verbatim: repair lines SPoRC's speaker flips broke; labels index the REPAIRED lines
END = re.compile(r"[.!?…][\"'”’)\]*]*\s*$"); GLUE = re.compile(r"^\s*(['’][a-z]|[.,!?;:…%)]|-\w)")
def split_long(s, cap=45):
    w = s["text"].split()
    if len(w) <= cap: return [s]
    parts, cur = [], []
    for x in w:
        cur.append(x)
        if (len(cur) >= 12 and x.endswith((",", ";", ":"))) or len(cur) >= 25: parts.append(cur); cur = []
    if cur: (parts.append(cur) if len(cur) >= 4 or not parts else parts[-1].extend(cur))
    n = sum(len(" ".join(p)) for p in parts); a = s["start"]; d = s["end"] - s["start"]; out = []
    for p in parts:
        b = a + d * len(" ".join(p)) / n; out.append(dict(s, text=" ".join(p), start=round(a, 2), end=round(b, 2))); a = b
    return out
def rejoin(sents, cap=45, gap=2.0):
    out, cur = [], None
    for i, s in enumerate(sents):
        t = s["text"].strip()
        if not t: continue
        if cur and not END.search(cur["text"]) and s["start"] - cur["end"] < gap and len(cur["text"].split()) + len(t.split()) <= cap:
            cur["text"] += ("" if GLUE.match(t) else " ") + t; cur["end"] = max(cur["end"], s["end"]); cur["src"].append(i)
        elif cur and re.fullmatch(r"[^\w]+", t) and s["start"] - cur["end"] < gap: cur["text"] += t if GLUE.match(t) else " " + t; cur["end"] = max(cur["end"], s["end"]); cur["src"].append(i)
        else:
            if cur: out += split_long(cur)
            cur = {"text": t, "start": s["start"], "end": s["end"], "src": [i]}
    if cur: out += split_long(cur)
    return out
# ----
shards = [s for s in os.environ["SHARDS"].split(",") if s][g::ng]
print(f"[{g}] shards {shards}", flush=True)
L = {"s3b": {}, "t400s": {}, "span": {}}; part = 0; n = 0; t0 = time.time(); cuda = torch.cuda.is_available(); worst = 0.0
def flush():
    global part
    for k in L:
        if L[k]: np.savez_compressed(f"{W}/r2-{k}-{g}-{part:02d}.npz", **L[k]); L[k] = {}
    part += 1
def logp(P): return np.log(np.clip(P.astype(np.float64), 1e-6, 1.0)).astype(np.float16)
def span(a, k):
    m = len(a)
    if m <= SPAN: return 0, m
    if a.max() >= FLAG:
        c = np.concatenate([[0.0], np.cumsum(a)]); i = int(np.argmax(c[SPAN:] - c[:-SPAN])); return i, i + SPAN
    i = int(np.random.default_rng(int(k[:8], 16)).integers(0, m - SPAN + 1)); return i, i + SPAN
for s in shards:
    if n and time.time() - T0 + 1.15 * worst > STOP: print(f"[{g}] not starting shard {s}: no time left", flush=True); break
    ts = time.time(); half = s[-1] if s[-1] in "ab" else ""; s = s.rstrip("ab")   # "36a", "36b": half a batch each (29 Dec: an account's last hour)
    eps = json.load(open(find(f"new6-episodes-{s}.json")))[:int(os.environ.get("EPS_N", "0")) or None]
    if half: eps = eps[:len(eps) // 2] if half == "a" else eps[len(eps) // 2:]
    for e in eps: e["sents"] = rejoin(e["sents"])
    st = {"shard": int(s), "episodes": len(eps), "done": 0, "flagged": 0}
    for e in eps:
        ep = {"sents": e["sents"], "labels": [None] * len(e["sents"]), "weight": 1.0}
        with torch.no_grad(), torch.autocast("cuda" if cuda else "cpu", dtype=torch.float16, enabled=cuda):
            T.BACKBONE = S_BB; P = T.predict(mS, ep, tokS); L["s3b"][e["k"]] = logp(P)
            ad = (P[:, 1] + P[:, 2] + P[:, 3]).astype(np.float64); a, b = span(ad, e["k"])
            sp = {"sents": e["sents"][a:b], "labels": [None] * (b - a), "weight": 1.0}
            T.BACKBONE = T_BB; L["t400s"][e["k"]] = logp(T.predict(mT, sp, tokT)); L["span"][e["k"]] = np.array([a, b], np.int32)
        st["done"] += 1; st["flagged"] += int(ad.max() >= FLAG); n += 1
        if n % 500 == 0: print(f"[{g}] {n} {(time.time() - t0) / n:.3f} s/ep", flush=True)
        if n % 1500 == 0: flush()
        if time.time() - T0 > STOP: break
    flush(); worst = max(worst, time.time() - ts)
    if st["done"] >= st["episodes"]: json.dump(st, open(f"{W}/r2-{'half' if half else 'screen'}-{s}{half}.json", "w"))
    print(f"[{g}] shard {s}: {st} in {time.time() - ts:.0f} s", flush=True); del eps
    if time.time() - T0 > STOP: print(f"[{g}] stopped at time", flush=True); break
print(f"[{g}] done {n} in {time.time() - t0:.0f} s", flush=True)
