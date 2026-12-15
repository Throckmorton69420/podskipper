import CoreML
import Foundation

// Pass 90: where Core ML places each operation of a compiled model (cost-weighted), for the Reader's units label.
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let cfg = MLModelConfiguration()
cfg.computeUnits = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "cpu" ? .cpuOnly : .cpuAndNeuralEngine
print("devices", MLModel.availableComputeDevices)
let t = Date()
let plan = try await MLComputePlan.load(contentsOf: url, configuration: cfg)
var cost: [String: Double] = [:]; var count: [String: Int] = [:]
func walk(_ block: MLModelStructure.Program.Block) {
    for op in block.operations {
        for b in op.blocks { walk(b) }
        guard let use = plan.deviceUsage(for: op) else { continue }
        let key: String
        switch use.preferred { case .cpu: key = "cpu"; case .gpu: key = "gpu"; case .neuralEngine: key = "ne"; @unknown default: key = "?" }
        cost[key, default: 0] += plan.estimatedCost(of: op)?.weight ?? 0
        count[key, default: 0] += 1
    }
}
if case .program(let program) = plan.modelStructure { for (_, f) in program.functions { walk(f.block) } }
print("plan s", Date().timeIntervalSince(t), "cost", cost, "ops", count)
