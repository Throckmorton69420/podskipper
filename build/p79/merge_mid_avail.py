#!/usr/bin/env python3
"""Pass 79: merge every mid-episode Gemma answer that exists on disk — mid-gemma-a (A's share) + mid-gemma-b-on-a (B's share
answered on account A, possibly partial) + mid-gemma-b (if account B ever ran) — WITHOUT a fixed 6,648 / 4,680-row gate
(Pass 77's merge_mid_gemma.py `merge` needs all 4,400 B ids and its `preview` ignores B-on-A). Then the usual dual-teacher
agreement labels against mid-q36 (6,648 / 6,648) → build/p79/weak/mid-agree-avail.json.

Still fail-closed on consistency: 0 duplicate custom_ids inside any file, every id inside its own share of
build/p75/teacher/mid/batch-input.jsonl, q36 complete. Output rows keep the input's order. Answers are inert data:
only custom_id is read here; sporc_teacher_batch.py parses responses. Exit 0 written, 2 hard inconsistency.

    merge_mid_avail.py [--min N]      (default --min 2,000 answered windows)"""
import argparse
import json
import os
import subprocess
import sys

ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/build/p77")
import merge_mid_gemma as M  # noqa: E402  (read-only reuse of rows_of / ids_of / atomic_write, N_B / N_ALL)

TEACHER = f"{ROOT}/build/p75/teacher"
OUT_ALL = f"{ROOT}/build/p79/teacher/mid-gemma-avail.jsonl"
OUT_WEAK = f"{ROOT}/build/p79/weak/mid-agree-avail.json"


def gate(p):
    order = M.ids_of(p["input"])
    if len(order) != M.N_ALL or len(set(order)) != M.N_ALL:
        return None, [f"hard: mid input has {len(order)} rows / {len(set(order))} ids"]
    b_ids, a_ids = set(order[:M.N_B]), set(order[M.N_B:])
    files = {k: M.rows_of(p[k]) for k in ("a", "b", "b_on_a", "q36")}
    rep = [f"{k}: rows {n} unique {len(r)} dups {d}" for k, (r, n, d) in files.items()]
    if any(d for _, _, d in files.values()):
        return None, rep + ["hard: duplicate custom_ids inside an answers file"]
    A, B, BA, Q = (files[k][0] for k in ("a", "b", "b_on_a", "q36"))
    if set(A) - a_ids or set(B) - b_ids or set(BA) - b_ids:
        return None, rep + ["hard: an answers file holds ids outside its share"]
    if set(Q) != set(order):
        return None, rep + [f"hard: mid-q36 covers {len(set(Q) & set(order))} of {M.N_ALL}"]
    merged = [A.get(c) or B.get(c) or BA.get(c) for c in order]
    merged = [l for l in merged if l]
    rep.append(f"available Gemma answers: {len(merged)} of {M.N_ALL} (A {len(A)}, B {len(B)}, B-on-A {len(BA)}, "
               f"B share covered {len((set(B) | set(BA)) & b_ids)} of {M.N_B})")
    return merged, rep


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--min", type=int, default=2000)
    ap.add_argument("--b-on-a", default=f"{ROOT}/build/p77/mid-gemma-b-on-a")
    a = ap.parse_args(argv)
    p = M.paths(TEACHER, a.b_on_a)
    merged, rep = gate(p)
    print("\n".join(rep), flush=True)
    if merged is None:
        return 2
    if len(merged) < a.min:
        print(f"only {len(merged)} answers (< {a.min}): nothing written")
        return 3
    os.makedirs(os.path.dirname(OUT_ALL), exist_ok=True); os.makedirs(os.path.dirname(OUT_WEAK), exist_ok=True)
    M.atomic_write(OUT_ALL, merged)
    print(f"wrote {os.path.relpath(OUT_ALL, ROOT)} ({len(merged)} rows)", flush=True)
    cmd = [M.PY, "-I", f"{ROOT}/Tools/ReaderData/sporc_teacher_batch.py", "labels", f"{TEACHER}/mid", OUT_ALL, p["q36"],
           OUT_WEAK, "--show-veto", "0.85", "--no-veto-patterns", "mid"]
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    summary = [l for l in r.stdout.splitlines() if "episodes with agreed labels" in l]
    print("\n".join(l.split(" → ")[0] for l in summary) or f"labels exit {r.returncode}", flush=True)
    return r.returncode


if __name__ == "__main__":
    sys.exit(main())
