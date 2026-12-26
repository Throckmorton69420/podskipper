#!/bin/zsh
# Round 1's last candidates (26 Dec): cut grids one after another. Pools are drawn only for candidates that pass G3a.
cd /Users/shashankpandya/Developer/podskipper || exit 1
for c in stu2+t400+s3b stu1+stu2+stu3+t400+s3b; do EVAL_THREADS=${EVAL_THREADS:-3} zsh build/p91/g3.sh grid $c; done
echo "== r1 grids complete $(date '+%m-%d %T')"
