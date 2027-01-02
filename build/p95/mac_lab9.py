#!/usr/bin/env python3
"""31 Dec: lab9.py for the Mac (Kaggle's copy is untouched): it can stop at any episode and go on later, and holds one episode's text at a time.
SIGTERM: finishes the episode, writes what it has, exits 75. A start in a folder with parts skips the episodes already in them. Run by mac_label.py."""
import json, os, signal, subprocess, sys
SRC = "/Users/shashankpandya/Developer/podskipper/build/p95/kaggle/lab9/lab9.py"
if len(sys.argv) == 4 and sys.argv[1] == "--lines":                  # in a process of its own, so the whole batch's text leaves memory again
    with open(sys.argv[3] + ".part", "w") as f:
        for e in json.load(open(sys.argv[2])): f.write(json.dumps(e) + "\n")
    os.replace(sys.argv[3] + ".part", sys.argv[3]); sys.exit(0)
STOPPING = False
def _stop(*_):
    global STOPPING; STOPPING = True
    if "DONE" not in globals(): os._exit(75)                          # still loading: nothing to write
signal.signal(signal.SIGTERM, _stop)
class Eps:
    def __init__(self, src, s):
        self.path = f"{W}/lines-{s}.jsonl"
        if not os.path.exists(self.path): subprocess.run([sys.executable, __file__, "--lines", src, self.path], check=True)
        self.n = sum(1 for _ in open(self.path)); k = int(os.environ.get("EPS_N", "0")); self.n = min(self.n, k) if k else self.n
    def __len__(self): return self.n
    def __iter__(self):
        for i, l in enumerate(open(self.path)):
            if i >= self.n: return
            e = json.loads(l)
            if e["k"] in DONE: continue
            e["sents"] = rejoin(e["sents"]); yield e
def earlier():
    """keys every kind of part has, and how many of them S3b saw a break in"""
    ks = {k: {} for k in ("s3b", "t400s", "span")}; last = -1; fl = 0
    for k in ks:
        for p in glob.glob(f"{W}/r2-{k}-{g}-*.npz"):
            z = np.load(p); last = max(last, int(p[:-4].rsplit("-", 1)[1]))
            for x in z.files:
                ks[k][x] = bool(np.exp(z[x][:, 1:4].astype(np.float64)).sum(1).max() >= FLAG) if k == "s3b" else True
    d = set(ks["s3b"]) & set(ks["t400s"]) & set(ks["span"]); return d, last + 1, sum(ks["s3b"][x] for x in d)
s_ = open(SRC).read()
for a, b in [
    ('part = 0; n = 0; t0', 'n = 0; DONE, part, FL = earlier(); print(f"[{g}] {len(DONE)} episodes from earlier, next part {part}", flush=True); t0'),
    ('np.savez_compressed(f"{W}/r2-{k}-{g}-{part:02d}.npz", **L[k]); L[k] = {}',
     'np.savez_compressed(f"{W}/tmp-{k}.npz", **L[k]); os.replace(f"{W}/tmp-{k}.npz", f"{W}/r2-{k}-{g}-{part:02d}.npz"); L[k] = {}'),
    ('eps = json.load(open(find(f"new6-episodes-{s}.json")))[:int(os.environ.get("EPS_N", "0")) or None]', 'eps = Eps(find(f"new6-episodes-{s}.json"), s)'),
    ('    for e in eps: e["sents"] = rejoin(e["sents"])\n', ''),
    ('"done": 0, "flagged": 0}', '"done": len(DONE), "flagged": FL}'),
    ('        if n % 1500 == 0: flush()\n', '        if n % 25 == 0: torch.mps.empty_cache()\n        if n % 1500 == 0: flush()\n        if STOPPING: flush(); print(f"[{g}] {st[\'done\']} of {len(eps)} episodes, stops here for now", flush=True); sys.exit(75)\n'),
    ('    print(f"[{g}] shard {s}: {st}', '    os.path.exists(eps.path) and os.remove(eps.path)\n    print(f"[{g}] shard {s}: {st}')]:
    assert s_.count(a) == 1, a
    s_ = s_.replace(a, b)
assert len(sys.argv) == 2
exec(compile(s_, "lab9-mac", "exec"))
