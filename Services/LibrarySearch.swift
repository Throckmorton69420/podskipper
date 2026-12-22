import Foundation
import SwiftData

/// Pass 93: which of his own episodes match what is typed in Search.
enum LibrarySearch {
    struct Found: Sendable { var titled: [PersistentIdentifier] = [], naming: [PersistentIdentifier] = [] }

    /// Compares every title and guest list with `term` in its own context, off the main thread, newest first.
    static func episodes(_ term: String, titles: Int = 8, guests: Bool = true, container: ModelContainer) async -> Found {
        await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var titled = FetchDescriptor<Episode>(predicate: #Predicate { !$0.isArchived && $0.title.localizedStandardContains(term) },
                                                  sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
            titled.fetchLimit = titles
            var found = Found(titled: ids(titled, in: context))
            guard guests else { return found }
            var naming = FetchDescriptor<Episode>(predicate: #Predicate { $0.people.localizedStandardContains(term) },
                                                  sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
            naming.fetchLimit = 12
            found.naming = ids(naming, in: context).filter { !found.titled.contains($0) }
            return found
        }.value
    }

    /// Only what is saved: SwiftData refuses to sort identifiers while unsaved changes count (`sortingPendingChangesWithIdentifiers`),
    /// and this context never has any.
    private static func ids(_ wanted: FetchDescriptor<Episode>, in context: ModelContext) -> [PersistentIdentifier] {
        var wanted = wanted
        wanted.includePendingChanges = false
        do { return try context.fetchIdentifiers(wanted) } catch {
            let problem = "Search couldn't read the library: \(error)"
            Task { @MainActor in BackgroundLog.shared.note(problem) }
            return []
        }
    }

    /// Those episodes for the screen, in the order found. One deleted in between is left out.
    @MainActor static func read(_ ids: [PersistentIdentifier], in context: ModelContext) -> [Episode] {
        guard !ids.isEmpty else { return [] }
        let read = (try? context.fetch(FetchDescriptor<Episode>(predicate: #Predicate { ids.contains($0.persistentModelID) }))) ?? []
        let byID = Dictionary(read.map { ($0.persistentModelID, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.compactMap { byID[$0] }
    }
}
