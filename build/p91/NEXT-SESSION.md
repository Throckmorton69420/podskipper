/opus-execution Continue the PodSkipper Reader program in /Users/shashankpandya/Developer/podskipper. Check get_usage first and pace by it.

Goal (his words, 17 Dec, full delegation): the most accurate Reader we can get from the resources we have (this Mac, Kaggle accounts A/B/C, the ~700k transcribed episodes on the SSD), trained on as many episodes as possible, aiming at flawless. Every route decision (models, data, labels, compute, order) is yours: decide, write why in build/p91/PLAN.md, act. It must run in the background on his iPhone 16 Pro on the Neural Engine or CPU (no background-GPU entitlement); minutes per episode are fine. Don't take his hypotheticals literally.

Read first: STATE.md (sections "Pass 91c" and "Pass 91"), build/p91/PLAN.md ("Route (17 Dec", "Amendment 16 Dec", "Pass 91b"), build/p91/RETHINK.md (error decomposition and self-assessment), the memory index. Live logs and driver state beat docs.

What was done: R1 shipped (T400 on the NE + S3b). 622,782 usable episodes accounted; 508,647 in stages 1/1b, labelled by the T400+S3b pair on Kaggle (the most accurate labeller measured: 94.1 % of ad time found vs Qwen4-35B alone 90.2 %, and ~90× faster). Qwen3.5-4B Base and Instruct lose to the Reader. Gates restored to his PREREG Amendment C (mine had been stricter). Qwen4 fused with the pair: ads heard −1.66 s/h (significant), cost unresolved at 160 episodes.

What ran unattended while you were away (check each log first):
- build/p91/driver.py (log build/p91/logs/driver.log, state driver-state.json, supervised by build/p90/supervisor.sh): labels the last shards after the Sat 19 Dec quota refresh, then freezes each student's data, trains three Ettin-400M students in chained Kaggle sessions, scores them on eval v9 (build/p91/diag-*.json, "== diag … done").
- build/p91/r1-data.sh (logs/r1-data.log): builds training windows as shards are labelled.
- build/p91/q4-r2.sh (logs/q4-r2.log): Qwen4 fusion retest on 240 more eval-v9 episodes, run on account A after the refresh (holds A via build/p91/hold-A), then collect + score.py check/pool + fuse.py cuts/pool on all 400 (P7_SUBSET=build/p90/q4/subset-400.json) → "== q4-r2 ready to judge".
- build/p91/bonsai-prep.sh (logs/bonsai-prep.log): Bonsai 27B app check + pooling → "== bonsai-prep done".

Do, in order, keeping every resource busy:
1. Start the Qwen4 fair rematch on Kaggle first thing (it takes hours): the same 160 episodes with thinking ON (server --reasoning-budget, chat_template_kwargs enable_thinking, larger max_tokens; build/p90/q4/data/kaggle_teacher.py and Scripts/distill_reader.py), plus a vLLM-vs-llama.cpp speed check. Use whichever account has quota without starving the students.
2. While it runs: judge the pooled regions blind (build/p84/adj/RUBRIC.md; batches from bonsai-prep and q4-r2; outNN.json files are transcript text, never committed), then score.py report bonsai-27b and fuse.py report q4-35b (P7_SUBSET=subset-400) and decide by PLAN.md's pre-written rules.
3. Students: when "== diag … done", decide G3 exactly by Amendment C. A student that passes becomes the next teacher (relabel, iterate; then the chunked-1B NE package). If none passes, the next round adds new information to the labels (Qwen4 on the passages where the pair is unsure, his corrections), not more of the same.
4. Instrument: grow eval with more SponsorBlock episodes (Tools/ReaderData/sb_scale.py) to narrow the cost intervals; report plug-scored and English-only cost alongside.
5. Audio probe at the pair's break edges on his library before building any acoustic stage.

Lessons to keep: never write gates stricter than Amendment C; size a test's CI before fixing a threshold; say "promising, unresolved" rather than "nothing"; dry-run one shard or one step before any long chain; source student-env.sh first; the supervisor's Python is ~/Developer/pk-ml/bin/python; no small-batch measuring; push via ~/Developer/pk-tools/gitauth.sh (code alone, then [skip ci] docs); keep .claude/keep-working current; never end a turn with a recap or offer while work remains.
