import Foundation

/// Pass 93, A8: each pattern compiled once. Sixteen places built the same `Regex` anew on every call, some inside a loop over
/// an episode's sentences. The text of a pattern decides its meaning, so what is found can't change.
enum CompiledPattern {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var kept: [String: Regex<AnyRegexOutput>] = [:]

    /// `pattern` is written in the app; one that doesn't compile is a mistake every test of its caller finds.
    static func of(_ pattern: String) -> Regex<AnyRegexOutput> {
        lock.withLock {
            if let made = kept[pattern] { return made }
            guard let made = try? Regex(pattern) else { preconditionFailure("Not a pattern: \(pattern)") }
            kept[pattern] = made
            return made
        }
    }
}
