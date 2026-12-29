#!/usr/bin/env python3
"""Pass 84: eval v9 adjudication pool (TREC-style pooling). Systems: {student, e150} x {detector v69, v70}.
  over-cut pool : C-labelled sentences inside any ad/crossPromo cut of any system at b = -1.0 (its most aggressive
                  grid point; cuts shrink as b grows, so this covers every operating point >= -1)
  missed pool   : A runs (3 s gap merge) with NO cut of ANY kind from a system at b = +2.0 (A runs only partly cut are
                  edges: left to SponsorBlock's boundaries)
Regions = maximal groups of consecutive pooled sentences (gap <= 1 sentence). Writes build/p84/pool.json with
numbered sentences + 2 lines of context each side. Judging is blind: the file never says which system cut what.
    pool_v9.py build [extra cut files…]     (extra = more candidates' cut JSONs to add to the pool later)"""
import collections, json, os, sys
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p83"); sys.path.insert(0, f"{ROOT}/build/p81"); sys.path.insert(0, f"{ROOT}/build/p84")
import evalx, evalv2 as V, noise_v8 as N
D = f"{ROOT}/build/p83/evalx/cuts"
SYS = [f"{D}/{t}/{c}" for t in ("v83@LAB_TAILFLOOR=0.3", "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5") for c in ("student", "e150")]
def build(extra_over=(), extra_miss=()):
    eps = evalx.episodes()
    over = [json.load(open(f"{s}/-1.00.json")) for s in SYS] + [json.load(open(p)) for p in extra_over]
    miss = [json.load(open(f"{s}/+2.00.json")) for s in SYS] + [json.load(open(p)) for p in extra_miss]
    old = {}
    try: old = {r["id"]: r for r in json.load(open(f"{ROOT}/build/p84/pool.json"))}
    except FileNotFoundError: pass
    regions = []; nsent = collections.Counter()
    for e in eps:
        S, L = e["sents"], e["labels"]; flag = {}
        for cuts in over:
            iv = V.union([(c[0], c[1]) for c in cuts[e["guid"]] if c[2] in ("ad", "crossPromo")])
            for i, (s, l) in enumerate(zip(S, L)):
                if l == "C" and V.cover(s["start"], s["end"], iv) > 0.5 * (s["end"] - s["start"]): flag[i] = "over"
        for cuts in miss:
            iv = V.union([(c[0], c[1]) for c in cuts[e["guid"]]])
            for r in N.aruns(e):
                if V.cover(r[0], r[1], iv) <= 0:
                    for i in range(r[2], r[3] + 1):
                        if L[i] == "A": flag[i] = "miss"
        idx = sorted(flag)
        groups = []
        for i in idx:
            if groups and i - groups[-1][-1] <= 2 and flag[groups[-1][-1]] == flag[i]: groups[-1].append(i)
            else: groups.append([i])
        for g in groups:
            a, b = g[0], g[-1]; rid = f"{e['guid']}#{a}-{b}"
            nsent[flag[a]] += b - a + 1
            regions.append(dict(id=rid, guid=e["guid"], kind=flag[a], a=a, b=b, seconds=round(S[b]["end"] - S[a]["start"], 1),
                                show=e["show"], title=e["title"], bench=e["bench"],
                                lines=[[i, L[i] or "-", S[i]["text"]] for i in range(max(0, a - 2), min(len(S), b + 3))],
                                verdict=old.get(rid, {}).get("verdict")))
    json.dump(regions, open(f"{ROOT}/build/p84/pool.json", "w"), indent=0)
    k = collections.Counter(r["kind"] for r in regions); sec = collections.Counter()
    for r in regions: sec[r["kind"]] += r["seconds"]
    print(f"pool: {len(regions)} regions {dict(k)}, sentences {dict(nsent)}, seconds {dict((a, round(b)) for a, b in sec.items())}, "
          f"episodes {len({r['guid'] for r in regions})}, already judged {sum(r['verdict'] is not None for r in regions)}")
def _flags(e, over, miss):
    S, L = e["sents"], e["labels"]; flag = {}
    for cuts in over:
        iv = V.union([(c[0], c[1]) for c in cuts[e["guid"]] if c[2] in ("ad", "crossPromo")])
        for i, (s, l) in enumerate(zip(S, L)):
            if l == "C" and V.cover(s["start"], s["end"], iv) > 0.5 * (s["end"] - s["start"]): flag[i] = "over"
    for cuts in miss:
        iv = V.union([(c[0], c[1]) for c in cuts[e["guid"]]])
        for r in N.aruns(e):
            if V.cover(r[0], r[1], iv) <= 0:
                for i in range(r[2], r[3] + 1):
                    if L[i] == "A": flag[i] = "miss"
    return flag

def extend(over_files, miss_files, per_batch=140):
    """Pass 84: add a NEW candidate without disturbing judged regions. Only its flagged sentences that no existing
    region covers become new regions (same grouping); they are appended to pool.json and written as blind batches
    adj/batchN.json (shuffled, seed 84) for judging. Old region ids and verdicts are untouched."""
    import random
    eps = evalx.episodes()
    pool = json.load(open(f"{ROOT}/build/p84/pool.json"))
    covered = collections.defaultdict(set)
    for r in pool: covered[r["guid"]].update(range(r["a"], r["b"] + 1))
    over = [json.load(open(p)) for p in over_files]; miss = [json.load(open(p)) for p in miss_files]
    new = []
    for e in eps:
        S, L = e["sents"], e["labels"]
        flag = {i: k for i, k in _flags(e, over, miss).items() if i not in covered[e["guid"]]}
        groups = []
        for i in sorted(flag):
            if groups and i - groups[-1][-1] <= 2 and flag[groups[-1][-1]] == flag[i]: groups[-1].append(i)
            else: groups.append([i])
        for g in groups:
            a, b = g[0], g[-1]; rid = f"{e['guid']}#{a}-{b}"
            new.append(dict(id=rid, guid=e["guid"], kind=flag[a], a=a, b=b, seconds=round(S[b]["end"] - S[a]["start"], 1),
                            show=e["show"], title=e["title"], bench=e["bench"],
                            lines=[[i, L[i] or "-", S[i]["text"]] for i in range(max(0, a - 2), min(len(S), b + 3))],
                            verdict=None))
    ids = {r["id"] for r in pool}; new = [r for r in new if r["id"] not in ids]
    json.dump(pool + new, open(f"{ROOT}/build/p84/pool.json", "w"), indent=0)
    sec = collections.Counter()
    for r in new: sec[r["kind"]] += r["seconds"]
    print(f"extend: +{len(new)} regions {dict(collections.Counter(r['kind'] for r in new))}, seconds "
          f"{dict((a, round(b)) for a, b in sec.items())}")
    adj = f"{ROOT}/build/p84/adj"; n0 = 1 + max(int(f[5:-5]) for f in os.listdir(adj) if f.startswith("batch"))
    rng = random.Random(84); order = new[:]; rng.shuffle(order); files = []
    for k in range(0, len(order), per_batch):
        batch = [dict(id=r["id"], show_title=r["title"],
                      lines=[dict(n=i, judge=r["a"] <= i <= r["b"], text=t) for i, _, t in r["lines"]])
                 for r in order[k:k + per_batch]]
        f = f"{adj}/batch{n0 + k // per_batch}.json"; json.dump(batch, open(f, "w"), indent=0); files.append(f)
    print("batches:", files)

if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "extend":
        # pool_v9.py extend <candidate> : its v70 and v69 grids at b -1.00 (over) and +2.00 (miss)
        c = sys.argv[2]; tags = ("v83@LAB_TAILFLOOR=0.3", "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5")
        extend([f"{D}/{t}/{c}/-1.00.json" for t in tags], [f"{D}/{t}/{c}/+2.00.json" for t in tags])
    elif sys.argv[1:] == ["build"]: build()          # starts the pool over; 28 Dec: "--help" did, over 1,703 regions
    else: sys.exit("pool_v9.py extend <candidate> | build")
