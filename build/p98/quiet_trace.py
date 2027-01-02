import contextlib, io, sys
src = open("/Users/shashankpandya/Developer/podskipper/build/p98/trace.py").read().replace('V.env_of("v83b@', 'V.env_of("v98@'); shows = sys.argv[1:]
for s in shows:
    for g in ("LAB_QUIETGAP=0", "LAB_QUIETGAP=20"):
        sys.argv = ["x", s, g]; b = io.StringIO()
        with contextlib.redirect_stdout(b): exec(src, {})
        print(s, g, *[l for l in b.getvalue().split("\n") if l.startswith(("final", "decoded")) or "dropped" in l], sep="\n   ")
