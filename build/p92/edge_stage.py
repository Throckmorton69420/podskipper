#!/usr/bin/env python3
"""Pass 92 round-2 item B: the acoustic boundary stage. It moves each break edge of the shipped T400+S3b pair (after the
v83b decoder) to the sentence boundary within ±W that the audio says is the real one — or leaves it.

Scorer (train): HistGradientBoosting on the 2,140 SponsorBlock episodes that are NOT in eval v9 and share no show with
it (edge_feats_train.py; SponsorBlock marks edges in seconds). For every true ad edge, 3 proposal centres are drawn
uniformly in ±W, and each sentence boundary in the centre's ±W window is a candidate, label = is the true edge. Its
features carry no offset from the centre (so it cannot learn the pair's error pattern from simulated proposals):
edge_feats' 28 numbers, the neighbours' pauses, pause minus the local max, window-relative pause rank / gap energy /
dip, and the side (start or end). The pair's own prior enters only at apply time:
    score(c) = logit p(c) + λ·[c is the pair's boundary] − μ·|c − pair's boundary|
λ, μ are cross-fitted on eval v9 by eval's own show folds (each fold uses the (λ, μ) that minimise cost at the
pair's b = +0.25 on the other four), as eval v9 cross-fits b. Edges of ad / selfPromo / crossPromo cuts move by the
time between the boundaries; intro/outro cuts are left alone.

    edge_stage.py train            → SSD p92/edge-stage.pkl (+ training-set show-grouped top-1 accuracy)
    edge_stage.py apply            → cuts for candidate t400+s3b+edge at every b (eval's cut_path) + edge tallies
    edge_stage.py pool             → its over-cut / missed regions not yet judged → pool.json + blind batches
    edge_stage.py report           → eval-v9 Amendment C table vs the pair → build/p92/report-edge.json"""
import collections, hashlib, json, math, os, pickle, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"
for p in ("build/p84", "build/p83", "build/p81", "build/p85"): sys.path.insert(0, f"{ROOT}/{p}")
FE = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p92/edgefeats"
MODEL = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p92/edge-stage.pkl"
TAG = "v83b@LAB_TAILFLOOR=0.3,LAB_SPAN=10,LAB_SPANMIN=5"
PAIR, CAND = "t400+s3b", "t400+s3b+edge"
W = int(os.environ.get("EDGE_W", "4"))
KINDS = ("ad", "selfPromo", "crossPromo")
LAMBDAS = [0, 0.5, 1, 1.5, 2, 3, 4, 6, math.inf]
MUS = [0, 0.25, 0.5, 1.0]


def feats(F, c, lo, hi, side):
    n = len(F); P = F[lo:hi + 1, 0]
    nb = [F[c - 1, 0], F[c + 1, 0] if c + 1 < n else 0.0]
    return np.r_[F[c], nb, F[c, 0] - F[c - 1:c + 2, 0].max(), float((P > F[c, 0]).sum()), F[c, 0] - P.max(),
                 F[c, 1] - F[lo:hi + 1, 1].min(), F[c, 2] - F[lo:hi + 1, 2].min(), float(side == "end")]


def gaps(st, en):
    """Time of boundary i (before sentence i): the middle of the gap between sentence i−1's end and i's start."""
    return np.r_[np.nan, (en[:-1] + st[1:]) / 2]


def true_edges(L):
    n = len(L); adish = np.array([l in ("A", "S") for l in L])
    starts = [i for i in range(1, n) if adish[i] and not adish[i - 1] and L[i - 1] is not None]
    ends = [i for i in range(1, n) if adish[i - 1] and not adish[i] and L[i] is not None]
    return starts, ends


def train():
    from sklearn.ensemble import HistGradientBoostingClassifier
    from sklearn.model_selection import GroupKFold
    eps = json.load(open(f"{ROOT}/build/p92/edge-train-episodes.json"))
    rng = np.random.default_rng(92); X, y, grp, win = [], [], [], []; missing = wid = 0
    for e in eps:
        p = f"{FE}/{e['key']}.npy"
        if not os.path.exists(p): missing += 1; continue
        F = np.load(p); n = len(F); starts, ends = true_edges(e["labels"])
        for side, T in (("start", starts), ("end", ends)):
            for t in T:
                for _ in range(3):
                    pb = t + int(rng.integers(-W, W + 1)); lo, hi = max(2, pb - W), min(n - 2, pb + W)
                    if not lo <= t <= hi: continue
                    for c in range(lo, hi + 1):
                        X.append(feats(F, c, lo, hi, side)); y.append(int(c == t)); grp.append(e["show"]); win.append(wid)
                    wid += 1
    X, y, grp, win = np.array(X, np.float32), np.array(y), np.array(grp), np.array(win)
    print(f"{len(eps) - missing} episodes ({missing} without features yet), {wid} windows, {len(y)} candidates", flush=True)
    mk = lambda: HistGradientBoostingClassifier(max_iter=400, learning_rate=0.05, max_leaf_nodes=31, l2_regularization=1.0, random_state=0)
    score = np.zeros(len(y))
    for tr, te in GroupKFold(5).split(X, y, grp):
        score[te] = mk().fit(X[tr], y[tr]).predict_proba(X[te])[:, 1]
    hit = collections.defaultdict(lambda: (-1, 0))
    for s, l, w in zip(score, y, win):
        if s > hit[w][0]: hit[w] = (s, l)
    print(f"training set, show-grouped 5-fold: top-1 picks the true edge in {100 * np.mean([h[1] for h in hit.values()]):.1f} % "
          f"of windows (chance {100 / (2 * W + 1):.1f} %)", flush=True)
    m = mk().fit(X, y); pickle.dump(m, open(MODEL, "wb")); print(f"saved {MODEL}")


_EN = set("the and to of a in that is it you i we this for was on with but so they have be are not just like what about "
           "know all can there if do my at as or one out think get your he his she her them our".split())


def english(e):
    """Crude, transparent language check: share of words that are common English function words (≥ 0.25 = English;
    English speech runs ~0.4–0.5, other languages written in Latin script ~0–0.05)."""
    w = " ".join(s.get("text", "") for s in e["sents"]).lower().split()
    return bool(w) and sum(x.strip(".,!?\"'") in _EN for x in w) / len(w) >= 0.25


def _eval_eps():
    import evalv9 as E9
    return E9, E9.V, E9.episodes_v9()


def _key(e):
    return e.get("key") or hashlib.sha256(e["guid"].encode()).hexdigest()[:20]


class Mover:
    def __init__(self, eps):
        self.m = pickle.load(open(MODEL, "rb")); self.cache = {}; self.F = {}; self.tx = {}
        for e in eps:
            self.F[e["guid"]] = np.load(f"{FE}/{_key(e)}.npy")
            tx = e["sents"]; self.tx[e["guid"]] = (np.array([s["start"] for s in tx]), np.array([s["end"] for s in tx]))

    def logits(self, g, side, lo, hi):
        k = (g, side, lo, hi)
        if k not in self.cache:
            F = self.F[g]; X = np.array([feats(F, c, lo, hi, side) for c in range(lo, hi + 1)], np.float32)
            p = np.clip(self.m.predict_proba(X)[:, 1], 1e-6, 1 - 1e-6); self.cache[k] = np.log(p / (1 - p))
        return self.cache[k]

    def choose(self, g, side, pb, lo, hi, lam, mu):
        if lam == math.inf or hi < lo: return pb
        cs = np.arange(lo, hi + 1); s = self.logits(g, side, lo, hi) + lam * (cs == pb) - mu * np.abs(cs - pb)
        return int(cs[np.argmax(s)])

    def windows(self, g, cuts):
        """The two windows of each edge, fixed by the pair's own cut (independent of the other edge's choice)."""
        st, en = self.tx[g]; n = len(st); out = []
        for cs_, ce_, kind in cuts:
            inside = np.where((st < ce_) & (en > cs_))[0]
            if kind not in KINDS or len(inside) == 0: out.append(None); continue
            # each edge's boundary = the sentence boundary nearest in time (the decoder's edges sit inside sentences;
            # "first/last sentence overlapped" put an edge 0.3 s into a sentence one boundary late)
            gm = gaps(st, en); pb = 1 + int(np.argmin(np.abs(gm[1:] - cs_))); pe = 1 + int(np.argmin(np.abs(gm[1:] - ce_)))
            if pe <= pb: out.append(None); continue
            ws = ("start", pb, max(2, pb - W), min(n - 2, pb + W, pe - 1)) if 2 <= pb <= n - 2 else None
            we = ("end", pe, max(2, pe - W, pb + 1), min(n - 2, pe + W)) if 2 <= pe <= n - 2 else None
            out.append((ws, we))
        return out

    def prefetch(self, cut_sets):
        keys = {(g, w[0], w[2], w[3]) for cuts_by in cut_sets for g, cuts in cuts_by.items() if g in self.F
                for ww in self.windows(g, cuts) if ww for w in ww if w and w[3] >= w[2]}
        keys = [k for k in keys if k not in self.cache]
        rows, spans = [], []
        for g, side, lo, hi in keys:
            F = self.F[g]; a = len(rows)
            rows += [feats(F, c, lo, hi, side) for c in range(lo, hi + 1)]; spans.append((a, len(rows)))
        if not rows: return
        p = np.clip(self.m.predict_proba(np.array(rows, np.float32))[:, 1], 1e-6, 1 - 1e-6); z = np.log(p / (1 - p))
        for k, (a, b) in zip(keys, spans): self.cache[k] = z[a:b]

    def move(self, g, cuts, lam, mu):
        st, en = self.tx[g]; out = []
        for (cs_, ce_, kind), ww in zip(cuts, self.windows(g, cuts)):
            if ww is None: out.append([cs_, ce_, kind]); continue
            ws, we = ww; ncs, nce = cs_, ce_
            cst = self.choose(g, "start", ws[1], ws[2], ws[3], lam, mu) if ws else None
            cen = self.choose(g, "end", we[1], we[2], we[3], lam, mu) if we else None
            if cst is not None and cen is not None and cen <= cst: cst, cen = ws[1], we[1]
            gm = gaps(st, en)
            if cst is not None: ncs = cs_ + (gm[cst] - gm[ws[1]])
            if cen is not None: nce = ce_ + (gm[cen] - gm[we[1]])
            out.append([float(ncs), float(max(nce, ncs + 0.5)), kind])
        return out


def apply():
    E9, V, eps = _eval_eps(); mv = Mover(eps)
    fold = V.folds_of(eps); K = fold.max() + 1
    base = {b: json.load(open(V.cut_path(TAG, PAIR, b))) for b in E9.GRID}
    ref = base[0.25]
    mv.prefetch(list(base.values())); print(f"prefetched {len(mv.cache)} windows", flush=True)
    T = {}
    for lam in LAMBDAS:
        for mu in (MUS if lam != math.inf else [0]):
            T[(lam, mu)] = V.tallies(eps, {e["guid"]: mv.move(e["guid"], ref[e["guid"]], lam, mu) for e in eps})
            m = V.metrics(T[(lam, mu)]); print(f"λ {lam:>4} μ {mu:4}: cost {m['cost s/h']:.3f} heard {m['heard s/h']:.3f} cut {m['show cut s/h']:.3f}", flush=True)
    pick = {}
    for k in range(K):
        tr = fold != k
        pick[k] = min(T, key=lambda q: V.metrics(T[q][tr])["cost s/h"])
    print("fold picks (λ, μ):", {k: v for k, v in pick.items()}, flush=True)
    for b, C in base.items():
        out = {e["guid"]: mv.move(e["guid"], C[e["guid"]], *pick[fold[i]]) for i, e in enumerate(eps)}
        p = V.cut_path(TAG, CAND, b); os.makedirs(os.path.dirname(p), exist_ok=True); json.dump(out, open(p, "w"))
    json.dump({str(k): list(v) for k, v in pick.items()}, open(f"{ROOT}/build/p92/edge-picks.json", "w"))
    print(f"wrote {CAND} cuts at {len(base)} b values", flush=True)


def pool():
    import pool_v9
    E9, V, eps = _eval_eps()
    picks = sorted({b for b in E9.GRID if -0.5 <= b <= 1.0})   # the pair's cross-fitted picks lie in this range
    files = [V.cut_path(TAG, CAND, b) for b in picks]
    pool_v9.extend(files, files)


def report():
    E9, V, eps = _eval_eps()
    unjudged = sum(1 for r in json.load(open(f"{ROOT}/build/p84/pool.json")) if r["id"] not in E9.verdicts())
    X, res = E9.score(eps, {"pair": (TAG, PAIR), "edge": (TAG, CAND)})
    out = {"unjudged_regions": unjudged, "picks": {k: r["picks"] for k, r in res.items()},
           "systems": {k: V.rnd(V.metrics(X[k])) for k in X}, "pair": V.boot(X["pair"], X["edge"], eps)}
    # Reported, never gating (PLAN Amendment 16 Dec): plug-scored (S counted as ad), English-only, share meeting ≤10/≤5.
    import copy
    ps = copy.deepcopy(eps)
    for e in ps: e["labels"] = ["A" if l == "S" else l for l in e["labels"]]
    Xp, _ = E9.score(ps, {"pair": (TAG, PAIR), "edge": (TAG, CAND)})
    out["plug_scored"] = {"systems": {k: V.rnd(V.metrics(Xp[k])) for k in Xp}, "pair": V.boot(Xp["pair"], Xp["edge"], ps)}
    en = np.array([english(e) for e in eps]); sub = [e for e, k in zip(eps, en) if k]
    out["english_only"] = {"episodes": int(en.sum()), "systems": {k: V.rnd(V.metrics(X[k][en])) for k in X},
                           "pair": V.boot(X["pair"][en], X["edge"][en], sub)}
    out["share_meeting_10_5"] = {k: float(np.mean(((X[k][:, 0] - X[k][:, 1]) / X[k][:, 4] <= 10) & (X[k][:, 3] / X[k][:, 4] <= 5))) for k in X}
    for name in ("plug_scored", "english_only"):
        d = out[name]["pair"]; print(f"[{name}] Δcost {d['cost s/h']['delta']:+.2f} {d['cost s/h']['ci95']}  Δsens {d['sens']['delta']:+.2f}")
    print("share meeting ≤10 heard and ≤5 cut s/h:", {k: round(v, 3) for k, v in out["share_meeting_10_5"].items()})
    json.dump(out, open(f"{ROOT}/build/p92/report-edge.json", "w"), indent=1, default=float)
    print(f"unjudged regions {unjudged}; picks {out['picks']}")
    for k, m in out["systems"].items():
        print(f"{k:6} cost {m['cost s/h']:6.2f}  heard {m['heard s/h']:6.2f}  cut {m['show cut s/h']:5.2f}  sens {m['sens']:6.2f}")
    d = out["pair"]
    print(f"edge vs pair: Δcost {d['cost s/h']['delta']:+.2f} {d['cost s/h']['ci95']}  Δsens {d['sens']['delta']:+.2f} {d['sens']['ci95']}  "
          f"Δheard {d['heard s/h']['delta']:+.2f}  Δcut {d['show cut s/h']['delta']:+.2f}")


if __name__ == "__main__":
    {"train": train, "apply": apply, "pool": pool, "report": report}[sys.argv[1]]()
