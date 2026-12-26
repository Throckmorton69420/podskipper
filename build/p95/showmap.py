"""k (labelling key) → podcast id/title for every labelled corpus episode → p95/k2pod.json"""
import glob, json, os, sys
ROOT = "/Users/shashankpandya/Developer/podskipper"; W = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p95"
sys.path[:0] = [f"{ROOT}/build/p81", f"{ROOT}/Tools/ReaderData"]
import evalv2 as V, sporc_scale as SS
c = SS.con(); m = f"{SS.SPORC}/metadata"
rows = c.execute(f"SELECT s.episode_id, s.podcast_id, p.pod_title FROM '{SS.OUT}/scan.parquet' s JOIN read_parquet('{m}/podcast_catalog.parquet') p ON p.podcast_id = s.podcast_id").fetchall()
print(len(rows), rows[0]); want = set(open(f"{W}/t.keys").read().split()); mp = {}
for ep, pod, title in rows: mp[V.key(f"sporc:{ep}")] = [str(pod), title]
print("sample keys mapped", len(want & set(mp)), "of", len(want)); json.dump(mp, open(f"{W}/k2pod.json", "w"))
