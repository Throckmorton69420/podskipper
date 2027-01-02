#!/usr/bin/env python3
"""Added-ads training set, round 2 (PLAN, 2 Jan 2027): one more episode of each show that round 1 could use. Starts only when round 1 is transcribed, because the hosts
fill the breaks at download time: hours later they serve other ads. Same fetch and the same usable rule as added_get.py (its code is run from there).
→ build/p98/added-set2.json (resumable), copies beside round 1's. One download at a time.
    python3 -I Tools/ReaderData/detach.py build/p98/added_get2.log ~/Developer/pk-ml/bin/python -I -u build/p98/added_get2.py [limit]"""
import time, xml.etree.ElementTree as ET
src = open("/Users/shashankpandya/Developer/podskipper/build/p98/added_get.py").read(); head, body = src.split("for r in pool[:LIMIT]:"); exec(head)
body = "for r in pool[:LIMIT]:" + body.replace("== added_get", "== added_get2")
while LIMIT > 50 and "== added_tx done" not in open(R + "added_tx.log").read(): time.sleep(60)
O = R + "added-set2.json"; out = json.load(open(O)) if os.path.exists(O) else []; have = {x["feed"] for x in out}
one = {x["feed"]: x for x in json.load(open(R + "added-set.json")) if x["usable"]}; pool = [r for r in pool if r["feed"] in one]; URL = {}; NS = "{http://www.itunes.com/dtds/podcast-1.0.dtd}duration"
def pick(r):
    """A random one of the feed's episodes 3–40 that runs 20–90 minutes and is not round 1's."""
    x = subprocess.run(["curl", "-sSL", "--proto", "=http,https", "--proto-redir", "=http,https", "--compressed", "--max-filesize", "60000000", "--max-time", "60", "-A", APP, "--", r["feed"]], capture_output=True).stdout; c = []
    for e in ET.fromstring(x).find("channel").findall("item")[2:40]:
        u = e.find("enclosure"); s = 0
        if u is None or "video" in (u.get("type") or "") or not u.get("url"): continue
        try:
            for p in (e.findtext(NS) or "0").split(":"): s = s * 60 + int(float(p or 0))
        except ValueError: continue
        t = (e.findtext("title") or "").strip(); old = one[r["feed"]]
        if 1200 <= s <= 5400 and u.get("url") != old["url"] and t != old["title"].strip(): c.append((u.get("url"), t))
    return random.Random(r["feed"]).choice(c) if c else None
none = 0
todo = []
for r in pool[:LIMIT]:
    if r["feed"] in have: continue
    try: p = pick(r)
    except Exception as ex: p = None; print("no feed:", r["show"][:30], type(ex).__name__, flush=True)
    if p: URL[r["feed"]] = dict(url=p[0], title=p[1]); todo.append(r)
    else: none += 1
print("episodes chosen", len(todo), "| shows without another fitting one", none, flush=True); pool = todo; total = len(out) + len(todo)
exec(body.replace("if len(out) >= len(pool):", "if len(out) >= total and LIMIT > 50:"))
