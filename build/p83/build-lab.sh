#!/bin/zsh
# Pass 83: lab tools from the working tree → build/p83/bin/lab-segments-<tag>, lab-bench-<tag>
cd /Users/shashankpandya/Developer/podskipper; T=${1:-v83}; B=${2:-build/p83/bin}
xcrun swiftc -O -parse-as-library -o build/p83/bin/lab-bench-$T Tools/DetectionLab/LabBench.swift \
     Services/{SegmentDetector,SegmentEvidence,TranscriptionService,AdDetector,AdFreeCopy,AdSlots,CompiledPattern,FeedbackMemory}.swift \
     Services/{FastReader,SentenceTagger,AdPrints,ModelCutCheck,ModelFinder,CutBlocks}.swift Models/DetectionTypes.swift \
     Services/LocalModel/{JudgePrompt,ModelAnswerFailure,BenchScripts,BenchSample,BenchTimings}.swift Services/PodTest/PodTestScore.swift 2>&1 | grep -E "error" -A3
Tools/DetectionLab/lab.sh build-segments $PWD/build/p83/bin/lab-segments-$T $PWD 2>&1 | grep -E "error" -A3
ls -la build/p83/bin/
