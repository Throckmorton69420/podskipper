#!/usr/bin/env python3
"""The Mac's GPU labels full-size batches (mac_lab9.py, about 2.4 s an episode, 3.9 h a batch) while Kaggle's weekly hours are used up; its labels match Kaggle's
(build/p97/parity.py). From the last full-size batch down; r3drive.py skips the one claimed in mac-claim.json.
31 Dec (the user: "my macbook is being pretty slow"): it runs only while nobody uses the Mac. No key, pointer or remote input for AWAY s: it starts; any input: it writes
what it has and quits, so its 4.6 GB are free again (paused in place it kept 7 GB). It goes on from there the next time. `touch build/p91/hold-mac` does the same (UI tests, timings).
31 Dec, later: BetterDisplay was the bigger load and the user closed it: "resume the labeling ... that takes priority". While build/p91/label-always exists it runs whether or not
the Mac is in use; without that file the rule above holds.
    python3 -I Tools/ReaderData/detach.py build/p95/mac_label.log ~/Developer/pk-ml/bin/python -u build/p95/mac_label.py"""
import glob, json, os, re, shutil, signal, subprocess, sys, time
ROOT = "/Users/shashankpandya/Developer/podskipper"
exec(compile(open(f"{ROOT}/build/p95/r3drive.py").read().rsplit('if __name__ == "__main__":', 1)[0], "r3drive", "exec"))
KIN = f"{SSD}/p97/mac-kin"; HOLD = f"{ROOT}/build/p91/hold-mac"; CLAIM = f"{ROOT}/build/p95/mac-claim.json"; bad = 0; AWAY = float(os.environ.get("AWAY", "600"))


ALWAYS = f"{ROOT}/build/p91/label-always"


def idle():
    """seconds since the last input; 0 when it can't be read"""
    try: return int(re.search(r'"HIDIdleTime" = (\d+)', subprocess.run(["ioreg", "-c", "IOHIDSystem", "-r", "-k", "HIDIdleTime", "-d", "1"], capture_output=True, text=True, timeout=20).stdout)[1]) / 1e9
    except Exception: return 0.0


def wait_away():
    told = False
    while os.path.exists(HOLD) or (idle() < AWAY and not os.path.exists(ALWAYS)):
        if not told: say("waits until the Mac is free"); told = True
        time.sleep(15)


def stop(p):
    p.send_signal(signal.SIGTERM)
    try: p.wait(60)
    except subprocess.TimeoutExpired: p.kill(); p.wait()


if __name__ == "__main__":
    json.dump({"pid": os.getpid(), "shard": -1, "child": 0}, open(CLAIM, "w"))
    def pick():
        taken = {g for j in load().get("labs", {}).values() if j["s"] == "running" for g in j["shards"]}
        left = [g for g in REST if g < 75 and g not in done_shards() and g not in taken]
        return left, [g for g in left if glob.glob(f"{LABDIR}/M-mac-{g}/r2-span-*.npz")]     # one begun earlier comes first
    while True:
        left, part = pick()
        json.dump({"pid": os.getpid(), "shard": part[-1] if part else -1, "child": 0}, open(CLAIM, "w"))   # Kaggle may take what isn't begun
        if left: wait_away(); left, part = pick()
        if not left: say("== mac labels: none left"); break
        g = (part or left)[-1]; d = f"{LABDIR}/M-mac-{g}"
        if not os.path.ismount("/Volumes/Samsung PSSD T9 Media"): say("ERROR mac labels: the SSD isn't there"); time.sleep(600); continue
        os.makedirs(d, exist_ok=True); link = f"{KIN}/new6-episodes-{g}.json"
        if not os.path.lexists(link): os.symlink(f"{SSD}/p88/kdata/new6-episodes-{g}.json", link)
        say(f"batch {g} {'goes on' if g in part else 'starts'}, {len(left)} full-size ones left"); t = time.time()
        p = subprocess.Popen([sys.executable, "-u", f"{ROOT}/build/p95/mac_lab9.py", "0"], cwd=d, start_new_session=True, stdout=open(f"{d}/log", "a"), stderr=subprocess.STDOUT,
                             env=dict(os.environ, KIN=KIN, KW=d, NGPU="1", SHARDS=str(g), STOP_H="60"))
        json.dump({"pid": os.getpid(), "shard": g, "child": p.pid}, open(CLAIM, "w")); gave = False
        signal.signal(signal.SIGTERM, lambda *_: (stop(p), sys.exit(0)))      # never leaves its labeller behind
        while p.poll() is None:
            if os.path.exists(HOLD) or (idle() < 30 and not os.path.exists(ALWAYS)): gave = True; stop(p); break
            time.sleep(5)
        last = open(f"{d}/log").read().strip().split("\n")[-1][:160]
        if g in done_shards(): bad = 0; say(f"== mac labels: batch {g} done, {len(left) - 1} full-size ones left")
        elif gave: bad = 0; say(f"{'held' if os.path.exists(HOLD) else 'the Mac is in use'}: stopped after {(time.time() - t) / 60:.0f} min: {last}")
        else:
            bad += 1; say(f"ERROR mac labels: batch {g} ended with {p.returncode}: {last}"); time.sleep(60)
            if bad >= 3: say("== mac labels FAILED three times"); break
