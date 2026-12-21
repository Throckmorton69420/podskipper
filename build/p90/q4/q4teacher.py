#!/usr/bin/env python3
"""Pass 90: Qwen4-35B-A3B (Qwen, released Dec 2026; 35B MoE, 3B active, + 20B n-gram table) as a TEACHER candidate,
measured on the P7 instrument (the 160 show-stratified eval-v9 episodes, build/p90/p7/subset.json) before it labels
anything. It cannot run on the phone, so it is not a P7 generalist; it can only matter as a labeller.

    q4teacher.py batch            → build/p90/q4/batch-input.jsonl (Pass 66 why-first prompt + JSON schema, 400-line
                                    windows, 20 overlap; the request every earlier large teacher got)
    q4teacher.py collect <out>    → build/p90/p7/reads/q4-35b/<guid>.json (the generalists' record form), then
                                    score.py check/pool/report q4-35b as for any generalist

Decision rule (written 15 Dec 2026 before any number): on the 160 episodes, all regions judged, with eval-v9 cost
(heard + 2×show cut, s/h), show-cluster bootstrap:
  - Q4 ALONE beats the T400+S3b pair (Δcost CI upper < 0) → it becomes the P5 labeller (with the pair as a check);
  - else Q4 fused with the pair beats the pair (Δcost CI upper < 0) → the fusion labels. The fusion is fixed in
    build/p90/q4/fuse.py (18:10, still before any answer; it replaces a looser first wording): +log 4 on the pair's ad
    log-probability inside Q4's ad spans, decoded and cross-fitted like any Reader, its new regions judged first;
  - else it labels nothing, and the reason is recorded. Thinking stays off (a 2,048-token answer budget; Pass 66).
"""
import json, os, sys

ROOT = "/Users/shashankpandya/Developer/podskipper"
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(ROOT, "Scripts"))
import distill_reader as D  # noqa: E402

SUBSET = os.path.join(ROOT, "build", "p90", "p7", "subset.json")
NAME = os.environ.get("Q4_NAME", "q4-35b")   # Pass 92: Q4_NAME=q4think for the thinking-on rematch
WINDOW, OVERLAP, MAX_TOKENS = 400, 20, 2048


def episodes():
    return json.load(open(SUBSET))["episodes"]


def lines(e):
    return [(l["text"], l["start"], l["end"]) for l in e["transcript"]]


def batch():
    out = os.path.join(HERE, "batch-input.jsonl"); n = 0
    with open(out, "w") as f:
        for e in episodes():
            L = lines(e)
            for w in D.windows(len(L), WINDOW, OVERLAP):
                body = D.request_body("teacher", MAX_TOKENS, D.user_prompt(e, L, w), "why-first")
                f.write(json.dumps({"custom_id": f"{e['guid']}|{w[0]}|{w[1]}", "method": "POST",
                                    "url": "/v1/chat/completions", "body": body}) + "\n"); n += 1
    print(f"{n} windows over {len(episodes())} episodes → {out}")


def collect(results):
    by = {}
    for row in open(results):
        row = json.loads(row)
        guid, a, b = row["custom_id"].rsplit("|", 2)
        text = (((row.get("response") or {}).get("body") or {}).get("choices") or [{}])[0].get("message", {}).get("content")
        by.setdefault(guid, []).append(((int(a), int(b)), text))
    out = os.path.join(ROOT, "build", "p90", "p7", "reads", NAME); os.makedirs(out, exist_ok=True)
    ident = {"teacher": NAME, "model": "unsloth/Qwen4-35B-A3B-GGUF UD-Q4_K_XL", "variant": "why-first",
             "window": WINDOW, "overlap": OVERLAP, "engine": "llama.cpp", "thinking": NAME == "q4think"}
    json.dump(ident, open(os.path.join(out, "teacher.json"), "w"), indent=1)
    eps = {e["guid"]: (i, e) for i, e in enumerate(episodes())}; missing = 0
    for guid, (i, e) in eps.items():
        answers = sorted(by.get(guid, []))
        L = lines(e); want = len(D.windows(len(L), WINDOW, OVERLAP))
        if len(answers) < want:
            missing += 1; continue
        found, kept = [], []
        for w, text in answers:
            kept.append({"first": w[0], "last": w[1] - 1, "text": text})
            found += D.found_entries(D.parse(text), w, L)
        rec = {"variant": "why-first", "budget": WINDOW, "cap": MAX_TOKENS, "parts": len(kept), "found": D.merge(found),
               "answers": kept, "guid": guid, "show": e["show"], "index": i, "teacher": ident}
        json.dump(rec, open(os.path.join(out, guid.replace("/", "_") + ".json"), "w"))
    print(f"{len(eps) - missing} episodes collected, {missing} incomplete")


if __name__ == "__main__":
    {"batch": lambda: batch(), "collect": lambda: collect(sys.argv[2])}[sys.argv[1]]()
