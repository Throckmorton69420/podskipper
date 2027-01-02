"""The table of judge.py from its saved json, without computing: judge_print.py stu4"""
import json, sys
N=sys.argv[1]; D=json.load(open(f"build/p95/judge-{N}.json")); REF="t400+s3b"; OLD="stu1+t400+s3b"; s="sens@spec99.8"
for x in [N,f"{N}+s3b",f"{N}+t400+s3b",OLD]:
    d=D[x];p=d["d_pr_vs_ref"];q=d["d_roc_vs_ref"];ds=d[s]-D[REF][s];ok=p[0]>0 and ds>0 and p[1]>=-.05 and q[1]>=-.05
    print(f"{x:18}{d['pr_auc']:8.3f}{p[0]:+10.3f} [{p[1]:+.3f}, {p[2]:+.3f}]{q[1]:+10.3f}{ds:+11.2f}  {'pass' if ok else 'fail'}")
