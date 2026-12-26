#!/usr/bin/env python3
"""r2push.py <A|B|C> <slug> <shards comma> [ENV=VAL…]: push a lab9 session (build/p95/kaggle/lab9/lab9.py) with the driver's own push code."""
import sys, types
sys.argv, a = ["x"], sys.argv[1:]
src = open("/Users/shashankpandya/Developer/podskipper/build/p91/driver.py").read().split("# ---------------------------------------------------------------- scoring")[0]
exec(compile(src, "driver", "exec")); acct, slug, sh = a[:3]; own = ACCT[acct][0]
ok = push_kernel(acct, slug, "lab9.py", header(SHARDS=sh, STOP_H="11.2", **dict(x.split("=", 1) for x in a[3:])) + open(f"{ROOT}/build/p95/kaggle/lab9/lab9.py").read(), [f"{own}/p91-teachers", STAGE1[acct], STAGE1B[acct]])
print("pushed" if ok else "REFUSED", f"{own}/{slug}")
