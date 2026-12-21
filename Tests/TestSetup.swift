import Foundation
@testable import PodSkipper

/// The unit bundle's principal class: made once, before any test runs.
///
/// Pass 93: tests read with the readers the build ships. A larger reader added by hand in this simulator (Pass 90)
/// stayed in the app's storage and changed what the reader and learner tests measured.
@objc(PodSkipperTestSetup)
final class PodSkipperTestSetup: NSObject {
    override init() {
        super.init()
        SentenceTagger.addedURLs = []
    }
}
