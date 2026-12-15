import CoreML
import Foundation
let cfg = MLModelConfiguration(); cfg.computeUnits = .cpuAndNeuralEngine
let t = Date(); _ = try MLModel(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]), configuration: cfg)
print("load s", Date().timeIntervalSince(t))
