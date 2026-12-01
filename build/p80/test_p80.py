#!/usr/bin/env python3
"""Pass 80 lab tests — synthetic fixtures only (no corpus, no benchmark, no network, CPU, < 10 s):
tagger LEAD_W / LEAD_REACH weighting and its cache signature, the W1 onset-agreement gate, the mid-core label trim,
and diag_val's edge split.
    ~/Developer/pk-ml/bin/python -I build/p80/test_p80.py"""
import json, os, sys, tempfile, unittest

ROOT = "/Users/shashankpandya/Developer/podskipper"
for k in ("LEAD_W", "LEAD_REACH", "EDGE_W", "PU"):
    os.environ.pop(k, None)
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab"); sys.path.insert(0, f"{ROOT}/build/p80")
import numpy as np  # noqa: E402
import tagger as T  # noqa: E402
import onset_gate as G  # noqa: E402
import mid_core as M  # noqa: E402
import diag_val as DV  # noqa: E402
import w2_score as W2  # noqa: E402


def ep_of(labels):
    n = len(labels)
    return {"labels": list(labels), "weight": 1.0, "_ids": [[5, 6]] * n, "_side": [[0.0] * T.NFEAT] * n}


class LeadWeight(unittest.TestCase):
    def lead(self, labels, reach=3):
        old = T.LEAD_REACH
        T.LEAD_REACH = reach
        try:
            e = ep_of(labels)
            return [i for i in range(len(labels)) if T.near_lead(e, i)]
        finally:
            T.LEAD_REACH = old

    def test_reach_before_onset_only(self):
        self.assertEqual(self.lead("CCCCCAAC"), [2, 3, 4])           # three show sentences before the break
        self.assertEqual(self.lead("CCCCCAACS"), [2, 3, 4, 7])       # and the one before the plug; never after a break

    def test_reach_limits_and_none(self):
        self.assertEqual(self.lead("CCCCA", reach=1), [3])
        self.assertEqual(self.lead(["C", None, "C", "A"]), [0, 2])  # unknowns are skipped, not counted
        self.assertEqual(self.lead([None, None, "A", "A"]), [])     # a break after unknowns only: nothing to weigh
        self.assertEqual(self.lead("AACCC"), [])                     # tails are not leads

    def test_window_weights(self):
        e = ep_of("CCCCAAC")
        old = (T.LEAD_W, T.LEAD_REACH, T.PU)
        T.LEAD_W, T.LEAD_REACH, T.PU = 3.0, 2, False
        try:
            w = T.window_item(e, 0, 7, 1, 2)["weights"]
        finally:
            T.LEAD_W, T.LEAD_REACH, T.PU = old
        self.assertEqual(w, [1.0, 1.0, 3.0, 3.0, T.PROMO_W, T.PROMO_W, 1.0])
        e2 = ep_of("CCCCAAC")
        self.assertEqual(T.window_item(e2, 0, 7, 1, 2)["weights"], [1.0] * 4 + [T.PROMO_W] * 2 + [1.0])  # off by default

    def test_signature_backward_compatible(self):
        self.assertNotIn("LEAD_W", T.items_signature())             # a P78 cache's signature is unchanged
        os.environ["LEAD_W"] = "3"; os.environ["LEAD_REACH"] = "3"
        try:
            sig = T.items_signature()
        finally:
            os.environ.pop("LEAD_W"); os.environ.pop("LEAD_REACH")
        self.assertEqual((sig["LEAD_W"], sig["LEAD_REACH"]), ("3", "3"))


def logp(p_show, promo_col=1):
    """n × 6 log-probs with the given P(show), the rest on one promo column."""
    P = np.full((len(p_show), 6), 1e-6)
    P[:, 0] = p_show
    P[:, promo_col] = 1 - np.asarray(p_show)
    return np.log(P / P.sum(1, keepdims=True))


class OnsetGate(unittest.TestCase):
    def test_runs(self):
        self.assertEqual(G.runs([False, True, True, False, True]), [(1, 2), (4, 4)])
        self.assertEqual(G.runs([]), [])

    def test_zone_and_gate(self):
        # sentences 0–9; Ettin calls 4–8 promo, finalv4 only 6–8 → E1 run starts at 5 (geometric mean < 0.5 there)
        pt = [0.9, 0.9, 0.9, 0.6, 0.2, 0.1, 0.1, 0.1, 0.1, 0.9]
        pf = [0.95, 0.95, 0.95, 0.95, 0.95, 0.9, 0.2, 0.1, 0.1, 0.95]
        LT, LF = logp(pt), logp(pf)
        promo = G._p_show(0.5 * LT + 0.5 * LF) < 0.5
        s = int(np.argmax(promo))
        z = G.onset_zone(LT, LF)
        # PRE 2 before the run, then the run's sentences until both readers agree (index 6), at most K = 2
        exp = {s - 2, s - 1} | {i for i in range(s, min(s + 2, 6))}
        self.assertEqual(set(np.flatnonzero(z)), exp)
        out = G.gate(LT, LF)
        E1 = 0.5 * LT + 0.5 * LF
        np.testing.assert_allclose(out[~z], E1[~z])
        np.testing.assert_allclose(out[z, 0], np.maximum(LT[z, 0], LF[z, 0]))
        np.testing.assert_allclose(out[:, 1:], E1[:, 1:])
        self.assertTrue((G._p_show(out) >= G._p_show(E1) - 1e-12).all())   # only ever towards the show

    def test_agreed_onset_not_gated(self):
        LT = logp([0.9, 0.9, 0.1, 0.1, 0.9]); LF = logp([0.9, 0.9, 0.2, 0.2, 0.9])
        z = G.onset_zone(LT, LF)
        self.assertEqual(list(np.flatnonzero(z)), [0, 1])            # only the two lead sentences

    def test_k_caps_the_gate(self):
        LT = logp([0.9] + [0.1] * 6); LF = logp([0.9] + [0.45] * 6)  # finalv4 never alone below 0.5? 0.45 < 0.5 → agreed
        LF2 = logp([0.9] + [0.6] * 6)                                # finalv4 never agrees: gate stops after K
        self.assertEqual(list(np.flatnonzero(G.onset_zone(LT, LF))), [0])
        z2 = G.onset_zone(LT, LF2)
        promo = G._p_show(0.5 * LT + 0.5 * LF2) < 0.5
        s = int(np.argmax(promo))
        self.assertEqual(list(np.flatnonzero(z2)), sorted({max(0, s - 2), s - 1} - {-1} | {s, s + 1}))


class MidCore(unittest.TestCase):
    def test_core_rows(self):
        rows = [[i, "A"] for i in range(10, 16)] + [[16, "S"], [17, "S"], [18, "S"], [19, "S"]] + [[30, "A"], [31, "A"]]
        self.assertEqual(M.core_rows(rows), [[12, "A"], [13, "A"], [14, "A"], [18, "S"]])

    def test_gap_splits_runs_and_dups(self):
        rows = [[1, "A"], [2, "A"], [3, "A"], [4, "A"], [6, "A"], [7, "A"], [8, "A"], [9, "A"], [3, "A"]]
        self.assertEqual(M.core_rows(rows), [[3, "A"], [8, "A"]])

    def test_core_file(self):
        d = tempfile.mkdtemp()
        src, dst = f"{d}/in.json", f"{d}/out.json"
        json.dump({"sporc:x": [[i, "A"] for i in range(5)], "sporc:y": [[0, "A"]]}, open(src, "w"))
        info = M.core(src, dst)
        self.assertEqual(json.load(open(dst)), {"sporc:x": [[2, "A"], [3, "A"]]})
        self.assertEqual(info["episodes out"], 1)


class EdgeSplit(unittest.TestCase):
    def test_sides(self):
        sents = [{"start": 10.0 * i, "end": 10.0 * i + 10} for i in range(8)]
        eps = [{"guid": "g", "sents": sents, "labels": list("CCAACACC")}]
        cuts = {"g": [[15.0, 65.0, "ad"], [72.0, 78.0, "ad"], [0.0, 5.0, "intro"]]}
        r = DV.edge_split(eps, cuts)
        self.assertEqual(r["lead"], 5.0)            # half of sentence 1
        self.assertEqual(r["inside"], 10.0)         # sentence 4, between two promo stretches
        self.assertEqual(r["tail"], 5.0)            # half of sentence 6
        self.assertEqual(r["false-alarm"], 6.0)     # the second cut covers show only; the intro cut is not counted


class W2Score(unittest.TestCase):
    def test_combine_is_e1_recipe(self):
        L = logp([0.9, 0.2]); pair = np.exp(logp([0.5, 0.4]))
        np.testing.assert_allclose(W2.combine(L, pair), 0.5 * L + 0.5 * np.log(np.clip(pair, 1e-6, 1.0)))
        z = W2.combine(L, np.zeros((2, 6)))                          # clipped, never -inf
        self.assertTrue(np.isfinite(z).all())

    def test_bars(self):
        res = {"clean": {"x": {"sens": 80.76, "show s cut": 569.9}}, "p67": {"x": {"sens": 86.69, "show s cut": 1542.2}}}
        self.assertEqual(W2.bars_of(res, "x"), {"C1": True, "C2": True, "PASS C1+C2": True})
        res["clean"]["x"]["show s cut"] = 570.0
        self.assertEqual(W2.bars_of(res, "x")["PASS C1+C2"], False)
        res["p67"]["x"]["sens"] = 86.68
        self.assertEqual(W2.bars_of(res, "x"), {"C1": False, "C2": False, "PASS C1+C2": False})


if __name__ == "__main__":
    unittest.main(verbosity=2)
