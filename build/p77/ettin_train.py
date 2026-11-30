#!/usr/bin/env python3
"""Pass 77 Track 2 training (pre-registered, build/p77/architecture-decision.md §4 + addendum): stage-1 Reader on
jhu-clsp/ettin-encoder-68m at MAXLEN 2048 over the Gate-L-checked corpus, MINUS every episode of Pass 76's 46 val
shows (kept unseen for the val-only operating-point calibration in ettin_score.py).

    ettin_train.py <out.pt>        env: BACKBONE MAXLEN EXTERNAL WEAK WEAK_W PU PU_ANCHOR WEAK_OVER_SHOW HOLD_TEST
                                        HOLD_MULTIGENRE PRE_EPOCHS SEEDS LR HEAD_LR BATCH (set by run-ettin.sh)
Writes <out.pt>.part then renames; a sidecar <out.pt>.json records the corpus counts."""
import hashlib, json, os, sys, time
ROOT = "/Users/shashankpandya/Developer/podskipper"
sys.path.insert(0, f"{ROOT}/Tools/DetectionLab")
import torch  # noqa: E402
import tagger as T  # noqa: E402
import reader_distill as rd  # noqa: E402
from transformers import AutoTokenizer  # noqa: E402


def val_shows():
    pool = json.load(open(f"{ROOT}/build/p76/s2/pool/episodes.json"))
    return {s for s in {rd.show_key(e["show"]) for e in pool} if int(hashlib.sha256(s.encode()).hexdigest(), 16) % 100 < 15}


def main():
    out = sys.argv[1]
    assert os.environ.get("HOLD_TEST") == "1" and os.environ.get("HOLD_MULTIGENRE") == "1", "hold-outs must be on"
    vs = val_shows()
    eps = rd.external_episodes()
    keep = [e for e in eps if rd.show_key(e["show"]) not in vs]
    for e in keep:
        e["weight"] = 1.0
    info = {"backbone": T.BACKBONE, "maxlen": T.MAXLEN, "external after hold-outs": len(eps),
            "dropped (P76 val shows)": len(eps) - len(keep), "val shows": len(vs), "train episodes": len(keep),
            "shows": len({e["show"] for e in keep}), "epochs": float(os.environ.get("PRE_EPOCHS", "1")),
            "seed": rd.SEEDS[0], "lr": T.LR, "head_lr": T.HEAD_LR, "batch": T.BATCH, "promo_w": T.PROMO_W}
    print(json.dumps(info), flush=True)
    T.EPOCHS = info["epochs"]
    T.SEED = rd.SEEDS[0]
    tok = AutoTokenizer.from_pretrained(T.BACKBONE)
    t0 = time.time()
    model = T.train_model(keep, tok, lambda *a: print(*a, flush=True))
    torch.save({k: v.detach().cpu() for k, v in model.state_dict().items()}, out + ".part")
    os.replace(out + ".part", out)
    info["train seconds"] = round(time.time() - t0)
    json.dump(info, open(out + ".json", "w"), indent=1)
    print("saved", out, flush=True)


if __name__ == "__main__":
    main()
