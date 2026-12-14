#!/usr/bin/env python3
"""Pass 88: can Kaggle's TPU v5e-8 (20 h/week per account, unused so far) label SPoRC shards like the T4 lab kernels?
Smoke on ONE chip: the tagger's encoder runs on XLA at one fixed shape [16, 2048] (padded windows; one compile), the
sentence pooling (cumsum + span gather) and head on the host — XLA would recompile for every batch's own length and
span count otherwise. e150 + S3b on the first N episodes of new5-episodes-0.json (already labelled on T4 by lab5a), at
matmul precision "default" (bf16 passes) and "highest" (fp32). Writes s/ep and the log-probs for a parity check:
/kaggle/working/tpu-<prec>-<model>.npz + tpu1.json."""
import glob, json, os, shutil, subprocess, sys, time
W = "/kaggle/working"; KIN = "/kaggle/input"; N = int(os.environ.get("N", "60"))
def find(n): return sorted(glob.glob(f"{KIN}/**/{n}", recursive=True))[0]
report = {}
try:
    import torch_xla
except ImportError:
    r = subprocess.run([sys.executable, "-m", "pip", "install", "-q", "torch_xla[tpu]", "-f", "https://storage.googleapis.com/libtpu-releases/index.html"], capture_output=True, text=True)
    report["pip"] = (r.stdout + r.stderr)[-2000:]
import numpy as np, torch
import torch_xla, torch_xla.core.xla_model as xm
report["versions"] = {"torch": torch.__version__, "torch_xla": torch_xla.__version__}
print(report, flush=True)
os.makedirs(f"{W}/code", exist_ok=True); shutil.copy(find("tagger86.py"), f"{W}/code/tagger.py")
os.environ.update(MAXLEN="2048"); os.environ.pop("INIT", None); sys.path.insert(0, f"{W}/code")
import tagger as T
from transformers import AutoTokenizer
DEV = xm.xla_device(); B, LEN = 16, 2048


def xla_pooled(self, ids, mask, spans):
    """Tagger.pooled with the encoder on the TPU at a fixed [16, 2048]; pooling on the host in fp32 (as Pass 78)."""
    n, t = ids.shape
    I = torch.full((B, LEN), T_PAD, dtype=torch.long); M = torch.zeros((B, LEN), dtype=torch.long); M[:, 0] = 1
    I[:n, :t] = ids; M[:n, :t] = mask
    h = self._xenc(input_ids=I.to(DEV), attention_mask=M.to(DEV)).last_hidden_state
    h = h[:n].float().cpu()[:, :t]
    cs = torch.cumsum(h, dim=1); cs = torch.cat([torch.zeros_like(cs[:, :1]), cs], dim=1)
    b, s, e = spans[:, 0], spans[:, 1], spans[:, 2]
    return (cs[b, e] - cs[b, s]) / (e - s).clamp(min=1).unsqueeze(1).to(h.dtype)


def load(backbone, pt):
    global T_PAD
    T.BACKBONE = backbone; tok = AutoTokenizer.from_pretrained(backbone); T_PAD = tok.pad_token_id
    m = T.build_model(backbone); m.load_state_dict({k: v.float() for k, v in torch.load(find(pt), map_location="cpu").items()})
    m = T.half_rounded(m).eval()
    import copy
    m._xenc = copy.deepcopy(m.enc).to(DEV).eval()
    m.pooled = xla_pooled.__get__(m)
    return tok, m


T_PAD = 0
eps = json.load(open(find("new5-episodes-0.json")))[:N]
for prec in ("default", "highest"):
    try:
        torch_xla._XLAC._xla_set_mat_mul_precision(prec)
    except Exception as ex:
        report[f"{prec}-precision-error"] = str(ex)[:300]
    for name, bb, pt in (("e150", "jhu-clsp/ettin-encoder-150m", "e150.pt"), ("s3b", "jhu-clsp/ettin-encoder-68m", "s3b.pt")):
        tok, m = load(bb, pt); out = {}; t0 = time.time(); first = None
        for i, e in enumerate(eps):
            ep = {"sents": e["sents"], "labels": [None] * len(e["sents"]), "weight": 1.0}
            with torch.no_grad():
                T.BACKBONE = bb; P = T.predict(m, ep, tok)
            out[e["k"]] = np.log(np.clip(P.astype(np.float64), 1e-6, 1.0)).astype(np.float16)
            if i == 0: first = time.time() - t0; t1 = time.time()
        rate = (time.time() - t1) / max(len(eps) - 1, 1)
        np.savez_compressed(f"{W}/tpu-{prec}-{name}.npz", **out)
        report[f"{prec}-{name}"] = {"first_ep_s (compile)": round(first, 1), "s_per_ep": round(rate, 3)}
        print(prec, name, report[f"{prec}-{name}"], flush=True)
        del m; import gc; gc.collect()
json.dump(report, open(f"{W}/tpu1.json", "w"), indent=1); print(json.dumps(report, indent=1))
