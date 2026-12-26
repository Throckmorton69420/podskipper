#!/bin/zsh
# Pass 90: lab tools (+ NeuralReaderEncoder.swift) from the working tree → build/p83/bin/lab-{segments,bench}-<tag> (evalx looks there).
cd /Users/shashankpandya/Developer/podskipper; T=${1:-v90}
xcrun swiftc -O -parse-as-library -o build/p83/bin/lab-bench-$T Tools/DetectionLab/LabBench.swift \
     Services/{SegmentDetector,SegmentEvidence,TranscriptionService,AdDetector,AdFreeCopy,FeedbackMemory}.swift \
     Services/{FastReader,SentenceTagger,NeuralReaderEncoder,AdPrints,ModelCutCheck,ModelFinder,CutBlocks}.swift Models/DetectionTypes.swift Services/CompiledPattern.swift Shared/WholeSeconds.swift \
     Services/LocalModel/{JudgePrompt,ModelAnswerFailure,BenchScripts,BenchSample,BenchTimings}.swift Services/PodTest/PodTestScore.swift Tools/DetectionLab/LabShims.swift 2>&1 | grep -E "error" -A3
Tools/DetectionLab/lab.sh build-segments $PWD/build/p83/bin/lab-segments-$T $PWD 2>&1 | grep -E "error" -A3
ls -la build/p83/bin/*-$T
