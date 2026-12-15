#!/usr/bin/env python3
"""Pass 88 stage 1 — plan the WHOLE SPoRC corpus for the Reader, not another 12–48k slice.

Passes 66–86 used 110,928 SPoRC episodes, all picked for a sponsor/credits cue (`sporc_scale.py select`). This plans
every remaining usable episode with speaker turns on the drive into tranches of 24,000 (4 shards × 6,000, the lab5
labelling kernels' unit), so Kaggle A, Kaggle B and the Mac (label_mac.py) can each take the next tranche without a
new selection step:
  pool     = scan.parquet (701,630 episodes with turns) ⋈ episode/podcast catalogs: English, 10 min – 4 h, ≥ 80
             sentences, its turns part on the drive, not used before (every sporc66 selection*.json), not his shows,
             not an eval-v8/v9 show (show key), not a Pass 76 validation show. (Content shingles: `audit` at build time.)
  strata   = CUE (hand-off / code / web offer) vs NOCUE. Earlier students saw cue episodes only; NOCUE episodes are
             the show-content negatives (and unmarked ads) the show-cut half of the cost needs. Each tranche is
             ≥ ⅓ NOCUE while CUE lasts, then all NOCUE.
  diversity= ≤ 4 episodes of one show per tranche and ≤ CAP (40) per show overall; shows round-robin over genres.
    plan.py              → sporc66/selection-5.json (rows with "tranche") + build/p88/stage1/plan-5.json (counts)
"""
import collections, json, os, random, sys, time
ROOT = "/Users/shashankpandya/Developer/podskipper"; SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"
for p in ("Tools/DetectionLab", "Tools/ReaderData", "build/p83", "build/p81", "build/p77"):
    sys.path.insert(0, f"{ROOT}/{p}")
os.environ.update(HOLD_TEST="1", HOLD_MULTIGENRE="1")
import sporc_scale as SS, sporc_sb_distill_pipeline as pipe
OUT = SS.OUT; TRANCHE, SHARD, PER_TR, CAP = 24000, 6000, 4, int(os.environ.get("CAP", "40"))
# Pass 91 stage 1b: SEL=selection-6.json MIN_SENT=40 DMIN=0 DMAX=1e9 CAP=1000000 plans every English episode with turns that
# no earlier selection holds (selection-5 included) → selection-6.json + plan-6.json; defaults reproduce stage 1.
SEL = os.environ.get("SEL", "selection-5.json"); TAG = SEL.split("-")[1].split(".")[0]
MIN_SENT, DMIN, DMAX = int(os.environ.get("MIN_SENT", "80")), float(os.environ.get("DMIN", "600")), float(os.environ.get("DMAX", "14400"))


def main():
    t0 = time.time(); c = SS.con(); meta = f"{SS.SPORC}/metadata"
    have = set(os.listdir(f"{SS.SPORC}/turns/text"))
    rows = c.execute(f"""SELECT s.episode_id, s.podcast_id, p.pod_title, e.ep_title, lower(coalesce(p.primary_category, '')) cat,
            e.duration_seconds d, s.sentences, s.handoff, s.code, s.url, s.credits, m.part
        FROM '{OUT}/scan.parquet' s JOIN read_parquet('{meta}/episode_catalog.parquet') e USING (episode_id)
        JOIN read_parquet('{meta}/podcast_catalog.parquet') p ON p.podcast_id = s.podcast_id
        JOIN (SELECT podcast_id, part FROM read_parquet('{meta}/shard_map.parquet') WHERE tree = 'turns_text') m ON m.podcast_id = s.podcast_id
        WHERE lower(coalesce(e.language, p.language, '')) LIKE 'en%' AND coalesce(e.duration_seconds, 0) BETWEEN {DMIN} AND {DMAX}
          AND s.sentences >= {MIN_SENT}""").fetchall()
    n = collections.Counter(); n[f"english {DMIN:.0f}–{DMAX:.0f} s ≥{MIN_SENT} sentences"] = len(rows)
    rows = [r for r in rows if r[11] in have]; n["turns part on the drive"] = len(rows)
    used = set()
    for f in sorted(os.listdir(OUT)):
        if f.startswith("selection") and f.endswith(".json") and f != SEL:
            used |= {e["episode_id"] if isinstance(e, dict) else e for e in json.load(open(f"{OUT}/{f}"))}
    rows = [r for r in rows if r[0] not in used]; n[f"not used before ({len(used):,} used)"] = len(rows)
    names, pattern = pipe.his_shows()
    rows = [r for r in rows if not pipe.is_his(r[2], names, pattern) and not pipe.is_his(r[3], names, pattern)]
    n["not his shows / titles"] = len(rows)
    import reader_distill as rd, evalx
    from ettin_train import val_shows
    ev = evalx.episodes(); held = {rd.show_key(e["show"]) for e in ev} | set(val_shows())
    rows = [r for r in rows if rd.show_key(r[2] or "") not in held]; n["not an eval v8/v9 or P76 val show"] = len(rows)
    print(dict(n), f"({time.time() - t0:.0f} s)", flush=True)

    cue = lambda r: (r[7] + r[8] + r[9]) > 0
    rng = random.Random(88)
    # one CAP per show over BOTH strata (strongest cues first), then split into a cue line and a no-cue line per genre
    by_show = collections.defaultdict(list)
    for r in rows: by_show[r[1]].append(r)
    Q = {"CUE": collections.defaultdict(list), "NOCUE": collections.defaultdict(list)}
    for show, eps in by_show.items():
        rng.shuffle(eps); eps.sort(key=lambda r: -((r[7] > 0) * 4 + (r[8] > 0) * 3 + (r[9] > 0) * 2 + (r[10] > 0)))
        g = SS.GENRES.get(eps[0][4].split()[0] if eps[0][4] else "", "Other"); eps = eps[:CAP]
        for k, part in (("CUE", [r for r in eps if cue(r)]), ("NOCUE", [r for r in eps if not cue(r)])):
            if part: Q[k][g].append(collections.deque(part))
    for q in Q.values():
        for g in q: rng.shuffle(q[g])
    left = {k: sum(len(d) for g in q.values() for d in g) for k, q in Q.items()}
    print("after per-show cap", CAP, left, flush=True)

    def take(q, k, per):
        """Up to k episodes from strata queue q, ≤ PER_TR per show this tranche (per: the tranche's shared count, both
        strata), genres round-robin."""
        out = []
        while len(out) < k and any(q.values()):
            moved = False
            for g in sorted(q):
                if not q[g]: continue
                d = q[g].pop(0); show = d[0][1]
                m = max(0, min(PER_TR - per[show], len(d), k - len(out)))
                for _ in range(m): out.append(d.popleft())
                per[show] += m; moved = moved or m > 0
                if d: q[g].append(d)                         # back of this genre's line (more of it in later tranches)
                if len(out) >= k: break
            if not moved: break
        return out
    plan = []; tr = 0
    while any(any(q.values()) for q in Q.values()):
        tr += 1
        per = collections.Counter()
        nocue = take(Q["NOCUE"], TRANCHE // 3, per); cues = take(Q["CUE"], TRANCHE - len(nocue), per)
        if len(cues) + len(nocue) < TRANCHE: nocue += take(Q["NOCUE"], TRANCHE - len(cues) - len(nocue), per)
        if not cues and not nocue: break
        mix = cues + nocue; rng.shuffle(mix)
        for i, r in enumerate(mix):
            plan.append({"episode_id": r[0], "podcast_id": r[1], "show": r[2], "title": r[3],
                         "genre": SS.GENRES.get(r[4].split()[0] if r[4] else "", "Other"), "category": r[4], "duration": r[5],
                         "sentences": int(r[6]), "cues": {k: int(v) for k, v in zip(SS.CUES, r[7:11])},
                         "stratum": "CUE" if cue(r) else "NOCUE", "tranche": tr, "shard": i // SHARD})
        print(f"tranche {tr}: {len(mix):,} ({len(cues):,} cue, {len(nocue):,} no-cue, {len({r[1] for r in mix}):,} shows)", flush=True)
    json.dump(plan, open(f"{OUT}/{SEL}", "w"))
    per_tr = collections.defaultdict(collections.Counter)
    for e in plan: per_tr[e["tranche"]][e["stratum"]] += 1
    summary = {"filters": dict(n), "per_show_cap": CAP, "per_show_per_tranche": PER_TR, "tranche_size": TRANCHE,
               "episodes": len(plan), "shows": len({e["podcast_id"] for e in plan}), "hours": round(sum(e["duration"] for e in plan) / 3600),
               "tranches": {t: dict(v) for t, v in sorted(per_tr.items())},
               "genres": dict(collections.Counter(e["genre"] for e in plan).most_common())}
    json.dump(summary, open(f"{ROOT}/build/p88/stage1/plan-{TAG}.json", "w"), indent=1)
    print(f"planned {len(plan):,} episodes ({summary['hours']:,} h, {summary['shows']:,} shows) in {tr} tranches → {OUT}/{SEL} "
          f"({time.time() - t0:.0f} s)")


if __name__ == "__main__":
    main()
