#!/usr/bin/env python3
"""Pass 81: ship rule v7 (build/p81/eval-v2.md) over every (detector tag × reader) with cuts on disk.

Reference = the app today: finalv4 on the HEAD detector (+ the completeShortReads crash fix), b 0 ("base").
For each combination: 5-fold show-clustered cross-fitted iso and cost operating points, paired show-cluster bootstrap
against the reference (pooled, clean, p67), rules 1–3, and the full-data cost-optimal b (what would ship).
    decide.py → build/p81/decision.json + a table on stdout"""
import json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import evalv2 as V

TAGS = ["base", "v81@LAB_LEADFLOOR=0.5", "v81@LAB_LEADFLOOR=0.5,LAB_SURE=0.9", "v81b@LAB_LEADFLOOR=0.5,LAB_SURE=0.9,LAB_JOKELEN=90"]
CANDS = ["finalv4", "w2b", "s1b", "student", "student+v4"]


def main():
    eps = V.episodes()
    fold = V.folds_of(eps)
    bench = np.array([e["bench"] for e in eps])
    sub = {n: [e for e in eps if e["bench"] == n] for n in ("clean", "p67")}
    ref = V.load_tallies("base", "finalv4", eps).get(0.0)
    assert ref is not None, "reference grid missing"
    out = {"reference": "finalv4 @ base, b 0", "ref": {n: V.rnd(V.metrics(ref[bench == n] if n != "all" else ref))
                                                        for n in ("clean", "p67", "all")}, "rows": []}
    print(f"reference finalv4@base b0: all Sens {out['ref']['all']['sens']:.2f}, cut {out['ref']['all']['show cut s/h']:.2f} s/h, "
          f"cost {out['ref']['all']['cost s/h']:.2f}")
    print("| detector | reader | rule | Sens all | cut s/h | cost s/h | ΔSens [CI] | Δcut [CI] | Δcost [CI] | clean ΔSens/Δcost | p67 ΔSens/Δcost | v7 1-3 |")
    for tag in TAGS:
        for c in CANDS:
            Tb = V.load_tallies(tag, c, eps)
            if len(Tb) < len(V.GRID):
                continue
            row = {"tag": tag, "reader": c}
            for rule in ("iso", "cost"):
                X, picks = V.crossfit(Tb, ref, fold, rule)
                r = {"picks": picks, "all": V.rnd(V.metrics(X)),
                     "vs ref": V.boot(ref, X, eps),
                     "clean": V.boot(ref[bench == "clean"], X[bench == "clean"], sub["clean"]),
                     "p67": V.boot(ref[bench == "p67"], X[bench == "p67"], sub["p67"])}
                row[rule] = r
            iso, cost = row["iso"], row["cost"]
            r1 = iso["vs ref"]["sens"]["ci95"][0] > 0 and iso["vs ref"]["show cut s/h"]["delta"] <= 0.5
            r2 = cost["vs ref"]["cost s/h"]["ci95"][1] < 0
            r3 = all(cost[n]["cost s/h"]["ci95"][1] < 2 and iso[n]["sens"]["delta"] > 0 for n in ("clean", "p67"))
            r1, r2, r3 = bool(r1), bool(r2), bool(r3)
            row["rules"] = {"1 iso": r1, "2 cost": r2, "3 no benchmark harmed": r3, "pass 1-3": r1 and r2 and r3}
            full = min(Tb, key=lambda b: V.metrics(Tb[b])["cost s/h"])
            iso_full = [b for b in Tb if V.metrics(Tb[b])["show cut s/h"] <= V.metrics(ref)["show cut s/h"] + 1e-9]
            row["ship b (cost, all data)"] = full
            row["ship b (iso, all data)"] = min(iso_full) if iso_full else None
            row["at ship b"] = {n: V.rnd(V.metrics(Tb[full][bench == n] if n != "all" else Tb[full])) for n in ("clean", "p67", "all")}
            out["rows"].append(row)
            for rule in ("iso", "cost"):
                x = row[rule]; d = x["vs ref"]
                print(f"| {tag.replace('LAB_LEADFLOOR=', 'lead').replace('LAB_SURE=', 'sure')} | {c} | {rule} | {x['all']['sens']:.2f} | "
                      f"{x['all']['show cut s/h']:.2f} | {x['all']['cost s/h']:.2f} | {d['sens']['delta']:+.2f} {d['sens']['ci95']} | "
                      f"{d['show cut s/h']['delta']:+.2f} {d['show cut s/h']['ci95']} | {d['cost s/h']['delta']:+.2f} {d['cost s/h']['ci95']} | "
                      f"{x['clean']['sens']['delta']:+.2f}/{x['clean']['cost s/h']['delta']:+.2f} | "
                      f"{x['p67']['sens']['delta']:+.2f}/{x['p67']['cost s/h']['delta']:+.2f} | "
                      f"{'PASS' if row['rules']['pass 1-3'] else ''} {''.join('✓' if v else '✗' for k, v in row['rules'].items() if k != 'pass 1-3')} |")
    json.dump(out, open(f"{V.ROOT}/build/p81/decision.json", "w"), indent=1)


if __name__ == "__main__":
    main()
