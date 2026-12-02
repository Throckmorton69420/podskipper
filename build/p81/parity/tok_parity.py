import json, sys, subprocess, os, time
sys.path.insert(0, "Tools/ReaderData")
import multigenre_bench as MB
from transformers import AutoTokenizer
tok = AutoTokenizer.from_pretrained("jhu-clsp/ettin-encoder-68m")
texts = []
for p in ["build/p68/multigenre-clean-episodes.json", "build/p67/multigenre-episodes.json"]:
    for e in MB.load(p):
        texts += [s["text"] for s in e["sents"]]
# plus odd cases
texts += ["", " ", "Hello  world, it's 2024!  \n ok", "Café naïve résumé — “quotes” ’s", "日本語のテキスト", "emoji 🎉🔥 ok",
          "tabs\tand\nnewlines", "[MASK] token", "<|endoftext|> eot", "x" * 300, "   leading", "trailing   "]
D = "build/p81/parity"
json.dump(texts, open(f"{D}/texts.json", "w"))
t = time.time(); py = tok(texts, add_special_tokens=False)["input_ids"]; print("python", round(time.time() - t, 1), "s")
env = dict(os.environ, LAB_TAGGER="/Volumes/Samsung PSSD T9 Media/PodSkipper/p81/export-s1b/TaggerWeights.bin",
           LAB_TOKDUMP=f"{D}/texts.json", LAB_TOKOUT=f"{D}/swift-ids.json")
tx = "build/p75/mgrows/" + sorted(f for f in os.listdir("build/p75/mgrows") if f.endswith(".tx.json"))[0]
r = subprocess.run(["build/p81/bin/lab-segments-dev", tx, "", "", ""], env=env, capture_output=True, text=True)
print(r.stdout.strip(), r.stderr[-300:])
sw = json.load(open(f"{D}/swift-ids.json"))
bad = [(i, texts[i], py[i], sw[i]) for i in range(len(texts)) if py[i] != sw[i]]
print(f"{len(texts)} texts, {len(bad)} mismatches")
for b in bad[:8]: print(repr(b[1][:80]), b[2][:20], b[3][:20])
