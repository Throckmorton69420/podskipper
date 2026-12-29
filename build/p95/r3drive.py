#!/usr/bin/env python3
"""Round 2, second step (28 Dec, plan and rule: build/p91/PLAN.md "Round 2, second step"): the other two thirds and the gold corpus's SPoRC half on repaired lines → stu5.
Unattended and restartable; state build/p95/r3-state.json; milestones start "== ". Reuses r2drive.py's functions with its own names.
  1 labels   A's p95-lab9-3/-4 (shards 0–70), then the 14 shards left and the gold parts 900–907 (SPAN=100000: T400 reads whole episodes) on whichever account has hours; 29 Dec: the Mac's GPU too (mac_label.py, from the end of the full-size ones)
  2 windows  as round 2 → items-2048-t6-<g>.npz; goldclean() rebuilds the gold corpus without its three SPoRC files → items-2048-gold5.npz
  3 student  stu5 = stu4's weights, stu4's recipe, these windows, one pass (at most 400k windows)
  4 scoring  eval v9 → build/p95/diag-stu5.json
    python3 -I Tools/ReaderData/detach.py build/p95/r3drive.log ~/Developer/pk-ml/bin/python -u build/p95/r3drive.py"""
base = open("/Users/shashankpandya/Developer/podskipper/build/p95/r2drive.py").read().split('if __name__ == "__main__":')[0]
# WEAK holds the gold episodes' older labels by line number, which re-joining changes (found in a rehearsal, 28 Dec): repaired text goes without them.
for a, b in [("student-env.sh; unset ITEMS_CACHE;", "student-env.sh; unset ITEMS_CACHE WEAK;"),
             ('INIT_NAME="t400.pt")', 'INIT_NAME="stu4.pt")'),
             ('stu/stu.py").read()', 'stu/stu.py").read().replace("items-2048-student.npz", "items-2048-gold5.npz")')]:
    assert base.count(a) == 1, a
    base = base.replace(a, b)
exec(compile(base, "r2drive", "exec"))
STATE = f"{ROOT}/build/p95/r3-state.json"; NAME = "stu5"; CLEAN = f"{IT}/items-2048-gold5.npz"
GOLDP = list(range(900, 908)); REST = [g for g in range(92) if g % 3 != 2]; WANT = REST + GOLDP
FIRST = {"A/p95-lab9-3": list(range(0, 70, 3)), "A/p95-lab9-4": list(range(1, 71, 3))}


def goldparts():
    """shard 900 in eight parts, so a session that runs out of time loses at most one"""
    d = f"{R2}/gold900"; os.makedirs(d, exist_ok=True)
    if os.path.exists(f"{d}/done"): return d
    new6 = json.load(open(f"{R2}/new6-episodes-900.json")); t6 = json.load(open(f"{R2}/t6-episodes-900.json"))
    for i, g in enumerate(GOLDP):
        json.dump(new6[i::8], open(f"{d}/new6-episodes-{g}.json", "w")); json.dump(t6[i::8], open(f"{SSD}/p88/t6/t6-episodes-{g}.json", "w"))
    open(f"{d}/done", "w").close(); say(f"== gold repair: {len(t6)} episodes in 8 parts"); return d


def golddata(acct, st):
    ident = f"{ACCT[acct][0]}/p95-gold900"
    if ready(acct, ident, st): return True
    src = goldparts(); d = f"{R2}/gold900-{ACCT[acct][0]}"; os.makedirs(d, exist_ok=True)
    for g in GOLDP:
        if not os.path.exists(f"{d}/new6-episodes-{g}.json"): os.link(f"{src}/new6-episodes-{g}.json", f"{d}/new6-episodes-{g}.json")
    json.dump({"title": "p95-gold900", "id": ident, "licenses": [{"name": "CC0-1.0"}]}, open(f"{d}/dataset-metadata.json", "w"))
    return upload(acct, ident, d) and ready(acct, ident, st)


def macs():
    """the batch build/p95/mac_label.py is on, while it lives"""
    try: c = json.load(open(f"{ROOT}/build/p95/mac-claim.json")); os.kill(c["pid"], 0); return {c["shard"]}
    except Exception: return set()


def labels(st):
    L = st.setdefault("labs", {k: {"shards": v, "s": "running"} for k, v in FIRST.items()})
    for key, j in L.items():
        if j["s"] != "running": continue
        a, slug = key[0], key[2:]; t = status(a, f"{ACCT[a][0]}/{slug}")
        if t not in ("COMPLETE", "ERROR", "CANCEL"): continue
        d = f"{LABDIR}/{a}-{slug}"; os.makedirs(d, exist_ok=True)
        for _ in range(8):                                                # sign-in gaps last 30 min
            kg(a, "kernels", "output", f"{ACCT[a][0]}/{slug}", "-p", d, timeout=7200)
            if glob.glob(f"{d}/**/r2-screen-*.json", recursive=True) or glob.glob(f"{d}/**/r2-half-*.json", recursive=True) or t != "COMPLETE": break
            time.sleep(300)
        for g in j["shards"]:                                             # both halves in: the batch is done
            h = [json.load(open(p)) for x in "ab" for p in glob.glob(f"{d}/**/r2-half-{g}{x}.json", recursive=True)[:1]]
            if len(h) == 2: json.dump({"shard": g, **{k: h[0][k] + h[1][k] for k in ("episodes", "done", "flagged")}}, open(f"{d}/r2-screen-{g}.json", "w"))
        got = [g for g in j["shards"] if g in done_shards()]; j["s"] = t; say(f"== labels {key} {t}: {len(got)} of {len(j['shards'])} shards"); save(st)
        if not got: st["empty"] = st.get("empty", 0) + 1
    if st.get("empty", 0) >= 4: say("== labels FAILED: four sessions without a finished shard"); raise SystemExit(1)
    out = {g for j in L.values() if j["s"] == "running" for g in j["shards"]} | macs(); busy = {k[0] for k, j in L.items() if j["s"] == "running"}; fin = done_shards()
    for gold in (False, True):
        miss = [g for g in (GOLDP if gold else REST) if g not in fin and g not in out]
        if not miss: continue
        q = {a: quota(a) for a in "ABC" if a not in busy and not os.path.exists(f"{ROOT}/build/p91/hold-{a}")}
        a = max(q, key=q.get) if q else None
        small = [g for g in miss if 75 <= g < 900]                           # half an hour each on one GPU
        if a and 0.75 <= q[a] < 4 and small and not gold:                     # 29 Dec: the week's last hours are used, not left to lapse
            take = small[:2 * int((q[a] - 0.2) / 0.55)]; slug = f"p95-lab9-{len(L) + 3}"
            if push_kernel(a, slug, "lab9.py", header(SHARDS=",".join(map(str, take)), STOP_H=round(q[a] - 0.1, 2)) + open(f"{ROOT}/build/p95/kaggle/lab9/lab9.py").read(), [f"{ACCT[a][0]}/p91-teachers", STAGE1[a], STAGE1B[a]]):
                L[f"{a}/{slug}"] = {"shards": take, "s": "running"}; busy.add(a); say(f"== labels: {a}/{slug} takes {take} ({q[a]} h left this week)"); save(st)
            break
        if a and 0.95 <= q[a] < 1.9 and not gold:                              # one full-size batch, half on each GPU: about 0.7 h
            g = miss[0]; slug = f"p95-lab9-{len(L) + 3}"
            if push_kernel(a, slug, "lab9.py", header(SHARDS=f"{g}a,{g}b", STOP_H=round(q[a] - 0.1, 2)) + open(f"{ROOT}/build/p95/kaggle/lab9/lab9.py").read(), [f"{ACCT[a][0]}/p91-teachers", STAGE1[a], STAGE1B[a]]):
                L[f"{a}/{slug}"] = {"shards": [g], "s": "running"}; busy.add(a); say(f"== labels: {a}/{slug} takes {g} in halves ({q[a]} h left this week)"); save(st)
            break
        if not a or q[a] < 1.9: break
        budget = round(min(11.2, q[a] - 0.6), 2); take = miss if gold else miss[:max(2, int(budget / 0.45))]; own = ACCT[a][0]
        if gold and (budget < 5 or not golddata(a, st)): break
        slug = f"p95-lab9-{len(L) + 3}"; kv = dict(SHARDS=",".join(map(str, take)), STOP_H=budget, **({"SPAN": 100000} if gold else {}))
        data_ = [f"{own}/p91-teachers"] + ([f"{own}/p95-gold900"] if gold else [STAGE1[a], STAGE1B[a]])
        if push_kernel(a, slug, "lab9.py", header(**kv) + open(f"{ROOT}/build/p95/kaggle/lab9/lab9.py").read(), data_):
            L[f"{a}/{slug}"] = {"shards": take, "s": "running"}; busy.add(a); say(f"== labels: {a}/{slug} takes {take} (budget {budget} h)"); save(st)
    return all(g in done_shards() for g in WANT)


def goldclean():
    if os.path.exists(CLEAN): return True
    cmd = (f"source build/p81/student-env.sh; unset ITEMS_CACHE; P=$HOME/Developer/pk-data; "
           f"EXTERNAL=\"$P/sb58/episodes.json,$P/sb65/episodes.json,$P/sb66/episodes.json\" {PY} -I -u build/p78/ettin_items.py '{IT}/.gold5.npz' && mv '{IT}/.gold5.npz' '{CLEAN}'")
    r = subprocess.run(["zsh", "-c", cmd], cwd=ROOT, capture_output=True, text=True); lines = [l for l in r.stdout.splitlines() if l.strip()]
    say("== clean gold: " + (lines[-1][:400] if r.returncode == 0 else "FAILED " + (r.stderr or r.stdout)[-400:])); return r.returncode == 0


def data(st, acct):
    own = ACCT[acct][0]; ident = f"{own}/p95-{NAME}-data"
    if ready(acct, ident, st): return True
    d = f"{R2}/data5-{own}"; os.makedirs(d, exist_ok=True); w4 = glob.glob(f"{SSD}/p85/stu4out/*/stu4.pt")[0]
    for a, b in [(f"{IT}/items-2048-t6-{g}.npz", f"items-2048-t6-{g}.npz") for g in WANT] + [(CLEAN, "items-2048-gold5.npz"), (w4, "stu4.pt"), (f"{SSD}/p86/lab5a/tagger86.py", "tagger86.py")]:
        if not os.path.exists(f"{d}/{b}"): os.link(a, f"{d}/{b}")
    json.dump({"title": f"p95-{NAME}-data", "id": ident, "licenses": [{"name": "CC0-1.0"}]}, open(f"{d}/dataset-metadata.json", "w"))
    return upload(acct, ident, d) and ready(acct, ident, st)


if __name__ == "__main__":
    say("r3 chain start"); last = 0; bad = 0
    while True:
        st = load()
        try:
            if not st.get("labelled"): st["labelled"] = labels(st); save(st)
            if not st.get("built") and not os.path.exists(f"{ROOT}/build/p91/hold-mac"): st["built"] = goldclean() and windows(st) and st["labelled"]; save(st)
            if st.get("built"):
                GOLD = int(len(np.load(CLEAN)["ids_off"]) - 1)
                if student(st): score(st); say("== round 2, second step complete"); break
            save(st)
        except Exception as ex: say(f"ERROR {type(ex).__name__}: {ex}")
        if time.time() - last > 3600: say("STATUS", {k: v["s"] for k, v in st.get("labs", {}).items()}, "built", st.get("built"), st.get(NAME, {}).get("slug"), st.get(NAME, {}).get("stage")); last = time.time()
        if st.get(NAME, {}).get("stage") == "failed": say("== round 2, second step FAILED"); break
        time.sleep(600)
