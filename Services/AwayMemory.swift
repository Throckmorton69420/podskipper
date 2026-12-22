import UIKit

/// What PodSkipper lets go of when it is left (Pass 93, B3).
///
/// iOS suspends the app seconds after you leave it, and when memory runs short it ends the largest suspended apps first.
/// A suspended app gets no memory warning and its timers don't run, so the Readers' 60-second release never came: left
/// within a minute of a reading, PodSkipper sat suspended with all of them and up to 72 MB of covers. Both load again in
/// a moment from this device's storage.
@MainActor
enum AwayMemory {
    /// Call when the app leaves the screen, and again when work done away from the screen ends.
    static func release(working: Bool? = nil,
                        readers: ReaderCache = .shared) {
        ImageCache.shared.release()
        // A job still running reads again soon: its own timer lets them go, as iOS keeps the app awake for it.
        if !(working ?? ProcessingPipeline.shared.isRunning) { readers.releaseNow() }
    }

    /// The same, for work that can also end with the app open. Asks iOS: an app launched in the background was never left.
    static func releaseIfAway(working: Bool? = nil) {
        if UIApplication.shared.applicationState == .background { release(working: working) }
    }
}
