#!/usr/bin/env python3
"""Pass 91 driver — the whole corpus left after Passes 66–86 (stage 1: 408,889 episodes, shards 0–74; stage 1b: 102,965,
shards 75–92) through teacher labels and three students, on Kaggle
accounts A, B and C with no one watching (build/p91/PLAN.md). Every 10 min, idempotent (state in
build/p91/driver-state.json; milestone log lines start "== "). One job per account at a time:
  1. LABELS first. While any shard 0–74 is unlabelled and unclaimed, a free account with ≥ 2.5 GPU h takes the next
     shards in plan order (the cue-rich ones first) in a lab8 session (build/p91/kaggle/lab8/lab8.py: S3b on every
     episode, T400 on its most ad-heavy 120-sentence span). Shards per session = 0.9 × budget ÷ the measured hours
     per shard (0.57 h on 2×T4: 0.33 s per episode). Output → SSD p88/labout/l8-<slug>; a shard counts as
     done when its screen-<g>.json says done == episodes; unfinished shards go back to the queue. Claims: ledger
     build/p88/stage1/ledger/l8-<g> (the Mac's label-ne.sh skips those and claims its own as mac-t400-<g>; it works
     from 74 down). B's lab7 (shards 3–6, full T400) is a claim until it ends.
  2. WINDOWS: build/p91/r1-data.sh builds items-2048-t6-<g>.npz as shards are labelled (separate job).
  3. STUDENTS: stu2 on A, stu3 on B, stu1 on C, each on its third of the corpus (shard g with g % 3 = 0, 1, 2) plus
     T400's gold corpus. A student starts when its third is ≥ 95 % built and either no shard is left to label or it is
     past 23 Dec 00:00 UTC (and stage 1b is built). Its data is frozen then (<owner>/p91-<stu>-data); EPOCHS = one pass, capped at 400k
     windows; chained 10.8 h sessions (session k+1 attaches session k's checkpoint); a failed session is retried once.
  4. SCORING: a finished student's eval-v9 predictions → SSD p85/<stu>out/<owner>/, then build/p85/diag.py scores every
     pre-registered ensemble against t400+s3b (NBOOT 2000) → build/p91/diag-<students>.json.
  5. SIDE: Qwen4's run (collect + the app check), A's TPU DAPT output, and C's TPU probe.
    python3 -I Tools/ReaderData/detach.py build/p91/logs/driver.log ~/Developer/pk-ml/bin/python -u build/p91/driver.py"""
import datetime, glob, json, os, re, shutil, subprocess, time
import numpy as np

ROOT = "/Users/shashankpandya/Developer/podskipper"; SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"
KAG = "/Users/shashankpandya/Developer/pk-ml/bin/kaggle"; PY = "/Users/shashankpandya/Developer/pk-ml/bin/python"
ACCT = {"A": ("throck", "/Users/shashankpandya"), "B": ("ionisger", "/Users/shashankpandya/.kaggle-b"),
        "C": ("pandscar", "/Users/shashankpandya/.kaggle-c")}
STAGE1 = {"A": "throck/p90-stage1", "B": "ionisger/p91-stage1", "C": "pandscar/p91-stage1"}   # shards 0–74
STAGE1B = {a: f"{o}/p91-stage1b" for a, (o, _) in {"A": ("throck", 0), "B": ("ionisger", 0), "C": ("pandscar", 0)}.items()}  # 75…
B1_DONE = "/Users/shashankpandya/Developer/podskipper/build/p91/stage1b-built"          # build/p91/build-1b.sh
STUDENTS = {"A": ("stu2", 2, 0), "B": ("stu3", 3, 1), "C": ("stu1", 1, 2)}       # name, seed, third (g % 3)
OTHER = {"A": ["throck/p90-q4-teacher"], "B": ["ionisger/p91-lab7"], "C": []}   # our older GPU jobs on the account
B_LAB7 = (3, 4, 5, 6)
CAP_WIN, GOLD = 400_000, 75_041
LAB = f"{SSD}/p88/labout"; ITEMS = f"{SSD}/p91/items"; LEDGER = f"{ROOT}/build/p88/stage1/ledger"
STATE = f"{ROOT}/build/p91/driver-state.json"; PUSH = f"{ROOT}/build/p91/kaggle/push"
CUTOFF = datetime.datetime(2026, 12, 23, 0, 0, tzinfo=datetime.timezone.utc)


def say(*a):
    print(time.strftime("%m-%d %H:%M:%S"), *a, flush=True)


def kg(acct, *args, timeout=1800):
    env = dict(os.environ, HOME=ACCT[acct][1])
    try:
        r = subprocess.run([KAG, *args], env=env, capture_output=True, text=True, timeout=timeout)
        return r.returncode, (r.stdout + r.stderr).strip()
    except subprocess.TimeoutExpired:
        return 1, "timeout"


def quota(acct):
    m = re.search(r"^GPU\s+\S+\s+([\d.]+)h", kg(acct, "quota", timeout=120)[1], re.M)
    return float(m.group(1)) if m else 0.0


def status(acct, slug):
    out = kg(acct, "kernels", "status", slug, timeout=120)[1]
    for s in ("RUNNING", "QUEUED", "COMPLETE", "ERROR", "CANCEL"):
        if s in out: return s
    return "?"


def ready(acct, ident, st):
    if ident in st.setdefault("ready", []): return True
    if "ready" in kg(acct, "datasets", "status", ident, timeout=120)[1]:
        st["ready"].append(ident); return True
    return False


def load():
    return json.load(open(STATE)) if os.path.exists(STATE) else {}


def save(st):
    json.dump(st, open(STATE + ".part", "w"), indent=1); os.replace(STATE + ".part", STATE)


def shards():
    """every built shard: stage 1 (0–74) and stage 1b (75…, build/p91/build-1b.sh)"""
    return sorted(g for g in range(300) if os.path.exists(f"{SSD}/p88/kdata/new6-episodes-{g}.json")
                  and os.path.exists(f"{SSD}/p88/t6/t6-episodes-{g}.json"))


def built():
    return {int(re.search(r"t6-(\d+)\.npz$", p).group(1)) for p in glob.glob(f"{ITEMS}/items-2048-t6-*.npz")}


def screened():
    """shards whose lab8 screen finished (done == episodes)"""
    out = set()
    for p in glob.glob(f"{LAB}/l8-*/**/screen-*.json", recursive=True):
        d = json.load(open(p))
        if d["done"] >= d["episodes"]: out.add(int(d["shard"]))
    return out


def full_t400(st):
    """shards labelled in full by T400 + S3b elsewhere (the Mac's done-t400-<g>; B's lab7 once it ended)"""
    out = {int(p.rsplit("-", 1)[1]) for p in glob.glob(f"{LAB}/mac/done-t400-*")}
    return out | set(st.get("lab7_done", []))


def upload(acct, ident, folder):
    rc, out = kg(acct, "datasets", "create", "-p", folder, timeout=7200)
    if rc != 0 and "already" in out.lower():
        rc, out = kg(acct, "datasets", "version", "-p", folder, "-m", "update", timeout=7200)
    say(f"upload {ident}: {out.splitlines()[-1] if out else rc}")
    for _ in range(120):
        if "ready" in kg(acct, "datasets", "status", ident, timeout=120)[1]: return True
        time.sleep(60)
    return False


def push_kernel(acct, slug, code_name, code, datasets, sources=()):
    own = ACCT[acct][0]; d = f"{PUSH}/{slug}"; os.makedirs(d, exist_ok=True)
    open(f"{d}/{code_name}", "w").write(code)
    json.dump({"id": f"{own}/{slug}", "title": slug, "code_file": code_name, "language": "python", "kernel_type": "script",
               "is_private": "true", "enable_gpu": "true", "enable_tpu": "false", "enable_internet": "true",
               "machine_shape": "NvidiaTeslaT4", "dataset_sources": list(datasets), "competition_sources": [],
               "kernel_sources": [f"{own}/{s}" for s in sources]}, open(f"{d}/kernel-metadata.json", "w"))
    rc, out = kg(acct, "kernels", "push", "-p", d, timeout=600)
    ok = "successfully pushed" in out
    if not ok: say(f"{acct}: push {slug} refused: {out.splitlines()[-1] if out else rc}")
    return ok


def header(**kv):
    return "".join(f"import os; os.environ.setdefault({k!r}, {str(v)!r})\n" for k, v in kv.items())


# ---------------------------------------------------------------- labels
def label_queue(st):
    done = screened() | full_t400(st)
    st["labelled"] = sorted(done)
    for g in done:                                            # r1-data.sh builds a shard's windows once this exists
        if not os.path.exists(f"{LAB}/ready-{g}"): open(f"{LAB}/ready-{g}", "w").close()
    claimed = {g for v in st.get("claims", {}).values() for g in v}
    claimed |= {int(p.rsplit("-", 1)[1]) for p in glob.glob(f"{LEDGER}/mac-t400-*")}
    if not st.get("lab7_over"): claimed |= set(B_LAB7)
    return [g for g in shards() if g not in done and g not in claimed]


def label_step(st, acct, left):
    own = ACCT[acct][0]; job = st.setdefault("lab", {}).get(acct)
    if job:                                                   # a lab8 session of ours is out on this account
        stt = status(acct, f"{own}/{job['slug']}")
        if stt in ("RUNNING", "QUEUED", "?"): return True
        dest = f"{LAB}/l8-{job['slug']}/{own}"; os.makedirs(dest, exist_ok=True)
        kg(acct, "kernels", "output", f"{own}/{job['slug']}", "-p", dest, timeout=7200)
        fin = screened(); got = [g for g in job["shards"] if g in fin]
        if got and len(got) == len(job["shards"]):            # measured hours per shard (push → done, so queue time counts)
            st["shard_h"] = round((time.time() - job["t"]) / 3600 / len(got), 3)
        elif got:
            st["shard_h"] = round(max(st.get("shard_h", 0.8), (time.time() - job["t"]) / 3600 / len(got)), 3)
        say(f"== labels {job['slug']} {stt}: finished shards {got} of {job['shards']} ({st.get('shard_h')} h a shard)")
        for g in job["shards"]:
            if g not in got and os.path.exists(f"{LEDGER}/l8-{g}"): os.remove(f"{LEDGER}/l8-{g}")   # back to the queue
        st["claims"].pop(acct, None); st["lab"].pop(acct); save(st)
        return False
    if left < 2.5: return False
    if not ready(acct, f"{own}/p91-teachers", st): return False          # upload-all.sh still sending
    has1 = ready(acct, STAGE1[acct], st); has1b = os.path.exists(B1_DONE) and ready(acct, STAGE1B[acct], st)
    q = [g for g in label_queue(st) if (g < 75 and has1) or (g >= 75 and has1b)]
    if not q: return False
    budget = round(min(11.2, left - 0.6), 2)
    n = max(2, int(0.9 * budget / st.get("shard_h", 1.0))); take = q[:n]; k = st.get("lab_k", 0) + 1; slug = f"p91-lab8-{k}"
    srcs = [f"{own}/p91-teachers"] + ([STAGE1[acct]] if min(take) < 75 else []) + ([STAGE1B[acct]] if max(take) >= 75 else [])
    code = header(SHARDS=",".join(map(str, take)), STOP_H=budget) + open(f"{ROOT}/build/p91/kaggle/lab8/lab8.py").read()
    if push_kernel(acct, slug, "lab8.py", code, srcs):
        st["lab_k"] = k; st["lab"][acct] = {"slug": slug, "shards": take, "t": time.time()}
        st.setdefault("claims", {})[acct] = take
        for g in take: open(f"{LEDGER}/l8-{g}", "w").write(f"{own}/{slug} {time.strftime('%m-%d %T')}\n")
        say(f"== labels: {own}/{slug} takes shards {take} (budget {budget} h; {len(q) - len(take)} more queued)"); save(st)
        return True
    return False


# ---------------------------------------------------------------- students
def ensure_s2base(acct, st):
    own = ACCT[acct][0]
    if acct != "C": return True
    if ready(acct, f"{own}/p84-s2-base", st): return True
    d = f"{SSD}/p91/s2base-{own}"; os.makedirs(d, exist_ok=True)
    for f in ("items-2048-student.npz", "bench.json", "tagger.py"):
        if not os.path.exists(f"{d}/{f}"): os.link(f"{SSD}/p84/s2base-throck/{f}", f"{d}/{f}")
    json.dump({"title": "p84-s2-base", "id": f"{own}/p84-s2-base", "licenses": [{"name": "CC0-1.0"}]}, open(f"{d}/dataset-metadata.json", "w"))
    return upload(acct, f"{own}/p84-s2-base", d)


def student_step(st, acct, left):
    stu, seed, third = STUDENTS[acct]; own = ACCT[acct][0]
    s = st.setdefault(stu, {"stage": "wait", "k": 1, "fails": 0})
    if s["stage"] in ("done", "failed"): return False
    if s["stage"] == "wait":
        mine = [g for g in shards() if g % 3 == third]; have = [g for g in mine if g in built()]
        if len(have) < 0.95 * len(mine): return False
        if (label_queue(st) or not os.path.exists(B1_DONE)) and datetime.datetime.now(datetime.timezone.utc) < CUTOFF: return False
        if left < 2.5 or not ensure_s2base(acct, st): return False
        d = f"{SSD}/p91/data-{stu}"; os.makedirs(d, exist_ok=True); n = 0
        for g in have:
            p = f"{ITEMS}/items-2048-t6-{g}.npz"; n += int(len(np.load(p)["ids_off"]) - 1)
            if not os.path.exists(f"{d}/items-2048-t6-{g}.npz"): os.link(p, f"{d}/items-2048-t6-{g}.npz")
        for src, name in ((f"{SSD}/p85/t400out/throck/t400.pt", "t400.pt"), (f"{SSD}/p86/lab5a/tagger86.py", "tagger86.py")):
            if not os.path.exists(f"{d}/{name}"): os.link(src, f"{d}/{name}")
        json.dump({"title": f"p91-{stu}-data", "id": f"{own}/p91-{stu}-data", "licenses": [{"name": "CC0-1.0"}]}, open(f"{d}/dataset-metadata.json", "w"))
        epochs = round(min(1.0, CAP_WIN / (GOLD + n)), 4)
        say(f"== {stu}: data frozen — {len(have)} shards of third {third}, {n} stage-1 windows + {GOLD} gold → EPOCHS {epochs}")
        if not upload(acct, f"{own}/p91-{stu}-data", d): return False
        s.update(stage="ready", shards=have, windows=n, epochs=epochs); save(st)
    if s["stage"] == "ready":
        if left < 2.5: return False
        slug = f"p91-{stu}-s{s['k']}"; budget = round(min(10.8, left - 0.6), 2)   # predictions (~1 h) fit in 12 h
        code = header(NAME=stu, SEED=seed, EPOCHS=s["epochs"], BUDGET_H=budget, EXTRA="items-2048-t6-*.npz",
                      INIT_NAME="t400.pt") + open(f"{ROOT}/build/p91/kaggle/stu/stu.py").read()
        if push_kernel(acct, slug, "stu.py", code, [f"{own}/p91-{stu}-data", f"{own}/p84-s2-base"], [s["src"]] if s.get("src") else []):
            s.update(stage="running", slug=slug); say(f"== {stu}: pushed {own}/{slug} (budget {budget} h, from {s.get('src') or 'T400'})"); save(st)
            return True
        return False
    if s["stage"] == "running":
        stt = status(acct, f"{own}/{s['slug']}")
        if stt in ("RUNNING", "QUEUED", "?"): return True
        listing = kg(acct, "kernels", "files", f"{own}/{s['slug']}", "--page-size", "200", timeout=300)[1]
        dest = f"{SSD}/p91/runs/{s['slug']}"
        if stt == "COMPLETE" and f"{stu}-logp.npz" in listing:
            os.makedirs(dest, exist_ok=True); kg(acct, "kernels", "output", f"{own}/{s['slug']}", "-p", dest, timeout=7200)
            if os.path.exists(f"{dest}/{stu}-logp.npz"):
                ev = f"{SSD}/p85/{stu}out/{own}"; os.makedirs(ev, exist_ok=True)
                for f in (f"{stu}-logp.npz", f"{stu}.json", f"{stu}.pt", "train.log"):
                    if os.path.exists(f"{dest}/{f}"): shutil.copy(f"{dest}/{f}", ev)
                s["stage"] = "done"; say(f"== {stu} FINISHED after {s['k']} sessions → {ev}"); save(st); return False
        if stt == "COMPLETE" and f"{stu}.ckpt" in listing:
            s.update(stage="ready", src=s["slug"], k=s["k"] + 1, fails=0); say(f"== {stu}: session {s['k'] - 1} ended with a checkpoint; next queued")
        else:
            s["fails"] += 1; say(f"== {stu}: {s['slug']} {stt} without checkpoint or predictions (failure {s['fails']})")
            if s["fails"] >= 2: s["stage"] = "failed"; say(f"== {stu} FAILED twice — needs a session")
            else: s.update(stage="ready", k=s["k"] + 1)
        save(st)
    return False


# ---------------------------------------------------------------- scoring + side jobs
def diag(st):
    done = [STUDENTS[a][0] for a in "CAB" if st.get(STUDENTS[a][0], {}).get("stage") == "done"]
    tag = "-".join(done)
    if not done or st.get("diag") == tag: return
    cands = []
    for n in done: cands += [n, f"{n}+s3b", f"{n}+t400+s3b"]
    if len(done) > 1: cands += ["+".join(done) + "+s3b", "+".join(done) + "+t400+s3b"]
    out = f"{ROOT}/build/p91/diag-{tag}.json"
    env = dict(os.environ, NBOOT="2000", OUT=out, P91_AVG=",".join(c for c in cands if "+" in c))
    say(f"== diag {tag}: {cands} vs t400+s3b")
    r = subprocess.run([PY, "-u", f"{ROOT}/build/p85/diag.py", "t400+s3b", *cands], env=env, capture_output=True, text=True)
    open(f"{ROOT}/build/p91/logs/diag-{tag}.log", "w").write(r.stdout + r.stderr)
    for line in (r.stdout.splitlines()[-25:] if r.returncode == 0 else (r.stdout + r.stderr).splitlines()[-8:]):
        say("   " + line)
    say(f"== diag {tag} {'done' if r.returncode == 0 else 'FAILED'} → {out}"); st["diag"] = tag


def side_jobs(st):
    if not st.get("lab7_over") and status("B", "ionisger/p91-lab7") in ("COMPLETE", "ERROR", "CANCEL") \
            and os.path.exists(f"{ROOT}/build/p91/logs/lab7.log") and "== lab7 done" in open(f"{ROOT}/build/p91/logs/lab7.log").read():
        ok = []
        for g in B_LAB7:
            r = subprocess.run([PY, "-I", f"{ROOT}/build/p89/have_labels.py", LAB, "t400", f"{SSD}/p88/kdata/new6-episodes-{g}.json"])
            if r.returncode == 0: ok.append(g)
        st["lab7_over"] = True; st["lab7_done"] = ok; say(f"== B lab7 over: T400 complete on shards {ok}"); save(st)
    if not st.get("q4") and status("A", "throck/p90-q4-teacher") in ("COMPLETE", "ERROR"):
        dest = f"{ROOT}/build/p90/q4/out"; os.makedirs(dest, exist_ok=True)
        kg("A", "kernels", "output", "throck/p90-q4-teacher", "-p", dest, timeout=3600)
        out = glob.glob(f"{dest}/**/batch-output.jsonl", recursive=True); say(f"== q4: output fetched ({out[:1]})")
        if out:
            for args in (["build/p90/q4/q4teacher.py", "collect", out[0]], ["build/p90/p7/score.py", "check", "q4-35b"]):
                r = subprocess.run([PY, "-u", *args], cwd=ROOT, capture_output=True, text=True)
                say(f"   {' '.join(args[:2])}: rc {r.returncode} {(r.stdout + r.stderr).strip().splitlines()[-1:]}")
        st["q4"] = "fetched"; say("== q4 ready for pooling + blind judging (score.py pool q4-35b)"); save(st)
    if not st.get("dapt") and status("A", "throck/p90-dapt") in ("COMPLETE", "ERROR"):
        dest = f"{SSD}/p90/daptout"; os.makedirs(dest, exist_ok=True)
        kg("A", "kernels", "output", "throck/p90-dapt", "-p", dest, timeout=7200)
        st["dapt"] = "fetched"; say(f"== TPU DAPT output fetched → {dest}"); save(st)
    probe = "pandscar/p91-tpuprobe"
    if not st.get("tpuprobe"):
        out = kg("C", "kernels", "push", "-p", f"{ROOT}/build/p91/kaggle/tpuprobe", timeout=300)[1]
        if "successfully pushed" in out: st["tpuprobe"] = "pushed"; say("== C TPU probe pushed"); save(st)
    elif st["tpuprobe"] == "pushed" and status("C", probe) in ("COMPLETE", "ERROR"):
        dest = f"{SSD}/p91/tpuprobe"; os.makedirs(dest, exist_ok=True); kg("C", "kernels", "output", probe, "-p", dest, timeout=600)
        lines = [l for p in glob.glob(f"{dest}/*.log") for l in open(p, errors="ignore") if any(w in l for w in ("accel devices", "packages", "jax", "device type", "TFLOP", "torch_xla:"))]
        st["tpuprobe"] = "done"; say(f"== C TPU probe: {[l.strip()[-220:] for l in lines[:6]]}"); save(st)


def main():
    say("driver start (v2: all 75 shards; students per third)")
    last = 0
    while True:
        st = load()
        for acct in "ABC":
            try:
                if os.path.exists(f"{ROOT}/build/p91/hold-{acct}"): continue   # Pass 91: another job (q4-r2.sh) has this account
                if any(status(acct, k) in ("RUNNING", "QUEUED") for k in OTHER[acct]): continue
                left = quota(acct)
                if not label_step(st, acct, left): student_step(st, acct, left)
                save(st)
            except Exception as ex:
                say(f"{acct}: {type(ex).__name__}: {ex}")
        try:
            side_jobs(st); diag(st); save(st)
        except Exception as ex:
            say(f"side: {type(ex).__name__}: {ex}")
        if time.time() - last > 3600:
            say("STATUS labelled", len(st.get("labelled", [])), f"of {len(shards())}; built", len(built()), "; queue", len(label_queue(st)),
                "; labs", {a: j["slug"] for a, j in st.get("lab", {}).items()},
                "; students", {v[0]: st.get(v[0], {}).get("stage") for v in STUDENTS.values()})
            last = time.time()
        if all(st.get(v[0], {}).get("stage") in ("done", "failed") for v in STUDENTS.values()) and st.get("diag"):
            say("== driver: round 1 complete"); break
        time.sleep(600)


if __name__ == "__main__":
    main()
