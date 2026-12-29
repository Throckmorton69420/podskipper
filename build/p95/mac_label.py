#!/usr/bin/env python3
"""29 Dec: the Mac's GPU labels full-size batches (lab9.py, one GPU, 2.6 s an episode, about 4.4 h a batch) while Kaggle's weekly hours are used up; its labels
match Kaggle's (build/p97/parity.py: every span the same, scores within 0.02). From the last full-size batch down; r3drive.py skips the one claimed in mac-claim.json.
`touch build/p91/hold-mac` pauses it within 10 s (UI tests, timings); removing the file lets it go on. Ends when none is left.
    python3 -I Tools/ReaderData/detach.py build/p95/mac_label.log ~/Developer/pk-ml/bin/python -u build/p95/mac_label.py"""
import json, os, shutil, signal, subprocess, sys, time
ROOT = "/Users/shashankpandya/Developer/podskipper"
exec(compile(open(f"{ROOT}/build/p95/r3drive.py").read().rsplit('if __name__ == "__main__":', 1)[0], "r3drive", "exec"))
KIN = f"{SSD}/p97/mac-kin"; HOLD = f"{ROOT}/build/p91/hold-mac"; CLAIM = f"{ROOT}/build/p95/mac-claim.json"; bad = 0
while True:
    taken = {g for j in load().get("labs", {}).values() if j["s"] == "running" for g in j["shards"]}
    left = [g for g in REST if g < 75 and g not in done_shards() and g not in taken]
    if not left: say("== mac labels: none left"); break
    g = left[-1]; d = f"{LABDIR}/M-mac-{g}"; shutil.rmtree(d, ignore_errors=True); os.makedirs(d)
    link = f"{KIN}/new6-episodes-{g}.json"
    if not os.path.lexists(link): os.symlink(f"{SSD}/p88/kdata/new6-episodes-{g}.json", link)
    say(f"== mac labels: batch {g} starts, {len(left)} full-size ones left"); t = time.time()
    p = subprocess.Popen([sys.executable, "-u", f"{ROOT}/build/p95/kaggle/lab9/lab9.py", "0"], cwd=d, start_new_session=True, stdout=open(f"{d}/log", "w"), stderr=subprocess.STDOUT,
                         env=dict(os.environ, KIN=KIN, KW=d, NGPU="1", SHARDS=str(g), STOP_H="60"))
    json.dump({"pid": os.getpid(), "shard": g, "child": p.pid}, open(CLAIM, "w")); held = False
    while p.poll() is None:
        want = os.path.exists(HOLD)
        if want != held: os.killpg(p.pid, signal.SIGSTOP if want else signal.SIGCONT); held = want; say("paused" if want else "goes on")
        time.sleep(10)
    if g in done_shards(): bad = 0; say(f"== mac labels: batch {g} done in {(time.time() - t) / 3600:.1f} h")
    else:
        bad += 1; say(f"ERROR mac labels: batch {g} ended with {p.returncode}: {open(f'{d}/log').read()[-300:]}")
        if bad >= 3: say("== mac labels FAILED three times"); break
