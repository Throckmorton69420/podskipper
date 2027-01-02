#!/bin/zsh
cd /Users/shashankpandya/Developer/podskipper; PY=~/Developer/pk-ml/bin/python
$PY -u build/p98/probe/run.py && $PY build/p98/probescore.py score && $PY build/p98/probe_lines.py && echo "== reprobe done" || echo "== reprobe FAILED"
