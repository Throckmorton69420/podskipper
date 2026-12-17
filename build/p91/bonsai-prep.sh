#!/bin/zsh
# Bonsai 27B P7: the mechanical steps (app check, pooling of disputed regions); judging + report stay for the session.
cd /Users/shashankpandya/Developer/podskipper || exit 1
PY=~/Developer/pk-ml/bin/python
$PY -u build/p90/p7/score.py check bonsai-27b && $PY -u build/p90/p7/score.py pool bonsai-27b && echo "== bonsai-prep done $(date '+%m-%d %T')"
