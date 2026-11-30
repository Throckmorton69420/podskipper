#!/usr/bin/env python3
"""Pass 77: s2_calib.py helpers — b_show shifts only the show logit, the pre-registered bars are what the doc says.
    ~/Developer/pk-ml/bin/python -I build/p77/test_s2_calib.py"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import s2_calib as C  # noqa: E402


def test_softmax_b_zero_is_softmax():
    L = np.random.default_rng(0).normal(size=(50, 6))
    p = np.exp(L) / np.exp(L).sum(1, keepdims=True)
    assert np.allclose(C.softmax_b(L, 0.0), p)


def test_b_raises_show_monotonically_and_keeps_other_ratios():
    L = np.random.default_rng(1).normal(size=(50, 6))
    lo, hi = C.softmax_b(L, -1.0), C.softmax_b(L, 2.0)
    assert (hi[:, 0] > lo[:, 0]).all()
    assert np.allclose(hi[:, 1] / hi[:, 2], lo[:, 1] / lo[:, 2])     # only the show logit moves


def test_bars_are_pre_registered():
    assert C.BARS == {"clean": (80.75, 569.9), "p67": (86.68, 1542.2)}
    assert (C.LO, C.HI, C.STEPS) == (-4.0, 8.0, 14) and C.WALL_CAP == 25 * 60


if __name__ == "__main__":
    tests = [v for k, v in sorted(globals().items()) if k.startswith("test_")]
    for t in tests:
        t()
    print(f"{len(tests)}/{len(tests)} passed")
