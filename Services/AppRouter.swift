import Foundation
import Observation
import UserNotifications
import UIKit

/// Where the app has been asked to go from outside a screen: a notification
/// tap, or a job that was stopped while the app was away.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    /// Set to an episode's guid to open its status sheet. RootView presents
    /// it and clears this.
    var statusEpisodeGUID: String?

    /// A launch-time widget/link can arrive before library and player setup.
    /// Keep the latest requested episode until both are ready to handle it.
    var playEpisodeGUID: String?
    var libraryReady = false

    /// A page to open in the tab behind the player — its ⋯ menu's Go to Show
    /// and Episode Details. RootView closes the player and pushes it onto
    /// the tab's own navigation path, as Apple Podcasts does.
    var pendingRoute: PendingRoute?

    enum PendingRoute: Hashable {
        case show(ShowRoute)
        case episode(EpisodeRoute)
    }

    func open(_ route: ShowRoute) { pendingRoute = .show(route) }
    func open(_ route: EpisodeRoute) { pendingRoute = .episode(route) }

    /// Pass 89: the iPad menu bar's and a hardware keyboard's Go to items
    /// (Home, New, Library, Search, Settings). RootView selects the tab and
    /// clears this.
    var requestedTab: String?
    /// Counts up for each Show Now Playing (⌘L); RootView opens the player.
    var nowPlayingRequests = 0
    /// Pass 89 (the Mac): whether a window shows Now Playing, so Controls can offer to hide it with Esc, and the
    /// requests that hide it. The Mac's full-window cover can't be swiped away, and a button's Esc shortcut inside
    /// it never fired; a menu item's does.
    var nowPlayingShown = false
    var hideNowPlayingRequests = 0
    /// Pass 89 (the Mac): what Now Playing opens with when the player bar's Transcript or Playing Next button
    /// opened it, as Apple Podcasts for Mac's bar does. Taken (and cleared) by the player as it appears.
    enum NowPlayingPanel { case transcript, playingNext }
    var nowPlayingPanel: NowPlayingPanel?
    /// Find (⌘F): the Search page puts the cursor in its field and clears it.
    var focusSearchPending = false

    /// Pass 89: File › New Station (⌘N), as Apple Podcasts for Mac has it. Counts up; RootView makes the station
    /// and opens its editor over whatever page is showing.
    var newStationRequests = 0

    func newStation() { newStationRequests += 1 }

    /// Go to Current Show (⌘L on the Mac): the playing show's page in the tab behind the player.
    func goToCurrentShow() {
        guard let podcast = PlayerEngine.shared.currentEpisode?.podcast else { return }
        open(ShowRoute(podcast))
    }

    /// Find, as Apple Podcasts on iPad has it: to Search, cursor in the field.
    func find() {
        requestedTab = "discover"
        focusSearchPending = true
    }

    /// A job the system stopped in the background, so the next time the app
    /// comes to the front it opens on that episode. This is the only way to
    /// answer a tap on the system's own "failed" notification — iOS draws that
    /// one and gives the app no way to know it was tapped.
    private let interruptedKey = "interruptedJob"

    func noteInterrupted(_ guid: String) {
        UserDefaults.standard.set(["guid": guid, "at": Date().timeIntervalSince1970],
                                  forKey: interruptedKey)
    }

    /// Called when the app becomes active. Opens the interrupted episode if
    /// it stopped within the last few hours; older than that is stale news.
    func openInterruptedIfAny() {
        guard let entry = UserDefaults.standard.dictionary(forKey: interruptedKey),
              let guid = entry["guid"] as? String,
              let at = entry["at"] as? Double else { return }
        UserDefaults.standard.removeObject(forKey: interruptedKey)
        guard Date().timeIntervalSince1970 - at < 6 * 3600 else { return }
        statusEpisodeGUID = guid
    }
}

/// Receives taps on PodSkipper's own notifications and routes them.
///
/// Without a delegate a tap just opens the app wherever it last was, which is
/// what the "tap the failure, land nowhere near it" report was.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    /// Must be set before launch finishes, or a tap that launched the app is
    /// delivered to nobody.
    func install() {
        UNUserNotificationCenter.current().delegate = self
        NotificationService.registerCategories()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let guid = response.notification.request.content.userInfo["episode"] as? String
        // "Keep reader's cuts": written down now, applied by the pipeline
        // when it next has the library open (the app may have been woken
        // just for this). "Re-check when I open the app" needs nothing: the
        // episode is already marked to be read again.
        if response.actionIdentifier == NotificationService.keepReaderAction, let guid {
            var list = UserDefaults.standard.stringArray(forKey: ProcessingPipeline.keepReaderKey) ?? []
            if !list.contains(guid) { list.append(guid) }
            UserDefaults.standard.set(list, forKey: ProcessingPipeline.keepReaderKey)
            Task { @MainActor in
                ProcessingPipeline.shared.applyKeptReaderCutsNow()
                completionHandler()
            }
            return
        }
        Task { @MainActor in
            if let guid { AppRouter.shared.statusEpisodeGUID = guid }
            completionHandler()
        }
    }

    /// In the app already: still show it, as a banner.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
