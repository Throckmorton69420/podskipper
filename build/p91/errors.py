#!/usr/bin/env python3
"""Pass 91 rethink — where the shipped pair's remaining eval-v9 cost comes from (no new model, no new labels).

For each episode, eval-v9 labels (A ad · C show · S plug, neutral · None unscored) are turned into labelled runs, and the
pair's cuts (Swift detector, v83b span decoder, t400+s3b, b = the cross-fitted pick 0.25) are compared run by run:

  heard seconds (A not cut), split into
    whole-miss   an ad run no cut touches at all
    edge         the uncut part of an ad run that some cut overlaps, within EDGE s of that cut's edge
    inner        the rest of a partly cut ad run (a hole in the middle, or a cut far shorter than the run)
  cut seconds (C inside an ad/crossPromo cut), split into
    overshoot    show seconds inside a cut that also covers ad or plug seconds, within EDGE s of them
    isolated     show seconds in cuts with no ad or plug second anywhere in them (a false break)
    other        the rest

Also: ad runs by length and position (first 5 % / last 5 % of the episode vs the middle), and how the edge seconds
distribute per edge (start vs end), so a boundary model's ceiling can be read off. Writes build/p91/errors.json.
    python3 build/p91/errors.py [b]"""
import json, os, sys, collections
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p84"); sys.path.insert(0, f"{ROOT}/build/p83"); sys.path.insert(0, f"{ROOT}/build/p81")
import evalv9 as E9
import evalv2 as V

B = float(sys.argv[1]) if len(sys.argv) > 1 else 0.25
EDGE = 15.0
CUTS = f"{ROOT}/build/p83/evalx/cuts/v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5/t400+s3b/{B:+.2f}.json"


def runs(sents, labels, want):
    out, cur = [], None
    for s, l in zip(sents, labels):
        if l == want and s["end"] > s["start"]:
            if cur and s["start"] - cur[1] < 3.0: cur[1] = s["end"]
            else:
                if cur: out.append(cur)
                cur = [s["start"], s["end"]]
        elif l is not None and l != want and cur:
            out.append(cur); cur = None
    if cur: out.append(cur)
    return out


def main():
    eps = E9.episodes_v9()
    cuts_by = json.load(open(CUTS))
    H = 0.0
    heard = collections.Counter(); cut = collections.Counter()
    edge_side = collections.Counter()
    miss_len = []; run_len = []; miss_pos = collections.Counter(); runs_pos = collections.Counter()
    per_ep = []
    for e in eps:
        S, L = e["sents"], e["labels"]
        dur = S[-1]["end"]; H += dur / 3600
        cuts = cuts_by[e["guid"]]
        all_ivs = V.union([(c[0], c[1]) for c in cuts])
        ad_ivs = V.union([(c[0], c[1]) for c in cuts if c[2] in ("ad", "crossPromo")])
        ep_heard = ep_cut = 0.0
        # heard: per ad sentence, attribute the uncut part
        A_runs = runs(S, L, "A")
        for a, b in A_runs:
            pos = "pre" if a < 0.05 * dur else ("post" if b > 0.95 * dur else "mid")
            runs_pos[pos] += 1; run_len.append(b - a)
            if V.cover(a, b, all_ivs) == 0:
                miss_pos[pos] += 1; miss_len.append(b - a)
        for s, l in zip(S, L):
            if l != "A" or s["end"] <= s["start"]: continue
            a, b = s["start"], s["end"]
            # uncut pieces of this sentence
            pieces, x = [], a
            for c0, c1 in all_ivs:
                if c1 <= x or c0 >= b: continue
                if c0 > x: pieces.append((x, min(c0, b)))
                x = max(x, c1)
            if x < b: pieces.append((x, b))
            run = next((r for r in A_runs if r[0] <= a + 1e-6 and b <= r[1] + 1e-6), (a, b))
            touched = V.cover(run[0], run[1], all_ivs) > 0
            for p0, p1 in pieces:
                sec = p1 - p0; ep_heard += sec
                if not touched: heard["whole-miss"] += sec; continue
                d_start = min((abs(p1 - c0) for c0, c1 in all_ivs if c1 > run[0] and c0 < run[1]), default=1e9)
                d_end = min((abs(p0 - c1) for c0, c1 in all_ivs if c1 > run[0] and c0 < run[1]), default=1e9)
                if min(d_start, d_end) <= EDGE:
                    heard["edge"] += sec; edge_side["start (cut began late)" if d_start <= d_end else "end (cut ended early)"] += sec
                else:
                    heard["inner"] += sec
        # cut: show seconds inside ad cuts
        AS = [(s["start"], s["end"]) for s, l in zip(S, L) if l in ("A", "S") and s["end"] > s["start"]]
        for c0, c1 in ad_ivs:
            nonshow = V.cover(c0, c1, AS)
            for s, l in zip(S, L):
                if l != "C": continue
                ov = V.cover(s["start"], s["end"], [(c0, c1)])
                if ov <= 0: continue
                ep_cut += ov
                if nonshow == 0: cut["isolated"] += ov; continue
                near = min((min(abs(s["start"] - y), abs(s["end"] - x)) for x, y in AS if x < c1 and y > c0), default=1e9)
                cut["overshoot" if near <= EDGE else "other"] += ov
        per_ep.append((e["show"], ep_heard / (dur / 3600), ep_cut / (dur / 3600)))
    hs = sum(heard.values()); cs = sum(cut.values())
    out = {
        "b": B, "hours": round(H, 1), "episodes": len(eps), "EDGE_s": EDGE,
        "heard_s_per_h": round(hs / H, 3), "cut_s_per_h": round(cs / H, 3), "cost_s_per_h": round((hs + 2 * cs) / H, 3),
        "heard_split_s_per_h": {k: round(v / H, 3) for k, v in heard.items()},
        "heard_edge_side_s_per_h": {k: round(v / H, 3) for k, v in edge_side.items()},
        "cut_split_s_per_h": {k: round(v / H, 3) for k, v in cut.items()},
        "ad_runs": len(run_len), "ad_runs_wholly_missed": len(miss_len),
        "missed_run_len_s_quartiles": [round(float(q), 1) for q in np.percentile(miss_len, [25, 50, 75])] if miss_len else None,
        "all_run_len_s_quartiles": [round(float(q), 1) for q in np.percentile(run_len, [25, 50, 75])],
        "runs_by_pos": dict(runs_pos), "missed_by_pos": dict(miss_pos),
    }
    # concentration: share of cost from the worst 10 % of episodes and the worst 10 shows
    c = np.array([h + 2 * k for _, h, k in per_ep]); w = np.array([1.0] * len(c))
    srt = np.sort(c)[::-1]; out["cost_share_worst_10pct_episodes"] = round(float(srt[: len(srt) // 10].sum() / srt.sum()), 3)
    by_show = collections.defaultdict(float)
    for (sh, h, k), e in zip(per_ep, eps): by_show[sh] += (h + 2 * k) * (e["sents"][-1]["end"] / 3600)
    tot = sum(by_show.values()); top = sorted(by_show.items(), key=lambda x: -x[1])[:10]
    out["cost_share_worst_10_shows"] = round(sum(v for _, v in top) / tot, 3); out["shows"] = len(by_show)
    json.dump(out, open(f"{ROOT}/build/p91/errors.json", "w"), indent=1)
    print(json.dumps(out, indent=1))


if __name__ == "__main__":
    main()
