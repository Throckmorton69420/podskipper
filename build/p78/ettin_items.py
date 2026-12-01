#!/usr/bin/env python3
"""Pass 78: build the Ettin-68M stage-1 training windows ONCE, in their own process, into a packed cache
(tagger.save_items → ITEMS_CACHE). Same corpus as build/p77/ettin_train.py (Gate-L environment, minus every episode of
Pass 76's 46 val shows); the training process then loads only the packed arrays (no corpus heap → no swap).
    ettin_items.py <items.npz>      env: as run-ettin.sh (BACKBONE MAXLEN EXTERNAL WEAK … HOLD_TEST HOLD_MULTIGENRE)"""
import json, os, sys, time
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab")
sys.path.insert(0, f"{ROOT}/build/p77")
import tagger as T  # noqa: E402
import reader_distill as rd  # noqa: E402
import ettin_train as ET  # noqa: E402  (val_shows: the P76 val split)
from transformers import AutoTokenizer  # noqa: E402


def main():
    out = sys.argv[1]
    assert os.environ.get("HOLD_TEST") == "1" and os.environ.get("HOLD_MULTIGENRE") == "1", "hold-outs must be on"
    t0 = time.time()
    vs = ET.val_shows()
    eps = rd.external_episodes()
    keep = [e for e in eps if rd.show_key(e["show"]) not in vs]
    for e in keep:
        e["weight"] = 1.0
    info = {"backbone": T.BACKBONE, "maxlen": T.MAXLEN, "external after hold-outs": len(eps),
            "dropped (P76 val shows)": len(eps) - len(keep), "val shows": len(vs), "train episodes": len(keep),
            "shows": len({e["show"] for e in keep}), "promo_w": T.PROMO_W}
    tok = AutoTokenizer.from_pretrained(T.BACKBONE)
    items = T.build_items(keep, tok)
    info["windows"] = len(items)
    info["tokens"] = int(sum(len(x["ids"]) for x in items))
    T.save_items(items, out, info)
    info["build seconds"] = round(time.time() - t0)
    print(json.dumps(info), flush=True)


if __name__ == "__main__":
    main()
