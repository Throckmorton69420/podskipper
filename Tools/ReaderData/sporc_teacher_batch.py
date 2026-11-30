#!/usr/bin/env python3
"""Pass 67 route 2: a multi-genre SPoRC batch for the teacher pair, and its agreed, vetoed answers as weak labels.

    sporc_teacher_batch.py build <out dir> [--n 500]
        n built SPoRC episodes (sporc66/episodes.json, which has four-Reader soft targets), round-robin over
        SPoRC's genres, one a show, sha256 order, <= 90 min → <out dir>/batch-input.jsonl (the why-first prompt,
        Scripts/distill_reader.py's windows and request) + episodes.json (guid, show, title, genre, sents)
    sporc_teacher_batch.py patterns <out dir> [--windows 2100] [--skip <episodes.json>,…]
        Pass 69 (his 23 Nov go-ahead): SPoRC episodes (all of sporc66/episodes*.json) that contain one of the three
        patterns every SponsorBlock/SPoRC-distilled Reader pair gets wrong (build/p68/v3-diagnosis.md) — a produced
        trailer-style ad ("now streaming on …", "in theaters"), a "coming up…" teaser just before a break, or a host's
        own lead-in line just before an offer — round-robin over the three patterns (sha256 order, <= 2 per show,
        <= 90 min, none already in --skip, the multi-genre benchmarks or a test show) until --windows windows;
        same files as build, plus each episode's "pattern" and hit sentence indices
    sporc_teacher_batch.py labels <out dir> <answers A.jsonl> <answers B.jsonl> <weak.json> [--show-veto 0.85]
                                  [--teaser-show] [--spare-hits 12] [--spare-patterns trailer,teaser]
        each window's answer parsed as distill_reader.py collect does; a sentence is labelled only where both
        teachers put it in a part of the same group (ad: PAID_AD/HOST_READ_AD → A, NETWORK_PROMO → N; plug:
        SELF_PROMO/GUEST_PLUG → S; INTRO → I; OUTRO/CREDITS → O; A's letter when both are in a group) and the four
        shipped Readers' p_show < --show-veto (Pass 65: the veto lifts a teacher's ad precision 0.746 → 0.970)
        → {guid: [[sentence index, letter], …]} for reader_distill.py WEAK=
        --teaser-show (Pass 69): a teaser hit that neither teacher put in a part, followed within 150 s by an agreed
        ad, is labelled show ("C") from the hit to the ad's first line (<= 60 s) — the one place a show label is
        given, since agreement on "not skippable" elsewhere would also catch ads both teachers missed
        --spare-hits N (Pass 69): an agreed ad within N sentences of the episode's pattern hit is kept whatever the
        Readers' p_show (build/p69/veto-audit.md: vetoed agreed ads there are ~75 % real — produced trailers the
        Readers call show — against ~50 % elsewhere); the veto still applies everywhere else. --spare-patterns
        (default trailer,teaser): at hand-off hits the vetoed ads were mostly show talk (2 of 6, one 11-minute span)
    sporc_teacher_batch.py ends <out dir> [--edge 240] [--pools sb58,sb65,sb66 files]
        Pass 73 (build/p72/kaggle-plan.md): the SponsorBlock training-pool episodes whose users marked sponsors only
        (no self-promo, intro or outro label anywhere — "sponsor-only", 1,914 in sb58+sb65+sb66), one window for the
        first --edge seconds and one for the last (one window when they meet), same prompt and request as
        `patterns`; held-out multi-genre channels, test episodes/shows and duplicate guids left out. Each episode
        carries "pattern": "ends" and its windows' line ranges as "hits".
    sporc_teacher_batch.py mid <out dir> [--windows 4000] [--context 60] [--zone 600] [--per-channel 2]
                                [--pools sb58,sb65,sb66 files]
        Pass 75 (build/p75/architecture-decision.md): mid-episode sponsor reads. SponsorBlock training-pool episodes
        with a sponsor cue (MIDCUE: an offer, code, "brought to you by", "today's sponsor", "link in the
        description" …) in a sentence its users did NOT mark as sponsor, more than --zone seconds from either end
        (an unmarked mid-roll read is labelled show in training today). One window of ±--context sentences around
        each cluster of hits (merged, <= 400 lines), sponsor-richest episodes first (most hit clusters), at most
        --per-channel episodes a channel, round-robin over channels in sha256 order, until --windows windows.
        --sporc-windows N adds SPoRC (sporc66, no human labels: every mid cue counts) episodes, round-robin over
        SPoRC genres, sponsor-richest first, --per-channel a show, none in --skip (earlier batches' episodes.json).
        Held-out multi-genre channels ("YouTube @"-normalised), benchmark guids, his channels, test
        episodes/titles/shows, titles naming his shows and duplicate guids left out. Each episode carries "pattern": "mid", its cue
        sentence indices as "hits" and its windows as "windows". For `labels`, the four-Reader show veto would
        throw away exactly these reads (the Readers call them show): use --no-veto-patterns mid.

His episodes never appear here (SPoRC selection excludes his shows); this is not a test set.
"""
import argparse, collections, hashlib, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(ROOT, "Scripts"))
import distill_reader as dr  # noqa: E402

D = "/Volumes/Samsung PSSD T9 Media/PodSkipper/data/pk-data/sporc66"
# Pass 73: + sbprobs, the same four-Reader rows for the SponsorBlock pools (the `ends` batch)
SOFT = [os.path.join(ROOT, "build", "p66", "distill", "sporcprobs"), os.path.join(D, "probs"),
        os.path.join(ROOT, "build", "p66", "distill", "sbprobs")]
SB_POOLS = [os.path.expanduser(f"~/Developer/pk-data/{p}/episodes.json") for p in ("sb58", "sb65", "sb66")]
GROUP = {"PAID_AD": ("ad", "A"), "HOST_READ_AD": ("ad", "A"), "NETWORK_PROMO": ("ad", "N"),
         "SELF_PROMO": ("plug", "S"), "GUEST_PLUG": ("plug", "S"), "INTRO": ("intro", "I"),
         "OUTRO": ("outro", "O"), "CREDITS": ("outro", "O")}


def h(x):
    return hashlib.sha256(x.encode()).hexdigest()


def build(a):
    eps = json.load(open(os.path.join(D, "episodes.json")))
    by = collections.defaultdict(list)
    seen_show = set()
    for e in sorted(eps, key=lambda e: h(e["guid"])):
        if e["show"] in seen_show or not e["sents"] or e["sents"][-1]["end"] > 5400:
            continue
        seen_show.add(e["show"])
        by[e["genre"]].append(e)
    picked, k = [], 0
    while len(picked) < a.n and any(len(v) > k for v in by.values()):
        picked += [by[g][k] for g in sorted(by) if len(by[g]) > k]
        k += 1
    picked = picked[: a.n]
    os.makedirs(a.out, exist_ok=True)
    n = 0
    with open(os.path.join(a.out, "batch-input.jsonl"), "w") as f:
        for e in picked:
            lines = [(s["text"], s["start"], s["end"]) for s in e["sents"]]
            for w in dr.windows(len(lines), 400, 20):
                body = dr.request_body("teacher", 2048, dr.user_prompt(e, lines, w), "why-first")
                f.write(json.dumps({"custom_id": f"{e['guid']}|{w[0]}|{w[1]}", "method": "POST",
                                    "url": "/v1/chat/completions", "body": body}) + "\n")
                n += 1
    json.dump([{k: e[k] for k in ("guid", "show", "title", "genre", "sents")} for e in picked],
              open(os.path.join(a.out, "episodes.json"), "w"))
    g = collections.Counter(e["genre"] for e in picked)
    print(f"{len(picked)} episodes ({len(picked)} shows), {n} windows → {a.out}/batch-input.jsonl")
    print("genres:", ", ".join(f"{k} {v}" for k, v in g.most_common()))


TRAILER = re.compile(r"\b(now streaming|streaming now|stream(?:ing)? (?:it |them )?(?:now |only )?on (?:paramount|peacock|hulu|"
                     r"netflix|max|disney|apple tv|prime video)|only on (?:paramount|peacock|hulu|netflix|max|disney|apple tv|"
                     r"prime video)|(?:only |now |exclusively )in theaters|in theaters (?:now|everywhere|this)|rated (?:r|pg-13|pg)\b|"
                     r"new season (?:is )?(?:streaming|now|available)|season premieres?|premieres (?:this|on|friday|saturday|sunday|monday|tuesday|wednesday|thursday)|"
                     r"tickets (?:are )?on sale now|from the (?:director|creators?|producers?) of)", re.I)
TEASER = re.compile(r"\b(coming up (?:after|next|later|right after)|coming up,|after the break|when we come back|stick around|"
                    r"still to come|later (?:on )?in (?:the|this) (?:show|episode)|right after this)\b", re.I)
LEADIN = re.compile(r"\b(you guys know (?:me|that)|you know me|speaking of which|which (?:brings|reminds) me|that reminds me|"
                    r"let me tell you about|i(?:'ve| have) been using|i(?:'m| am) obsessed with|i love my|real quick,? (?:guys|folks|y'all))\b", re.I)
OFFER = re.compile(r"(promo code|use (?:the )?code|code [A-Z0-9]{3,}|\.com/|dot com slash|percent off|% off|free trial|"
                   r"first (?:month|box|order) free|this episode is (?:brought to you|sponsored|presented)|"
                   r"(?:brought to you|sponsored|presented) by)", re.I)


def pattern_hits(sents):
    """{pattern: [sentence index, …]} for one episode."""
    offer = [i for i, s in enumerate(sents) if OFFER.search(s["text"])]
    out = collections.defaultdict(list)
    for i, s in enumerate(sents):
        t = s["text"]
        if TRAILER.search(t):
            out["trailer"].append(i)
        near = [j for j in offer if j > i and sents[j]["start"] - s["end"] <= 150]
        if TEASER.search(t) and near:
            out["teaser"].append(i)
        if LEADIN.search(t) and any(sents[j]["start"] - s["end"] <= 60 for j in near):
            out["handoff"].append(i)
    return out


WARN_BYTES = 65000   # Pass 69: the four pattern windows llama-server refused (16,541–17,386 tokens > --ctx 16384)


def write_batch(out, picked, max_bytes=0):
    """max_bytes > 0 leaves out windows whose request is longer (logged); 0 only warns."""
    os.makedirs(out, exist_ok=True)
    n = 0
    with open(os.path.join(out, "batch-input.jsonl"), "w") as f:
        for e in picked:
            lines = [(s["text"], s["start"], s["end"]) for s in e["sents"]]
            for w in dr.windows(len(lines), 400, 20):
                body = dr.request_body("teacher", 2048, dr.user_prompt(e, lines, w), "why-first")
                cid = f"{e['guid']}|{w[0]}|{w[1]}"
                line = json.dumps({"custom_id": cid, "method": "POST", "url": "/v1/chat/completions", "body": body})
                if max_bytes and len(line.encode()) > max_bytes:
                    print(f"   left out {cid}: {len(line.encode())} bytes > --max-window-bytes {max_bytes}", flush=True)
                    continue
                if len(line.encode()) > WARN_BYTES:
                    print(f"   warning: {cid} is {len(line.encode())} bytes (> {WARN_BYTES}); it may exceed the "
                          f"teacher's 16,384-token context", flush=True)
                f.write(line + "\n")
                n += 1
    keys = ("guid", "show", "title", "genre", "sents", "pattern", "hits")
    json.dump([{k: e[k] for k in keys if k in e} for e in picked], open(os.path.join(out, "episodes.json"), "w"))
    return n


def patterns(a):
    sys.path.insert(0, os.path.join(ROOT, "Tools", "DetectionLab"))
    os.environ["HOLD_TEST"] = "1"
    import reader_distill as rd
    held_channels, held_guids = rd.multigenre_held()
    test_guids, test_titles, test_shows = rd.test_held()
    skip = set()
    for path in filter(None, a.skip.split(",")):
        skip |= {e["guid"] for e in json.load(open(path))}
    files = sorted(f for f in os.listdir(D) if re.fullmatch(r"episodes(-\d+)?\.json", f))
    cands = collections.defaultdict(list)
    counts = collections.Counter()
    for name in files:
        for e in json.load(open(os.path.join(D, name))):
            if not e["sents"] or e["sents"][-1]["end"] > 5400:
                continue
            if e["guid"] in skip:
                counts["already labelled"] += 1
                continue
            if (e["guid"] in held_guids or e["show"] in held_channels or e["guid"] in test_guids
                    or rd.norm(e["title"]) in test_titles or rd.show_key(e["show"]) in test_shows):
                counts["held out"] += 1
                continue
            hits = pattern_hits(e["sents"])
            for p, idx in hits.items():
                counts[p] += 1
                cands[p].append((h(e["guid"]), e["guid"], e["show"], e["genre"], idx))
        print(f"   {name}: {dict(counts)}", flush=True)
    # round-robin over the patterns; every episode has >= 1 window, so a.windows episodes are always enough
    order = {p: sorted(v) for p, v in cands.items()}
    per_show, chosen, k = collections.Counter(), {}, collections.Counter()
    pats = sorted(order)
    while len(chosen) < a.windows and any(k[p] < len(order[p]) for p in pats):
        for p in pats:
            while k[p] < len(order[p]):
                _, guid, show, genre, idx = order[p][k[p]]
                k[p] += 1
                if guid in chosen or per_show[show] >= 2:
                    continue
                chosen[guid] = (p, idx)
                per_show[show] += 1
                break
    eps, picked = {}, []
    for name in files:  # second pass keeps only the chosen episodes' sentences in memory
        for e in json.load(open(os.path.join(D, name))):
            if e["guid"] in chosen and e["guid"] not in eps:
                p, idx = chosen[e["guid"]]
                eps[e["guid"]] = dict({k2: e[k2] for k2 in ("guid", "show", "title", "genre", "sents")}, pattern=p, hits=idx)
    # exact window budget, in the round-robin order the episodes were chosen
    total = 0
    for guid in chosen:
        e = eps[guid]
        w = len(dr.windows(len(e["sents"]), 400, 20))
        if total + w > a.windows:
            break
        picked.append(e)
        total += w
    n = write_batch(a.out, picked, a.max_window_bytes)
    pc = collections.Counter(e["pattern"] for e in picked)
    g = collections.Counter(e["genre"] for e in picked)
    print(f"candidates: {dict(counts)}")
    print(f"{len(picked)} episodes ({len(set(e['show'] for e in picked))} shows), {n} windows → {a.out}/batch-input.jsonl")
    print("patterns:", dict(pc))
    print("genres:", ", ".join(f"{k2} {v}" for k2, v in g.most_common()))


def ends(a):
    sys.path.insert(0, os.path.join(ROOT, "Tools", "DetectionLab"))
    os.environ["HOLD_TEST"] = "1"
    import reader_distill as rd
    held_channels, held_guids = rd.multigenre_held()
    test_guids, test_titles, test_shows = rd.test_held()
    counts, picked, seen = collections.Counter(), [], set()
    for path in a.pools.split(","):
        for e in json.load(open(path)):
            if not e["sents"]:
                continue
            if e["guid"] in seen:
                counts["duplicate"] += 1
                continue
            seen.add(e["guid"])
            if set(e.get("labels") or []) & {"S", "I", "O"}:
                counts["has S/I/O"] += 1
                continue
            if (e["guid"] in held_guids or e["show"] in held_channels or e["guid"] in test_guids
                    or rd.norm(e["title"]) in test_titles or rd.show_key(e["show"]) in test_shows):
                counts["held out"] += 1
                continue
            counts["sponsor-only"] += 1
            sents = e["sents"]
            end = sents[-1]["end"]
            head = [i for i, s_ in enumerate(sents) if s_["start"] < a.edge]
            tail = [i for i, s_ in enumerate(sents) if s_["end"] > end - a.edge]
            ws = [(0, head[-1] + 1)] if head else []
            if tail:
                if ws and tail[0] <= ws[-1][1]:
                    ws[-1] = (0, len(sents))
                else:
                    ws.append((tail[0], len(sents)))
            if not ws:
                continue
            picked.append(dict({k: e.get(k, "") for k in ("guid", "show", "title", "genre", "sents")},
                               pattern="ends", windows=ws))
        print(f"   {os.path.basename(os.path.dirname(path))}: {dict(counts)}", flush=True)
    picked.sort(key=lambda e: h(e["guid"]))
    os.makedirs(a.out, exist_ok=True)
    n, big = 0, 0
    with open(os.path.join(a.out, "batch-input.jsonl"), "w") as f:
        for e in picked:
            lines = [(s_["text"], s_["start"], s_["end"]) for s_ in e["sents"]]
            for w in e["windows"]:
                body = dr.request_body("teacher", 2048, dr.user_prompt(e, lines, w), "why-first")
                line = json.dumps({"custom_id": f"{e['guid']}|{w[0]}|{w[1]}", "method": "POST",
                                   "url": "/v1/chat/completions", "body": body})
                big += len(line.encode()) > WARN_BYTES
                f.write(line + "\n")
                n += 1
    json.dump([{"guid": e["guid"], "show": e["show"], "title": e["title"], "genre": e["genre"], "sents": e["sents"],
                "pattern": "ends", "hits": [i for w in e["windows"] for i in range(w[0], w[1])]} for e in picked],
              open(os.path.join(a.out, "episodes.json"), "w"))
    print(f"candidates: {dict(counts)}")
    print(f"{len(picked)} episodes ({len(set(e['show'] for e in picked))} channels), {n} windows "
          f"({big} over {WARN_BYTES} bytes) → {a.out}/batch-input.jsonl")


MIDCUE = re.compile(r"(promo code|use (?:the |my )?code|code [A-Z0-9]{3,}|\.com/|dot com slash|percent off|% off|free trial|"
                    r"first (?:month|box|order) free|(?:brought to you|sponsored|presented) by|(?:today'?s|our) sponsor|"
                    r"(?:this|today'?s) (?:video|episode) is sponsored|thanks? (?:again )?to \w[\w .&'-]{0,30} for "
                    r"sponsoring|link (?:is )?in the (?:description|show notes)|links? (?:are )?(?:below|down below))", re.I)


def mid_windows(sents, labels, zone, context, size=400):
    """(cue hit indices, merged windows) for one episode: unmarked (not "A") cue sentences more than zone seconds
    from either end, each widened by ±context sentences, overlapping windows merged, any merged window over size
    lines split into size-line pieces."""
    if not sents:
        return [], []
    end = sents[-1]["end"]
    labels = labels or [None] * len(sents)
    hits = [i for i, s_ in enumerate(sents)
            if labels[i] != "A" and zone < (s_["start"] + s_["end"]) / 2 < end - zone and MIDCUE.search(s_["text"])]
    ws = []
    for i in hits:
        a, b = max(0, i - context), min(len(sents), i + context + 1)
        if ws and a <= ws[-1][1]:
            ws[-1] = (ws[-1][0], max(ws[-1][1], b))
        else:
            ws.append((a, b))
    out = []
    for a, b in ws:
        while b - a > size:
            out.append((a, a + size)); a += size
        out.append((a, b))
    return hits, out


def names_his_show(title):
    """Pass 75: a title naming one of his shows (sponsorblock_select.HIS_SHOWS, as reader_distill leakcheck (c)); a
    loose regex, so some are false positives — left out anyway."""
    sys.path.insert(0, HERE)
    import sponsorblock_select as sbs
    return bool(sbs.HIS_SHOWS.search(title or ""))


def held_sets():
    """Everything a teacher batch must never contain: (multi-genre channels incl. his, benchmark guids, test guids,
    test titles, test show keys). Channels are bare YouTube channel ids (pool shows are "YouTube @<id>")."""
    sys.path.insert(0, os.path.join(ROOT, "Tools", "DetectionLab"))
    os.environ["HOLD_TEST"] = "1"; os.environ["HOLD_MULTIGENRE"] = "1"
    import reader_distill as rd
    held_channels, held_guids = rd.multigenre_held()
    test_guids, test_titles, test_shows = rd.test_held()
    return rd, held_channels | rd.HIS_CHANNELS, held_guids, test_guids, test_titles, test_shows


def mid(a):
    rd, held_channels, held_guids, test_guids, test_titles, test_shows = held_sets()
    counts, cands, seen = collections.Counter(), [], set()
    for path in a.pools.split(","):
        for e in json.load(open(path)):
            if not e["sents"]:
                continue
            if e["guid"] in seen:
                counts["duplicate"] += 1
                continue
            seen.add(e["guid"])
            ch = e["show"].removeprefix("YouTube @")
            if (e["guid"] in held_guids or ch in held_channels or e["guid"] in test_guids
                    or rd.norm(e["title"]) in test_titles or rd.show_key(e["show"]) in test_shows
                    or names_his_show(e["title"])):
                counts["held out"] += 1
                continue
            if e["sents"][-1]["end"] < 2 * a.zone + 60:
                counts["too short for a mid zone"] += 1
                continue
            hits, ws = mid_windows(e["sents"], e.get("labels"), a.zone, a.context)
            if not ws:
                counts["no unmarked mid cue"] += 1
                continue
            counts["candidate"] += 1
            cands.append(dict({k: e.get(k, "") for k in ("guid", "show", "title", "genre", "sents")},
                              pattern="mid", hits=hits, windows=ws))
        print(f"   {os.path.basename(os.path.dirname(path))}: {dict(counts)}", flush=True)
    by = collections.defaultdict(list)
    for e in sorted(cands, key=lambda e: (-len(e["windows"]), h(e["guid"]))):
        by[e["show"]].append(e)
    chans = sorted(by, key=h)
    picked, total, k = [], 0, 0
    while total < a.windows and k < a.per_channel:
        for c in chans:
            if k < len(by[c]) and total + len(by[c][k]["windows"]) <= a.windows:
                picked.append(by[c][k]); total += len(by[c][k]["windows"])
        k += 1
    sb_windows = total
    if a.sporc_windows > 0:
        picked += mid_sporc(a, rd, held_channels, held_guids, test_guids, test_titles, test_shows)
    os.makedirs(a.out, exist_ok=True)
    n, big, nbytes = 0, 0, 0
    with open(os.path.join(a.out, "batch-input.jsonl"), "w") as f:
        for e in picked:
            lines = [(s_["text"], s_["start"], s_["end"]) for s_ in e["sents"]]
            for w in e["windows"]:
                body = dr.request_body("teacher", 2048, dr.user_prompt(e, lines, w), "why-first")
                line = json.dumps({"custom_id": f"{e['guid']}|{w[0]}|{w[1]}", "method": "POST",
                                   "url": "/v1/chat/completions", "body": body})
                big += len(line.encode()) > WARN_BYTES
                nbytes += len(line.encode()) + 1
                f.write(line + "\n")
                n += 1
    json.dump([{k2: e[k2] for k2 in ("guid", "show", "title", "genre", "sents", "pattern", "hits", "windows")}
               for e in picked], open(os.path.join(a.out, "episodes.json"), "w"))
    print(f"candidates: {dict(counts)}")
    print(f"{len(picked)} episodes ({len({e['show'] for e in picked})} channels), {n} windows "
          f"({big} over {WARN_BYTES} bytes, {nbytes / 1e6:.1f} MB), {sum(len(e['hits']) for e in picked)} cue hits "
          f"→ {a.out}/batch-input.jsonl")
    src = collections.Counter("sporc" if e["guid"].startswith("sporc") or not e["guid"].startswith("sponsorblock:") else "sb"
                              for e in picked for _ in e["windows"])
    print(f"windows by source: {dict(src)} (SponsorBlock pools {sb_windows})")
    g = collections.Counter(e.get("genre") or "?" for e in picked)
    print("genres:", ", ".join(f"{k2} {v}" for k2, v in g.most_common(12)))


def mid_sporc(a, rd, held_channels, held_guids, test_guids, test_titles, test_shows):
    """Pass 75: the SPoRC part of `mid` — every sporc66 episodes*.json episode (none labelled by people, so every mid
    cue counts), <= 90 min, not in --skip (earlier teacher batches), not held out; round-robin over SPoRC genres,
    sponsor-richest first within a genre, at most --per-channel episodes a show, until --sporc-windows windows.
    Two passes so only the chosen episodes' sentences stay in memory."""
    skip = set()
    for path in filter(None, a.skip.split(",")):
        skip |= {e["guid"] for e in json.load(open(path))}
    files = sorted(f for f in os.listdir(D) if re.fullmatch(r"episodes(-\d+)?\.json", f))
    counts, cands, seen = collections.Counter(), collections.defaultdict(list), set()
    for name in files:
        for e in json.load(open(os.path.join(D, name))):
            if not e["sents"] or e["sents"][-1]["end"] > 5400 or e["guid"] in seen:
                continue
            seen.add(e["guid"])
            if e["guid"] in skip:
                counts["already sent to a teacher"] += 1
                continue
            if (e["guid"] in held_guids or e["show"].removeprefix("YouTube @") in held_channels or e["guid"] in test_guids
                    or rd.norm(e["title"]) in test_titles or rd.show_key(e["show"]) in test_shows
                    or names_his_show(e["title"])):
                counts["held out"] += 1
                continue
            hits, ws = mid_windows(e["sents"], None, a.zone, a.context)
            if not ws:
                counts["no mid cue"] += 1
                continue
            counts["candidate"] += 1
            cands[e.get("genre") or "?"].append((-len(ws), h(e["guid"]), e["guid"], e["show"], len(ws)))
        print(f"   sporc66/{name}: {dict(counts)}", flush=True)
    order = {g: sorted(v) for g, v in cands.items()}
    chosen, per_show, k, total = set(), collections.Counter(), collections.Counter(), 0
    genres = sorted(order)
    while total < a.sporc_windows and any(k[g] < len(order[g]) for g in genres):
        for g in genres:
            while k[g] < len(order[g]):
                _, _, guid, show, nw = order[g][k[g]]
                k[g] += 1
                if per_show[show] >= a.per_channel or total + nw > a.sporc_windows:
                    continue
                chosen.add(guid); per_show[show] += 1; total += nw
                break
    out = {}
    for name in files:
        for e in json.load(open(os.path.join(D, name))):
            if e["guid"] in chosen and e["guid"] not in out:
                hits, ws = mid_windows(e["sents"], None, a.zone, a.context)
                out[e["guid"]] = dict({k2: e.get(k2, "") for k2 in ("guid", "show", "title", "genre", "sents")},
                                      pattern="mid", hits=hits, windows=ws)
    print(f"   SPoRC: {dict(counts)}; chose {len(out)} episodes, {total} windows", flush=True)
    return sorted(out.values(), key=lambda e: h(e["guid"]))


def answers(path, eps):
    """({guid: [(first, last, label), …]} with episode line numbers, {guids with >= 1 answered window}).
    Pass 69: an episode a teacher answered with no parts is answered (it found nothing), not missing."""
    out, seen = collections.defaultdict(list), set()
    for line in open(path):
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if (row.get("response") or {}).get("status_code") != 200:
            continue
        guid, a, b = row["custom_id"].rsplit("|", 2)
        if guid not in eps:
            continue
        seen.add(guid)
        text = row["response"]["body"]["choices"][0]["message"].get("content") or ""
        lines = [(s["text"], s["start"], s["end"]) for s in eps[guid]["sents"]]
        for p in dr.found_entries(dr.parse(text), (int(a), int(b)), lines):
            out[guid].append((p["firstLine"], p["lastLine"], p["label"]))
    return out, seen


def soft_rows(guid, sents):
    name = re.sub(r"[^A-Za-z0-9]", "_", guid) + ".json"
    for d in SOFT:
        path = os.path.join(d, name)
        if os.path.exists(path):
            rows = json.load(open(path))["rows"]
            by = {round(r[0], 2): r[2:8] for r in rows}
            return [by.get(round(s["start"], 2)) for s in sents]
    return None


def labels(a):
    eps = {e["guid"]: e for e in json.load(open(os.path.join(a.dir, "episodes.json")))}
    (A, seen_a), (B, seen_b) = answers(a.a, eps), answers(a.b, eps)
    out, counts = {}, collections.Counter()
    no_veto = set(filter(None, a.no_veto_patterns.split(",")))
    # Pass 73 (build/p73/edge-pilot.txt): the four Readers put p_show >= 0.85 on 57 % of TRUE outro, 30 % of intro and
    # 19 % of plug sentences (1 % of ads) — the veto would throw away most of what the `ends` batch exists to add.
    no_veto_groups = set(filter(None, a.no_veto_groups.split(",")))
    per = collections.defaultdict(collections.Counter)   # Pass 69: per pattern
    for guid, e in eps.items():
        pc = per[e.get("pattern") or "-"]
        pc["episodes"] += 1
        both = guid in seen_a and guid in seen_b
        if not both:
            counts["not answered by both"] += 1
        else:
            pc["answered by both"] += 1
        n = len(e["sents"])
        ga, gb = [None] * n, [None] * n
        for first, last, label in A.get(guid, []):
            for i in range(first, min(last, n - 1) + 1):
                ga[i] = GROUP.get(label)
        for first, last, label in B.get(guid, []):
            for i in range(first, min(last, n - 1) + 1):
                gb[i] = GROUP.get(label)
        probs = soft_rows(guid, e["sents"])
        rows = []
        for i in range(n):
            if ga[i] and gb[i] and ga[i][0] == gb[i][0]:
                ad = ga[i][0] == "ad"
                pc["agreed ad"] += ad
                # Pass 70 (Option 1): a pattern listed in --no-veto-patterns keeps every agreed ad, whatever
                # the shipped Readers think (Pass 69's 0.85 veto removed 503 of 581 trailer sentences away from the hit).
                unvetoed = (ad and e.get("pattern") in no_veto) or ga[i][0] in no_veto_groups
                if probs is not None and probs[i] is not None and probs[i][0] >= a.show_veto and not unvetoed:
                    if ad and a.spare_hits and e.get("pattern") in a.spare_patterns.split(",") and any(abs(i - h) <= a.spare_hits for h in e.get("hits", [])):
                        counts["spared ad at the pattern hit"] += 1
                        pc["spared ad"] += 1
                        rows.append([i, ga[i][1]])
                        counts[ga[i][1]] += 1
                        continue
                    counts["vetoed (Reader sure it is the show)"] += 1
                    pc["vetoed ad" if ad else "vetoed other"] += 1
                    continue
                if unvetoed and probs is not None and probs[i] is not None and probs[i][0] >= a.show_veto:
                    counts["kept: pattern not vetoed"] += 1
                    pc["unvetoed ad"] += 1
                rows.append([i, ga[i][1]])
                counts[ga[i][1]] += 1
                pc["kept ad" if ad else "kept other"] += 1
            elif ga[i] or gb[i]:
                counts["one teacher only (left out)"] += 1
        if a.teaser_show and e.get("pattern") == "teaser" and both:
            labelled = {r[0] for r in rows}
            given = set()
            for i in e.get("hits", []):
                if ga[i] or gb[i]:
                    continue
                ad = next((j for j in range(i + 1, n) if j in labelled and ga[j] and ga[j][0] == "ad"
                           and e["sents"][j]["start"] - e["sents"][i]["end"] <= 150), None)
                if ad is None or any(ga[j] or gb[j] for j in range(i, ad)):
                    continue
                for j in range(i, ad):
                    if e["sents"][ad]["start"] - e["sents"][j]["start"] <= 60 and j not in given:
                        given.add(j)
                        rows.append([j, "C"])
                        counts["C (teaser before an agreed ad)"] += 1
                        pc["C"] += 1
        if rows:
            out[guid] = rows
    json.dump(out, open(a.weak, "w"))
    print(f"{len(out)} of {len(eps)} episodes with agreed labels; {dict(counts)} → {a.weak}")
    cols = ["episodes", "answered by both", "agreed ad", "vetoed ad", "spared ad", "unvetoed ad", "kept ad",
            "vetoed other", "kept other", "C"]
    print(f"\nper pattern (sentences; --show-veto {a.show_veto}, --spare-hits {a.spare_hits} for {a.spare_patterns}):")
    print("| pattern | " + " | ".join(cols) + " | ad vetoed % |")
    print("|---" * (len(cols) + 2) + "|")
    for p in sorted(per):
        c = per[p]
        pct = 100 * c["vetoed ad"] / c["agreed ad"] if c["agreed ad"] else 0.0
        print(f"| {p} | " + " | ".join(str(c[k]) for k in cols) + f" | {pct:.1f} |")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build")
    b.add_argument("out")
    b.add_argument("--n", type=int, default=500)
    l = sub.add_parser("labels")
    l.add_argument("dir")
    l.add_argument("a")
    l.add_argument("b")
    l.add_argument("weak")
    l.add_argument("--show-veto", type=float, default=0.85)
    l.add_argument("--teaser-show", action="store_true")
    l.add_argument("--spare-hits", type=int, default=0,
                   help="Pass 69: no veto for an agreed ad within this many sentences of the episode's pattern hit")
    l.add_argument("--spare-patterns", default="trailer,teaser",
                   help="patterns --spare-hits applies to (hand-off hits: vetoed ads there were mostly show talk)")
    l.add_argument("--no-veto-patterns", default="",
                   help="Pass 70: patterns whose agreed ads are never vetoed (e.g. trailer)")
    l.add_argument("--no-veto-groups", default="",
                   help="Pass 73: label groups never vetoed (ad,plug,intro,outro), e.g. plug,intro,outro for `ends`")
    q = sub.add_parser("patterns")
    q.add_argument("out")
    q.add_argument("--windows", type=int, default=2100)
    q.add_argument("--skip", default="")
    q.add_argument("--max-window-bytes", type=int, default=0,
                   help="leave out windows whose request is longer than this (0: warn over 65,000 bytes only)")
    en = sub.add_parser("ends")
    en.add_argument("out")
    en.add_argument("--edge", type=float, default=240.0, help="seconds at each end of the episode")
    en.add_argument("--pools", default=",".join(SB_POOLS))
    md = sub.add_parser("mid")
    md.add_argument("out")
    md.add_argument("--windows", type=int, default=4000)
    md.add_argument("--context", type=int, default=60, help="sentences each side of a cue hit")
    md.add_argument("--zone", type=float, default=600.0, help="seconds from either end that are not mid-episode")
    md.add_argument("--per-channel", type=int, default=2)
    md.add_argument("--pools", default=",".join(SB_POOLS))
    md.add_argument("--sporc-windows", type=int, default=0, help="SPoRC windows on top of the SponsorBlock pools' (0: none)")
    md.add_argument("--skip", default="", help="episodes.json files of earlier teacher batches (left out of the SPoRC part)")
    args = ap.parse_args()
    {"build": build, "labels": labels, "patterns": patterns, "ends": ends, "mid": mid}[args.cmd](args)


if __name__ == "__main__":
    main()
