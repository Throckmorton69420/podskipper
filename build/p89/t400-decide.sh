#!/bin/zsh
# Pass 89: finish PREREG-t400 — §3 leave-one-show-out, §2 Δ vs e150+s3b (NBOOT 2000), §1 again without the most
# influential show (NBOOT 2000).
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python
echo "== loso start $(date)"
$PY -I -u build/p89/t400-loso.py || { echo "== loso FAILED"; exit 1; }
echo "== s2 start $(date)"
NBOOT=2000 OUT=build/p89/diag-t400-vs-e150s3b.json $PY -I -u build/p85/diag.py e150+s3b t400+s3b t400+e150+s3b t400 || echo "== s2 FAILED"
SHOW=$($PY -I -c "import json; print(json.load(open('build/p89/t400-loso.json'))['most_influential_pr']['show'])")
SHOW2=$($PY -I -c "import json; print(json.load(open('build/p89/t400-loso.json'))['most_influential_sens']['show'])")
echo "== s3 start $(date): excluding '$SHOW' and '$SHOW2'"
EXCLUDE_SHOWS="$SHOW" NBOOT=2000 OUT=build/p89/diag-t400-drop-pr.json $PY -I -u build/p85/diag.py e150 t400 || echo "== s3a FAILED"
if [ "$SHOW2" != "$SHOW" ]; then
  EXCLUDE_SHOWS="$SHOW2" NBOOT=2000 OUT=build/p89/diag-t400-drop-sens.json $PY -I -u build/p85/diag.py e150 t400 || echo "== s3b FAILED"
fi
echo "== t400 decide done $(date)"
