"""Repair SPoRC lines: turn_sentences() starts a new line at every diarised turn, so a speaker-label flip breaks sentences ("I" / "suppose."). Join a line to the
next while it has no sentence end, the gap is < 2 s and the result stays ≤ 45 words; then break any line > 45 words at commas (or every 25 words).
rejoin(sents) → new sents with "src" = original line numbers. CLI: rejoin.py <in.json> <out.json>"""
import json, re, sys
import numpy as np
END = re.compile(r"[.!?…][\"'”’)\]*]*\s*$"); GLUE = re.compile(r"^\s*(['’][a-z]|[.,!?;:…%)]|-\w)")
def split_long(s, cap=45):
    w = s["text"].split()
    if len(w) <= cap: return [s]
    parts, cur = [], []
    for x in w:
        cur.append(x)
        if (len(cur) >= 12 and x.endswith((",", ";", ":"))) or len(cur) >= 25: parts.append(cur); cur = []
    if cur: (parts.append(cur) if len(cur) >= 4 or not parts else parts[-1].extend(cur))
    n = sum(len(" ".join(p)) for p in parts); a = s["start"]; d = s["end"] - s["start"]; out = []
    for p in parts:
        b = a + d * len(" ".join(p)) / n; out.append(dict(s, text=" ".join(p), start=round(a, 2), end=round(b, 2))); a = b
    return out
def rejoin(sents, cap=45, gap=2.0):
    out, cur = [], None
    for i, s in enumerate(sents):
        t = s["text"].strip()
        if not t: continue
        if cur and not END.search(cur["text"]) and s["start"] - cur["end"] < gap and len(cur["text"].split()) + len(t.split()) <= cap:
            cur["text"] += ("" if GLUE.match(t) else " ") + t; cur["end"] = max(cur["end"], s["end"]); cur["src"].append(i)
        elif cur and re.fullmatch(r"[^\w]+", t) and s["start"] - cur["end"] < gap: cur["text"] += t if GLUE.match(t) else " " + t; cur["end"] = max(cur["end"], s["end"]); cur["src"].append(i)
        else:
            if cur: out += split_long(cur)
            cur = {"text": t, "start": s["start"], "end": s["end"], "src": [i]}
    if cur: out += split_long(cur)
    return out
if __name__ == "__main__":
    E = json.load(open(sys.argv[1])); st = lambda x: np.round([np.mean([not END.search(s["text"]) for s in x]), np.mean([len(s["text"].split()) for s in x]), np.mean([len(s["text"].split()) <= 2 for s in x])], 3)
    a, b = [], []
    for e in E: a.append(st(e["sents"])); e["sents"] = rejoin(e["sents"]); b.append(st(e["sents"]))
    json.dump(E, open(sys.argv[2], "w")); print("unpunctuated, words/line, ≤2 words: before", np.mean(a, 0).round(3), "after", np.mean(b, 0).round(3), "| lines", sum(len(e["sents"]) for e in E))
