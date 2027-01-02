"""The app's own sentence splitter (SegmentDetector.sentences(from:)), in Python: at . ? ! from the second word on, and at a pause over 1.2 s."""
def app_sentences(segments):
    out = []
    for g in segments:
        W = g.get("words") or []
        if not W:
            t = g["text"].strip()
            if t: out.append(dict(text=t, start=g["start"], end=g["end"]))
            continue
        cur = []
        def flush():
            if cur: out.append(dict(text=" ".join(w["text"] for w in cur).replace(" ,", ","), start=cur[0]["start"], end=cur[-1]["end"])); cur.clear()
        for w in W:
            if cur and w["start"] - cur[-1]["end"] > 1.2: flush()
            cur.append(w)
            if w["text"] and w["text"][-1] in ".?!" and len(cur) >= 2: flush()
        flush()
    return sorted(out, key=lambda s: s["start"])
def unmatched(segments, rows):
    """share of the app's sentences for which the lab finds no row at the same start (SegmentDetector.readSentences: then 'show')"""
    K = {round(r["start"] * 100) for r in rows}; A = app_sentences(segments)
    return sum(not ({round(a["start"] * 100) + d for d in (-1, 0, 1)} & K) for a in A), len(A)
