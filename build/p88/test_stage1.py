#!/usr/bin/env python3
"""Pass 88 pipeline checks (stage 1 + discrimination table). Run: pk-ml python -I build/p88/test_stage1.py
  plan      selection-5 holds no episode of an earlier selection, ≤ 4 per show per tranche, ≤ CAP per show, full tranches
            first, every tranche's shards contiguous and ≤ 6,000
  audit     every audited shard's keys are unique across shards, none is an eval-v8/v9 guid or an earlier-used guid,
            kdata and t6 agree (same keys, same sentence counts)
  discrim   threshold-free metrics on synthetic scores (perfect → AUC 100, reversed → 0, ties → 50), the b direction
            (higher b ⇒ fewer cuts), and LR+/LR− from Sens/Spec"""
import collections, glob, hashlib, json, os, sys
import numpy as np
ROOT = "/Users/shashankpandya/Developer/podskipper"; SSD = "/Volumes/Samsung PSSD T9 Media/PodSkipper"
RAW = f"{SSD}/data/pk-data/sporc66"
FAIL = []


def check(ok, what):
    print(("ok   " if ok else "FAIL ") + what); (None if ok else FAIL.append(what))


def plan():
    plan = json.load(open(f"{RAW}/selection-5.json"))
    used = set()
    for f in glob.glob(f"{RAW}/selection*.json"):
        if not f.endswith("selection-5.json"):
            used |= {e["episode_id"] if isinstance(e, dict) else e for e in json.load(open(f))}
    ids = [e["episode_id"] for e in plan]
    check(len(ids) == len(set(ids)), f"plan: {len(ids):,} episodes, no duplicates")
    check(not (set(ids) & used), f"plan: none of the {len(used):,} earlier-selected episodes")
    per_tr = collections.Counter((e["tranche"], e["podcast_id"]) for e in plan)
    check(max(per_tr.values()) <= 4, f"plan: ≤ 4 per show per tranche (max {max(per_tr.values())})")
    per_show = collections.Counter(e["podcast_id"] for e in plan)
    check(max(per_show.values()) <= 40, f"plan: ≤ 40 per show overall (max {max(per_show.values())})")
    sizes = collections.Counter(e["tranche"] for e in plan); trs = sorted(sizes)
    check(all(sizes[a] >= sizes[b] for a, b in zip(trs, trs[1:])) and sizes[trs[0]] == 24000, "plan: tranche sizes never grow (full 24,000 first, then the tail)")
    order = [(e["tranche"], e["shard"]) for e in plan]
    check(order == sorted(order), "plan: rows in (tranche, shard) order — shards are contiguous slices")
    check(max(collections.Counter(order).values()) <= 6000, "plan: shards ≤ 6,000")
    check(sizes[1] == 24000 and sum(e["stratum"] == "NOCUE" for e in plan if e["tranche"] == 1) >= 8000,
          "plan: tranche 1 is full and ≥ ⅓ no-cue")


def audit():
    sys.path.insert(0, f"{ROOT}/build/p83"); sys.path.insert(0, f"{ROOT}/build/p81")
    files = sorted(glob.glob(f"{SSD}/p88/kdata/new6-episodes-*.json"), key=lambda f: int(f.split("-")[-1][:-5]))
    if not files:
        check(False, "audit: no audited shard yet"); return
    import evalx
    eg = {hashlib.sha256(e["guid"].encode()).hexdigest()[:20] for e in evalx.episodes()}
    used = {hashlib.sha256(g.encode()).hexdigest()[:20] for g in json.load(open(f"{SSD}/p88/used-guids.json"))}
    seen = set()
    for f in files[:6]:                                     # the first shards (enough to catch a systematic error)
        g = f.split("-")[-1][:-5]; k = json.load(open(f)); full = json.load(open(f"{SSD}/p88/t6/t6-episodes-{g}.json"))
        keys = [x["k"] for x in k]
        check(len(keys) == len(set(keys)) and not (set(keys) & seen), f"audit {g}: {len(keys):,} keys unique across shards")
        check(not (set(keys) & eg), f"audit {g}: no eval v8/v9 episode")
        check(not (set(keys) & used), f"audit {g}: no episode used by Passes 80–86")
        fk = [hashlib.sha256(e["guid"].encode()).hexdigest()[:20] for e in full]
        check(fk == keys and all(len(a["sents"]) == len(b["sents"]) for a, b in zip(k, full)), f"audit {g}: kdata = t6 (keys, sentences)")
        seen |= set(keys)


def discrim():
    sys.argv = ["discrim.py"]; sys.path.insert(0, f"{ROOT}/build/p87")
    import discrim as D
    def mk(s, y, w=None):
        s = np.asarray(s, float); y = np.asarray(y, bool); w = np.ones(len(s)) if w is None else np.asarray(w, float)
        o = np.argsort(-s, kind="mergesort")
        return dict(s=s[o], y=y[o], w=w[o], g=np.zeros(len(s), int), last=np.r_[np.diff(s[o]) != 0, True])
    rng = np.random.default_rng(0); y = rng.random(4000) < 0.1
    p = D.intrinsic(mk(np.where(y, 1.0, 0.0) + rng.random(4000) * 0.01, y), np.ones(4000))
    check(abs(p["roc"] - 100) < 1e-6 and abs(p["pr"] - 100) < 1e-6 and abs(p["pauc1"] - 100) < 1e-6, "discrim: perfect scores → ROC/PR/pAUC 100")
    r = D.intrinsic(mk(np.where(y, 0.0, 1.0) + rng.random(4000) * 0.01, y), np.ones(4000))
    check(r["roc"] < 1e-6, "discrim: reversed scores → ROC 0")
    t = D.intrinsic(mk(np.zeros(4000), y), np.ones(4000))
    check(abs(t["roc"] - 50) < 1e-6, "discrim: all-tied scores → ROC 50")
    s = rng.normal(0, 1, 4000) + 2 * y; d = mk(s, y)
    lo, hi = D.at_cut(d, -1.0), D.at_cut(d, 1.0)
    check(lo["sens"] > hi["sens"] and lo["spec"] < hi["spec"], "discrim: higher b ⇒ fewer cuts (lower Sens, higher Spec)")
    se, sp = hi["sens"] / 100, hi["spec"] / 100
    check(abs(hi["lr+"] - se / (1 - sp)) < 1e-9 and abs(hi["lr-"] - (1 - se) / sp) < 1e-9, "discrim: LR+ = Sens/(1−Spec), LR− = (1−Sens)/Spec")
    w = rng.random(4000) * 10; a1 = D.intrinsic(mk(s, y, w), w)["roc"]; a2 = D.intrinsic(mk(s, y, 2 * w), 2 * w)["roc"]
    check(abs(a1 - a2) < 1e-9, "discrim: metrics invariant to scaling the seconds weights")


def labeller():
    """Core ML labeller (label_cm.py) vs the MPS labeller (label_mac.py) on the same 30 shard-0 episodes
    (SSD p88/labtest/{cm,mac}); the same keys, one log-prob row per sentence, |Δp| ≤ 0.01 (MPS vs T4: 0.009)."""
    S = "/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/labtest"
    for m in ("e150", "s3b"):
        a, b = np.load(f"{S}/cm/t6-{m}-mac-000.npz"), np.load(f"{S}/mac/t6-{m}-mac-000.npz")
        check(set(a.files) == set(b.files) and len(a.files) == 30, f"labeller {m}: same 30 episodes from both labellers")
        check(all(a[k].shape == b[k].shape and a[k].dtype == np.float16 for k in a.files), f"labeller {m}: float16 rows per sentence, shapes match")
        d = max(float(np.abs(np.exp(a[k].astype(np.float64)) - np.exp(b[k].astype(np.float64))).max()) for k in a.files)
        check(d <= 0.01, f"labeller {m}: Core ML vs MPS max |Δp| {d:.4f} ≤ 0.01")


if __name__ == "__main__":
    for part in (sys.argv[1:] or ["discrim", "plan", "audit", "labeller"]):
        {"plan": plan, "audit": audit, "discrim": discrim, "labeller": labeller}[part]()
    print(f"\n{'FAILED ' + str(len(FAIL)) if FAIL else 'all passed'}"); sys.exit(1 if FAIL else 0)
