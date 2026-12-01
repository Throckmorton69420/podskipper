#!/usr/bin/env python3
"""Pass 79: his "Not an ad" verdicts in build/phone-1029/results.json (71 phone episodes, eval-only) split by the
rejected cut's own words with the app's PromoCues lexicon (keyword_fp.py): keyword-only / selling / no-cue, with
seconds, counts by finder and the trigger words. Prints counts and words only — never transcript text."""
import collections, json, sys
sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p79")
from keyword_fp import selling, triggers  # noqa: E402


def main():
    r = json.load(open("/Users/shashankpandya/Developer/podskipper/build/phone-1029/results.json"))
    cls_n, cls_s, words, by_kind = collections.Counter(), collections.Counter(), collections.Counter(), collections.Counter()
    verdicts = collections.Counter()
    for e in r["episodes"]:
        lines = e.get("transcript") or []
        for s in e.get("segments") or []:
            verdicts[s.get("verdict", "")] += 1
            if s.get("verdict") != "notAnAd":
                continue
            a, b = s["start"], s["end"]
            text = " ".join(l["text"] for l in lines if l["end"] > a and l["start"] < b)
            c = "selling" if selling(text) else ("keyword-only" if triggers(text) else "no-cue")
            cls_n[c] += 1; cls_s[c] += b - a; by_kind[(c, s.get("kind"))] += 1
            if c == "keyword-only":
                for w in triggers(text):
                    words[w] += 1
    out = {"verdicts": dict(verdicts), "rejected cuts": dict(cls_n), "rejected seconds": {k: round(v, 1) for k, v in cls_s.items()},
           "by class/kind": {f"{c}/{k}": n for (c, k), n in by_kind.items()}, "keyword-only trigger words": words.most_common(15)}
    json.dump(out, sys.stdout, indent=1); print()


if __name__ == "__main__":
    main()
