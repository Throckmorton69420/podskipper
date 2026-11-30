#!/usr/bin/env python3
"""Pass 76: the stage-2 pilot's invariants — both configs start as exactly the base pair (zero head), the PU loss lets an
unmarked sentence be show or an unmarked category, and the pool has no held-out episode.

    ~/Developer/pk-ml/bin/python -I build/p76/test_s2_pilot.py"""
import json, os, sys, unittest
import numpy as np

sys.path.insert(0, "/Users/shashankpandya/Developer/podskipper/build/p76")
import s2_pilot as S  # noqa: E402


class StageTwo(unittest.TestCase):
    def test_starts_as_the_base(self):
        import torch
        for kind in ("gru", "tcn"):
            m = S.build(kind).eval()
            x = torch.randn(1, 37, S.IN)
            base = torch.log_softmax(torch.randn(1, 37, 6), 2)
            with torch.no_grad():
                self.assertTrue(torch.allclose(m(x, base), base), kind)

    def test_pu_loss_accepts_an_unmarked_category(self):
        import torch
        logits = torch.log(torch.tensor([[[0.02, 0.02, 0.02, 0.02, 0.02, 0.90]]]))   # says outro
        y = torch.tensor([0]); w = torch.tensor([1.0])
        plain = S.loss_of(logits, y, w, None).item()
        allow = torch.zeros((1, 6), dtype=torch.bool); allow[0, 0] = True; allow[0, 5] = True   # O never marked
        pu = S.loss_of(logits, y, w, allow).item()
        self.assertGreater(plain, 3.0)
        self.assertLess(pu, 0.6, "show-or-outro: an outro answer is not punished as show")

    def test_unlabelled_episode_has_no_loss(self):
        import torch
        self.assertIsNone(S.loss_of(torch.zeros(1, 3, 6), torch.tensor([-100, -100, -100]), torch.zeros(3), None))

    def test_pool_is_leak_free_and_disjoint_from_the_benchmarks(self):
        path = f"{S.POOLDIR}/episodes.json"
        if not os.path.exists(path):
            self.skipTest("pool not built")
        pool = {e["guid"] for e in json.load(open(path))}
        for epath, _ in S.BENCHES.values():
            bench = {e["guid"] for e in json.load(open(f"{S.ROOT}/{epath}"))}
            self.assertFalse(pool & bench)


if __name__ == "__main__":
    unittest.main(verbosity=1)
