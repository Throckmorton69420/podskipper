import json, glob, collections, sys, os, statistics
sys.path.insert(0, "Tools/DetectionLab")
os.environ.update(HOLD_TEST="1", HOLD_MULTIGENRE="1")
import reader_distill as rd
D = os.path.expanduser("~/Developer/pk-data/sporc66")
files = sorted(glob.glob(f"{D}/episodes*.json"))
os.environ["EXTERNAL"] = ",".join(files)
eps = rd.external_episodes()
shows = collections.Counter(rd.show_key(e["show"]) for e in eps)
genres = collections.Counter(e.get("genre") for e in eps)
n = [len(e["sents"]) for e in eps]
dur = [e["sents"][-1]["end"] / 60 for e in eps if e["sents"]]
print("episodes", len(eps), "shows", len(shows), "median sents", statistics.median(n), "median min", round(statistics.median(dur), 1))
print("genres", genres.most_common(20))
print("eps/show quantiles", [sorted(shows.values())[int(q * (len(shows) - 1))] for q in (0.5, 0.9, 0.99, 1)])
for p in ["build/p67/multigenre-test.json", "build/p68/multigenre-clean.json"]:
    b = json.load(open(p)); print(p, len(b["episodes"]), collections.Counter(e["guid"].split(":")[0] for e in b["episodes"]))
