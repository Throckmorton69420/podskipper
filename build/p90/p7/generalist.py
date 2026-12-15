#!/usr/bin/env python3
"""Pass 90 P7: the app's general on-device models on eval v9, paired with the Reader on the same episodes.

    generalist.py subset                 → subset.json: 160 eval-v9 episodes, one per show (seed 90), as mlx-lab input
    generalist.py run <teacher>          → reads/<teacher>/<guid>.json (resumable; mlx-lab judge, the app's read path)

Teachers are teacher_annotate.TEACHERS (MLX, ≤ 4B on this Mac; never Gemma here). Scoring (cuts vs eval-v9 labels,
the Reader's cuts on the same episodes) is separate, once the reads exist.
"""
import hashlib, json, os, random, subprocess, sys, time

ROOT = "/Users/shashankpandya/Developer/podskipper"
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, f"{ROOT}/build/p84"); sys.path.insert(0, f"{ROOT}/build/p85"); sys.path.insert(0, f"{ROOT}/Tools/ReaderData")
SUBSET = os.path.join(HERE, "subset.json")
BENCH = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p90/g1/bench941.json"


def subset():
    import evalv9 as E9
    eps = E9.episodes_v9()
    sents = {e["k"]: e["sents"] for e in json.load(open(BENCH))}
    by_show = {}
    for e in eps:
        by_show.setdefault(e["show"], []).append(e)
    rng = random.Random(90)
    shows = sorted(by_show)
    rng.shuffle(shows)
    picked = []
    for s in shows[:160]:
        e = rng.choice(sorted(by_show[s], key=lambda x: x["guid"]))
        k = hashlib.sha256(e["guid"].encode()).hexdigest()[:20]   # build/p84/s2_prep.py's key
        if k not in sents:
            raise SystemExit(f"no bench transcript for {e['guid']}")
        picked.append({"guid": e["guid"], "k": k, "show": s, "title": e.get("title", e["guid"]),
                       "transcript": [{"text": x["text"], "start": float(x["start"]), "end": float(x["end"])} for x in sents[k]]})
    json.dump({"episodes": picked}, open(SUBSET, "w"))
    hours = sum(p["transcript"][-1]["end"] for p in picked) / 3600
    print(f"{len(picked)} episodes from {len(picked)} shows, {hours:.1f} audio hours → {SUBSET}")


def run(name):
    import teacher_annotate as T
    eps = json.load(open(SUBSET))["episodes"]
    ident = T.identity(name)
    out = os.path.join(HERE, "reads", name)
    os.makedirs(out, exist_ok=True)
    json.dump(ident, open(os.path.join(out, "teacher.json"), "w"), indent=1)
    for i, e in enumerate(eps):
        path = os.path.join(out, e["guid"].replace("/", "_") + ".json")
        if os.path.exists(path):
            continue
        tmp, detail = os.path.join(out, "part.json"), os.path.join(out, "detail.json")
        env = dict(os.environ, LAB_ONLY="", LAB_VARIANT=ident["variant"], LAB_BUDGET=str(ident["budget"]), LAB_OUT=tmp, LAB_DETAIL=detail)
        t0 = time.time()
        r = subprocess.run([T.LAB, T.model_dir(name), SUBSET, str(i), "judge"], env=env, capture_output=True, text=True)
        if r.returncode != 0:
            print(f"{i} {e['title'][:40]} failed: {r.stderr[-300:]}", flush=True)
            continue
        record = json.load(open(detail))
        record.update({"guid": e["guid"], "show": e["show"], "index": i, "teacher": ident,
                       "date": time.strftime("%Y-%m-%dT%H:%M:%S"), "wall": round(time.time() - t0, 1)})
        json.dump(record, open(path, "w"))
        print(f"{time.strftime('%H:%M:%S')} {i:3d} {e['show'][:30]:30} {e['transcript'][-1]['end']/3600:.2f} h · "
              f"{len(record['found'])} found · {record['wall']:.0f} s", flush=True)
    print("== done", flush=True)


if __name__ == "__main__":
    {"subset": lambda: subset(), "run": lambda: run(sys.argv[2])}[sys.argv[1]]()
