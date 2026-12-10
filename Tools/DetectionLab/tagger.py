#!/usr/bin/env python3
"""PodSkipper's own reader, full strength (pass 25): a small transformer that
labels every sentence of an episode (C A S N I O) from the sentence and the
sentences around it — the job Apple's on-device model did, without Apple's
model, so iOS's limit on that model (locked, on battery) no longer matters.

    tagger.py loso  [groups…]   leave-one-show-out: out-of-fold probabilities
                                for every lab fixture → build/tagger/<tag>/oof/
    tagger.py train <out.bin>   train on everything, write the app's weights
    tagger.py dump <weights.bin> <key>   probabilities from exported weights
                                (checks the Swift reader against Python)

Settings come from the environment (TAG, BACKBONE, EPOCHS, LR, PHONE_W, …).
Run with ~/Developer/pk-ml/bin/python (torch, transformers).
"""
import json, os, re, sys, glob, gzip, math, time, random, struct
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LAB = os.path.join(ROOT, "build", "lab")
KEYS = ["stav199", "stavb199", "mssp633", "mssp636", "los952", "los956", "los957", "ymh1", "bears1",
        "bears2", "badf1", "theo1", "wg1", "afs2", "ct262", "ct284", "chaos1"]
LABELS = "CASNIO"
GROUPS = {"stav": ["stav199", "stavb199"], "mssp": ["mssp633", "mssp636"], "los": ["los952", "los956", "los957"],
          "ymh": ["ymh1"], "bears": ["bears1", "bears2"], "badf": ["badf1"], "theo": ["theo1"], "wg": ["wg1"],
          "afs": ["afs2"], "ct": ["ct262", "ct284"], "chaos": ["chaos1"]}
# How each group's show is named in his phone's results.
SHOWWORDS = {"stav": "stavvy", "mssp": "matt and shane", "los": "legion of skanks", "ymh": "your mom",
             "bears": "2 bears", "badf": "bad friends", "theo": "this past weekend", "wg": "whiskey ginger",
             "afs": "adam friedland", "ct": "cumtown", "chaos": "chrissy chaos"}

E = os.environ.get
TAG = E("TAG", "t1")
BACKBONE = E("BACKBONE", "google/electra-small-discriminator")
EPOCHS = float(E("EPOCHS", "3"))
LR = float(E("LR", "1e-4"))
HEAD_LR = float(E("HEAD_LR", "1e-3"))
PHONE_W = float(E("PHONE_W", "0.4"))
MAXLEN = int(E("MAXLEN", "512"))
SENT_CAP = int(E("SENT_CAP", "96"))
BATCH = int(E("BATCH", "8"))
PROMO_W = float(E("PROMO_W", "2.0"))
SEED = int(E("SEED", "7"))
# Pass 53: CTX=k adds a layer that reads each sentence's neighbours (k either
# side) after the head's first layer — `ctx.weight` [mid, mid, 2k+1], added
# to the sentence's own (zero at the start, so it begins as the plain head).
CTX = int(E("CTX", "0"))
# Pass 53: EDGE_W=w weighs the two sentences either side of every change of
# label w times — where a break starts and ends, which is where the reader's
# show cuts come from (its cuts run on past the break).
EDGE_W = float(E("EDGE_W", "1"))
# Pass 80: LEAD_W=w weighs the show sentences ("C") 1..LEAD_REACH sentences BEFORE a break starts (a known show label
# followed by a known promo label) w times. Pass 80's diagnosis (build/p80/diag-lead-*.json): Ettin's extra show seconds
# on both multi-genre benchmarks are cut starts placed early (lead spill), not tails. One-sided, unlike EDGE_W.
LEAD_W = float(E("LEAD_W", "1"))
LEAD_REACH = int(E("LEAD_REACH", "3"))
# Pass 56: focal loss — each sentence's loss scaled by (1 - p_true)^FOCAL, so
# training concentrates on sentences the reader still gets confidently wrong
# (the show it cuts at > 0.9) instead of the many it already reads right.
FOCAL = float(E("FOCAL", "0"))
# Pass 57: SWA=f averages the weights over the last f of the steps (every
# SWA_EVERY steps) and keeps the average — the readers vary a lot from seed
# to seed (9.6–18.9 s/h show cut at 40 heard on the same folds); averaging
# along the low-learning-rate tail is the one-model form of averaging readers.
SWA = float(E("SWA", "0"))
SWA_EVERY = int(E("SWA_EVERY", "25"))
# Pass 58: INIT=<state dict .pt> starts the whole tagger (body and head) from
# a stage-1 model trained on external episodes only (reader_distill.py
# pretrain), instead of from ELECTRA-small and a fresh head.
INIT = E("INIT", "")
# Pass 72: PU=1 — partial labels. An episode may carry "_U", the categories its
# source never marks (SponsorBlock episodes where nobody marked an outro, a plug
# or an intro: reader_distill.external_episodes sets it). Its "C" sentences
# then mean "show, or one of _U": the loss is -log(p_C + sum p_U) plus
# PU_ANCHOR x CE(C), so show stays the default without contradicting an
# unmarked outro. Marked sentences and every other episode are unchanged.
PU = E("PU", "0") == "1"
PU_ANCHOR = float(E("PU_ANCHOR", "0.1"))
# Pass 66: soft targets. An episode may carry "soft": for each sentence the
# probabilities (CASNIO) of the readers being distilled, or None. Sentences
# with one add SOFT_W x KL(soft || reader) to the loss (temperature 1), and a
# window with soft rows is trained on even when it has no hard label. Without
# any "soft" in the training episodes nothing changes.
SOFT_W = float(E("SOFT_W", "1.0"))
# Pass 67: an episode may also carry "softsw", a per-sentence factor on its soft
# weight (reader_distill.py sets 0 on sentences with a human or gold label, so
# such a sentence is never pulled towards a teacher that contradicts it).
# SCHED_FROM / SCHED_TO (fractions, default 0 / 1): this run is that stretch of
# one longer linear-decay schedule — a stage-1 pass split into shards, each run
# from the previous shard's model (re-warmed over its first 2 % of steps, since
# the optimiser starts afresh). Unset, the schedule is unchanged.
SCHED_FROM = float(E("SCHED_FROM", "0"))
SCHED_TO = float(E("SCHED_TO", "1"))
# Pass 78: long-window training that survives a 16 GiB Mac (Pass 77's Ettin run at 2,048 tokens thrashed swap and
# stalled). All off by default, so every earlier recipe trains exactly as before.
#   AMP=fp16|bf16   autocast the forward pass (fp16 with a GradScaler); the loss is computed in fp32.
#   TPAD=n          pad every batch's length up to a multiple of n tokens, and ROWPAD=n its sentence rows to a
#                   multiple of n (label -100, weight 0) — few distinct shapes, so MPS stops compiling and caching a
#                   new graph for every batch.
#   BUCKET=k        batches drawn from k-batch chunks of the shuffled order, sorted by length inside the chunk.
#   GRAD_CKPT=1     gradient checkpointing in the encoder.   ACCUM=n   n micro-batches of BATCH per optimiser step.
#   EMPTY_CACHE=n   torch.mps.empty_cache() every n optimiser steps.   LOG_EVERY=n (default 200)  progress lines.
#   CKPT=<path> CKPT_EVERY=n   a resumable checkpoint (model, optimiser, scheduler, scaler, order, position, RNG)
#                   every n optimiser steps, written atomically; a run that finds it resumes from it. Removed when
#                   training ends. PROBE=n stops after n optimiser steps (memory/speed probes).
AMP = E("AMP", "0")
TPAD = int(E("TPAD", "0"))
ROWPAD = int(E("ROWPAD", "0"))
BUCKET = int(E("BUCKET", "0"))
GRAD_CKPT = E("GRAD_CKPT", "0") == "1"
ACCUM = max(1, int(E("ACCUM", "1")))
EMPTY_CACHE = int(E("EMPTY_CACHE", "0"))
LOG_EVERY = int(E("LOG_EVERY", "200"))
# Pass 86: DEADLINE=<unix seconds> stops training at the first 50-step boundary past it (all ranks agree), writes the
#   resumable CKPT and returns the model with .incomplete = True, so one run can span several time-limited sessions.
DEADLINE = float(E("DEADLINE", "0"))
CKPT = E("CKPT", "")
CKPT_EVERY = int(E("CKPT_EVERY", "0"))
PROBE = int(E("PROBE", "0"))
# Pass 85: data-parallel training over WORLD processes (one GPU each; torch.distributed already initialised by the
# caller). Every rank builds the same shuffled plan from the same seed and takes every WORLD-th batch; gradients are
# summed across ranks before the scaler unscales them (so an inf on one rank skips the step on all). Rank 0 alone logs
# and checkpoints. WORLD=1 (default) is the old single-process loop, unchanged.
WORLD = int(E("WORLD", "1"))
RANK = int(E("RANK", "0"))
# LEAN=1: after the windows are built, train_model drops each training episode's "_ids", "sents" and "_edges" (the
# caller must not need them afterwards; build/p77/ettin_train.py saves the model and exits).
LEAN = E("LEAN", "0") == "1"
# ITEMS_CACHE=<file.npz>: train on the packed windows save_items wrote (same settings, checked) instead of building them
# from the episodes — build/p78/ettin_items.py builds it in its own process.
ITEMS_CACHE = E("ITEMS_CACHE", "")
OUT = os.path.join(ROOT, "build", "tagger", TAG)

# ---------------------------------------------------------------- sentences

def sentences(segments):
    """The same sentences SegmentDetector.sentences builds."""
    out = []
    for seg in segments:
        words = seg.get("words") or []
        if not words:
            t = seg["text"].strip()
            if t: out.append({"text": t, "start": seg["start"], "end": seg["end"]})
            continue
        cur = []
        def flush():
            if cur:
                text = " ".join(w["text"] for w in cur).replace(" ,", ",")
                out.append({"text": text, "start": cur[0]["start"], "end": cur[-1]["end"]})
                cur.clear()
        for w in words:
            if cur and w["start"] - cur[-1]["end"] > 1.2: flush()
            cur.append(w)
            if w["text"] and w["text"][-1] in ".?!" and len(cur) >= 2: flush()
        flush()
    out.sort(key=lambda s: s["start"])
    return out

# ---------------------------------------------------------------- side features
# A few facts the words don't carry: where the sentence is in the episode, the
# pauses around it, its length and speed. The Swift reader computes the same.

NFEAT = 22

def bucket(v, edges):
    for i, e in enumerate(edges):
        if v < e: return i
    return len(edges)

def side_features(sents, duration):
    F = np.zeros((len(sents), NFEAT), dtype=np.float32)
    for i, s in enumerate(sents):
        n = len(s["text"].split())
        f = F[i]
        f[0] = 1.0 if s["start"] < 120 else 0.0
        f[1] = 1.0 if s["start"] < 600 else 0.0
        f[2] = 1.0 if s["end"] > duration - 180 else 0.0
        f[3] = 1.0 if s["end"] > duration - 600 else 0.0
        gb = s["start"] - sents[i - 1]["end"] if i > 0 else 9.0
        ga = sents[i + 1]["start"] - s["end"] if i + 1 < len(sents) else 9.0
        f[4 + bucket(gb, [0.2, 0.5, 1.0, 2.0])] = 1.0          # 4..8
        f[9 + bucket(ga, [0.2, 0.5, 1.0, 2.0])] = 1.0          # 9..13
        length = max(0.3, s["end"] - s["start"])
        f[14 + bucket(n / length, [1.5, 2.5, 3.2, 4.0])] = 1.0  # 14..18
        f[19] = min(1.0, n / 30.0)
        f[20] = s["start"] / max(1.0, duration)
        f[21] = 1.0
    return F

# ---------------------------------------------------------------- data

LAB_KINDS = {"ADVERTISEMENT": "A", "SELF_PROMOTION": "S", "NETWORK_PROMOTION": "N", "INTRO": "I",
             "OUTRO": "O", "CREDITS": "O", "EITHER": None, "NORMAL": "C"}
APP_KINDS = {"ad": "A", "selfPromo": "S", "crossPromo": "N", "intro": "I", "outro": "O", "credits": "O"}

def label_by(sents, regions, kinds):
    out = []
    for s in sents:
        mid = (s["start"] + s["end"]) / 2
        lab = "C"
        for r in regions:
            if r["start"] <= mid <= r["end"]:
                lab = kinds.get(r["label"], None)
                break
        out.append(lab)
    return out

def group_of(key):
    for g, ks in GROUPS.items():
        if key in ks: return g
    return None

def lab_episode(key):
    segs = json.load(open(os.path.join(LAB, key + ".json")))
    sents = sentences(segs)
    rpath = os.path.join(LAB, key + ".regions.json")
    regions = json.load(open(rpath)) if os.path.exists(rpath) else []
    tpath = os.path.join(LAB, key + ".title")
    title = open(tpath).read().strip() if os.path.exists(tpath) else key
    return {"key": key, "title": title, "show": group_of(key), "sents": sents,
            "labels": label_by(sents, regions, LAB_KINDS), "weight": 1.0, "gold": True}

def phone_files():
    paths = []
    for d in sorted(glob.glob(os.path.join(ROOT, "build", "phone-*")), reverse=True):
        paths += sorted(glob.glob(os.path.join(d, "results*.json")), reverse=True)
        paths += sorted(glob.glob(os.path.join(d, "results*.json.gz")), reverse=True)
    return paths

def extra_gold():
    """His phone's episodes labelled sentence by sentence (extra-gold.json):
    guid → [(first, last, label)], used instead of the detector's cuts."""
    path = os.path.join(ROOT, "Tools", "DetectionLab", "extra-gold.json")
    return {g["guid"]: g["regions"] for g in json.load(open(path))} if os.path.exists(path) else {}

# Pass 38: which teacher labelled a phone episode (its "finder" line). The
# reader's own cuts teach the reader nothing new (and repeat its mistakes),
# so an episode the reader alone labelled is used only for the parts he
# reviewed; an episode a language model or Apple's model read is a second
# opinion (weight PHONE_W); what he confirmed, locked, added or called "not
# an ad" is gold (weight REVIEW_W per sentence).
REVIEW_W = float(E("REVIEW_W", "1.0"))
SELF_TAUGHT = E("SELF_TAUGHT", "0") == "1"   # 1: keep reader-only episodes (old behaviour)
# 0: from detector-25 exports (Pass 38) take only what he reviewed — no
# model-read second opinions — to measure his corrections on their own.
V25_SILVER = E("V25_SILVER", "1") == "1"

def reader_only(e):
    finder = (e.get("finder") or "")
    return finder.startswith("Found by PodSkipper's reader") or finder.startswith("Found by the reader")

def reviewed(seg):
    return seg.get("locked") or seg.get("verdict") in ("confirmed", "notAnAd") or seg.get("origin") == "added"

def phone_episodes(min_version=17):
    seen, out = set(), []
    gold = extra_gold()
    for path in phone_files():
        data = json.load(gzip.open(path) if path.endswith(".gz") else open(path))
        for e in data["episodes"]:
            if e["guid"] in seen or not e.get("transcript"): continue
            if e["guid"] in gold:
                seen.add(e["guid"])
                sents = sentences(e["transcript"])
                labels = ["C"] * len(sents)
                for a, b, lab, *_ in gold[e["guid"]]:
                    for i in range(a, min(b, len(sents) - 1) + 1): labels[i] = lab
                out.append({"key": "gold:" + e["guid"], "title": e["title"], "show": e.get("show", ""),
                            "sents": sents, "labels": labels, "weight": 1.0, "gold": True})
                continue
            v = e.get("detectorVersion", 0) or 0
            # 20 is the quick-check stamp: those cuts aren't the full check's.
            if v < min_version or v == 20: continue
            if "We Are Garbage" in e["title"]: continue
            sents = sentences(e["transcript"])
            if len(sents) < 20: continue
            any_review = any(reviewed(s) for s in e["segments"])
            self_only = v >= 25 and (reader_only(e) or not V25_SILVER) and not SELF_TAUGHT
            # Not marked seen when skipped: an older export of the same
            # episode (another teacher) may still be used.
            if self_only and not any_review: continue
            seen.add(e["guid"])
            regions = []
            for s in e["segments"]:
                kind = "C" if s.get("verdict") == "notAnAd" else APP_KINDS.get(s["kind"])
                if kind: regions.append({"start": s["start"], "end": s["end"], "label": kind, "reviewed": reviewed(s)})
            labels, weights = [], []
            for s in sents:
                mid = (s["start"] + s["end"]) / 2
                hit = next((r for r in regions if r["start"] <= mid <= r["end"]), None)
                labels.append(hit["label"] if hit else "C")
                if hit and hit["reviewed"]: weights.append(REVIEW_W)
                elif self_only: weights.append(0.0)        # his reviews only
                else: weights.append(PHONE_W)
            out.append({"key": "phone:" + e["guid"], "title": e["title"], "show": e.get("show", ""),
                        "sents": sents, "labels": [l if w > 0 else None for l, w in zip(labels, weights)],
                        "weight": 1.0, "sw": weights, "gold": False})
    return out

def same_show(ep, group):
    return SHOWWORDS[group] in (ep["show"] + " " + ep["title"]).lower()

# ---------------------------------------------------------------- windows

def encode_episode(ep, tok):
    """Token ids of every sentence (no specials), capped."""
    if "_ids" not in ep:
        ids = tok([s["text"] for s in ep["sents"]], add_special_tokens=False)["input_ids"]
        ep["_ids"] = [x[:SENT_CAP] if x else [tok.unk_token_id] for x in ids]
        dur = ep["sents"][-1]["end"] if ep["sents"] else 0
        ep["_side"] = side_features(ep["sents"], dur)
    return ep["_ids"]

def windows(sent_ids, room):
    """[first, last) sentence ranges, each at most `room` tokens, each
    starting about halfway through the one before."""
    n = len(sent_ids)
    out, s = [], 0
    while s < n:
        total, e = 0, s
        while e < n and total + len(sent_ids[e]) <= room:
            total += len(sent_ids[e]); e += 1
        if e == s: e = s + 1
        out.append((s, e))
        if e >= n: break
        half, acc, nxt = total / 2, 0, s
        while nxt < e and acc + len(sent_ids[nxt]) <= half:
            acc += len(sent_ids[nxt]); nxt += 1
        s = max(s + 1, nxt)
    return out

def centre_window(wins, sent_ids):
    """For every sentence, the window it sits most centrally in (by tokens)."""
    best = [(-1, -1.0)] * len(sent_ids)
    for w, (a, b) in enumerate(wins):
        lens = [len(sent_ids[i]) for i in range(a, b)]
        total = sum(lens); acc = 0
        for i, L in zip(range(a, b), lens):
            margin = min(acc + L / 2, total - acc - L / 2)
            if margin > best[i][1]: best[i] = (w, margin)
            acc += L
    return [w for w, _ in best]

def near_edge(ep, i, reach=2):
    """Whether a sentence is within `reach` of a change of label."""
    if "_edges" not in ep:
        labs = ep["labels"]; n = len(labs); edge = [False] * n
        known = [j for j in range(n) if labs[j] is not None]
        for x, y in zip(known, known[1:]):
            if labs[x] != labs[y]:
                for j in range(max(0, x - reach + 1), min(n, y + reach)): edge[j] = True
        ep["_edges"] = edge
    return ep["_edges"][i]

def near_lead(ep, i):
    """Whether sentence i is a show sentence within LEAD_REACH sentences before the start of a break: the next known
    label after a run of show sentences is a promo, and i is one of the last LEAD_REACH sentences of that run."""
    if "_lead" not in ep:
        labs = ep["labels"]; n = len(labs); lead = [False] * n
        for j in range(1, n):
            if labs[j] not in (None, "C"):
                k, seen = j - 1, 0
                while k >= 0 and seen < LEAD_REACH and labs[k] in ("C", None):
                    if labs[k] == "C":
                        lead[k] = True; seen += 1
                    k -= 1
                    if k >= 0 and labs[k] not in (None, "C"):
                        break
        ep["_lead"] = lead
    return ep["_lead"][i]

def window_item(ep, a, b, cls, sep):
    ids, spans = [cls], []
    for i in range(a, b):
        spans.append((len(ids), len(ids) + len(ep["_ids"][i])))
        ids += ep["_ids"][i]
    ids.append(sep)
    labs = [(-100 if ep["labels"][i] is None else LABELS.index(ep["labels"][i])) for i in range(a, b)]
    sw = ep.get("sw")
    wts = [ep["weight"] * (sw[i] if sw else 1.0) * (1.0 if ep["labels"][i] in ("C", None) else PROMO_W)
           * (EDGE_W if EDGE_W != 1 and near_edge(ep, i) else 1.0)
           * (LEAD_W if LEAD_W != 1 and near_lead(ep, i) else 1.0)
           for i in range(a, b)]
    # Pass 78: int32 array, not a Python list (a 2,048-token corpus held ~80 M list slots + int objects: GiBs of heap)
    item = {"ids": np.asarray(ids, dtype=np.int32), "spans": spans, "labels": labs, "weights": wts, "side": ep["_side"][a:b]}
    if PU and ep.get("_U"):
        allow = [0] + [LABELS.index(k) for k in ep["_U"]]
        item["allow"] = [allow if l == 0 else None for l in labs]
    soft = ep.get("soft")
    if soft is not None:
        item["soft"] = [soft[i] for i in range(a, b)]
        ssw = ep.get("softsw")
        item["softw"] = [ep["weight"] * (ssw[i] if ssw else 1.0) if soft[i] is not None else 0.0 for i in range(a, b)]
    return item

# ---------------------------------------------------------------- model

# Pass 78: ATTN=banded — ModernBERT/Ettin's local layers (|q - k| <= 64) computed over 64-token query blocks against
# their 192-key neighbourhood instead of a full T x T masked attention; the band mask is gathered from the model's own
# dense mask, so the result is the same function (build/p78/test_tagger_train.py checks it). Global layers and every
# other encoder use the stock SDPA. Off by default.
ATTN = E("ATTN", "")
BAND_BLOCK = 64

def register_banded_attention():
    import torch
    import torch.nn.functional as F
    from transformers import AttentionInterface
    from transformers.masking_utils import AttentionMaskInterface, sdpa_mask
    from transformers.integrations.sdpa_attention import sdpa_attention_forward

    def banded(module, query, key, value, attention_mask, dropout=0.0, scaling=None, sliding_window=None, **kw):
        W = BAND_BLOCK
        B, H, T, D = query.shape
        if (sliding_window is None or attention_mask is None or attention_mask.dtype != torch.bool
                or sliding_window - 1 > W or T <= 3 * W):
            return sdpa_attention_forward(module, query, key, value, attention_mask, dropout=dropout, scaling=scaling,
                                          sliding_window=sliding_window, **kw)
        Tp = round_up(T, W); nb = Tp // W
        q = F.pad(query, (0, 0, 0, Tp - T)).view(B, H, nb, W, D)
        k = F.pad(key, (0, 0, W, Tp - T + W)).view(B, H, nb + 2, W, D)
        v = F.pad(value, (0, 0, W, Tp - T + W)).view(B, H, nb + 2, W, D)
        k = torch.cat([k[:, :, :nb], k[:, :, 1:nb + 1], k[:, :, 2:]], dim=3)
        v = torch.cat([v[:, :, :nb], v[:, :, 1:nb + 1], v[:, :, 2:]], dim=3)
        m = attention_mask.expand(B, 1, T, T)
        m = F.pad(m, (W, Tp - T + W, 0, Tp - T), value=False).view(B, 1, nb, W, Tp + 2 * W)
        idx = (torch.arange(nb, device=m.device)[:, None] * W + torch.arange(3 * W, device=m.device)[None, :])
        band = m.gather(-1, idx.view(1, 1, nb, 1, 3 * W).expand(B, 1, nb, W, 3 * W))
        # Pass 79: fold the query-block axis into the batch so SDPA sees plain 4-D tensors — MPS's SDPA raises "view
        # size is not compatible" on the 5-D (B, H, nb, ...) layout whenever B > 1 (predict()'s 16-window batches).
        q = q.transpose(1, 2).reshape(B * nb, H, W, D)
        k = k.transpose(1, 2).reshape(B * nb, H, 3 * W, D)
        v = v.transpose(1, 2).reshape(B * nb, H, 3 * W, D)
        band = band.transpose(1, 2).reshape(B * nb, 1, W, 3 * W)
        out = F.scaled_dot_product_attention(q, k, v, attn_mask=band, dropout_p=dropout, scale=scaling)
        out = out.view(B, nb, H, W, D).transpose(1, 2).reshape(B, H, Tp, D)[:, :, :T]
        return out.transpose(1, 2).contiguous(), None

    AttentionInterface.register("banded_sdpa", banded)
    AttentionMaskInterface.register("banded_sdpa", sdpa_mask)

def build_model(backbone):
    import torch, torch.nn as nn
    from transformers import AutoModel
    enc_kw = {}
    if ATTN == "banded":
        register_banded_attention()
        enc_kw["attn_implementation"] = "banded_sdpa"

    class Tagger(nn.Module):
        def __init__(self):
            super().__init__()
            self.enc = AutoModel.from_pretrained(backbone, **enc_kw)
            H = self.enc.config.hidden_size
            self.mid = nn.Linear(H + NFEAT, 128)
            self.out = nn.Linear(128, len(LABELS))
            self.act = nn.GELU()
            if CTX > 0:
                self.ctx = nn.Conv1d(128, 128, 2 * CTX + 1, padding=CTX)
                nn.init.zeros_(self.ctx.weight); nn.init.zeros_(self.ctx.bias)

        def pooled(self, ids, mask, spans):
            # Pass 77: ModernBERT/Ettin has no token types (its forward takes no token_type_ids); ELECTRA unchanged.
            kw = {"token_type_ids": torch.zeros_like(ids)} if getattr(self.enc.config, "type_vocab_size", 0) else {}
            # Pass 78: pooled in fp32 — a running sum over 2,048 fp16 tokens loses the sentence means (AMP).
            h = self.enc(input_ids=ids, attention_mask=mask, **kw).last_hidden_state.float()
            cs = torch.cumsum(h, dim=1)
            cs = torch.cat([torch.zeros_like(cs[:, :1]), cs], dim=1)   # cs[:, t] = sum of h[:, :t]
            b, s, e = spans[:, 0], spans[:, 1], spans[:, 2]
            return (cs[b, e] - cs[b, s]) / (e - s).clamp(min=1).unsqueeze(1).to(h.dtype)

        def forward(self, ids, mask, spans, side, with_pooled=False):
            pooled = self.pooled(ids, mask, spans)
            z = torch.cat([pooled, side], dim=1)
            h = self.act(self.mid(z))
            if CTX > 0:
                # Sentences of one window are consecutive rows, in order.
                parts, b = [], spans[:, 0]
                for w in torch.unique_consecutive(b):
                    seq = h[b == w]
                    parts.append(seq + self.ctx(seq.t().unsqueeze(0)).squeeze(0).t())
                h = torch.cat(parts, dim=0)
            logits = self.out(h)
            return (logits, pooled) if with_pooled else logits
    model = Tagger()
    if INIT:
        import torch
        state = torch.load(INIT, map_location="cpu")
        missing, unexpected = model.load_state_dict(state, strict=False)
        print(f"   started from {os.path.basename(INIT)}: {len(state) - len(unexpected)} tensors"
              + (f", {len(missing)} new" if missing else ""), flush=True)
    return model

def round_up(n, m):
    return n if m <= 0 else -(-n // m) * m

def pad_rows(items):
    """Pass 78: dummy sentence rows ROWPAD adds after a batch's real ones (0 without ROWPAD or with CTX, whose
    layer reads each window's rows as one consecutive run)."""
    n = sum(len(x["spans"]) for x in items)
    return 0 if CTX > 0 else round_up(n, ROWPAD) - n

def collate(items, pad, device):
    """A batch's tensors. Items may be window_item's lists or pack_items' arrays (Pass 78); both give the same tensors."""
    import torch
    T = round_up(max(len(x["ids"]) for x in items), TPAD)
    ids = torch.full((len(items), T), pad, dtype=torch.long)
    mask = torch.zeros((len(items), T), dtype=torch.long)
    spans, labs, wts, side = [], [], [], []
    for bi, x in enumerate(items):
        ids[bi, :len(x["ids"])] = torch.as_tensor(np.asarray(x["ids"], dtype=np.int64))
        mask[bi, :len(x["ids"])] = 1
        sp = np.asarray(x["spans"], dtype=np.int64).reshape(-1, 2)
        spans.append(np.concatenate([np.full((len(sp), 1), bi, dtype=np.int64), sp], axis=1))
        labs.append(np.asarray(x["labels"], dtype=np.int64)); wts.append(np.asarray(x["weights"], dtype=np.float32))
        side.append(x["side"])
    extra = pad_rows(items)
    if extra:
        spans.append(np.tile(np.array([[0, 0, 1]], dtype=np.int64), (extra, 1)))
        labs.append(np.full(extra, -100, dtype=np.int64)); wts.append(np.zeros(extra, dtype=np.float32))
        side.append(np.zeros((extra, NFEAT), dtype=np.float32))
    return (ids.to(device), mask.to(device), torch.from_numpy(np.concatenate(spans)).to(device),
            torch.from_numpy(np.concatenate(side).astype(np.float32)).to(device),
            torch.from_numpy(np.concatenate(labs)).to(device), torch.from_numpy(np.concatenate(wts)).to(device))

def soft_rows(x):
    """An item's soft targets as (rows [n, 6] float32, weights [n] float32), uniform rows with weight 0 where a
    sentence has none."""
    n = len(x["spans"])
    soft, sw = x.get("soft"), x.get("softw")
    if isinstance(soft, np.ndarray):
        return soft, np.asarray(sw, dtype=np.float32)
    soft, sw = soft or [None] * n, sw or [0.0] * n
    rows = np.array([r if r is not None else [1.0 / len(LABELS)] * len(LABELS) for r in soft], dtype=np.float32)
    return rows.reshape(n, len(LABELS)), np.array([v if r is not None else 0.0 for r, v in zip(soft, sw)], dtype=np.float32)

def collate_soft(items, device):
    """Pass 66: the soft targets of a batch, in collate's sentence order, or
    None when no item carries any: (targets [n, 6], weight per sentence)."""
    import torch
    if not any("soft" in x for x in items):
        return None
    rows, w = zip(*(soft_rows(x) for x in items))
    rows, w = list(rows), list(w)
    extra = pad_rows(items)
    if extra:
        rows.append(np.full((extra, len(LABELS)), 1.0 / len(LABELS), dtype=np.float32)); w.append(np.zeros(extra, dtype=np.float32))
    t = torch.from_numpy(np.concatenate(rows)).clamp(min=1e-6)
    return (t / t.sum(1, keepdim=True)).to(device), torch.from_numpy(np.concatenate(w)).to(device)

def allow_mask(x):
    """An item's PU allow-mask [n, 6] bool (row all False where the sentence has no partial label), or None."""
    al = x.get("allow")
    if al is None or isinstance(al, np.ndarray):
        return al
    m = np.zeros((len(al), len(LABELS)), dtype=bool)
    for r, a in enumerate(al):
        if a is not None:
            m[r, a] = True
    return m

# ---------------------------------------------------------------- packed windows (Pass 78)
# A long-window corpus as a few flat arrays instead of ~3.5 M small Python objects: built once by a separate process
# (ITEMS_CACHE), so the training process never holds the corpus heap (Pass 78 probes: 5 GiB of heap + 7–9 GiB of MPS
# swapped a 16 GiB Mac). unpack_items gives items collate/collate_soft/batch_loss read exactly like window_item's.

def pack_items(items):
    n_s = [len(x["spans"]) for x in items]
    so = np.concatenate([[0], np.cumsum(n_s)]).astype(np.int64)
    io = np.concatenate([[0], np.cumsum([len(x["ids"]) for x in items])]).astype(np.int64)
    S = int(so[-1])
    has_soft = np.array(["soft" in x for x in items], dtype=bool)
    has_allow = np.array(["allow" in x for x in items], dtype=bool)
    soft = np.full((S, len(LABELS)), 1.0 / len(LABELS), dtype=np.float32); softw = np.zeros(S, dtype=np.float32)
    allow = np.zeros((S, len(LABELS)), dtype=bool)
    for i, x in enumerate(items):
        if has_soft[i]:
            soft[so[i]:so[i + 1]], softw[so[i]:so[i + 1]] = soft_rows(x)
        if has_allow[i]:
            allow[so[i]:so[i + 1]] = allow_mask(x)
    return {"ids": np.concatenate([np.asarray(x["ids"], dtype=np.int32) for x in items]), "ids_off": io,
            "sent_off": so, "spans": np.concatenate([np.asarray(x["spans"], dtype=np.int32).reshape(-1, 2) for x in items]),
            "labels": np.concatenate([np.asarray(x["labels"], dtype=np.int16) for x in items]),
            "weights": np.concatenate([np.asarray(x["weights"], dtype=np.float32) for x in items]),
            "side": np.concatenate([np.asarray(x["side"], dtype=np.float32) for x in items]),
            "has_soft": has_soft, "soft": soft, "softw": softw, "has_allow": has_allow, "allow": allow}

def unpack_items(z):
    io, so = z["ids_off"], z["sent_off"]
    out = []
    for i in range(len(io) - 1):
        a, b = so[i], so[i + 1]
        it = {"ids": z["ids"][io[i]:io[i + 1]], "spans": z["spans"][a:b], "labels": z["labels"][a:b],
              "weights": z["weights"][a:b], "side": z["side"][a:b]}
        if z["has_allow"][i]:
            it["allow"] = z["allow"][a:b]
        if z["has_soft"][i]:
            it["soft"], it["softw"] = z["soft"][a:b], z["softw"][a:b]
        out.append(it)
    return out

def items_signature():
    """What a cached window set depends on (besides the episodes, named by their sources)."""
    keys = ("BACKBONE", "MAXLEN", "SENT_CAP", "PROMO_W", "EDGE_W", "PU", "EXTERNAL", "WEAK", "WEAK_W", "WEAK_OVER_SHOW",
            "HOLD_TEST", "HOLD_MULTIGENRE", "PU_ANCHOR", "SOFT_W")
    sig = {k: E(k, "") for k in keys}
    if E("LEAD_W", ""):
        # Pass 80: only when set, so caches written before LEAD_W existed (P78's) still load unchanged
        sig |= {"LEAD_W": E("LEAD_W"), "LEAD_REACH": E("LEAD_REACH", "")}
    return sig

def save_items(items, path, info=None):
    import json as _json
    z = pack_items(items)
    z["meta"] = np.frombuffer(_json.dumps({"sig": items_signature(), "info": info or {}}).encode(), dtype=np.uint8)
    part = path + ".part.npz"
    np.savez(part, **z)
    os.replace(part, path)

def load_items(path):
    """(items, info) from save_items' file; refuses a file built under different settings."""
    import json as _json
    z = dict(np.load(path))
    meta = _json.loads(bytes(z.pop("meta")).decode())
    want = items_signature()
    if E("ITEMS_ANY_BACKBONE", "0") == "1":
        # Pass 82: the Ettin sizes share one tokenizer (tokenizer.json sha256 9fd55248d51d3397 for 68m and 150m), so a
        # cache built for one trains another; everything else must still match.
        meta["sig"]["BACKBONE"] = want["BACKBONE"]
    if meta["sig"] != want:
        raise SystemExit(f"window cache {path} was built under other settings: {meta['sig']} vs {items_signature()}")
    return unpack_items(z), meta["info"]

# Pass 81: SOFT_THIN=1 — an episode with soft targets and no hard label keeps every other window (windows start about
# halfway through the one before, so the even ones tile the episode): each sentence is distilled once, in context, at
# half the windows. Labelled episodes keep every window.
SOFT_THIN = E("SOFT_THIN", "0") == "1"

def build_items(train_eps, tok):
    cls, sep = tok.cls_token_id, tok.sep_token_id
    items = []
    for ep in train_eps:
        sid = encode_episode(ep, tok)
        thin = SOFT_THIN and ep.get("soft") is not None and all(l is None for l in ep["labels"])
        for w, (a, b) in enumerate(windows(sid, MAXLEN - 2)):
            if thin and w % 2:
                continue
            it = window_item(ep, a, b, cls, sep)
            if any(l != -100 for l in it["labels"]) or any(it.get("softw") or []): items.append(it)
    return items

def device():
    import torch
    # Pass 82: CUDA first (Kaggle T4 runs), then MPS, then the CPU.
    if torch.cuda.is_available():
        return torch.device("cuda")
    return torch.device("mps" if torch.backends.mps.is_available() else "cpu")

def mps_memory():
    """(allocated, driver) GiB on MPS, or (0, 0)."""
    import torch
    if torch.backends.mps.is_available():
        return torch.mps.current_allocated_memory() / 2**30, torch.mps.driver_allocated_memory() / 2**30
    return 0.0, 0.0

def batch_plan(order, items):
    """Pass 78: one pass over `order` as batches of item indices. BUCKET=k sorts each k-batch chunk by length and
    shuffles the chunk's batches, so a batch pads little; without BUCKET, consecutive slices (the old order)."""
    if BUCKET <= 0:
        return [order[i:i + BATCH] for i in range(0, len(order), BATCH)]
    out, chunk = [], BATCH * BUCKET
    for c in range(0, len(order), chunk):
        part = sorted(order[c:c + chunk], key=lambda j: len(items[j]["ids"]))
        bs = [part[i:i + BATCH] for i in range(0, len(part), BATCH)]
        random.shuffle(bs)
        out += bs
    return out

def batch_loss(model, batch, pad, dev):
    import torch
    ids, mask, spans, side, labs, wts = collate(batch, pad, dev)
    if AMP in ("fp16", "bf16"):
        with torch.autocast(device_type=dev.type, dtype=torch.float16 if AMP == "fp16" else torch.bfloat16):
            logits = model(ids, mask, spans, side)
    else:
        logits = model(ids, mask, spans, side)
    logits = logits.float()
    keep = labs != -100
    loss = logits.sum() * 0.0
    if keep.any():
        loss_all = torch.nn.functional.cross_entropy(logits[keep], labs[keep], reduction="none")
        if PU and any("allow" in x for x in batch):
            # Pass 78: built on the CPU in one go (was one MPS write per sentence)
            rows = [allow_mask(x) if "allow" in x else np.zeros((len(x["labels"]), len(LABELS)), dtype=bool) for x in batch]
            extra = logits.shape[0] - sum(len(r) for r in rows)
            if extra:
                rows.append(np.zeros((extra, len(LABELS)), dtype=bool))
            m = torch.from_numpy(np.concatenate(rows)).to(logits.device)
            logp = torch.log_softmax(logits, dim=1)
            marg = -torch.logsumexp(logp.masked_fill(~m, -1e9), dim=1) + PU_ANCHOR * (-logp[:, 0])
            loss_all = torch.where(m.any(1)[keep], marg[keep], loss_all)
        if FOCAL > 0:
            loss_all = loss_all * (1 - torch.exp(-loss_all.detach())) ** FOCAL
        loss = (loss_all * wts[keep]).sum() / wts[keep].sum().clamp(min=1e-6)
    soft = collate_soft(batch, dev)
    if soft is not None and SOFT_W > 0 and soft[1].sum() > 0:
        target, sw = soft
        kl = (target * (target.log() - torch.log_softmax(logits, dim=1))).sum(1)
        loss = loss + SOFT_W * (kl * sw).sum() / sw.sum().clamp(min=1e-6)
    return loss

def _sync_grads(model):
    """Pass 85 (WORLD > 1): sum every gradient across ranks, then divide by WORLD — one flat all-reduce."""
    import torch, torch.distributed as dist
    gs = [p.grad for p in model.parameters() if p.grad is not None]
    flat = torch.cat([g.reshape(-1) for g in gs])
    dist.all_reduce(flat); flat /= WORLD
    o = 0
    for g in gs:
        n = g.numel(); g.copy_(flat[o:o + n].view_as(g)); o += n

def train_model(train_eps, tok, log=print):
    import torch
    torch.manual_seed(SEED); random.seed(SEED); np.random.seed(SEED)
    dev = device()
    model = build_model(BACKBONE).to(dev)
    if GRAD_CKPT:
        model.enc.gradient_checkpointing_enable(gradient_checkpointing_kwargs={"use_reentrant": False})
    pad = tok.pad_token_id
    if ITEMS_CACHE and os.path.exists(ITEMS_CACHE):
        items, _ = load_items(ITEMS_CACHE)
        log("   %d windows from %s" % (len(items), ITEMS_CACHE))
    else:
        items = build_items(train_eps, tok)
    if LEAN and train_eps:
        # the windows carry everything training reads; drop the episodes' token lists and sentence texts
        import gc
        for ep in train_eps:
            for k in ("_ids", "sents", "_edges", "_lead"):
                ep.pop(k, None)
        gc.collect()
    micro_per_epoch = math.ceil(len(items) / BATCH / WORLD)
    steps_per_epoch = math.ceil(micro_per_epoch / ACCUM)
    total = int(steps_per_epoch * EPOCHS)
    enc_params = list(model.enc.parameters())
    head_params = list(model.mid.parameters()) + list(model.out.parameters()) + (list(model.ctx.parameters()) if CTX > 0 else [])
    opt = torch.optim.AdamW([{"params": enc_params, "lr": LR}, {"params": head_params, "lr": HEAD_LR}],
                            weight_decay=0.01)
    warm = max(1, int(0.06 * total))
    if (SCHED_FROM, SCHED_TO) == (0.0, 1.0):
        sched = torch.optim.lr_scheduler.LambdaLR(opt, lambda s: min(1.0, (s + 1) / warm) * max(0.0, (total - s) / max(1, total - warm)))
    else:
        # one shard of a longer schedule: global warm-up only in the first shard, a short re-warm in the others
        rewarm = warm if SCHED_FROM == 0 else max(1, int(0.02 * total))
        sched = torch.optim.lr_scheduler.LambdaLR(opt, lambda s: min(1.0, (s + 1) / rewarm) * max(
            0.0, 1.0 - (SCHED_FROM + (SCHED_TO - SCHED_FROM) * s / max(1, total))))
        log("   schedule %.3f → %.3f of one decay (re-warm %d steps)" % (SCHED_FROM, SCHED_TO, rewarm))
    scaler = torch.amp.GradScaler(dev.type) if AMP == "fp16" else None
    log("   training on %d windows, %d steps, %s on %s" % (len(items), total, BACKBONE, dev)
        + ("" if (AMP, TPAD, ROWPAD, BUCKET, GRAD_CKPT, ACCUM) == ("0", 0, 0, 0, False, 1) else
           " · amp %s tpad %d rowpad %d bucket %d grad-ckpt %d accum %d" % (AMP, TPAD, ROWPAD, BUCKET, GRAD_CKPT, ACCUM)))
    swa_from = int(total * (1 - SWA)) if SWA > 0 else None
    swa, swa_n = None, 0
    step, run, spent = 0, 0.0, 0.0
    order, plan, pos = list(range(len(items))), None, 0
    sig = {"backbone": BACKBONE, "maxlen": MAXLEN, "batch": BATCH, "accum": ACCUM, "bucket": BUCKET, "windows": len(items),
           "total": total, "seed": SEED, "lr": LR, "head_lr": HEAD_LR, "amp": AMP}
    if CKPT and os.path.exists(CKPT):
        ck = torch.load(CKPT, map_location="cpu", weights_only=False)
        if ck["sig"] != sig:
            raise SystemExit(f"checkpoint {CKPT} is from another run: {ck['sig']} vs {sig} — move it away to start afresh")
        model.load_state_dict(ck["model"]); opt.load_state_dict(ck["opt"]); sched.load_state_dict(ck["sched"])
        if scaler is not None and ck["scaler"]: scaler.load_state_dict(ck["scaler"])
        step, run, spent, order, plan, pos = ck["step"], ck["run"], ck["spent"], ck["order"], ck["plan"], ck["pos"]
        swa, swa_n = ck["swa"], ck["swa_n"]
        if swa is not None: swa = {k: v.to(dev) for k, v in swa.items()}
        random.setstate(ck["py_rng"]); np.random.set_state(ck["np_rng"]); torch.set_rng_state(ck["torch_rng"])
        log("   resumed from %s at step %d/%d (%.0f s already spent)" % (CKPT, step, total, spent))
        del ck

    def save_checkpoint():
        part = CKPT + ".part"
        torch.save({"sig": sig, "model": {k: v.detach().cpu() for k, v in model.state_dict().items()},
                    "opt": opt.state_dict(), "sched": sched.state_dict(),
                    "scaler": scaler.state_dict() if scaler is not None else None,
                    "step": step, "run": run, "spent": spent + time.time() - t0, "order": order, "plan": plan, "pos": pos,
                    "swa": None if swa is None else {k: v.cpu() for k, v in swa.items()}, "swa_n": swa_n,
                    "py_rng": random.getstate(), "np_rng": np.random.get_state(), "torch_rng": torch.get_rng_state()}, part)
        os.replace(part, CKPT)

    model.train(); t0 = time.time(); t_last, s_last = t0, step
    stop_at = min(total, step + PROBE) if PROBE > 0 else total
    while step < stop_at:
        opt.zero_grad(set_to_none=True)
        n_micro, step_loss = 0, 0.0
        while n_micro < ACCUM:
            if plan is None or pos >= len(plan):
                if n_micro: break          # an epoch's last partial step
                random.shuffle(order); plan, pos = batch_plan(order, items), 0
                if WORLD > 1:
                    plan = plan[:len(plan) // WORLD * WORLD][RANK::WORLD]
            batch = [items[j] for j in plan[pos]]; pos += 1
            loss = batch_loss(model, batch, pad, dev) / ACCUM
            (scaler.scale(loss) if scaler is not None else loss).backward()
            step_loss += loss.item(); n_micro += 1
        if WORLD > 1:
            _sync_grads(model)
        if scaler is not None:
            scaler.unscale_(opt)
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        if scaler is not None:
            scaler.step(opt); scaler.update()
        else:
            opt.step()
        sched.step(); step += 1
        if swa_from is not None and step >= swa_from and (step - swa_from) % SWA_EVERY == 0:
            with torch.no_grad():
                if swa is None:
                    swa = {k: v.detach().clone().float() for k, v in model.state_dict().items() if v.dtype.is_floating_point}
                else:
                    for k, v in model.state_dict().items():
                        if k in swa: swa[k].mul_(swa_n / (swa_n + 1)).add_(v.detach().float() / (swa_n + 1))
            swa_n += 1
        run = 0.98 * run + 0.02 * step_loss if step > 1 else step_loss
        if EMPTY_CACHE > 0 and step % EMPTY_CACHE == 0 and dev.type == "mps":
            torch.mps.empty_cache()
        if step % LOG_EVERY == 0 and RANK == 0:
            now = time.time()
            line = "   step %d/%d loss %.4f (%.0f s)" % (step, total, run, spent + now - t0)
            if (AMP, TPAD, ROWPAD, BUCKET, GRAD_CKPT, ACCUM, CKPT) != ("0", 0, 0, 0, False, 1, ""):
                a, d = mps_memory()
                rate = (now - t_last) / max(1, step - s_last)
                line += " · %.2f s/step · eta %.1f h · mps %.2f/%.2f GiB" % (rate, rate * (total - step) / 3600, a, d)
            log(line); t_last, s_last = now, step
        if CKPT and CKPT_EVERY > 0 and step % CKPT_EVERY == 0 and step < total and RANK == 0:
            save_checkpoint()
            log("   checkpoint at step %d → %s" % (step, CKPT))
        if DEADLINE and CKPT and step % 50 == 0 and step < stop_at:
            late = torch.tensor([1.0 if time.time() > DEADLINE else 0.0], device=dev)
            if WORLD > 1:
                import torch.distributed as _dist
                _dist.all_reduce(late, op=_dist.ReduceOp.MAX)
            if late.item() > 0:
                if RANK == 0:
                    save_checkpoint()
                log("   deadline: stopped at step %d/%d, checkpoint → %s (resume in the next session)" % (step, total, CKPT))
                model.eval(); model.incomplete = True
                return model
    log("   trained in %.0f s" % (spent + time.time() - t0))
    if swa is not None:
        sd = model.state_dict()
        for k, v in swa.items(): sd[k].copy_(v.to(sd[k].dtype))
        log("   averaged the last %d of %d steps (%d snapshots)" % (total - swa_from, total, swa_n))
    if CKPT and step >= total and os.path.exists(CKPT) and RANK == 0:
        os.remove(CKPT)
    model.eval()
    return model

def predict(model, ep, tok, with_vectors=False):
    import torch
    dev = next(model.parameters()).device
    sid = encode_episode(ep, tok)
    wins = windows(sid, MAXLEN - 2)
    centre = centre_window(wins, sid)
    cls, sep, pad = tok.cls_token_id, tok.sep_token_id, tok.pad_token_id
    P = np.zeros((len(sid), len(LABELS)), dtype=np.float32)
    V = None
    with torch.no_grad():
        for i in range(0, len(wins), 16):
            chunk = wins[i:i + 16]
            items = [window_item(ep, a, b, cls, sep) for a, b in chunk]
            ids, mask, spans, side, _, _ = collate(items, pad, dev)
            logits, pooled = model(ids, mask, spans, side, with_pooled=True)
            probs = torch.softmax(logits, dim=1).float().cpu().numpy()
            pooled = pooled.float().cpu().numpy()
            if V is None: V = np.zeros((len(sid), pooled.shape[1]), dtype=np.float32)
            k = 0
            for w, (a, b) in enumerate(chunk):
                for si in range(a, b):
                    if centre[si] == i + w: P[si] = probs[k]; V[si] = pooled[k]
                    k += 1
        if CTX > 0:
            # Pass 53: as the app reads it — every sentence's centre-window
            # summary, then the head over the whole episode in order.
            z = torch.cat([torch.from_numpy(V).to(dev), torch.from_numpy(ep["_side"]).to(dev)], dim=1)
            h = model.act(model.mid(z))
            h = h + model.ctx(h.t().unsqueeze(0)).squeeze(0).t()
            P = torch.softmax(model.out(h), dim=1).float().cpu().numpy()
    return (P, V) if with_vectors else P

# ---------------------------------------------------------------- export

def export(model, tok, path, log=print, extra=None):
    """The app's format (SentenceTagger.swift): "PSTG", version 1, the
    length of a JSON header (config, tensor names/shapes/offsets, where the
    vocabulary is), the header, then every tensor as float16 and the
    vocabulary one word-piece per line. `extra`: more tensors by name (the
    delivery reader's, from `style`)."""
    cfg = model.enc.config
    blob, tensors = bytearray(), []
    items = [(k[4:] if k.startswith("enc.") else k, v.detach().float().cpu().numpy()) for k, v in model.state_dict().items()]
    items += list((extra or {}).items())
    for name, v in items:
        if name.startswith("pooler.") or name.endswith("position_ids"): continue
        arr = np.asarray(v, dtype=np.float32).astype("<f2")
        tensors.append({"name": name, "shape": list(arr.shape), "offset": len(blob)})
        blob += arr.tobytes()
    vocab = [t for t, _ in sorted(tok.get_vocab().items(), key=lambda x: x[1])]
    vbytes = "\n".join(vocab).encode("utf-8")
    header = {"config": {"vocab_size": cfg.vocab_size, "hidden": cfg.hidden_size, "layers": cfg.num_hidden_layers,
                         "heads": cfg.num_attention_heads, "intermediate": cfg.intermediate_size,
                         "max_pos": cfg.max_position_embeddings,
                         "emb_size": getattr(cfg, "embedding_size", cfg.hidden_size) or cfg.hidden_size,
                         "ln_eps": cfg.layer_norm_eps, "nfeat": NFEAT, "mid": model.mid.out_features,
                         "sent_cap": SENT_CAP, "maxlen": MAXLEN, "cls_id": tok.cls_token_id,
                         "sep_id": tok.sep_token_id, "unk_id": tok.unk_token_id},
              "tensors": tensors, "vocab_offset": len(blob), "vocab_length": len(vbytes)}
    blob += vbytes
    hj = json.dumps(header).encode("utf-8")
    hj += b" " * ((-len(hj)) % 4)
    with open(path, "wb") as f:
        f.write(b"PSTG"); f.write(struct.pack("<II", 1, len(hj))); f.write(hj); f.write(bytes(blob))
    log("   wrote %s (%.1f MB)" % (path, os.path.getsize(path) / 1e6))

def half_rounded(model):
    """The model as the app runs it: every weight rounded to float16."""
    import torch
    with torch.no_grad():
        for p in model.parameters(): p.copy_(p.half().float())
    return model

# ---------------------------------------------------------------- scoring

def auc_ap(truth, score):
    from sklearn.metrics import roc_auc_score, average_precision_score
    if 0 < sum(truth) < len(truth):
        return roc_auc_score(truth, score), average_precision_score(truth, score)
    return float("nan"), float("nan")

def write_oof(key, ep, P):
    d = os.path.join(OUT, "oof"); os.makedirs(d, exist_ok=True)
    rows = [[round(s["start"], 3), round(s["end"], 3)] + [round(float(x), 6) for x in p] for s, p in zip(ep["sents"], P)]
    json.dump(rows, open(os.path.join(d, key + ".json"), "w"))

def sentence_report(key, ep, P, log):
    lab = ep["labels"]
    idx = [i for i, l in enumerate(lab) if l is not None]
    truth = [0 if lab[i] == "C" else 1 for i in idx]
    score = [1 - P[i, 0] for i in idx]
    auc, ap = auc_ap(truth, score)
    pred = P.argmax(axis=1)
    agree = np.mean([LABELS[pred[i]] == lab[i] for i in idx]) if idx else float("nan")
    log("   %-9s promo AUC %.3f AP %.3f  label agreement %.3f  (promo share %.2f)" % (
        key, auc, ap, agree, sum(truth) / max(1, len(truth))))
    return idx, truth, score

# ---------------------------------------------------------------- main

def main():
    from transformers import AutoTokenizer
    mode = sys.argv[1] if len(sys.argv) > 1 else "loso"
    os.makedirs(OUT, exist_ok=True)
    logf = open(os.path.join(OUT, "log.txt"), "a")
    def log(*a):
        s = " ".join(str(x) for x in a); print(s, flush=True); logf.write(s + "\n"); logf.flush()
    log("== %s %s tag=%s backbone=%s epochs=%s lr=%s phone_w=%s promo_w=%s maxlen=%d" % (
        time.strftime("%H:%M:%S"), mode, TAG, BACKBONE, EPOCHS, LR, PHONE_W, PROMO_W, MAXLEN))
    tok = AutoTokenizer.from_pretrained(BACKBONE)
    labs = {k: lab_episode(k) for k in KEYS if os.path.exists(os.path.join(LAB, k + ".json"))}
    phone = phone_episodes() if PHONE_W > 0 else []
    log("lab fixtures %d, phone episodes %d" % (len(labs), len(phone)))
    if mode == "loso":
        # A fold is one show or several joined by "+" (FIVE: five folds of
        # two or three shows each, about four hours of fixtures apiece).
        groups = sys.argv[2:] or list(GROUPS)
        if groups == ["FIVE"]:
            groups = ["stav+ymh+theo", "mssp+wg", "los", "bears+badf+afs", "ct+chaos"]
        # EPISODES: hold out episodes, not shows — a new episode of a show
        # the reader knows, which is what his phone meets. Each fold holds
        # out one or two episodes of different shows; the same episodes are
        # left out of his phone's results too (by title).
        if groups == ["EPISODES"]:
            groups = ["stav199,mssp633,los952,bears1,ct262", "stavb199,mssp636,los956,bears2,chaos1",
                      "los957,ct284,ymh1,badf1", "theo1,wg1,afs2"]
        norm = lambda t: re.sub(r"[^a-z0-9]", "", t.lower())[:30]
        T, S = [], []
        for g in groups:
            if "," in g:
                held = [k for k in g.split(",") if k in labs]
                titles = {norm(labs[k]["title"]) for k in held}
                train_eps = [e for k, e in labs.items() if k not in held] + \
                            [e for e in phone if norm(e["title"]) not in titles]
                g = g.replace(",", "+")
            else:
                parts = g.split("+")
                held = [k for p in parts for k in GROUPS[p] if k in labs]
                train_eps = [e for k, e in labs.items() if k not in held] + \
                            [e for e in phone if not any(same_show(e, p) for p in parts)]
            log("fold %s: hold out %s; train on %d episodes" % (g, held, len(train_eps)))
            model = train_model(train_eps, tok, log)
            fd = os.path.join(OUT, "folds"); os.makedirs(fd, exist_ok=True)
            export(model, tok, os.path.join(fd, g + ".bin"), log)
            for k in held:
                P = predict(model, labs[k], tok)
                write_oof(k, labs[k], P)
                _, t, s = sentence_report(k, labs[k], P, log)
                T += t; S += s
            del model
            import torch
            if torch.backends.mps.is_available(): torch.mps.empty_cache()
        auc, ap = auc_ap(T, S)
        log("POOLED promo AUC %.3f AP %.3f over %d sentences" % (auc, ap, len(T)))
        return
    if mode == "train":
        train_eps = list(labs.values()) + phone
        model = train_model(train_eps, tok, log)
        import torch
        torch.save(model.state_dict(), os.path.join(OUT, "model.pt"))
        if len(sys.argv) > 2: export(model, tok, sys.argv[2], log)
        return
    if mode == "style":
        # style <model.pt> <out.bin>: the delivery reader — host-read or
        # produced, played for laughs or not — as two logistic regressions
        # over an ad's mean sentence summary, fitted on the answers Apple's
        # model gave on his phone (every export) and the lab's delivery
        # labels; written into the app's weights with the reader.
        import torch
        from sklearn.linear_model import LogisticRegression
        from sklearn.metrics import roc_auc_score
        model = build_model(BACKBONE)
        model.load_state_dict(torch.load(sys.argv[2], map_location="cpu"))
        model = model.to(device()).eval()
        rows = []   # (vector, host, comedy or None, show)
        def add(ep, spans):
            if not spans: return
            _, V = predict(model, ep, tok, with_vectors=True)
            mids = np.array([(s["start"] + s["end"]) / 2 for s in ep["sents"]])
            for a, b, host, comedy in spans:
                idx = np.where((mids >= a) & (mids <= b))[0]
                if len(idx): rows.append((V[idx].mean(axis=0), host, comedy, ep["show"]))
        seen = set()
        for path in phone_files():
            data = json.load(gzip.open(path) if path.endswith(".gz") else open(path))
            for e in data["episodes"]:
                if e["guid"] in seen or not e.get("transcript"): continue
                spans = [(s["start"], s["end"], s.get("delivery") == "host",
                          bool(s.get("comedyBit")) if s.get("delivery") == "host" else None)
                         for s in e["segments"] if s["kind"] == "ad" and s.get("delivery") in ("host", "produced")
                         and s.get("verdict") != "notAnAd"]
                if not spans: continue
                seen.add(e["guid"])
                sents = sentences(e["transcript"])
                add({"key": e["guid"], "sents": sents, "labels": ["C"] * len(sents), "weight": 1.0,
                     "show": e.get("show", "")}, spans)
        for k, ep in labs.items():
            rp = os.path.join(LAB, k + ".regions.json")
            if not os.path.exists(rp): continue
            regions = json.load(open(rp))
            spans = [(r["start"], r["end"], r.get("delivery") == "host", None) for r in regions
                     if r["label"] == "ADVERTISEMENT" and r.get("delivery") in ("host", "produced")]
            add(ep, spans)
        # Pass 44: the phone episodes labelled from their transcripts
        # (phone-labels/) say how each ad was delivered too.
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import phone_eval
        labelled = phone_eval.load_labels()
        done = set()
        for path in phone_files():
            if len(done) == len(labelled): break
            data = json.load(gzip.open(path) if path.endswith(".gz") else open(path))
            for e in data["episodes"]:
                label = labelled.get(e["guid"])
                if not label or not e.get("transcript") or e["guid"] in done: continue
                done.add(e["guid"])
                lines = e["transcript"]
                spans = [(a, b, r.get("delivery") == "host", None)
                         for (a, b, kind, rid), r in zip(phone_eval.spans(label, lines), label["regions"])
                         if kind == "AD" and r.get("delivery") in ("host", "produced")]
                sents = sentences(lines)
                add({"key": e["guid"], "sents": sents, "labels": ["C"] * len(sents), "weight": 1.0,
                     "show": e.get("show", "")}, spans)
        X = np.stack([r[0] for r in rows]); host = np.array([r[1] for r in rows], dtype=int)
        shows = [r[3] for r in rows]
        log("delivery examples: %d (%d host-read), comedy answers %d (%d played for laughs)" % (
            len(rows), host.sum(), sum(r[2] is not None for r in rows), sum(bool(r[2]) for r in rows)))
        mu, sd = X.mean(axis=0), X.std(axis=0) + 1e-6
        Z = (X - mu) / sd
        C = float(E("STYLE_C", "0.05"))
        def cv(y, mask):
            # Leave one show out, pooled AUC.
            idx = np.where(mask)[0]; scores = np.zeros(len(idx))
            for show in sorted(set(shows[i] for i in idx)):
                te = [n for n, i in enumerate(idx) if shows[i] == show]
                tr = [n for n, i in enumerate(idx) if shows[i] != show]
                if len(set(y[idx[tr]])) < 2: scores[te] = y[idx[tr]].mean(); continue
                m = LogisticRegression(C=C, max_iter=2000).fit(Z[idx[tr]], y[idx[tr]])
                scores[te] = m.predict_proba(Z[idx[te]])[:, 1]
            return roc_auc_score(y[idx], scores), scores, idx
        auc_h, _, _ = cv(host, np.ones(len(rows), dtype=bool))
        cmask = np.array([r[2] is not None for r in rows])
        comedy = np.array([1 if r[2] else 0 for r in rows])
        auc_c, sc, idx = cv(comedy, cmask)
        yc = comedy[idx]
        for tau in (0.4, 0.5, 0.6, 0.7):
            pred = sc >= tau
            log("   comedy at %.1f: %d called funny, %d of them right; %d of %d funny found" % (
                tau, pred.sum(), (pred & (yc == 1)).sum(), (pred & (yc == 1)).sum(), yc.sum()))
        log("delivery reader, leave one show out: host-read AUC %.3f, played-for-laughs AUC %.3f" % (auc_h, auc_c))
        mh = LogisticRegression(C=C, max_iter=2000).fit(Z, host)
        mc = LogisticRegression(C=C, max_iter=2000).fit(Z[cmask], comedy[cmask])
        W = np.stack([mh.coef_[0] / sd, mc.coef_[0] / sd]).astype(np.float32)
        b = np.array([mh.intercept_[0] - (mh.coef_[0] * mu / sd).sum(),
                      mc.intercept_[0] - (mc.coef_[0] * mu / sd).sum()], dtype=np.float32)
        export(model.cpu(), tok, sys.argv[3], log, extra={"style.weight": W, "style.bias": b})
        return
    if mode == "dump":
        # dump <model.pt> <key> <out.json>: float16-rounded weights on the
        # CPU, as the app runs them, for comparing with LAB_TAGDUMP.
        import torch
        model = build_model(BACKBONE)
        model.load_state_dict(torch.load(sys.argv[2], map_location="cpu"))
        model = half_rounded(model).eval()
        ep = labs[sys.argv[3]]
        P = predict(model, ep, tok)
        rows = [[s["start"], s["end"]] + [float(x) for x in p] for s, p in zip(ep["sents"], P)]
        json.dump(rows, open(sys.argv[4], "w"))
        log("dumped %d sentences" % len(rows))
        return
    if mode == "anchor":
        # Pass 38: anchor <out dir> <weights.bin> [<weights-2.bin> …]: labelled
        # lab sentences as the given readers see them, for the on-device
        # learner (OnDeviceReaderLearner): replayed while it trains and held
        # out to check each new head. Features come from the Swift reader
        # itself (lab-segments LAB_FEATDUMP), so they are exactly the app's.
        # Per fixture: up to 40 promo sentences across labels, as many
        # sentences of the show within 60 s of a promo edge (the hard ones)
        # and 20 more from anywhere. Stamped with each weights file's SHA-256
        # (first 16 bytes), the reader's identity in the app.
        import hashlib, subprocess, tempfile
        out_dir, weights = sys.argv[2], sys.argv[3:]
        os.makedirs(out_dir, exist_ok=True)
        binary = os.environ.get("ANCHOR_BIN", os.path.join(ROOT, "build", "anchor", "lab-segments-p38"))
        rng = random.Random(38)
        entries, blob = [], bytearray()
        for k, ep in labs.items():
            sents, labels = ep["sents"], ep["labels"]
            promo = [i for i, l in enumerate(labels) if l not in ("C", None)]
            edges = [i for i, l in enumerate(labels) if l == "C" and any(
                abs(sents[i]["start"] - sents[j]["start"]) <= 60 for j in promo)]
            plain = [i for i, l in enumerate(labels) if l == "C" and i not in set(edges)]
            pick = rng.sample(promo, min(40, len(promo)))
            pick += rng.sample(edges, min(len(pick), len(edges)))
            pick += rng.sample(plain, min(20, len(plain)))
            with tempfile.TemporaryDirectory() as tmp:
                pick_file, dump = os.path.join(tmp, "pick.json"), os.path.join(tmp, "dump.json")
                json.dump([sents[i]["start"] for i in pick], open(pick_file, "w"))
                env = dict(os.environ, LAB_TAGGER=":".join(os.path.abspath(w) for w in weights),
                           LAB_FEATPICK=pick_file, LAB_FEATDUMP=dump)
                subprocess.run([binary, os.path.join(LAB, k + ".json"), os.path.join(LAB, k + ".notes.txt"), "", ""],
                               env=env, check=True, capture_output=True)
                rows = json.load(open(dump))
            by_start = {round(r[0] * 100): r[1:] for r in rows}
            per = None
            for i in pick:
                f = by_start.get(round(sents[i]["start"] * 100))
                if f is None: continue
                per = len(f) // len(weights)
                entries.append({"e": "anchor:" + k, "s": ep["show"] or k, "l": LABELS.index(labels[i]), "w": 1.0,
                                "src": 2, "dims": [per] * len(weights)})
                blob += np.asarray(f, dtype=np.float32).astype("<f2").tobytes()
            log("   %-9s %d anchor sentences" % (k, sum(1 for e in entries if e["e"] == "anchor:" + k)))
        header = json.dumps(entries).encode("utf-8")
        with open(os.path.join(out_dir, "ReaderAnchor.bin"), "wb") as f:
            f.write(b"PSRX"); f.write(struct.pack("<II", 1, len(header))); f.write(header); f.write(bytes(blob))
        ids = [hashlib.sha256(open(w, "rb").read()).digest()[:16].hex() for w in weights]
        json.dump({"readers": ids}, open(os.path.join(out_dir, "ReaderAnchor.json"), "w"))
        log("anchor: %d sentences, %.1f MB, readers %s" % (len(entries), os.path.getsize(os.path.join(out_dir, "ReaderAnchor.bin")) / 1e6, ids))
        return
    raise SystemExit("unknown mode " + mode)

if __name__ == "__main__":
    main()
