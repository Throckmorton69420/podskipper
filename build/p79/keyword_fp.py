#!/usr/bin/env python3
"""Pass 79: where a detector's show cuts come from — false-positive show seconds (cuts of kind ad / crossPromo over
sentences labelled C, the same definition as clinical.mg_scope's "show s cut") split by what the cut's own words hold,
with the app's lexicon (Models/DetectionTypes.swift PromoCues, mirrored here):
  false-alarm/*  the cut overlaps no labelled promo at all; spill/* it does (its show seconds are edge error)
  keyword-only   promo words (sponsor, tour, movie, ...) and no selling wording  → the keyword false alarm
  selling        selling wording (a web address, a code, "brought to you by")    → mostly boundary spill around a real ad
  no-cue         neither
Prints counts, seconds and trigger words only — never transcript text.

    keyword_fp.py <bench-episodes.json> name=<cuts.json> [name=<cuts.json> ...]   → JSON on stdout"""
import collections, json, re, sys

SOFT = ["sponsor", "sponsors", "sponsorship", "advertiser", "advertisers", "tour", "touring", "tickets", "ticket",
        "patreon", "merch", "trailer", "movie", "film", "theaters", "theatres", "netflix", "hbo", "hulu",
        "podcast", "subscribe", "download", "app", "deal", "discount", "offer", "brand", "product", "products",
        "shop", "store", "special", "album", "book", "membership", "bonus", "premiere", "streaming", "giveaway",
        "free", "promo", "code", "link", "website", "support"]
SELLING = ["dot com", "dot co", ".com", ".co/", ".net", ".org", ".io", ".fm", ".tv", "promo code", "use code",
           "use the code", "code at checkout", "brought to you by", "sponsored by", "supported by", "presented by",
           "percent off", "% off", "free trial", "sign up at", "go to ", "slash ", "visit ", "link in the",
           "tickets at", "on sale now", "limited time", "first month", "terms apply", "available now on",
           "available wherever", "download it", "download the app", "check them out at", "head to "]
WORD = re.compile(r"[a-z0-9']+")


def triggers(text):
    present = set(WORD.findall(text.lower()))
    return [w for w in SOFT if w in present]


def selling(text):
    t = text.lower()
    return any(s in t for s in SELLING)


def analyse(eps, cuts_by):
    out = {f"{scope}/{k}": [0, 0.0] for scope in ("false-alarm", "spill") for k in ("keyword-only", "selling", "no-cue")}
    words = collections.Counter()
    total = 0.0
    for e in eps:
        for c in cuts_by.get(e["guid"], []):
            a, b, kind = c[0], c[1], c[2]
            if kind not in ("ad", "crossPromo"):
                continue
            show, real, text = 0.0, 0.0, []
            for s, l in zip(e["sents"], e["labels"]):
                ov = max(0.0, min(b, s["end"]) - max(a, s["start"]))
                if ov <= 0:
                    continue
                text.append(s["text"])
                if l == "C":
                    show += ov
                elif l is not None:
                    real += ov
            if show <= 0:
                continue
            total += show
            t = " ".join(text)
            cls = ("spill/" if real > 0 else "false-alarm/") + (
                "selling" if selling(t) else ("keyword-only" if triggers(t) else "no-cue"))
            out[cls][0] += 1; out[cls][1] += show
            if cls.endswith("keyword-only"):
                for w in triggers(t):
                    words[w] += show
    return {"show s cut (ad+cross)": round(total, 1),
            **{k: {"cuts": n, "show s": round(s, 1), "share": round(s / total, 3) if total else 0} for k, (n, s) in out.items()},
            "keyword-only top words (show s)": [[w, round(s, 1)] for w, s in words.most_common(12)]}


def main():
    eps = json.load(open(sys.argv[1]))
    res = {}
    for spec in sys.argv[2:]:
        name, path = spec.split("=", 1)
        res[name] = analyse(eps, json.load(open(path)))
    json.dump(res, sys.stdout, indent=1)
    print()


if __name__ == "__main__":
    main()
