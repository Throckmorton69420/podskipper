#!/usr/bin/env python3
"""Pass 77: fail-closed merge of the mid-episode Gemma answers (replaces Pass 76's unconditional `cat`).

    merge_mid_gemma.py merge   [--labels]   both halves → build/p75/teacher/mid-gemma-all.jsonl (atomic), then `labels`
    merge_mid_gemma.py preview              mid-gemma-a + mid-q36 → build/p75/weak/mid-agree-partial-a.json (≥ 2,000 A answers)
    merge_mid_gemma.py check                print the gate, write nothing

Gemma's windows are split: account B answers the FIRST 4,400 of build/p75/teacher/mid/batch-input.jsonl
(mid-gemma-b/), account A the last 2,248 (mid-gemma-a/). B's share may also be (partly) answered on account A by the
Pass 77 fallback (build/p77/mid-gemma-b-on-a/). The merge writes only when every gate holds:
  * mid-gemma-a output: rows == unique custom_ids == 2,248, ids == A's share exactly;
  * B's share: B output ∪ B-on-A output covers B's 4,400 ids exactly (first good answer wins, no foreign ids),
    and each file alone has 0 duplicate custom_ids;
  * merged file: 6,648 rows, 6,648 unique ids == mid/batch-input.jsonl's ids; mid-q36 output 6,648 / 6,648 likewise.
Exit 0 = merged (or preview written), 3 = not ready (nothing written), 2 = a hard inconsistency (nothing written).
Answers files are inert data: only custom_id and the response status are read here.
"""
import argparse
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PY = os.path.expanduser("~/Developer/pk-ml/bin/python")
N_B, N_A, N_ALL = 4400, 2248, 6648


def ids_of(path):
    return [json.loads(l)["custom_id"] for l in open(path) if l.strip()]


def rows_of(path):
    """custom_id → raw line (first occurrence), plus the number of rows and of duplicate ids. Missing file → empty."""
    rows, n, dups = {}, 0, 0
    if not path or not os.path.exists(path):
        return rows, 0, 0
    for line in open(path):
        if not line.strip():
            continue
        try:
            cid = json.loads(line)["custom_id"]
        except (ValueError, KeyError, TypeError):
            raise SystemExit(f"hard: unparsable row in {path}")
        n += 1
        if cid in rows:
            dups += 1
            continue
        rows[cid] = line if line.endswith("\n") else line + "\n"
    return rows, n, dups


def paths(teacher, b_on_a):
    return {
        "input": os.path.join(teacher, "mid", "batch-input.jsonl"),
        "a": os.path.join(teacher, "mid-gemma-a", "batch-output.jsonl"),
        "b": os.path.join(teacher, "mid-gemma-b", "batch-output.jsonl"),
        "b_on_a": os.path.join(b_on_a, "batch-output.jsonl"),
        "q36": os.path.join(teacher, "mid-q36", "batch-output.jsonl"),
        "all": os.path.join(teacher, "mid-gemma-all.jsonl"),
    }


def gate(p):
    """Returns (status, report, merged_lines). status: 'ok' | 'not-ready' | 'hard'."""
    order = ids_of(p["input"])
    rep = []
    if len(order) != N_ALL or len(set(order)) != N_ALL:
        return "hard", [f"mid input has {len(order)} rows / {len(set(order))} ids (want {N_ALL})"], None
    b_ids, a_ids = order[:N_B], order[N_B:]
    A, na, da = rows_of(p["a"])
    B, nb, db = rows_of(p["b"])
    BA, nba, dba = rows_of(p["b_on_a"])
    Q, nq, dq = rows_of(p["q36"])
    rep.append(f"mid-gemma-a rows {na} unique {len(A)} dups {da} (want {N_A})")
    rep.append(f"mid-gemma-b rows {nb} unique {len(B)} dups {db}")
    rep.append(f"mid-gemma-b-on-a rows {nba} unique {len(BA)} dups {dba}")
    rep.append(f"mid-q36 rows {nq} unique {len(Q)} dups {dq} (want {N_ALL})")
    if da or db or dba or dq:
        return "hard", rep + ["duplicate custom_ids inside an answers file"], None
    if set(A) - set(a_ids) or set(B) - set(b_ids) or set(BA) - set(b_ids):
        return "hard", rep + ["an answers file holds ids outside its share"], None
    status = "ok"
    if na != N_A or set(A) != set(a_ids):
        rep.append(f"A's share incomplete: {len(set(A) & set(a_ids))} of {N_A}")
        status = "not-ready"
    b_cover = set(B) | set(BA)
    if b_cover != set(b_ids):
        rep.append(f"B's share incomplete: {len(b_cover & set(b_ids))} of {N_B}")
        status = "not-ready"
    if nq != N_ALL or set(Q) != set(order):
        rep.append(f"mid-q36 incomplete: {len(set(Q) & set(order))} of {N_ALL}")
        status = "not-ready"
    if status != "ok":
        return status, rep, None
    merged = [(B.get(c) or BA[c]) for c in b_ids] + [A[c] for c in a_ids]
    got = [json.loads(l)["custom_id"] for l in merged]
    if len(got) != N_ALL or len(set(got)) != N_ALL or got != order:
        return "hard", rep + ["merged ids do not equal the input's ids in order"], None
    rep.append(f"merged {len(merged)} rows, {len(set(got))} unique ids, order == mid input")
    return "ok", rep, merged


def atomic_write(path, lines):
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        f.writelines(lines)
    os.replace(tmp, path)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["merge", "preview", "check"])
    ap.add_argument("--teacher", default=os.path.join(ROOT, "build", "p75", "teacher"))
    ap.add_argument("--b-on-a", default=os.path.join(ROOT, "build", "p77", "mid-gemma-b-on-a"))
    ap.add_argument("--weak", default=os.path.join(ROOT, "build", "p75", "weak"))
    ap.add_argument("--labels", action="store_true", help="merge: then run sporc_teacher_batch.py labels → mid-agree.json")
    a = ap.parse_args(argv)
    p = paths(a.teacher, a.b_on_a)
    if a.cmd == "preview":
        A, na, da = rows_of(p["a"])
        if da or len(A) < 2000:
            print(f"preview: mid-gemma-a has {len(A)} answers ({da} dups); needs ≥ 2,000 and no dups — nothing written")
            return 3
        out = os.path.join(a.weak, "mid-agree-partial-a.json")
        cmd = [PY, "-I", os.path.join(ROOT, "Tools", "ReaderData", "sporc_teacher_batch.py"), "labels",
               os.path.join(a.teacher, "mid"), p["a"], p["q36"], out, "--show-veto", "0.85", "--no-veto-patterns", "mid"]
        print("preview:", " ".join(cmd[2:]), flush=True)
        return subprocess.run(cmd, cwd=ROOT).returncode
    status, rep, merged = gate(p)
    print("\n".join(rep), flush=True)
    if status == "hard":
        print("HARD STOP: nothing written", flush=True)
        return 2
    if status != "ok":
        print("not ready: nothing written", flush=True)
        return 3
    if a.cmd == "check":
        print("gate OK (check only, nothing written)")
        return 0
    atomic_write(p["all"], merged)
    print(f"wrote {os.path.relpath(p['all'], ROOT)} ({len(merged)} rows)", flush=True)
    if a.labels:
        cmd = [PY, "-I", os.path.join(ROOT, "Tools", "ReaderData", "sporc_teacher_batch.py"), "labels",
               os.path.join(a.teacher, "mid"), p["all"], p["q36"], os.path.join(a.weak, "mid-agree.json"),
               "--show-veto", "0.85", "--no-veto-patterns", "mid"]
        print("labels:", " ".join(cmd[2:]), flush=True)
        return subprocess.run(cmd, cwd=ROOT).returncode
    return 0


if __name__ == "__main__":
    sys.exit(main())
