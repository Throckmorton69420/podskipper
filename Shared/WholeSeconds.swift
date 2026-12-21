import Foundation

extension Double {
    /// Whole seconds for a label. Swift stops the app on `Int(infinity)`, and "inf" in a feed reads as a number.
    var wholeSeconds: Int { isFinite ? Int(Swift.min(1e12, Swift.max(-1e12, self))) : 0 }
}
