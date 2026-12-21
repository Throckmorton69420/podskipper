/opus-execution Pass 90 — the PodSkipper Reader program. Work in /Users/shashankpandya/Developer/podskipper. First read STATE.md, claude/FINISH-PLAN.md (Phase 0), build/p90/READER-PLAN.md, claude/HANDOFF.md §1z26 and the memory index.

Finish line: a Reader that learns from every usable episode (the ~695k transcribed SPoRC episodes on the external SSD plus every real label). It must separate best on eval v9, beating S3b and the T400+S3b pair under PREREG Amendment C. It must beat every on-device general model the app can run, on the same episodes. It must run in the background on my iPhone 16 Pro on the Neural Engine or CPU, within about 2 minutes per audio hour; my signing profile has no background-GPU entitlement. Accuracy comes before speed. Never being paused in the background is not negotiable.

You own every route decision: model size, data, labels, teachers, compute and order. Use the MacBook and both Kaggle accounts in parallel, TPU quota included (A is the default; B via HOME=~/.kaggle-b). Pre-approved without asking:
- pushing validated work (the code commit alone first, then [skip ci] docs);
- starting and stopping Kaggle jobs;
- long GPU, Neural Engine and CPU jobs on the Mac;
- downloading public datasets and open model weights (such as Ettin-1B) to the external SSD;
- installing packages into the project venv.

Don't ask me to choose. Decide, write why in the plan, and keep going. Stop only for things only I can do (installing and testing on my phone, my sign-ins, my settings) or when the finish line is verified.

Start P1 (Neural-Engine-faithful 400M and the app's runner, on the Mac) and P3 (prove the Kaggle TPU path, then the DAPT probe) in parallel. Ship R1, the pair, as soon as G1 passes. The Kaggle CLI works on both accounts. If it ever refuses, retry later; if it keeps refusing, tell me once and carry on with the Mac work.
