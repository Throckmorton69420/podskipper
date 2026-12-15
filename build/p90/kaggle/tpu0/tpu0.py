#!/usr/bin/env python3
"""Pass 90 P3 step 1: does Kaggle's TPU v5e-8 run the Reader's DAPT? Self-contained (no datasets; Ettin from the Hub).
 1. versions + device count;
 2. parity: Ettin-400M MLM forward on one real SPoRC window [1, 2048] — CPU fp32 vs XLA at matmul precision
    "highest" and "default" (bf16 passes): max |Δ log-prob| over the vocabulary and min token cosine of hidden states;
 3. training throughput: data-parallel masked-LM steps on all chips (xmp), bf16 autocast, AdamW, per-chip batch
    2/4/8 x 2048 at a fixed shape (one compile per batch size), tokens/s and step s; peak HBM where reported.
Writes /kaggle/working/tpu0.json (+ stdout)."""
import json, os, subprocess, sys, time, traceback
W = "/kaggle/working"; R = {"t0": time.time()}
def save():
    json.dump(R, open(f"{W}/tpu0.json", "w"), indent=1, default=str)
def _ok():
    r = subprocess.run([sys.executable, "-c", "import torch, torch_xla, torch_xla.core.xla_model; print(torch.__version__, torch_xla.__version__)"], capture_output=True, text=True)
    return r.returncode == 0, (r.stdout + r.stderr)[-600:]


def _pip(*a):
    r = subprocess.run([sys.executable, "-m", "pip", "install", "-q", *a], capture_output=True, text=True)
    return (r.stdout + r.stderr)[-800:]


def setup():
    """Kaggle's TPU image (Python 3.13) shipped a torch_xla whose _XLAC doesn't match its torch (15 Dec: undefined
    symbol c10::TensorImpl::is_non_overlapping_and_dense_custom). Pin torch (CPU wheel) to torch_xla's version."""
    import importlib.metadata as md
    def ver(p):
        try: return md.version(p)
        except Exception: return None
    R["preinstalled"] = {p: ver(p) for p in ("torch", "torch_xla", "libtpu", "jax", "jaxlib", "transformers")}
    ok, msg = _ok(); R["setup"] = [("as shipped", ok, msg)]
    if ok: return
    CPU = ["--index-url", "https://download.pytorch.org/whl/cpu", "--extra-index-url", "https://pypi.org/simple"]
    xv = (ver("torch_xla") or "").split("+")[0]
    if xv:
        mm = ".".join(xv.split(".")[:2])
        R["setup"].append(("pin torch to torch_xla " + xv, _pip(f"torch=={mm}.*", *CPU)))
        ok, msg = _ok(); R["setup"].append(("after pin", ok, msg))
        if ok: return
    R["setup"].append(("latest torch_xla[tpu]", _pip("-U", "torch_xla[tpu]", "-f", "https://storage.googleapis.com/libtpu-releases/index.html")))
    xv = ver("torch_xla").split("+")[0]; mm = ".".join(xv.split(".")[:2])
    R["setup"].append(("pin torch to torch_xla " + xv, _pip(f"torch=={mm}.*", *CPU)))
    ok, msg = _ok(); R["setup"].append(("after latest", ok, msg))
    if not ok:
        save(); print(json.dumps(R, indent=1, default=str)); sys.exit(1)


if sys.argv[1:] != ["parity"]:
    setup(); save(); print(R, flush=True)
try:
    from transformers import ModernBertModel  # noqa
except Exception:
    subprocess.run([sys.executable, "-m", "pip", "install", "-q", "-U", "transformers>=4.48"], capture_output=True, text=True)
import numpy as np, torch, transformers
import torch_xla, torch_xla.core.xla_model as xm, torch_xla.runtime as xr
DEVICE = getattr(torch_xla, "device", None) or xm.xla_device
SYNC = getattr(torch_xla, "sync", None) or xm.mark_step
R["versions"] = {"torch": torch.__version__, "torch_xla": torch_xla.__version__, "transformers": transformers.__version__}
print(R, flush=True); save()
NAME = "jhu-clsp/ettin-encoder-400m"; L = 2048
IDS = [50281, 60, 46, 3016, 1864, 45516, 2637, 62, 733, 434, 9037, 11289, 273, 253, 346, 25582, 494, 20361, 4008, 449, 1244, 309, 1353, 634, 3167, 13, 9069, 460, 15, 11056, 327, 253, 2086, 310, 13114, 27286, 15, 754, 434, 253, 1481, 273, 2608, 2793, 323, 10834, 6972, 13, 253, 1881, 14, 41571, 1113, 2567, 326, 28087, 562, 273, 5559, 15, 844, 1472, 1469, 281, 2312, 670, 752, 352, 434, 751, 281, 2216, 253, 4588, 2793, 273, 1633, 326, 9193, 751, 5859, 14459, 15, 13114, 13, 6701, 594, 1199, 323, 1146, 327, 253, 2086, 15, 11239, 368, 13, 9069, 15, 309, 1353, 2221, 9049, 670, 436, 984, 309, 1353, 816, 39974, 407, 512, 273, 436, 4302, 15, 1292, 309, 971, 281, 1265, 342, 247, 1652, 2926, 670, 896, 672, 309, 369, 3652, 8078, 11554, 13, 253, 8266, 2579, 327, 253, 4384, 15, 831, 310, 751, 884, 1107, 3622, 1024, 15, 1292, 581, 273, 253, 1511, 22507, 326, 359, 4307, 342, 369, 247, 5599, 4907, 4744, 3759, 43893, 15, 1244, 344, 574, 3562, 1142, 13, 1142, 5389, 36622, 15, 1292, 309, 33048, 4456, 581, 673, 672, 359, 497, 5015, 326, 344, 2183, 479, 253, 2926, 670, 789, 326, 344, 858, 20462, 512, 253, 1745, 3756, 323, 253, 4382, 14584, 326, 497, 908, 275, 253, 8141, 29024, 11321, 15, 1893, 10793, 581, 273, 253, 6251, 327, 253, 9729, 13, 352, 434, 751, 37005, 327, 581, 273, 616, 12646, 13, 326, 369, 512, 1060, 964, 11739, 13, 10902, 15, 1310, 368, 858, 512, 326, 5017, 13, 285, 309, 1900, 1869, 13, 39361, 13, 752, 247, 794, 5691, 326, 651, 320, 15, 1422, 1472, 6153, 4588, 19069, 323, 5017, 326, 816, 2506, 626, 2226, 15, 1244, 840, 594, 672, 309, 3735, 13, 309, 369, 5611, 281, 368, 285, 309, 369, 751, 13, 12506, 13, 359, 943, 513, 436, 21110, 15, 309, 369, 751, 13, 12506, 13, 39361, 15, 831, 9193, 751, 352, 9193, 751, 359, 1472, 275, 247, 1533, 273, 5859, 14459, 15, 46759, 326, 4446, 3746, 15, 2064, 434, 11720, 6896, 84, 285, 9711, 19519, 285, 512, 273, 253, 5017, 359, 8899, 598, 342, 15, 1292, 368, 1472, 2686, 2403, 271, 5673, 281, 1633, 326, 359, 13, 247, 2159, 1180, 273, 1107, 3622, 13, 812, 417, 1014, 8564, 15, 1422, 1472, 2403, 25497, 921, 269, 2244, 15, 2064, 434, 14331, 964, 6089, 13, 309, 1599, 13, 359, 5604, 1928, 1077, 27949, 281, 320, 275, 436, 2317, 15, 1244, 352, 434, 11755, 326, 368, 3324, 598, 326, 1650, 13, 984, 326, 434, 1048, 644, 3686, 273, 619, 4279, 17119, 2628, 13, 326, 309, 3078, 281, 513, 13, 310, 2216, 512, 273, 1110, 1663, 4484, 19069, 323, 5579, 285, 6440, 15, 1244, 594, 309, 476, 7964, 14588, 342, 253, 8141, 29024, 1650, 15, 754, 753, 352, 369, 2221, 4484, 13, 984, 309, 1599, 13, 368, 9093, 8564, 20462, 342, 690, 1445, 3884, 13, 533, 642, 7658, 15, 10154, 32, 6975, 352, 434, 417, 1663, 1014, 4158, 964, 733, 434, 816, 1445, 387, 326, 1127, 15, 1292, 326, 5017, 310, 816, 13, 352, 434, 594, 4956, 285, 1364, 320, 816, 247, 11010, 281, 320, 2104, 281, 513, 326, 2238, 273, 5017, 15, 1292, 368, 403, 13, 368, 1472, 20462, 13, 368, 1472, 37676, 13, 368, 1472, 4283, 247, 2285, 323, 690, 273, 253, 5017, 326, 13, 751, 309, 753, 13, 751, 359, 4571, 626, 1014, 8564, 15, 309, 1053, 626, 1014, 871, 15, 6975, 835, 513, 368, 1014, 1265, 32, 9870, 13, 309, 1833, 2028, 368, 752, 13, 1339, 479, 1642, 368, 13, 849, 858, 368, 755, 3686, 273, 715, 436, 1899, 32, 1737, 3686, 273, 3977, 598, 281, 436, 1798, 2554, 32, 6089, 13, 309, 5476, 672, 309, 2238, 273, 1007, 896, 387, 253, 14545, 2112, 619, 5249, 13, 309, 1158, 627, 434, 644, 436, 3626, 3686, 273, 7462, 3535, 281, 436, 15171, 273, 14149, 4302, 285, 952, 285, 3686, 273, 9745, 326, 747, 4302, 281, 247, 1781, 1180, 273, 12633, 964, 1244, 594, 1014, 672, 309, 1158, 896, 281, 752, 309, 369, 2509, 326, 18521, 6836, 13, 323, 1650, 13, 436, 369, 896, 1475, 6157, 13, 987, 672, 253, 41823, 369, 816, 2238, 273, 3551, 562, 15, 1244, 638, 14, 40887, 1897, 13, 627, 369, 247, 2257, 273, 4722, 789, 1469, 327, 275, 253, 2317, 1475, 13, 368, 452, 436, 6109, 2813, 15, 1422, 812, 513, 1841, 751, 29908, 285, 13, 273, 2282, 13, 1379, 7968, 13, 533, 840, 359, 497, 387, 253, 260, 14147, 273, 512, 841, 643, 3510, 273, 897, 2219, 326, 368, 476, 513, 342, 326, 1652, 2181, 326, 368, 452, 275, 634, 1133, 390, 275, 634, 11320, 15, 1244, 594, 13, 309, 1871, 1333, 4983, 2393, 327, 432, 18521, 6836, 285, 840, 846, 18521, 6836, 13, 309, 2427, 281, 26252, 285, 326, 369, 387, 253, 673, 835, 597, 497, 816, 4704, 281, 3324, 616, 4684, 13, 616, 9374, 1546, 5673, 562, 273, 15685, 285, 1379, 352, 715, 2791, 15, 1244, 594, 597, 497, 2820, 281, 3662, 247, 2257, 273, 4722, 3533, 1475, 849, 1057, 247, 9374, 1546, 5673, 2238, 273, 789, 275, 253, 3811, 2316, 32, 1359, 513, 368, 13398, 4318, 342, 326, 347, 973, 32, 1244, 969, 13, 436, 369, 638, 3686, 273, 1907, 253, 5559, 17762, 320, 2439, 247, 12190, 273, 4095, 275, 634, 1728, 15, 1244, 594, 323, 479, 13, 352, 9193, 751, 352, 434, 644, 3686, 273, 247, 3626, 3213, 15, 309, 369, 13476, 984, 309, 369, 387, 5559, 2168, 285, 309, 369, 2444, 327, 247, 2285, 326, 369, 1077, 1199, 7106, 327, 2820, 281, 4979, 253, 1039, 326, 952, 2075, 15, 1244, 594, 1158, 512, 1841, 3686, 273, 5559, 2075, 15, 1244, 969, 13, 309, 1158, 5046, 17755, 281, 1841, 326, 671, 19837, 3746, 715, 952, 434, 15363, 4852, 15, 1244, 594, 326, 434, 1529, 23176, 2181, 15, 1292, 10902, 13, 309, 4925, 562, 281, 253, 2285, 15, 309, 8344, 326, 253, 2285, 369, 4983, 281, 1756, 285, 816, 3053, 690, 16072, 627, 15, 1244, 10902, 13, 581, 2181, 3977, 281, 1529, 15, 1244, 1024, 1740, 1107, 1996, 13, 352, 434, 644, 247, 1270, 9549, 15, 1893, 2080, 13, 285, 352, 434, 644, 283, 309, 1928, 1077, 27949, 281, 320, 275, 247, 2317, 15, 11739, 13, 642, 5419, 6034, 13, 4555, 15, 2064, 434, 4484, 15, 1893, 752, 434, 253, 2285, 751, 32, 309, 651, 751, 281, 1158, 273, 441, 347, 247, 283, 417, 12401, 752, 368, 1537, 923, 352, 323, 643, 1885, 2216, 6671, 15, 1244, 594, 670, 2716, 253, 2285, 403, 8607, 285, 670, 2716, 403, 22507, 15, 1244, 327, 253, 2561, 1930, 13, 368, 812, 2740, 326, 715, 18276, 2561, 285, 11745, 2561, 15, 1623, 253, 2216, 1930, 13, 359, 452, 247, 5878, 273, 22507, 15, 1244, 594, 359, 452, 952, 326, 13, 273, 2282, 13, 1705, 432, 1077, 3676, 1885, 2216, 24550, 964, 844, 671, 403, 2444, 283, 47199, 342, 776, 9137, 285, 776, 7138, 2285, 15, 1284, 368, 476, 8564, 13, 776, 7138, 13, 359, 1472, 247, 21629, 2567, 285, 816, 2820, 281, 2489, 3686, 273, 751, 247, 11692, 1416, 15, 1244, 368, 1663, 2238, 273, 1756, 253, 7138, 310, 1633, 326, 359, 671, 7832, 342, 327, 253, 9137, 1930, 15, 1244, 840, 359, 671, 452, 247, 1387, 273, 22507, 665, 403, 1077, 13, 1077, 22500, 670, 4812, 5657, 15, 1244, 594, 347, 368, 476, 8564, 13, 253, 11369, 1232, 323, 849, 1881, 14, 41571, 8458, 2686, 755, 4270, 310, 2221, 4722, 15, 1244, 326, 671, 3637, 949, 327, 253, 4588, 24824, 15, 1310, 368, 1472, 271, 16518, 285, 368, 1472, 2403, 247, 1818, 281, 776, 2127, 2613, 285, 368, 403, 1469, 281, 11929, 326, 715, 247, 3727, 13, 326, 4588, 24824, 310, 2221, 4722, 15, 1244, 594, 368, 476, 8564, 627, 310, 247, 4484, 4968, 873, 326, 434, 908, 26506, 347, 973, 326, 359, 671, 2770, 327, 964, 5531, 13, 10902, 15, 1621, 13, 309, 8715, 626, 2686, 2783, 326, 15, 1292, 627, 434, 671, 247, 19999, 1180, 273, 5304, 5904, 326, 309, 452, 2326, 3686, 273, 1652, 14584, 40396, 1060, 285, 627, 273, 752, 253, 1113, 11403, 285, 5017, 751, 326, 15, 309, 8564, 247, 2257, 273, 2216, 789, 4566, 715, 326, 964, 11739, 13, 352, 9106, 1057, 15, 24697, 13, 776, 1421, 17039, 665, 16633, 327, 512, 273, 253, 4812, 4968, 5017, 13, 703, 3249, 432, 25565, 7873, 13, 323, 1650, 13, 534, 368, 3164, 871, 13, 556, 751, 247, 3676, 2892, 275, 253, 24426, 273, 1663, 2570, 1491, 15, 1244, 326, 434, 247, 5699, 629, 273, 752, 359, 513, 13, 1097, 327, 253, 10630, 1930, 285, 26506, 327, 253, 4968, 5239, 326, 359, 789, 342, 964, 11739, 13, 10902, 13, 326, 434, 1270, 15, 25714, 15, 1893, 309, 1353, 2119, 359, 1833, 452, 625, 3533, 670, 849, 253, 2285, 2987, 285, 512, 273, 326, 2238, 273, 5017, 15, 1292, 352, 651, 320, 4722, 281, 4089, 368, 2312, 670, 253, 1895, 368, 1472, 2820, 281, 8415, 1060, 15, 309, 452, 247, 1048, 4114, 275, 9093, 751, 14121, 494, 8238, 285, 28572, 1475, 21834, 15, 25053, 272, 556, 1900, 644, 247, 1943, 629, 273, 619, 1495, 15, 309, 8899, 598, 275, 253, 35821, 273, 12226, 15, 733, 369, 1077, 2590, 281, 479, 13, 3965, 2393, 327, 13, 326, 368, 1904, 626, 755, 281, 10078, 275, 5948, 604, 368, 1904, 626, 452, 247, 1113, 15, 1244, 326, 310, 417, 760, 751, 432, 271, 28092, 1127, 273, 1859, 15, 1707, 403, 9828, 273, 952, 326, 3365, 476, 626, 4446, 13, 533, 309, 671, 8156, 2378, 309, 4395, 715, 8750, 8238, 13, 751, 5003, 10765, 13, 1024, 309, 3153, 275, 4693, 13, 326, 352, 434, 2221, 8312, 15, 844, 1918, 598, 594, 1199, 273, 776, 2846, 281, 12832, 253, 6278, 20541, 273, 776, 2846, 13, 9940, 281, 3672, 835, 368, 812, 816, 3150, 407, 7824, 15, 1244, 594, 309, 1900, 3543, 1663, 7052, 670, 326, 15, 309, 369, 1900, 1077, 3206, 275, 253, 5003, 10765, 13696, 20706, 285, 1841, 751, 326, 15, 1281, 434, 816, 1089, 253, 987, 6654, 13, 534, 310, 309, 1158, 581, 273, 253, 4606, 2139, 309, 1353, 594, 17755, 281, 436, 13, 281, 253, 1895, 368, 1472, 2820, 281, 8415, 13, 534, 310, 8558, 352, 9193, 751, 581, 273, 5252, 964, 733, 310, 15, 309, 1599, 13, 326, 434, 247, 1943, 13, 326, 310, 387, 253, 2798, 273, 3253, 326, 359, 513, 387, 10834, 6972, 15, 1244, 352, 434, 581, 273, 253, 1841, 326, 359, 1928, 1077, 1175, 670, 26506, 984, 352, 434, 247, 1943, 629, 273, 776, 4812, 4466, 15, 1244, 309, 1158, 11648, 310, 1663, 8877, 407, 326, 7517, 15, 309, 8899, 598, 275, 253, 35821, 273, 10128, 13, 285, 352, 369, 3686, 273, 2074, 275, 253, 3282, 326, 368, 3053, 6276, 347, 253, 7017, 326, 368, 812, 755, 326, 6254, 434, 7981, 285, 840, 2238, 273, 751, 634, 9659, 285, 512, 1110, 3510, 273, 1841, 15, 1244, 594, 752, 309, 5476, 253, 806, 2181, 326, 5046, 326, 3249, 281, 2564, 323, 479, 310, 253, 958, 326, 309, 1158, 752, 15265, 684, 253, 2285, 285, 359, 347, 22507, 310, 326, 359, 403, 9745, 1881, 14, 41571, 4302, 281, 253, 11843, 15, 1244, 594, 352, 434, 417, 670, 816, 3686, 273, 20462, 247, 13, 271, 8214, 370, 2313, 13, 933, 1113, 326, 952, 275, 34413, 10947, 403, 1469, 281, 452, 2289, 281, 15, 733, 1663, 310, 271, 5107, 281, 3324, 1881, 14, 41571, 4302, 281, 15363, 952, 15, 1244, 326, 434, 752, 309, 1158, 359, 1472, 2509, 13, 323, 1650, 13, 275, 21809, 15, 1244, 594, 247, 1943, 629, 273, 752, 359, 1472, 2820, 281, 513, 275, 841, 2393, 1897, 310, 326, 359, 871, 326, 2761, 11648, 13, 285, 309, 1158, 352, 434, 4999, 281, 1333, 11648, 326, 28742, 342, 441, 3063, 13, 352, 310, 616, 806, 2793, 275, 247, 1881, 14, 41571, 1113, 15, 1244, 594, 247, 1943, 629, 273, 752, 359, 2770, 327, 310, 1663, 4517, 15, 1244, 849, 513, 359, 22846, 4517, 875, 776, 4302, 285, 776, 26825, 32, 2064, 434, 752, 359, 2238, 273, 923, 347, 1663, 3686, 273, 13, 253, 806, 3686, 273, 1663, 1029, 1268, 4736, 326, 359, 1472, 2820, 281, 513, 275, 841, 2393, 1897, 964, 11739, 13, 352, 1663, 310, 15, 309, 1599, 13, 359, 2312, 247, 2257, 670, 4517, 275, 2216, 15, 1244, 1014, 512, 253, 1039, 1066, 281, 849, 253, 1039, 275, 534, 368, 50282]


def parity():
    from transformers import AutoModelForMaskedLM
    ids = torch.tensor([IDS]); mask = torch.ones_like(ids)
    m = AutoModelForMaskedLM.from_pretrained(NAME, attn_implementation="sdpa").float().eval()
    with torch.no_grad():
        o = m(input_ids=ids, attention_mask=mask, output_hidden_states=True)
    ref_lp = torch.log_softmax(o.logits.double(), -1); ref_h = o.hidden_states[-1][0].double()
    dev = DEVICE(); mx = m.to(dev)
    for prec in ("highest", "default"):
        try:
            torch_xla._XLAC._xla_set_mat_mul_precision(prec)
        except Exception as ex:
            R[f"parity-{prec}-precision-error"] = str(ex)[:200]
        t = time.time()
        with torch.no_grad():
            ox = mx(input_ids=ids.to(dev), attention_mask=mask.to(dev), output_hidden_states=True)
            lp = torch.log_softmax(ox.logits.double().cpu(), -1); h = ox.hidden_states[-1][0].double().cpu()
        cos = (h * ref_h).sum(-1) / (h.norm(dim=-1) * ref_h.norm(dim=-1))
        p, q = lp.exp(), ref_lp.exp()
        R[f"parity-{prec}"] = {"first_s": round(time.time() - t, 1), "max_abs_dlogp_top": float((lp - ref_lp).gather(-1, ref_lp.argmax(-1, keepdim=True)).abs().max()),
                               "max_abs_dp": float((p - q).abs().max()), "argmax_agree": float((lp.argmax(-1) == ref_lp.argmax(-1)).double().mean()),
                               "min_tok_cos": float(cos.min()), "mean_tok_cos": float(cos.mean())}
        print(prec, R[f"parity-{prec}"], flush=True); save()
    torch_xla._XLAC._xla_set_mat_mul_precision("default")


def train_worker(index, bs, steps, q):
    import torch_xla.core.xla_model as xm
    from transformers import AutoModelForMaskedLM
    dev = DEVICE(); torch.manual_seed(index)
    m = AutoModelForMaskedLM.from_pretrained(NAME, attn_implementation="sdpa").to(dev).train()
    if os.environ.get("GC") == "1": m.gradient_checkpointing_enable()
    opt = torch.optim.AdamW(m.parameters(), lr=1e-5, weight_decay=0.01)
    vocab = m.config.vocab_size; base = torch.tensor(IDS)
    times = []
    for s in range(steps):
        ids = base.roll(int(torch.randint(0, L, (1,)))).unsqueeze(0).repeat(bs, 1)
        lab = torch.full_like(ids, -100); msk = torch.rand(ids.shape) < 0.3
        lab[msk] = ids[msk]; inp = ids.clone(); inp[msk] = 50284 if vocab > 50284 else 4
        t = time.time()
        with torch.autocast("xla", dtype=torch.bfloat16):
            out = m(input_ids=inp.to(dev), attention_mask=torch.ones_like(inp).to(dev), labels=lab.to(dev))
        out.loss.backward(); xm.optimizer_step(opt); opt.zero_grad(set_to_none=True)
        SYNC(); loss = float(out.loss.detach().cpu())
        times.append(time.time() - t)
        if index == 0: print(f"bs {bs} step {s} {times[-1]:.2f}s loss {loss:.3f}", flush=True)
    mem = None
    try:
        mem = xm.get_memory_info(dev)
    except Exception as ex:
        mem = str(ex)[:100]
    if index == 0:
        st = float(np.median(times[3:])) if len(times) > 4 else times[-1]
        res = {"compile_s": round(times[0], 1), "step_s": round(st, 3), "tok_per_s_total": round(bs * L * xr.world_size() / st),
               "world": xr.world_size(), "mem": mem}
        json.dump(res, open(f"{W}/train-bs{bs}{os.environ.get('GC', '')}.json", "w"), default=str)


def train(bs):
    import torch_xla.distributed.xla_multiprocessing as xmp
    try:
        xmp.spawn(train_worker, args=(bs, 12, None))
        R[f"train-bs{bs}{os.environ.get('GC', '')}"] = json.load(open(f"{W}/train-bs{bs}{os.environ.get('GC', '')}.json"))
    except Exception as ex:
        R[f"train-bs{bs}{os.environ.get('GC', '')}-error"] = traceback.format_exc()[-1500:]
    print(bs, R.get(f"train-bs{bs}{os.environ.get('GC', '')}"), flush=True); save()


if __name__ == "__main__":
    # parity in a child process: the parent must not own a TPU client before xmp.spawn
    pr = subprocess.run([sys.executable, __file__, "parity"], capture_output=True, text=True, timeout=3600) if sys.argv[1:] != ["parity"] else None
    if sys.argv[1:] == ["parity"]:
        try: parity()
        except Exception: R["parity-error"] = traceback.format_exc()[-1500:]; save()
        sys.exit(0)
    R.update({k: v for k, v in json.load(open(f"{W}/tpu0.json")).items() if k.startswith("parity")})
    R["parity-stdout"] = pr.stdout[-1500:] + pr.stderr[-1500:]; save()
    for bs in (4, 8, 2):
        train(bs)
        if f"train-bs{bs}" in R and bs == 8: break
    if not any(k.startswith("train-bs") and not k.endswith("error") for k in R):
        os.environ["GC"] = "1"; train(8)
    R["total_s"] = round(time.time() - R["t0"]); save(); print(json.dumps(R, indent=1, default=str))
