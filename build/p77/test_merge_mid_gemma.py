#!/usr/bin/env python3
"""Pass 77: merge_mid_gemma.py gates on synthetic answers (never the real files).
    ~/Developer/pk-ml/bin/python -I build/p77/test_merge_mid_gemma.py"""
import importlib.util
import io
import json
import os
import sys
import tempfile
import contextlib

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("m", os.path.join(HERE, "merge_mid_gemma.py"))
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

IDS = [f"w{i:05d}" for i in range(m.N_ALL)]


def write(path, ids, extra=()):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        for c in list(ids) + list(extra):
            f.write(json.dumps({"custom_id": c, "response": {"status_code": 200}}) + "\n")


def setup(d, a=True, b=True, q=True, b_part=None, b_on_a=None, dup_a=False):
    t, boa = os.path.join(d, "teacher"), os.path.join(d, "boa")
    write(os.path.join(t, "mid", "batch-input.jsonl"), IDS)
    if a:
        write(os.path.join(t, "mid-gemma-a", "batch-output.jsonl"), IDS[m.N_B:], [IDS[-1]] if dup_a else [])
    if b:
        write(os.path.join(t, "mid-gemma-b", "batch-output.jsonl"), IDS[:m.N_B] if b_part is None else IDS[:b_part])
    if b_on_a is not None:
        write(os.path.join(boa, "batch-output.jsonl"), IDS[b_on_a[0]:b_on_a[1]])
    if q:
        write(os.path.join(t, "mid-q36", "batch-output.jsonl"), IDS)
    return ["--teacher", t, "--b-on-a", boa, "--weak", os.path.join(d, "weak")], os.path.join(t, "mid-gemma-all.jsonl")


def run(args):
    with contextlib.redirect_stdout(io.StringIO()):
        return m.main(args)


def test_full_merge():
    with tempfile.TemporaryDirectory() as d:
        args, out = setup(d)
        assert run(["merge"] + args) == 0
        got = [json.loads(l)["custom_id"] for l in open(out)]
        assert got == IDS and len(set(got)) == 6648


def test_b_missing_writes_nothing():   # Pass 76's hazard: A finishes first
    with tempfile.TemporaryDirectory() as d:
        args, out = setup(d, b=False)
        assert run(["merge"] + args) == 3 and not os.path.exists(out)


def test_b_partial_plus_b_on_a_covers():
    with tempfile.TemporaryDirectory() as d:
        args, out = setup(d, b_part=1000, b_on_a=(500, m.N_B))   # overlap 500..999 is deduplicated
        assert run(["merge"] + args) == 0
        assert [json.loads(l)["custom_id"] for l in open(out)] == IDS


def test_b_on_a_short_not_ready():
    with tempfile.TemporaryDirectory() as d:
        args, out = setup(d, b=False, b_on_a=(0, 2430))
        assert run(["merge"] + args) == 3 and not os.path.exists(out)


def test_duplicate_is_hard_stop():
    with tempfile.TemporaryDirectory() as d:
        args, out = setup(d, dup_a=True)
        assert run(["merge"] + args) == 2 and not os.path.exists(out)


def test_preview_needs_2000():
    with tempfile.TemporaryDirectory() as d:
        args, _ = setup(d, a=False)
        assert run(["preview"] + args) == 3


if __name__ == "__main__":
    tests = [v for k, v in sorted(globals().items()) if k.startswith("test_")]
    for t in tests:
        t()
    print(f"{len(tests)}/{len(tests)} passed")
