#!/usr/bin/env python3
"""Pass 80 Wave 2 label prep (pre-registered, build/p80/architecture-decision.md §4).

  core   build/p79/weak/mid-agree-avail.json (dual-teacher agreed mid-episode promo sentences, {guid: [[i, letter], …]})
         → build/p80/weak/mid-core.json: each run of consecutive same-letter sentences loses its first DROP_HEAD (2) and
         last DROP_TAIL (1) sentences; a run of <= DROP_HEAD + DROP_TAIL sentences is dropped whole. The teachers' own
         break edges never train where a cut starts or ends (Pass 80's miss is cut starts); only break interiors do.
  sporc  the SPoRC episodes that keep >= 1 core label → an EXTERNAL episodes file (labels all None, so only the WEAK
         core labels carry loss) on the SSD: "$SSD/p80/sporc-mid-episodes.json". Hold-outs are applied downstream by
         reader_distill.external_episodes and checked by its fail-closed leakcheck.

Labels and transcripts are inert data; this prints counts only.
    mid_core.py core | sporc"""
import collections, json, os, sys

ROOT = "/Users/shashankpandya/Developer/podskipper"
SRC = f"{ROOT}/build/p79/weak/mid-agree-avail.json"
CORE = f"{ROOT}/build/p80/weak/mid-core.json"
MID_EPS = f"{ROOT}/build/p75/teacher/mid/episodes.json"
SPORC_OUT = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p80/sporc-mid-episodes.json"
DROP_HEAD, DROP_TAIL = 2, 1


def core_rows(rows, head=DROP_HEAD, tail=DROP_TAIL):
    """[[i, letter], …] → the interior of every run of consecutive indices with one letter, in index order."""
    rows = sorted({(int(i), l) for i, l in rows})
    out, run = [], []

    def flush():
        if len(run) > head + tail:
            out.extend([i, l] for i, l in run[head:len(run) - tail])
    for i, l in rows:
        if run and (i != run[-1][0] + 1 or l != run[-1][1]):
            flush(); run = []
        run.append((i, l))
    if run:
        flush()
    return out


def core(src=SRC, dst=CORE):
    d = json.load(open(src))
    out = {g: r for g, r in ((g, core_rows(rows)) for g, rows in d.items()) if r}
    before = collections.Counter(l for v in d.values() for _, l in v)
    after = collections.Counter(l for v in out.values() for _, l in v)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    json.dump(out, open(dst + ".part", "w")); os.replace(dst + ".part", dst)
    info = {"episodes in": len(d), "episodes out": len(out), "sentences in": dict(before), "sentences out": dict(after),
            "by source out": dict(collections.Counter(g.split(":")[0] for g in out))}
    print(json.dumps(info))
    return info


def sporc(core_path=CORE, mid_eps=MID_EPS, dst=SPORC_OUT):
    keep = {g for g in json.load(open(core_path)) if g.startswith("sporc:")}
    out = []
    for e in json.load(open(mid_eps)):
        if e["guid"] in keep:
            out.append({"guid": e["guid"], "key": e["guid"], "title": e["title"], "show": e["show"],
                        "genre": e.get("genre"), "sents": [{"text": s["text"], "start": s["start"], "end": s["end"]}
                                                           for s in e["sents"]],
                        "labels": [None] * len(e["sents"]), "source": "sporc-mid", "license": "SPoRC"})
    seen = set()
    out = [e for e in out if not (e["guid"] in seen or seen.add(e["guid"]))]
    json.dump(out, open(dst + ".part", "w")); os.replace(dst + ".part", dst)
    info = {"sporc core episodes": len(keep), "written": len(out), "shows": len({e["show"] for e in out}),
            "genres": dict(collections.Counter(e["genre"] for e in out).most_common(8))}
    print(json.dumps(info))
    return info


if __name__ == "__main__":
    {"core": core, "sporc": sporc}[sys.argv[1]]()
