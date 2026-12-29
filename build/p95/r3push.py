#!/usr/bin/env python3
"""Round 2, second step (28 Dec): label sessions for the two thirds stu4 did not repair. r3push.py <acct> <slug> <stop_h> <shards comma> [dataset…]"""
import sys
sys.argv, a = ["x"], sys.argv[1:]
src = open("/Users/shashankpandya/Developer/podskipper/build/p91/driver.py").read().split("# ---------------------------------------------------------------- scoring")[0]
exec(compile(src, "driver", "exec")); acct, slug, stop, sh = a[:4]; own = ACCT[acct][0]
ok = push_kernel(acct, slug, "lab9.py", header(SHARDS=sh, STOP_H=stop) + open(f"{ROOT}/build/p95/kaggle/lab9/lab9.py").read(), [f"{own}/p91-teachers", STAGE1[acct], STAGE1B[acct], *a[4:]])
print("pushed" if ok else "REFUSED", f"{own}/{slug}", sh)
