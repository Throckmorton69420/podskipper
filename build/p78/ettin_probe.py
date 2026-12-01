#!/usr/bin/env python3
"""Pass 78: realistic speed/memory probe of the Ettin-68M stage-1 recipe on this Mac — the exact training corpus
(Gate-L environment, minus Pass 76's 46 val shows, as build/p77/ettin_train.py), PROBE=n optimiser steps over the real
shuffled order (variable-length windows, not one repeated batch), a progress line every LOG_EVERY steps with s/step,
MPS allocated/driver GiB and system swap. Writes a JSON summary: the step-time trend (first vs last quarter), peak
memory, swap growth, checkpoint write time.
    ettin_probe.py <summary.json>     env: the run's training env + AMP TPAD ROWPAD BUCKET GRAD_CKPT ACCUM EMPTY_CACHE
                                           PROBE LOG_EVERY CKPT CKPT_EVERY"""
import json, os, re, subprocess, sys, time
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab")
sys.path.insert(0, f"{ROOT}/build/p77")
import tagger as T  # noqa: E402
import reader_distill as rd  # noqa: E402
import ettin_train as ET  # noqa: E402
from transformers import AutoTokenizer  # noqa: E402


def swap_gib():
    out = subprocess.run(["sysctl", "-n", "vm.swapusage"], capture_output=True, text=True).stdout
    m = re.search(r"used = ([\d.]+)M", out)
    return float(m.group(1)) / 1024 if m else -1.0


def footprint_gib():
    out = subprocess.run(["footprint", "-p", str(os.getpid())], capture_output=True, text=True).stdout
    m = re.search(r"phys_footprint: ([\d.]+) (KB|MB|GB)", out)
    return round(float(m.group(1)) / {"KB": 2**20, "MB": 1024, "GB": 1}[m.group(2)], 2) if m else -1.0


def main():
    out = sys.argv[1]
    assert os.environ.get("HOLD_TEST") == "1" and os.environ.get("HOLD_MULTIGENRE") == "1", "hold-outs must be on"
    if T.ITEMS_CACHE and os.path.exists(T.ITEMS_CACHE):
        keep = []                                  # train_model loads the packed windows
    else:
        vs = ET.val_shows()
        keep = [e for e in rd.external_episodes() if rd.show_key(e["show"]) not in vs]
        for e in keep:
            e["weight"] = 1.0
    T.EPOCHS = float(os.environ.get("PRE_EPOCHS", "1"))
    T.SEED = rd.SEEDS[0]
    tok = AutoTokenizer.from_pretrained(T.BACKBONE)
    rows, ck_times, swap0 = [], [], swap_gib()
    t_ck = [None]

    def log(*a):
        line = " ".join(str(x) for x in a)
        m = re.search(r"step (\d+)/\d+ .*· ([\d.]+) s/step .*mps ([\d.]+)/([\d.]+) GiB", line)
        if m:
            rows.append({"step": int(m.group(1)), "s_per_step": float(m.group(2)), "alloc": float(m.group(3)),
                         "driver": float(m.group(4)), "swap": round(swap_gib(), 2),
                         "footprint": footprint_gib()})
            line += " · swap %.2f GiB · process %.2f GiB" % (rows[-1]["swap"], rows[-1]["footprint"])
            t_ck[0] = time.time()
        if "checkpoint at step" in line and t_ck[0]:
            ck_times.append(round(time.time() - t_ck[0], 1))
        print(line, flush=True)

    t0 = time.time()
    T.train_model(keep, tok, log)
    q = max(1, len(rows) // 4)
    first, last = rows[1:1 + q], rows[-q:]          # rows[0] includes warm-up compilation
    mean = lambda r: round(sum(x["s_per_step"] for x in r) / max(1, len(r)), 3)
    summary = {"env": {k: os.environ.get(k) for k in ("BACKBONE", "MAXLEN", "BATCH", "ACCUM", "AMP", "TPAD", "ROWPAD",
                                                      "BUCKET", "GRAD_CKPT", "EMPTY_CACHE", "PROBE", "LEAN", "ITEMS_CACHE",
                                                      "PYTORCH_MPS_HIGH_WATERMARK_RATIO", "PYTORCH_MPS_LOW_WATERMARK_RATIO")},
               "rows": rows, "first_quarter_s_per_step": mean(first), "last_quarter_s_per_step": mean(last),
               "trend_last_over_first": round(mean(last) / max(1e-9, mean(first)), 3),
               "peak_driver_gib": max(r["driver"] for r in rows), "peak_alloc_gib": max(r["alloc"] for r in rows),
               "peak_process_gib": max(r["footprint"] for r in rows),
               "swap_start_gib": round(swap0, 2), "swap_end_gib": rows[-1]["swap"], "checkpoint_write_s": ck_times,
               "wall_s": round(time.time() - t0)}
    if os.environ.get("CKPT"):
        p = os.environ["CKPT"]
        summary["checkpoint_bytes"] = os.path.getsize(p) if os.path.exists(p) else None
    json.dump(summary, open(out, "w"), indent=1)
    print(json.dumps({k: v for k, v in summary.items() if k != "rows"}), flush=True)


if __name__ == "__main__":
    main()
