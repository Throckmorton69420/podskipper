import Foundation
import SwiftData

#if DEBUG
/// Pass 93 lab (debug builds only): a library of his size, about 74 shows and 5,900 episodes, one show with 1,400 of them, for
/// measuring Home, Library, a long show page and Up Next. `-LabLargeLibrary 74` adds it. It sits under the lab downloads'
/// address, so `-LabDownloadedLibrary clear` removes it with them (and seeding those first keeps both).
enum LabLargeLibrary {
    static func runIfAsked(container: ModelContainer) {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-LabLargeLibrary"), args.indices.contains(i + 1), let shows = Int(args[i + 1]) else { return }
        Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let marker = LabDownloadedLibrary.feedPrefix + "large/0"
            guard (try? context.fetchCount(FetchDescriptor<Podcast>(predicate: #Predicate { $0.feedURL == marker }))) == 0 else {
                print("LabLargeLibrary: already there"); return
            }
            var total = 0
            for s in 0..<shows {
                let show = Podcast(feedURL: LabDownloadedLibrary.feedPrefix + "large/\(s)", title: "Large \(s) · \(words[s % words.count].capitalized) Hour")
                show.catalogueIndexedAt = .now
                context.insert(show)
                let count = s == 0 ? 1_400 : s < 6 ? 400 : 37
                for n in 0..<count {
                    let title = "\(n + 1). The \(words[(n + s) % words.count]) and the \(words[(n * 7 + s) % words.count])"
                    let episode = Episode(guid: "lab-large-\(s)-\(n)", title: title,
                                          episodeDescription: "<p>" + (0..<40).map { words[($0 * 3 + n) % words.count] }.joined(separator: " ") + ".</p>",
                                          audioURL: "https://lab.invalid/large/\(s)-\(n).mp3",
                                          publishedAt: Date(timeIntervalSinceNow: -Double(count - n) * 86_400 * 3 - Double(s) * 600),
                                          duration: 2_400 + Double(n % 60) * 60)
                    episode.podcast = show
                    episode.isPlayed = n % 3 == 0
                    episode.isInQueue = s < 20 && n == count - 1
                    if n % 11 == 0 { episode.playbackPosition = 600; episode.lastPlayedAt = Date(timeIntervalSinceNow: -Double(n) * 3_600) }
                    context.insert(episode)
                    total += 1
                }
                context.saveOrReport()
            }
            print("LabLargeLibrary: \(shows) shows, \(total) episodes")
        }
    }

    private static let words = "harbour printer lantern orchard railway comet teapot bishop meadow engine glacier violin market shadow pepper bridge"
        .split(separator: " ").map(String.init)
}
#endif
