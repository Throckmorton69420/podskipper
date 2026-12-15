#!/bin/zsh
# Pass 91: sign the Kaggle CLI in to the third account (pandscar) in its own home folder, ~/.kaggle-c, so accounts A
# (default) and B (~/.kaggle-b) stay signed in. A browser window opens: sign in as pandscar and approve. Nothing here
# prints or copies the token; it stays in ~/.kaggle-c/.kaggle/credentials.json.
#   zsh build/p91/kaggle-c-login.sh
set -u
mkdir -p ~/.kaggle-c
HOME=~/.kaggle-c ~/Developer/pk-ml/bin/kaggle auth login --force || exit 1
echo; echo "Signed in. Weekly quota for this account:"
HOME=~/.kaggle-c ~/Developer/pk-ml/bin/kaggle quota
