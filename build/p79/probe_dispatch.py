import os, sys
os.environ.setdefault("HF_HUB_OFFLINE", "1")
sys.path.insert(0, "Tools/DetectionLab")
import torch, tagger as T
import transformers.integrations.sdpa_attention as S
calls = {"sdpa": 0}
orig = S.sdpa_attention_forward
def spy(*a, **k):
    calls["sdpa"] += 1; return orig(*a, **k)
S.sdpa_attention_forward = spy
T.register_banded_attention()
from transformers import AttentionInterface
fn = AttentionInterface._global_mapping["banded_sdpa"]
info = {}
def wrap(module, q, k, v, mask, **kw):
    info.setdefault("seen", []).append((None if mask is None else (mask.dtype, tuple(mask.shape)), kw.get("sliding_window")))
    return fn(module, q, k, v, mask, **kw)
AttentionInterface.register("banded_sdpa", wrap)
for dev in sys.argv[1:]:
    T.CTX = 0; T.ATTN = ""
    m = T.build_model("jhu-clsp/ettin-encoder-68m").eval().to(dev)
    m.enc.config._attn_implementation = "banded_sdpa"
    info.clear(); calls["sdpa"] = 0
    ids = torch.randint(1000, 40000, (3, 2048), device=dev); mask = torch.ones_like(ids); mask[1, 1500:] = 0
    with torch.no_grad(): m.enc(input_ids=ids, attention_mask=mask)
    print(dev, len(info.get("seen", [])), "layers via banded;", calls["sdpa"], "fell back;", sorted(set(map(str, info.get("seen", []))))[:3])
