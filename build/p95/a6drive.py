#!/usr/bin/env python3
"""stu6: the added-ads labels on top of the better student (PLAN 29 Dec 2026 09:00 and 2 Jan 2027). Started by hand once stu5 is judged:
    python3 -I Tools/ReaderData/detach.py build/p95/a6drive.log ~/Developer/pk-ml/bin/python -u build/p95/a6drive.py <stu4|stu5>
Needs items-2048-t6-added.npz (added_items.sh). r3drive.py's own training, upload, session and scoring code; one pass over the clean gold corpus + the added windows. → build/p95/diag-stu6.json"""
import sys
INIT = sys.argv[1]; assert INIT in ("stu4", "stu5"), "stu4 or stu5"
base = open("/Users/shashankpandya/Developer/podskipper/build/p95/r3drive.py").read().split('if __name__ == "__main__":\n    say(')[0]
for a, b in [('NAME = "stu5"', 'NAME = "stu6"'), ('/build/p95/r3-state.json"', '/build/p95/a6-state.json"'), ("WANT = REST + GOLDP", 'WANT = ["added"]'), ("'INIT_NAME=\"stu4.pt\")'", f"'INIT_NAME=\"{INIT}.pt\")'"),
             ("/p85/stu4out/*/stu4.pt", f"/p85/{INIT}out/*/{INIT}.pt"), ('(w4, "stu4.pt")', f'(w4, "{INIT}.pt")'), ("/data5-", "/data6-")]:
    assert base.count(a) == 1, (a, base.count(a)); base = base.replace(a, b)
exec(compile(base, "r3drive", "exec"))
if __name__ == "__main__":
    if "check" in sys.argv: print(NAME, WANT, STATE, CLEAN, os.path.exists(CLEAN), glob.glob(f"{SSD}/p85/{INIT}out/*/{INIT}.pt")); sys.exit()
    assert os.path.exists(f"{IT}/items-2048-t6-added.npz") and glob.glob(f"{SSD}/p85/{INIT}out/*/{INIT}.pt"), "windows or start weights missing"
    GOLD = int(len(np.load(CLEAN)["ids_off"]) - 1); say(f"added-ads student starts, from {INIT}")
    while True:
        st = load()
        try:
            if student(st): score(st); say("== stu6 complete"); break
            save(st)
        except Exception as ex: say(f"ERROR {type(ex).__name__}: {ex}")
        if st.get(NAME, {}).get("stage") == "failed": say("== stu6 FAILED"); break
        time.sleep(600)
