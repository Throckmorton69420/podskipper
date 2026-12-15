#!/usr/bin/env python3
"""Pass 90 P3 — the DAPT corpus: every usable SPoRC transcript (speaker turns on the drive: 701,630 episodes, ~4.4B
Whisper tokens), tokenized for Ettin, minus the leak audit, packed into fixed [2048] masked-LM windows.

Leak audit (the same rules as build/p88/stage1/audit.py, at corpus scale):
  - eval v8/v9 episodes (guid), eval titles (normalized, > 12 chars), eval show keys;
  - eval content: 6-gram shingles (1/8 sampled, blake2b) covering ≥ 15 % of an eval episode (and ≥ 20 shingles);
  - his shows (corpus manifest show keys; HIS_SHOWS in titles); Pass 76 validation shows;
  - non-English episodes (episode language, else podcast language).
  No minimum length beyond 64 tokens: DAPT has no labels, so short episodes still teach the domain.
Packing: each episode's turns in order joined by spaces, tokenized without specials, then one stream per part
(episode + [SEP]) cut into windows [CLS] + 2,046 tokens + [SEP] (ModernBERT-style packing). Bucket: blake2b(episode
id) % 4 == 0 → "a" (the DAPT probe, ~¼), else "b".
    dapt_corpus.py exclude        → OUT/exclude.json (+ eval shingle index OUT/eval-shingles.npz)
    dapt_corpus.py build [-j N]   → OUT/win-{a,b}-<part>.npy (uint16 [n, 2048]) + OUT/eps-<part>.json; resumable
    dapt_corpus.py summary        → OUT/summary.json"""
import collections, glob, hashlib, json, os, re, sys, time
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"
SPORC = f"{SSD}/data/sporc"; OUT = f"{SSD}/p90/dapt"; L = 2048; BB = "jhu-clsp/ettin-encoder-400m"
W = re.compile(r"[a-z0-9']+")
norm_title = lambda s: re.sub(r"[^a-z0-9]", "", (s or "").lower())
show_key = lambda s: re.sub(r"[^a-z0-9]", "", (s or "").lower())


def shingles(text):
    w = W.findall(text.lower()); out = set()
    for i in range(len(w) - 5):
        h = int.from_bytes(hashlib.blake2b(" ".join(w[i:i + 6]).encode(), digest_size=8).digest(), "little")
        if h % 8 == 0: out.add(h)
    return out


def exclude():
    for p in ("Tools/DetectionLab", "Tools/ReaderData", "build/p83", "build/p81", "build/p77"):
        sys.path.insert(0, f"{ROOT}/{p}")
    os.environ.update(HOLD_TEST="1", HOLD_MULTIGENRE="1")
    import reader_distill as rd, corpus, sponsorblock_select as sbs, evalx
    from ettin_train import val_shows
    assert rd.show_key("A b-C") == show_key("A b-C")
    ev = evalx.episodes()
    sh_keys, sh_sizes = [], {}
    for e in ev:
        s = shingles(" ".join(x["text"] for x in e["sents"])); sh_sizes[e["guid"]] = len(s)
        sh_keys += [(h, e["guid"]) for h in s]
    guids = sorted(sh_sizes); gi = {g: i for i, g in enumerate(guids)}
    np.savez(f"{OUT}/eval-shingles.npz", h=np.array([h for h, _ in sh_keys], dtype=np.uint64),
             g=np.array([gi[g] for _, g in sh_keys], dtype=np.int32), size=np.array([sh_sizes[g] for g in guids], dtype=np.int32))
    ex = {"eval_episode_ids": sorted({e["guid"][6:] for e in ev if e["guid"].startswith("sporc:")}),
          "eval_guids": len(ev), "eval_titles": sorted({rd.norm(e["title"] or "") for e in ev if e.get("title") and len(rd.norm(e["title"])) > 12}),
          "eval_shows": sorted({rd.show_key(e["show"]) for e in ev}),
          "his_shows": sorted({rd.show_key(m["show"]) for m in corpus.load_manifest()["episodes"].values()}),
          "val_shows": sorted(val_shows()), "his_title_re": sbs.HIS_SHOWS.pattern}
    assert all(rd.norm(t) == norm_title(t) for t in ["Ab C!", "x-Y 2"]), "rd.norm differs from norm_title"
    json.dump(ex, open(f"{OUT}/exclude.json", "w"))
    print({k: (len(v) if isinstance(v, list) else v) for k, v in ex.items() if k != "his_title_re"})


G = {}
def init():
    os.environ["TOKENIZERS_PARALLELISM"] = "false"
    from transformers import AutoTokenizer
    import duckdb
    G["tok"] = AutoTokenizer.from_pretrained(BB)
    ex = json.load(open(f"{OUT}/exclude.json")); G["ex"] = {k: set(v) if isinstance(v, list) else v for k, v in ex.items()}
    G["his_re"] = re.compile(ex["his_title_re"])
    z = np.load(f"{OUT}/eval-shingles.npz"); idx = collections.defaultdict(list)
    for h, g in zip(z["h"].tolist(), z["g"].tolist()): idx[h].append(g)
    G["idx"], G["esz"] = idx, z["size"]
    c = duckdb.connect(); c.execute("SET threads=1")
    rows = c.execute(f"""SELECT e.episode_id, e.ep_title, p.pod_title, lower(coalesce(e.language, p.language, '')) lang
        FROM read_parquet('{SPORC}/metadata/episode_catalog.parquet') e
        JOIN read_parquet('{SPORC}/metadata/podcast_catalog.parquet') p USING (podcast_id)""").fetchall()
    G["meta"] = {r[0]: r[1:] for r in rows}


def why_out(eid, text):
    ex = G["ex"]; m = G["meta"].get(eid)
    if m is None: return "no catalog row"
    title, show, lang = m
    if not lang.startswith("en"): return "not English"
    if eid in ex["eval_episode_ids"]: return "eval episode"
    sk = show_key(show)
    if sk in ex["eval_shows"]: return "eval show"
    if sk in ex["his_shows"] or G["his_re"].search(title or "") or G["his_re"].search(show or ""): return "his show"
    if sk in ex["val_shows"]: return "P76 val show"
    nt = norm_title(title)
    if len(nt) > 12 and nt in ex["eval_titles"]: return "eval title"
    cnt = collections.Counter(g for h in shingles(text) for g in G["idx"].get(h, ()))
    if any(n >= 0.15 * max(int(G["esz"][g]), 1) and n >= 20 for g, n in cnt.items()): return "eval content"
    return None


def part(path):
    import pyarrow.parquet as pq
    name = os.path.basename(path)[:-8]; done = f"{OUT}/eps-{name}.json"
    if os.path.exists(done): return name, json.load(open(done))["counts"]
    t0 = time.time(); tok = G["tok"]
    t = pq.read_table(path, columns=["episode_id", "turn_text", "turn_count"]).to_pandas()
    t = t.sort_values(["episode_id", "turn_count"], kind="stable")
    c = collections.Counter(); keep = {"a": [], "b": []}; streams = {"a": [], "b": []}
    texts = []
    for eid, g in t.groupby("episode_id", sort=False):
        text = " ".join(x for x in g["turn_text"].tolist() if x)
        w = why_out(eid, text)
        if w: c[w] += 1; continue
        texts.append((eid, text))
    del t
    for i in range(0, len(texts), 64):
        batch = texts[i:i + 64]
        enc = tok([x for _, x in batch], add_special_tokens=False)["input_ids"]
        for (eid, _), ids in zip(batch, enc):
            if len(ids) < 64: c["< 64 tokens"] += 1; continue
            b = "a" if int.from_bytes(hashlib.blake2b(eid.encode(), digest_size=8).digest(), "little") % 4 == 0 else "b"
            streams[b].extend(ids); streams[b].append(tok.sep_token_id); keep[b].append(eid); c[f"kept {b}"] += 1; c[f"tokens {b}"] += len(ids)
    for b, s in streams.items():
        n = len(s) // (L - 2)
        if n == 0: continue
        arr = np.empty((n, L), dtype=np.uint16); body = np.asarray(s[:n * (L - 2)], dtype=np.uint16).reshape(n, L - 2)
        arr[:, 0] = tok.cls_token_id; arr[:, 1:-1] = body; arr[:, -1] = tok.sep_token_id
        np.save(f"{OUT}/.win-{b}-{name}.npy", arr); os.replace(f"{OUT}/.win-{b}-{name}.npy", f"{OUT}/win-{b}-{name}.npy")
        c[f"windows {b}"] = n
    json.dump({"counts": c, "a": keep["a"], "b": keep["b"], "s": round(time.time() - t0)}, open(done + ".tmp", "w")); os.replace(done + ".tmp", done)
    return name, c


def build(j):
    from multiprocessing import Pool
    parts = sorted(glob.glob(f"{SPORC}/turns/text/part-*.parquet")); tot = collections.Counter(); t0 = time.time()
    with Pool(j, initializer=init, maxtasksperchild=8) as p:
        for k, (name, c) in enumerate(p.imap_unordered(part, parts)):
            tot.update(c); print(f"{k + 1}/{len(parts)} {name} {dict(c)} | total windows a {tot['windows a']:,} b {tot['windows b']:,} ({time.time() - t0:.0f} s)", flush=True)
    summary()


def summary():
    tot = collections.Counter()
    for f in glob.glob(f"{OUT}/eps-*.json"): tot.update(json.load(open(f))["counts"])
    s = {"parts": len(glob.glob(f"{OUT}/eps-*.json")), **tot}; json.dump(s, open(f"{OUT}/summary.json", "w"), indent=1); print(s)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    if sys.argv[1] == "exclude": exclude()
    elif sys.argv[1] == "build": build(int(sys.argv[3]) if len(sys.argv) > 3 else 5)
    elif sys.argv[1] == "summary": summary()
