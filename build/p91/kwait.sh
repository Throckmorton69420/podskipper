# source me: kwait <HOME> <owner/slug> [poll s] → returns when Kaggle itself says COMPLETE / ERROR / CANCEL; prints that word.
# Anything else (denied, "Authentication required", network) is UNKNOWN and keeps waiting: the CLI renews its 12 h token only 30 min AFTER it
# expires (kagglesdk/kaggle_creds.py access_token_has_expired has the sign wrong), so all accounts look signed out for 30 min twice a day.
kwait() { local s; while true; do s=$(HOME=$1 ~/Developer/pk-ml/bin/kaggle kernels status $2 2>&1)
  case $s in *COMPLETE*) echo COMPLETE; return;; *ERROR*) echo ERROR; return;; *CANCEL*) echo CANCEL; return;; esac; sleep ${3:-300}; done }
# kfetch <HOME> <owner/slug> <dir> <file that must exist>: download with retries over the same window
kfetch() { mkdir -p "$3"; for i in {1..12}; do HOME=$1 ~/Developer/pk-ml/bin/kaggle kernels output $2 -p "$3" >/dev/null 2>&1; [ -s "$3/$4" ] && return 0; sleep 300; done; return 1 }
