import Foundation

/// The lab tools compile a handful of the app's Services files without the rest of the app. Names those files reach
/// for that live in app-only files (UIKit, SwiftData) get a stand-in here. Pass 90: `Diagnostics.deviceName`, used in
/// AdDetector's user-facing strings since Pass 89, broke every lab build (`build/p87/build-lab.sh`).
enum Diagnostics {
    static let deviceName = "Mac"
}
