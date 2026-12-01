import os, sys
os.environ.setdefault("HF_HUB_OFFLINE", "1")
sys.path.insert(0, "Tools/DetectionLab")
import torch, tagger as T
dev = torch.device(sys.argv[1])
T.ATTN = "banded"; T.CTX = 0
m = T.build_model("jhu-clsp/ettin-encoder-68m").eval().to(dev)
for B, Tl in [(1, 2048), (2, 2048), (3, 1999), (16, 2048)]:
    ids = torch.randint(1000, 40000, (B, Tl), device=dev); mask = torch.ones_like(ids)
    try:
        with torch.no_grad(): h = m.enc(input_ids=ids, attention_mask=mask).last_hidden_state
        print(B, Tl, "ok", tuple(h.shape))
    except Exception as e:
        print(B, Tl, "FAIL", type(e).__name__, str(e)[:90])
