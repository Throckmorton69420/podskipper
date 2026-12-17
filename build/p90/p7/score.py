#!/usr/bin/env python3
"""Pass 90 P7: a general model's eval-v9 reads scored like the Reader — eval-v9 cost (heard + 2×cut, s/h) on the same
160 episodes (subset.json), paired with the Reader at its cross-fitted operating point, show-cluster bootstrap.

    score.py check <teacher>    the app's own cut check on each read (lab-cutcheck, built from today's sources, with
                                the shipped Reader's show probabilities for the veto) → cuts/<teacher>-{alone,checked}.json
    score.py pool <teacher>     its disputed regions not yet judged (show cut / ad missed) → build/p84/pool.json + blind
                                batches build/p84/adj/batchN.json (judge under build/p84/adj/RUBRIC.md → outN.json)
    score.py report <teacher>   cost of alone / checked vs the T400+S3b pair and S3b on the same episodes → report-<teacher>.json

alone = the model's cuts as the app reads its answers; checked = after ModelCutCheck (what the app saves).
"""
import json, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np

ROOT = "/Users/shashankpandya/Developer/podskipper"
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, f"{ROOT}/build/p84"); sys.path.insert(0, f"{ROOT}/build/p85")
SUBSET = os.environ.get("P7_SUBSET") or os.path.join(HERE, "subset.json")  # Pass 91: P7_SUBSET=…/subset-400.json for the fusion retest
BIN = os.path.join(HERE, "lab-cutcheck")
TAGGER = f"{ROOT}/Resources/Detection/TaggerWeights.bin"   # S3b, the shipped Reader
TAG = "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5"   # the shipped decoder (Amendment C's cost path)
READERS = {"pair": "t400+s3b", "s3b": "s3b"}


PREVIEW = os.environ.get("PREVIEW", "")   # PREVIEW=<teacher>: only the episodes it has read so far (an early look, no pool)


def subset():
    eps = json.load(open(SUBSET))["episodes"]
    if PREVIEW:
        eps = [e for e in eps if os.path.exists(os.path.join(HERE, "reads", PREVIEW, e["guid"].replace("/", "_") + ".json"))]
    return eps


def cuts_path(teacher, mode):
    return os.path.join(HERE, "cuts", f"{teacher}-{mode}{'-preview' if PREVIEW else ''}.json")


def check(teacher):
    eps = subset(); reads = os.path.join(HERE, "reads", teacher)
    missing = [e["guid"] for e in eps if not os.path.exists(os.path.join(reads, e["guid"].replace("/", "_") + ".json"))]
    if missing:
        raise SystemExit(f"{len(missing)} of {len(eps)} episodes not read yet")

    def one(e):
        env = dict(os.environ, LAB_TAGGER=TAGGER)
        r = subprocess.run([BIN, os.path.join(HERE, "tx", e["k"] + ".json"), os.path.join(reads, e["guid"].replace("/", "_") + ".json")],
                           env=env, capture_output=True, text=True)
        if r.returncode != 0:
            raise RuntimeError(f"{e['guid']}: {r.stderr[-300:]}")
        out = json.loads(r.stdout.strip().splitlines()[-1])
        rows = lambda k: [[c[0], c[1], c[2]] for c in out[k]]
        return e["guid"], rows("proposed"), rows("checked"), out["unreadable"], out["dropped"]

    alone, checked, unreadable, dropped = {}, {}, 0, 0
    with ThreadPoolExecutor(6) as ex:
        for g, a, c, u, d in ex.map(one, eps):
            alone[g], checked[g] = a, c; unreadable += u; dropped += d
    os.makedirs(os.path.join(HERE, "cuts"), exist_ok=True)
    json.dump(alone, open(cuts_path(teacher, "alone"), "w")); json.dump(checked, open(cuts_path(teacher, "checked"), "w"))
    print(f"{len(eps)} episodes: {sum(map(len, alone.values()))} cuts alone, {sum(map(len, checked.values()))} checked; "
          f"unreadable answers {unreadable}, dropped {dropped}")


def pool(teacher):
    import pool_v9; evalx = pool_v9.evalx
    guids = set(json.load(open(cuts_path(teacher, "alone"))))   # the episodes it was checked on
    every = evalx.episodes
    pool_v9.evalx.episodes = lambda: [e for e in every() if e["guid"] in guids]   # only the subset's episodes
    files = [cuts_path(teacher, "alone"), cuts_path(teacher, "checked")]
    pool_v9.extend(files, files)


def report(teacher):
    import evalv9 as E9
    V = E9.V
    have = json.load(open(cuts_path(teacher, "alone")))
    guids = [e["guid"] for e in subset() if e["guid"] in have]   # (a preview's reads keep coming after its check)
    every = E9.episodes_v9()
    row = {e["guid"]: i for i, e in enumerate(every)}
    eps = [every[row[g]] for g in guids]
    pick = np.array([row[g] for g in guids])
    unjudged = sum(1 for r in json.load(open(f"{ROOT}/build/p84/pool.json"))
                   if r["guid"] in set(guids) and r["id"] not in E9.verdicts())
    # The Reader's operating point is cross-fitted on all 941 episodes (as Amendment C), then the subset's rows are taken.
    X, res = E9.score(every, {k: (TAG, c) for k, c in READERS.items()})
    T = {k: X[k][pick] for k in READERS}
    for mode in ("alone", "checked"):
        T[f"{teacher}-{mode}"] = V.tallies(eps, json.load(open(cuts_path(teacher, mode))))
    out = {"episodes": len(eps), "shows": len({e["show"] for e in eps}), "unjudged_regions": unjudged,
           "reader_picks": {k: res[k]["picks"] for k in READERS},
           "systems": {k: V.rnd(V.metrics(t)) for k, t in T.items()}, "pairs": {}}
    for k in T:
        if k.startswith(teacher):
            for ref in READERS:
                out["pairs"][f"{k} vs {ref}"] = V.boot(T[ref], T[k], eps)
    json.dump(out, open(os.path.join(HERE, f"report-{teacher}{'-preview' if PREVIEW else ''}.json"), "w"), indent=1, default=float)
    print(f"{out['episodes']} episodes, {out['shows']} shows; unjudged regions {unjudged}")
    for k, m in out["systems"].items():
        print(f"{k:22} cost {m['cost s/h']:6.2f}  heard {m['heard s/h']:6.2f}  cut {m['show cut s/h']:5.2f}  sens {m['sens']:6.2f}")
    for k, d in out["pairs"].items():
        print(f"{k:32} Δcost {d['cost s/h']['delta']:+.2f} {d['cost s/h']['ci95']}  Δsens {d['sens']['delta']:+.2f} {d['sens']['ci95']}")


if __name__ == "__main__":
    {"check": check, "pool": pool, "report": report}[sys.argv[1]](sys.argv[2])
