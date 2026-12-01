#!/usr/bin/env python3
"""Pass 78: build/p77/ettin_train.py (pre-registered recipe, unchanged) trained from the packed window cache
(ITEMS_CACHE, built by ettin_items.py) with the survivability knobs in the env (AMP TPAD ROWPAD BUCKET ACCUM
EMPTY_CACHE CKPT CKPT_EVERY …). Resumes from CKPT if present. Writes <out.pt>.part then renames; sidecar <out.pt>.json.
    ettin_train.py <out.pt>"""
import json, os, sys, time
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab")
import torch  # noqa: E402
import tagger as T  # noqa: E402
import reader_distill as rd  # noqa: E402
from transformers import AutoTokenizer  # noqa: E402


def main():
    out = sys.argv[1]
    assert os.environ.get("HOLD_TEST") == "1" and os.environ.get("HOLD_MULTIGENRE") == "1", "hold-outs must be on"
    assert T.ITEMS_CACHE and os.path.exists(T.ITEMS_CACHE), "build the window cache first (ettin_items.py)"
    _, info = T.load_items(T.ITEMS_CACHE)          # checks the cache's settings before anything trains
    info.update({"epochs": float(os.environ.get("PRE_EPOCHS", "1")), "seed": rd.SEEDS[0], "lr": T.LR,
                 "head_lr": T.HEAD_LR, "batch": T.BATCH, "accum": T.ACCUM, "amp": T.AMP, "items cache": T.ITEMS_CACHE})
    print(json.dumps(info), flush=True)
    T.EPOCHS = info["epochs"]
    T.SEED = rd.SEEDS[0]
    tok = AutoTokenizer.from_pretrained(T.BACKBONE)
    t0 = time.time()
    model = T.train_model([], tok, lambda *a: print(*a, flush=True))
    torch.save({k: v.detach().cpu() for k, v in model.state_dict().items()}, out + ".part")
    os.replace(out + ".part", out)
    info["train seconds (this attempt)"] = round(time.time() - t0)
    json.dump(info, open(out + ".json", "w"), indent=1)
    print("saved", out, flush=True)


if __name__ == "__main__":
    main()
