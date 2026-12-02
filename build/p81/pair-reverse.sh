#!/bin/zsh
cd /Users/shashankpandya/Developer/podskipper || exit 1
export HF_HUB_OFFLINE=1 PYTORCH_MPS_HIGH_WATERMARK_RATIO=0.7 PYTORCH_MPS_LOW_WATERMARK_RATIO=0.5 TEACHER_REVERSE=1
~/Developer/pk-ml/bin/python -I -u build/p81/teacher.py pair 6000 2>&1 | grep --line-buffered -v "Loading\|UNEXPECTED\|^-\|Key \|Notes\|LOAD\|^$\|Token indices"
