#!/bin/zsh
# ne-student.sh <stu> <pt>: does this student stay faithful on the Neural Engine? convert_ne.py (the shipped T400's recipe, ne16v4) + tokdiag.py's token gate (min cos ≥ 0.99, 0 bad tokens).
cd /Users/shashankpandya/Developer/podskipper || exit 1; PY=~/Developer/pk-ml/bin/python
echo "== ne $1 start $(date '+%m-%d %T')"
OUTNAME=$1 PKG=ne16v4.mlpackage $PY -I -u build/p90/p1/convert_ne.py 400m "$2" || { echo "== ne $1 FAILED convert"; exit 1; }
$PY -I -u build/p88/ane/tokdiag.py "/Volumes/Samsung PSSD T9 Media/PodSkipper/p88/ane/$1/ne16v4.mlpackage" CPU_AND_NE || { echo "== ne $1 FAILED tokdiag"; exit 1; }
echo "== ne $1 done $(date '+%m-%d %T')"
