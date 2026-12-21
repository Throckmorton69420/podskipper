import Foundation
import Observation

/// Pass 93: why a download he asked to remove is still there. Removing refuses a file that is playing, being worked on or
/// published (and the disk can refuse too); the menus, swipes and show page took that for done and said nothing.
@MainActor
@Observable
final class RemovalNotice {
    static let shared = RemovalNotice()
    var text: String?

    /// One removal by hand, of one or several. Returns how many went.
    @discardableResult
    func remove(_ episodes: [Episode], protectedGUIDs: Set<String>? = nil,
                using remove: @MainActor (Episode, Set<String>) -> FileStore.DeletionResult = {
                    DownloadManager.removeFiles($0, protectedGUIDs: $1)
                }) -> Int {
        let protected = protectedGUIDs ?? ProcessingPipeline.shared.protectedCleanupGUIDs
        var inUse: [String] = [], failed: [String] = [], removed = 0
        for episode in episodes {
            if protected.contains(episode.guid) { inUse.append(episode.title); continue }
            if remove(episode, protected).failed.isEmpty { removed += 1 } else { failed.append(episode.title) }
        }
        text = Self.words(inUse: inUse, failed: failed)
        return removed
    }

    nonisolated static func words(inUse: [String], failed: [String]) -> String? {
        var lines: [String] = []
        if inUse.count == 1 { lines.append("“\(inUse[0])” is in use. Remove it when PodSkipper has finished with it.") }
        if inUse.count > 1 { lines.append("\(inUse.count) episodes are in use. Remove them when PodSkipper has finished with them.") }
        if failed.count == 1 { lines.append("“\(failed[0])” couldn’t be removed. Try again.") }
        if failed.count > 1 { lines.append("\(failed.count) episodes couldn’t be removed. Try again.") }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
