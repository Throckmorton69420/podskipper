#!/usr/bin/env python3
"""Pass 91 driver — runs round 1 of the student program on Kaggle with no one watching (build/p91/PLAN.md).

Every 10 min, idempotent (state in build/p91/driver-state.json, log lines start "== " for milestones):
  * Students (name, account, seed): stu1 on C, stu2 on A, stu3 on B. A student starts when its account is free
    (no other GPU job of ours there), has ≥ 2.5 GPU h left, and the round-1 windows are ready: every stage-1 shard 0–7
    built (build/p91/r1-data.sh → SSD p91/items), or, from 19 Dec 00:30 UTC (the quota refresh), at least four shards.
    At its first push the student's data is frozen: the built items + t400.pt + tagger86.py → <owner>/p91-<stu>-data;
    EPOCHS = 200,000 windows / (75,041 gold + its stage-1 windows) — about 26 GPU h of 2×T4 at T400's 2.17 windows/s.
  * Sessions <owner>/p91-<stu>-s<k> run build/p91/kaggle/stu/stu.py (BUDGET_H = min(10.8, quota − 0.6)); session k+1
    attaches session k's output (its checkpoint). A failed session is pushed again once from the last good checkpoint.
  * A finished student's 941 eval-v9 predictions go to SSD p85/<stu>out/<owner>/ (p85cands registers them) and
    build/p85/diag.py scores every pre-registered ensemble against t400+s3b (NBOOT 2000) → build/p91/diag-<names>.json.
  * Qwen4's teacher run (throck/p90-q4-teacher): on completion, collect + the app check (build/p90/p7/score.py check);
    its disputed regions are judged in a later session. A's TPU DAPT (throck/p90-dapt): output → SSD p90/daptout.
    python3 -I Tools/ReaderData/detach.py build/p91/logs/driver.log ~/Developer/pk-ml/bin/python -u build/p91/driver.py"""
import datetime, glob, json, os, re, shutil, subprocess, time
import numpy as np

ROOT = "/Users/shashankpandya/Developer/podskipper"; SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"
KAG = "/Users/shashankpandya/Developer/pk-ml/bin/kaggle"; PY = "/Users/shashankpandya/Developer/pk-ml/bin/python"
ACCT = {"A": ("throck", "/Users/shashankpandya"), "B": ("ionisger", "/Users/shashankpandya/.kaggle-b"),
        "C": ("pandscar", "/Users/shashankpandya/.kaggle-c")}
STUDENTS = [("stu1", "C", 1), ("stu2", "A", 2), ("stu3", "B", 3)]
BLOCKERS = {"A": ["throck/p90-q4-teacher"], "B": ["ionisger/p91-lab7"], "C": ["pandscar/p91-lab7-c"]}
TARGET, GOLD = 200_000, 75_041
ITEMS = f"{SSD}/p91/items"; STATE = f"{ROOT}/build/p91/driver-state.json"; PUSH = f"{ROOT}/build/p91/kaggle/push"
REFRESH = datetime.datetime(2026, 12, 19, 0, 30, tzinfo=datetime.timezone.utc)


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
    _, out = kg(acct, "quota", timeout=120)
    m = re.search(r"^GPU\s+\S+\s+([\d.]+)h", out, re.M)
    return float(m.group(1)) if m else 0.0


def status(acct, slug):
    _, out = kg(acct, "kernels", "status", slug, timeout=120)
    for s in ("RUNNING", "QUEUED", "COMPLETE", "ERROR", "CANCEL"):
        if s in out: return s
    return "?"


def files(acct, slug):
    _, out = kg(acct, "kernels", "files", slug, "--page-size", "200", timeout=300)
    return out


def load():
    return json.load(open(STATE)) if os.path.exists(STATE) else {}


def save(st):
    json.dump(st, open(STATE + ".part", "w"), indent=1); os.replace(STATE + ".part", STATE)


def built():
    return sorted(int(re.search(r"t6-(\d+)\.npz$", p).group(1)) for p in glob.glob(f"{ITEMS}/items-2048-t6-*.npz"))


def data_ready():
    b = built()
    if all(g in b for g in range(8)): return True
    return datetime.datetime.now(datetime.timezone.utc) >= REFRESH and len(b) >= 4


def free(acct):
    return all(status(acct, k) not in ("RUNNING", "QUEUED") for k in BLOCKERS[acct])


def upload(acct, ident, folder):
    """create (or version) a dataset and wait until Kaggle says ready"""
    rc, out = kg(acct, "datasets", "create", "-p", folder, timeout=7200)
    if rc != 0 and "already" in out.lower():
        rc, out = kg(acct, "datasets", "version", "-p", folder, "-m", "update", timeout=7200)
    say(f"upload {ident}: {out.splitlines()[-1] if out else rc}")
    for _ in range(120):
        if "ready" in kg(acct, "datasets", "status", ident, timeout=120)[1]: return True
        time.sleep(60)
    return False


def ensure_s2base(acct):
    """account C has no p84-s2-base yet (gold corpus + bench.json + tagger.py)"""
    own = ACCT[acct][0]
    if acct != "C" or "ready" in kg(acct, "datasets", "status", f"{own}/p84-s2-base", timeout=120)[1]: return True
    d = f"{SSD}/p91/s2base-{own}"; os.makedirs(d, exist_ok=True)
    for f in ("items-2048-student.npz", "bench.json", "tagger.py"):
        if not os.path.exists(f"{d}/{f}"): os.link(f"{SSD}/p84/s2base-throck/{f}", f"{d}/{f}")
    json.dump({"title": "p84-s2-base", "id": f"{own}/p84-s2-base", "licenses": [{"name": "CC0-1.0"}]}, open(f"{d}/dataset-metadata.json", "w"))
    return upload(acct, f"{own}/p84-s2-base", d)


def freeze(stu, acct):
    own = ACCT[acct][0]; d = f"{SSD}/p91/data-{stu}"; os.makedirs(d, exist_ok=True)
    shards = built(); n = 0
    for g in shards:
        p = f"{ITEMS}/items-2048-t6-{g}.npz"
        n += int(len(np.load(p)["ids_off"]) - 1)
        if not os.path.exists(f"{d}/items-2048-t6-{g}.npz"): os.link(p, f"{d}/items-2048-t6-{g}.npz")
    for src, name in ((f"{SSD}/p85/t400out/throck/t400.pt", "t400.pt"), (f"{SSD}/p86/lab5a/tagger86.py", "tagger86.py")):
        if not os.path.exists(f"{d}/{name}"): os.link(src, f"{d}/{name}")
    json.dump({"title": f"p91-{stu}-data", "id": f"{own}/p91-{stu}-data", "licenses": [{"name": "CC0-1.0"}]}, open(f"{d}/dataset-metadata.json", "w"))
    epochs = round(TARGET / (GOLD + n), 4)
    say(f"== {stu}: data frozen — shards {shards}, {n} stage-1 windows + {GOLD} gold → EPOCHS {epochs}")
    return d, shards, n, epochs


def push(stu, acct, seed, s):
    own = ACCT[acct][0]; k = s["k"]; slug = f"p91-{stu}-s{k}"
    left = quota(acct)
    if left < 2.5: return None
    budget = round(min(10.8, left - 0.6), 2)          # predictions (~1 h) must fit inside the 12 h session
    d = f"{PUSH}/{slug}"; os.makedirs(d, exist_ok=True)
    hdr = "".join(f"import os; os.environ.setdefault({k_!r}, {v!r})\n" for k_, v in
                  (("NAME", stu), ("SEED", str(seed)), ("EPOCHS", str(s["epochs"])), ("BUDGET_H", str(budget)),
                   ("EXTRA", "items-2048-t6-*.npz"), ("INIT_NAME", "t400.pt")))
    open(f"{d}/stu.py", "w").write(hdr + open(f"{ROOT}/build/p91/kaggle/stu/stu.py").read())
    meta = {"id": f"{own}/{slug}", "title": slug, "code_file": "stu.py", "language": "python", "kernel_type": "script",
            "is_private": "true", "enable_gpu": "true", "enable_tpu": "false", "enable_internet": "true",
            "machine_shape": "NvidiaTeslaT4", "dataset_sources": [f"{own}/p91-{stu}-data", f"{own}/p84-s2-base"],
            "competition_sources": [], "kernel_sources": [f"{own}/{s['src']}"] if s.get("src") else []}
    json.dump(meta, open(f"{d}/kernel-metadata.json", "w"))
    rc, out = kg(acct, "kernels", "push", "-p", d, timeout=600)
    if "successfully pushed" not in out:
        say(f"{stu}: push {slug} refused: {out.splitlines()[-1] if out else rc}"); return None
    say(f"== {stu}: pushed {own}/{slug} (budget {budget} h, quota left {left} h, resumes from {s.get('src') or 'T400'})")
    return slug


def diag(st):
    done = [n for n, *_ in STUDENTS if st.get(n, {}).get("stage") == "done"]
    if not done: return
    tag = "-".join(done)
    if st.get("diag") == tag: return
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
    say(f"== diag {tag} {'done' if r.returncode == 0 else 'FAILED'} → {out}")
    st["diag"] = tag


def student(st, stu, acct, seed):
    s = st.setdefault(stu, {"stage": "wait", "k": 1, "fails": 0})
    own = ACCT[acct][0]
    if s["stage"] in ("done", "failed"): return
    if s["stage"] == "wait":
        if not (data_ready() and free(acct) and quota(acct) >= 2.5): return
        if not ensure_s2base(acct): say(f"{stu}: p84-s2-base upload not ready"); return
        d, shards, n, epochs = freeze(stu, acct)
        if not upload(acct, f"{own}/p91-{stu}-data", d): say(f"{stu}: data upload not ready yet"); return
        s.update(stage="ready", shards=shards, windows=n, epochs=epochs); save(st)
    if s["stage"] == "ready":
        slug = push(stu, acct, seed, s)
        if slug: s.update(stage="running", slug=slug, pushed=time.time()); save(st)
        return
    if s["stage"] == "running":
        stt = status(acct, f"{own}/{s['slug']}")
        if stt in ("RUNNING", "QUEUED", "?"): return
        listing = files(acct, f"{own}/{s['slug']}")
        dest = f"{SSD}/p91/runs/{s['slug']}"
        if stt == "COMPLETE" and f"{stu}-logp.npz" in listing:
            os.makedirs(dest, exist_ok=True); kg(acct, "kernels", "output", f"{own}/{s['slug']}", "-p", dest, timeout=7200)
            if os.path.exists(f"{dest}/{stu}-logp.npz"):
                ev = f"{SSD}/p85/{stu}out/{own}"; os.makedirs(ev, exist_ok=True)
                for f in (f"{stu}-logp.npz", f"{stu}.json", f"{stu}.pt", "train.log"):
                    if os.path.exists(f"{dest}/{f}"): shutil.copy(f"{dest}/{f}", ev)
                s["stage"] = "done"; say(f"== {stu} FINISHED after {s['k']} sessions → {ev}"); save(st); return
        if stt == "COMPLETE" and f"{stu}.ckpt" in listing:
            s.update(stage="ready", src=s["slug"], k=s["k"] + 1, fails=0); say(f"== {stu}: session {s['k'] - 1} done (checkpoint); next session queued")
        else:
            s["fails"] += 1
            say(f"== {stu}: session {s['slug']} {stt} without a checkpoint or predictions (failure {s['fails']})")
            if s["fails"] >= 2: s["stage"] = "failed"; say(f"== {stu} FAILED twice — left for the next session")
            else: s.update(stage="ready", k=s["k"] + 1)          # same source checkpoint, fresh slug
        save(st)


def side_jobs(st):
    if not st.get("q4") and status("A", "throck/p90-q4-teacher") in ("COMPLETE", "ERROR"):
        dest = f"{ROOT}/build/p90/q4/out"; os.makedirs(dest, exist_ok=True)
        kg("A", "kernels", "output", "throck/p90-q4-teacher", "-p", dest, timeout=3600)
        out = glob.glob(f"{dest}/**/batch-output.jsonl", recursive=True)
        say(f"== q4: output fetched ({out[:1]})")
        if out:
            for args in (["build/p90/q4/q4teacher.py", "collect", out[0]], ["build/p90/p7/score.py", "check", "q4-35b"]):
                r = subprocess.run([PY, "-u", *args], cwd=ROOT, capture_output=True, text=True)
                say(f"   {' '.join(args[:2])}: rc {r.returncode} {(r.stdout + r.stderr).strip().splitlines()[-1:] }")
        st["q4"] = "fetched"; say("== q4 ready for pooling + blind judging (score.py pool q4-35b)"); save(st)
    if not st.get("dapt") and status("A", "throck/p90-dapt") in ("COMPLETE", "ERROR"):
        dest = f"{SSD}/p90/daptout"; os.makedirs(dest, exist_ok=True)
        kg("A", "kernels", "output", "throck/p90-dapt", "-p", dest, timeout=7200)
        st["dapt"] = "fetched"; say(f"== TPU DAPT output fetched → {dest}"); save(st)
    # Does account C get a TPU v5e-8? (A queues for hours, B gets the CPU image.) Pushed once C may run notebooks.
    probe = "pandscar/p91-tpuprobe"
    if not st.get("tpuprobe"):
        rc, out = kg("C", "kernels", "push", "-p", f"{ROOT}/build/p91/kaggle/tpuprobe", timeout=300)
        if "successfully pushed" in out: st["tpuprobe"] = "pushed"; say("== C TPU probe pushed"); save(st)
    elif st["tpuprobe"] == "pushed":
        stt = status("C", probe)
        if stt in ("COMPLETE", "ERROR"):
            dest = f"{SSD}/p91/tpuprobe"; os.makedirs(dest, exist_ok=True); kg("C", "kernels", "output", probe, "-p", dest, timeout=600)
            lines = [l for p in glob.glob(f"{dest}/*.log") for l in open(p, errors="ignore") if "device type" in l or "TFLOP" in l]
            st["tpuprobe"] = stt; say(f"== C TPU probe {stt}: {[l.strip()[-160:] for l in lines[:2]]}"); save(st)


def main():
    say("driver start", {n: a for n, a, _ in STUDENTS})
    last = 0
    while True:
        st = load()
        try:
            for stu, acct, seed in STUDENTS:
                try:
                    student(st, stu, acct, seed)
                except Exception as ex:
                    say(f"{stu}: {type(ex).__name__}: {ex}")
            side_jobs(st); diag(st); save(st)
        except Exception as ex:
            say(f"loop: {type(ex).__name__}: {ex}")
        if time.time() - last > 3600:
            say("STATUS built shards", built(), {n: (st.get(n, {}).get("stage"), st.get(n, {}).get("slug")) for n, *_ in STUDENTS})
            last = time.time()
        if all(st.get(n, {}).get("stage") in ("done", "failed") for n, *_ in STUDENTS) and st.get("diag"):
            say("== driver: round 1 complete"); break
        time.sleep(600)


if __name__ == "__main__":
    main()
