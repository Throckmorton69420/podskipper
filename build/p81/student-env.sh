# Pass 81 student env — W2's exact corpus and objective (build/p80/w2-env.sh) plus the W2b teacher's soft targets on
# 6,000 sporc66 episodes from 6,000 shows (build/p81/teacher.py), thinned to tiling windows. Sourced by run-student.sh
# and the fail-closed leakcheck so both see the same corpus.
source build/p80/w2-env.sh
SSD81="/Volumes/Samsung PSSD T9 Media/PodSkipper/p81"
export EXTERNAL="$EXTERNAL,$SSD81/sporc-teacher-train.json"
export SOFT="$SSD81/soft" SOFT_W=1 SOFT_THIN=1
export PRE_EPOCHS=0.4 SEEDS=81 LR=2e-5 HEAD_LR=2e-4
export ITEMS_CACHE="$SSD81/items-2048-student.npz"
