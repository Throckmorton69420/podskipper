#!/usr/bin/env python3
"""Held-out podcast-feed test ("RSS set"): SPoRC episodes of the shows no training selection may touch — the 239 eval-v9 shows and his own shows
(plan.py's filters inverted). Natural mix: no cue filter. One pass of the show line, seeded, ≤ 2 per eval show and ≤ 6 per his show, 200 episodes at most.
→ sporc66/selection-rss.json, then sporc_scale.py build → episodes-rss.json. Reported beside eval v9, never a G3 gate."""
import collections, json, os, random, sys
ROOT = "/Users/shashankpandya/Developer/podskipper"
for p in ("Tools/DetectionLab", "Tools/ReaderData", "build/p83", "build/p81", "build/p77"): sys.path.insert(0, f"{ROOT}/{p}")
os.environ.update(HOLD_TEST="1", HOLD_MULTIGENRE="1")
import sporc_scale as SS, sporc_sb_distill_pipeline as pipe, reader_distill as rd, evalx
OUT = SS.OUT; c = SS.con(); meta = f"{SS.SPORC}/metadata"; have = set(os.listdir(f"{SS.SPORC}/turns/text"))
rows = c.execute(f"""SELECT s.episode_id, s.podcast_id, p.pod_title, e.ep_title, lower(coalesce(p.primary_category, '')) cat, e.duration_seconds d,
        s.sentences, s.handoff, s.code, s.url, s.credits, m.part
    FROM '{OUT}/scan.parquet' s JOIN read_parquet('{meta}/episode_catalog.parquet') e USING (episode_id)
    JOIN read_parquet('{meta}/podcast_catalog.parquet') p ON p.podcast_id = s.podcast_id
    JOIN (SELECT podcast_id, part FROM read_parquet('{meta}/shard_map.parquet') WHERE tree = 'turns_text') m ON m.podcast_id = s.podcast_id
    WHERE lower(coalesce(e.language, p.language, '')) LIKE 'en%' AND coalesce(e.duration_seconds, 0) BETWEEN 600 AND 7200 AND s.sentences >= 80""").fetchall()
rows = [r for r in rows if r[11] in have]
used = {}
for f in sorted(os.listdir(OUT)):
    if f.startswith("selection") and f.endswith(".json") and "rss" not in f:
        for e in json.load(open(f"{OUT}/{f}")): used[e["episode_id"] if isinstance(e, dict) else e] = f
names, pattern = pipe.his_shows(); held = {rd.show_key(e["show"]) for e in evalx.episodes()}
grp = collections.defaultdict(lambda: collections.defaultdict(list)); trained = collections.Counter()
show_used = {r[1] for r in rows if r[0] in used}
for r in rows:
    g = "his" if pipe.is_his(r[2], names, pattern) else "eval" if rd.show_key(r[2] or "") in held else None
    if g:
        if r[1] in show_used: trained[(g, r[2])] += 1; continue      # a show any earlier selection used is not held out
        grp[g][r[2]].append(r)
rng = random.Random(26); pick = []
for g, per in (("his", 6), ("eval", 2)):
    n = 0
    for s in sorted(grp[g]):
        for r in rng.sample(sorted(grp[g][s]), min(per, len(grp[g][s]))): pick.append((g, r)); n += 1
    print(g, "shows", len(grp[g]), "episodes", sum(map(len, grp[g].values())), "picked", n, "| shows dropped (an earlier selection used them):", len([1 for k in trained if k[0] == g]))
rng.shuffle(pick)
his = [p for p in pick if p[0] == "his"]; pick = his + [p for p in pick if p[0] == "eval"][:200 - len(his)]
json.dump([{"episode_id": r[0], "podcast_id": r[1], "show": r[2], "title": r[3], "genre": SS.GENRES.get(r[4].split()[0] if r[4] else "", "Other"), "category": r[4],
            "duration": r[5], "sentences": int(r[6]), "cues": {k: int(v) for k, v in zip(SS.CUES, r[7:11])}, "group": g, "tranche": 1, "shard": 0} for g, r in pick], open(f"{OUT}/selection-rss.json", "w"))
print("selection", len(pick), "hours", round(sum(p[1][5] for p in pick) / 3600), "sentences", sum(int(p[1][6]) for p in pick), "with a cue", sum(sum(p[1][7:10]) > 0 for p in pick))
