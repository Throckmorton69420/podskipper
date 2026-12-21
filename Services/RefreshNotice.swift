import Foundation
import UIKit

/// Pass 93, A6: with Background App Refresh off, iOS never opens PodSkipper on its own: no new episodes and no ads found
/// until he opens it. Home says so once, with the way to Settings; dismissed, it stays away until the setting has been on
/// again and is turned off anew. Low Power Mode turns the same setting off for a while and gets no notice.
@MainActor @Observable
final class RefreshNotice {
    static let shared = RefreshNotice()

    private static let dismissedKey = "refreshNoticeDismissed"
    private let defaults: UserDefaults
    private(set) var isOff = false
    private(set) var dismissed: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        dismissed = defaults.bool(forKey: Self.dismissedKey)
    }

    var shows: Bool { isOff && !dismissed }

    /// Asked when the app comes to the front, which is also how he returns from Settings.
    func refresh() {
        if DemoData.isEnabled {
            // The screenshot library shows it only when a tour asks for it.
            return note(ProcessInfo.processInfo.arguments.contains("-RefreshOffDemo") ? .denied : .available, lowPower: false)
        }
        #if targetEnvironment(macCatalyst)
        note(.available, lowPower: false)   // An open Mac app keeps running; there is no such setting.
        #else
        note(UIApplication.shared.backgroundRefreshStatus, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        #endif
    }

    func note(_ status: UIBackgroundRefreshStatus, lowPower: Bool) {
        let off = status == .denied && !lowPower
        if isOff != off { isOff = off }
        if status == .available, dismissed {
            dismissed = false
            defaults.removeObject(forKey: Self.dismissedKey)
        }
    }

    func dismiss() {
        dismissed = true
        defaults.set(true, forKey: Self.dismissedKey)
    }

    static func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
