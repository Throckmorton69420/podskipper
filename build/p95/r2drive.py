#!/usr/bin/env python3
"""Round 2 chain, unattended and restartable (rule: build/p91/PLAN.md "Round 2 rule"). State build/p95/r2-state.json; milestones start "== ".
  1 labels   ionisger/p95-lab9-1, -2 → SSD p95/lab/<slug>; a shard counts when r2-screen-<g>.json says done == episodes; shards missing after both go to a third session.
  2 windows  prep2.py (re-joined lines, pair targets, S3b-only runs → T400) + ettin_items.py → SSD p95/items/items-2048-t6-<g>.npz
  3 student  stu4 = stu1's recipe exactly (seed 1, gold, T400 start, EPOCHS as the driver computes them). Each session goes to the account with most GPU hours (≥ 4);
             when the account changes, the checkpoint moves as a private dataset. A file build/p91/hold-<acct> keeps an account out.
  4 scoring  eval-v9 predictions → SSD p85/stu4out, diag.py for the three candidates + stu1 → build/p95/diag-stu4.json
    python3 -I Tools/ReaderData/detach.py build/p95/r2drive.log ~/Developer/pk-ml/bin/python -u build/p95/r2drive.py"""
src = open("/Users/shashankpandya/Developer/podskipper/build/p91/driver.py").read().split("# ---------------------------------------------------------------- scoring")[0]
exec(compile(src, "driver", "exec"))
STATE = f"{ROOT}/build/p95/r2-state.json"; R2 = f"{SSD}/p95"; LABDIR = f"{R2}/lab"; IT = f"{R2}/items"; NAME = "stu4"
WANT = [2, 5, 8, 11, 14, 17, 20, 23, 26, 29, 32, 35, 38, 41, 44, 47, 50, 53, 56, 59, 62, 65, 68, 71, 74, 77, 80, 83, 86, 89, 92]


def done_shards():
    out = set()
    for p in glob.glob(f"{LABDIR}/**/r2-screen-*.json", recursive=True):
        d = json.load(open(p)); out |= {int(d["shard"])} if d["done"] >= d["episodes"] else set()
    return out


def labels(st):
    """labs: "<acct>/<slug>" → running | dropped | COMPLETE …. The same slug on two accounts is one job queued twice: the first to start wins, the queued copy is deleted."""
    L = st.setdefault("labs", {}); L.update({k if "/" in k else f"B/{k}": L.pop(k) for k in list(L)}); now = {}
    for key, s in L.items():
        if s == "running": now[key] = status(key[0], f"{ACCT[key[0]][0]}/{key[2:]}")
    for key, t in list(now.items()):
        twin = [k for k in now if k != key and k[2:] == key[2:]]
        if t in ("RUNNING", "COMPLETE"):
            for k in twin:
                if now[k] == "QUEUED" and L[key] == "running" and L[k] == "running":
                    kg(k[0], "kernels", "delete", f"{ACCT[k[0]][0]}/{k[2:]}", "-y"); L[k] = "dropped"; say(f"== labels {key} started; queued copy {k} dropped"); save(st)
    for key, t in now.items():
        if L[key] != "running" or t not in ("COMPLETE", "ERROR", "CANCEL"): continue
        a, slug = key[0], key[2:]; d = f"{LABDIR}/{a}-{slug}"; os.makedirs(d, exist_ok=True); kg(a, "kernels", "output", f"{ACCT[a][0]}/{slug}", "-p", d, timeout=7200)
        n = len(glob.glob(f"{d}/**/r2-screen-*.json", recursive=True))
        if n or t != "COMPLETE": L[key] = t; say(f"== labels {key} {t}: {n} shards"); save(st)
    if any(s == "running" for s in L.values()): return False
    miss = [g for g in WANT if g not in done_shards()]
    if not miss: return True
    if len(L) >= 7: say("== labels FAILED: shards missing", miss); raise SystemExit(1)
    a = max("BC", key=quota); slug = f"p95-lab9-{len(L) + 1}"; sh = ",".join(map(str, miss)); own = ACCT[a][0]
    if push_kernel(a, slug, "lab9.py", header(SHARDS=sh, STOP_H="11.2") + open(f"{ROOT}/build/p95/kaggle/lab9/lab9.py").read(), [f"{own}/p91-teachers", STAGE1[a], STAGE1B[a]]):
        L[f"{a}/{slug}"] = "running"; say(f"== labels: {a}/{slug} takes missing shards {sh}"); save(st)
    return False


def windows(st):
    os.makedirs(IT, exist_ok=True); os.makedirs(f"{R2}/soft", exist_ok=True); os.makedirs(f"{R2}/prep", exist_ok=True)
    for g in sorted(done_shards()):
        out = f"{IT}/items-2048-t6-{g}.npz"
        if g not in WANT or os.path.exists(out): continue
        ep = f"{R2}/prep/eps-{g}.json"
        cmd = (f"source build/p81/student-env.sh; unset ITEMS_CACHE; {PY} -I build/p95/prep2.py '{SSD}/p88/t6/t6-episodes-{g}.json' '{LABDIR}' '{R2}/soft' '{ep}' && "
               f"SOFT='{R2}/soft' EXTERNAL='{ep}' {PY} -I -u build/p78/ettin_items.py '{IT}/.items-2048-t6-{g}.npz' && mv '{IT}/.items-2048-t6-{g}.npz' '{out}'")
        r = subprocess.run(["zsh", "-c", cmd], cwd=ROOT, capture_output=True, text=True); lines = [l for l in r.stdout.splitlines() if l.strip()]
        say(f"shard {g}: " + (" | ".join(l[:230] for l in lines[-2:]) if r.returncode == 0 else "FAILED " + (r.stderr or r.stdout)[-400:]))
        if r.returncode: raise RuntimeError(f"windows {g}")
    return all(os.path.exists(f"{IT}/items-2048-t6-{g}.npz") for g in WANT)


def data(st, acct):
    own = ACCT[acct][0]; ident = f"{own}/p95-{NAME}-data"
    if ready(acct, ident, st): return True
    d = f"{R2}/data-{own}"; os.makedirs(d, exist_ok=True)
    for a, b in [(f"{IT}/items-2048-t6-{g}.npz", f"items-2048-t6-{g}.npz") for g in WANT] + [(f"{SSD}/p85/t400out/throck/t400.pt", "t400.pt"), (f"{SSD}/p86/lab5a/tagger86.py", "tagger86.py")]:
        if not os.path.exists(f"{d}/{b}"): os.link(a, f"{d}/{b}")
    json.dump({"title": f"p95-{NAME}-data", "id": ident, "licenses": [{"name": "CC0-1.0"}]}, open(f"{d}/dataset-metadata.json", "w"))
    return upload(acct, ident, d) and ready(acct, ident, st)


def student(st):
    s = st.setdefault(NAME, {"stage": "ready", "k": 1, "fails": 0})
    if s["stage"] == "running":
        a = s["acct"]; own = ACCT[a][0]; t = status(a, f"{own}/{s['slug']}")
        if t in ("RUNNING", "QUEUED", "?"): return False
        dest = f"{R2}/runs/{s['slug']}"; os.makedirs(dest, exist_ok=True)
        for _ in range(8):                                   # sign-in gaps last 30 min
            kg(a, "kernels", "output", f"{own}/{s['slug']}", "-p", dest, timeout=7200)
            if any(os.path.exists(f"{dest}/{f}") for f in (f"{NAME}-logp.npz", f"{NAME}.ckpt")) or t != "COMPLETE": break
            time.sleep(300)
        if os.path.exists(f"{dest}/{NAME}-logp.npz"):
            ev = f"{SSD}/p85/{NAME}out/{own}"; os.makedirs(ev, exist_ok=True)
            for f in (f"{NAME}-logp.npz", f"{NAME}.json", f"{NAME}.pt", "train.log"):
                if os.path.exists(f"{dest}/{f}"): shutil.copy(f"{dest}/{f}", ev)
            s["stage"] = "done"; say(f"== {NAME} FINISHED after {s['k']} sessions → {ev}"); save(st); return True
        if os.path.exists(f"{dest}/{NAME}.ckpt"):
            s.update(stage="ready", src=dest, src_slug=s["slug"], src_acct=a, k=s["k"] + 1, fails=0); say(f"== {NAME}: session {s['k'] - 1} left a checkpoint")
        else:
            s["fails"] += 1; s.update(stage="ready" if s["fails"] < 3 else "failed", k=s["k"] + 1); say(f"== {NAME}: {s['slug']} {t} without checkpoint (failure {s['fails']})" + (" FAILED for good" if s["fails"] >= 3 else ""))
        save(st)
    if s["stage"] != "ready": return s["stage"] == "done"
    if "epochs" not in s:
        n = sum(int(len(np.load(f"{IT}/items-2048-t6-{g}.npz")["ids_off"]) - 1) for g in WANT)
        s.update(windows=n, epochs=round(min(1.0, CAP_WIN / (GOLD + n)), 4)); say(f"== {NAME}: {n} repaired windows + {GOLD} gold → EPOCHS {s['epochs']} (stu1: 195864)"); save(st)
    q = {a: quota(a) for a in "CAB" if not os.path.exists(f"{ROOT}/build/p91/hold-{a}")}
    if s.get("src_acct") in q and q[s["src_acct"]] >= 4: a = s["src_acct"]      # no checkpoint move while the same account has hours
    else: a = max(q, key=q.get) if q else None
    if not a or q[a] < 4: return False
    if not ensure_s2base(a, st) or not data(st, a): return False
    own = ACCT[a][0]; ds = [f"{own}/p95-{NAME}-data", f"{own}/p84-s2-base"]; ks = []
    if s.get("src"):
        if s["src_acct"] == a: ks = [s["src_slug"]]
        else:
            ident = f"p95-{NAME}-ck{s['k'] - 1}"; d = f"{R2}/ck-{own}-{s['k'] - 1}"; os.makedirs(d, exist_ok=True)
            for f in (f"{NAME}.ckpt", f"{NAME}-plan.json"):
                if not os.path.exists(f"{d}/{f}"): os.link(f"{s['src']}/{f}", f"{d}/{f}")
            json.dump({"title": ident, "id": f"{own}/{ident}", "licenses": [{"name": "CC0-1.0"}]}, open(f"{d}/dataset-metadata.json", "w"))
            if not ready(a, f"{own}/{ident}", st) and not upload(a, f"{own}/{ident}", d): return False
            ds.append(f"{own}/{ident}")
    slug = f"p95-{NAME}-s{s['k']}"; budget = round(min(10.8, q[a] - 0.6), 2)
    code = header(NAME=NAME, SEED=1, EPOCHS=s["epochs"], BUDGET_H=budget, EXTRA="items-2048-t6-*.npz", INIT_NAME="t400.pt") + open(f"{ROOT}/build/p91/kaggle/stu/stu.py").read()
    if push_kernel(a, slug, "stu.py", code, ds, ks):
        s.update(stage="running", slug=slug, acct=a); say(f"== {NAME}: pushed {own}/{slug} (budget {budget} h, from {s.get('src_slug') or 'T400'})"); save(st)
    return False


def score(st):
    c = [NAME, f"{NAME}+s3b", f"{NAME}+t400+s3b", "stu1"]; out = f"{ROOT}/build/p95/diag-{NAME}.json"
    env = dict(os.environ, NBOOT="2000", OUT=out, P91_AVG=",".join(x for x in c if "+" in x))
    r = subprocess.run([PY, "-u", f"{ROOT}/build/p85/diag.py", "t400+s3b", *c], env=env, capture_output=True, text=True)
    open(f"{ROOT}/build/p95/diag-{NAME}.log", "w").write(r.stdout + r.stderr); say(f"== diag {NAME} {'done' if r.returncode == 0 else 'FAILED'} → {out}")


if __name__ == "__main__":
    say("r2 chain start"); last = 0
    while True:
        st = load()
        try:
            if not st.get("labelled"): st["labelled"] = labels(st)
            if not st.get("built"): st["built"] = windows(st) and st["labelled"]; save(st)
            if st["built"] and student(st): score(st); say("== round 2 chain complete"); break
            save(st)
        except Exception as ex: say(f"ERROR {type(ex).__name__}: {ex}")
        if time.time() - last > 3600: say("STATUS", {k: st.get(k) for k in ("labs", "built")}, st.get(NAME, {}).get("slug"), st.get(NAME, {}).get("stage")); last = time.time()
        if st.get(NAME, {}).get("stage") == "failed": break
        time.sleep(600)
