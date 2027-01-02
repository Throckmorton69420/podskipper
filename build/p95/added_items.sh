#!/bin/zsh
# Added-ads labels → training windows (PLAN 29 Dec 2026 09:00, 2 Jan 2027): added_prep.py → added_windows.py → ettin_items.py, as r3drive.py builds its own.  added_items.sh [out.npz]
# No older labels by line number (WEAK) and no soft targets: these episodes carry only "A" inside exact breaks.
set -e; cd /Users/shashankpandya/Developer/podskipper; PY=~/Developer/pk-ml/bin/python; S="/Volumes/Samsung PSSD T9 Media/PodSkipper"; [ -d "$S" ] || exit 1
OUT="${1:-$S/p95/items/items-2048-t6-added.npz}"
$PY build/p98/added_prep.py; $PY build/p98/added_windows.py "$S/p98/added-eps.json" "$S/p98/added-labelled.json"
source build/p81/student-env.sh; unset ITEMS_CACHE WEAK SOFT; T="${OUT:h}/.${OUT:t}"
EXTERNAL="$S/p98/added-labelled.json" $PY -I -u build/p78/ettin_items.py "$T"; mv "$T" "$OUT"
$PY - "$OUT" <<'P'
import sys, numpy as np
z = np.load(sys.argv[1]); l = z["labels"]; v = l[l >= 0]; n = len(z["ids_off"]) - 1; so = z["sent_off"]
print("== added windows:", n, "| labelled lines", len(v), "by class", {c: int((v == i).sum()) for i, c in enumerate("CASNIO") if (v == i).any()}, "| windows with a label", sum(bool((l[so[i]:so[i+1]] >= 0).any()) for i in range(n)), "| with soft targets", int(z["has_soft"].sum()))
P
