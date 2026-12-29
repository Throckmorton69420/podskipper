import Foundation
import os

/// How Apple's page descriptions are read: which drawing style each of its section types gets, which of its item types
/// are the same thing under a new name, and where in the web page the description starts (Pass 96).
///
/// Apple adds and renames these from its servers, without an app update. So the table isn't only in the app: a copy is
/// fetched about once a day from PodSkipper's public repository (`Rules/store-rules.json`), and a new name can be
/// taught without a new build. It is data only. Anything that isn't exactly the expected shape is ignored and the
/// built-in table stands.
struct StoreRules: Codable, Equatable, Sendable {
    var version: Int
    /// Apple's section type → one of `StoreShelf.Kind`'s names, or "omit".
    var shelves: [String: String]
    /// Apple's item type → an item type this version reads.
    var items: [String: String]
    /// What stands right before the description in the page's source.
    var openers: [String]

    static let omit = "omit"

    /// The item types `StoreClient.readItem` knows.
    static let readableItems: Set<String> = [
        "Showcase", "LegacyLockup", "LegacyEpisodeLockup", "ShowHero", "Brick", "Link", "LegacyChannelLockup",
        "CategoryHeader", "Paragraph", "ChannelHeader", "Label",
    ]

    static let builtIn: StoreRules = {
        var shelves = Dictionary(uniqueKeysWithValues: StoreShelf.Kind.allCases.filter { $0 != .unknown }.map { ($0.rawValue, $0.rawValue) })
        shelves["episodeSwoosh"] = StoreShelf.Kind.episodeChartLockup.rawValue
        shelves["labelWithoutTopSeparator"] = StoreShelf.Kind.label.rawValue
        // A paid subscription can only be started in Apple's own app.
        shelves["upsellBanner"] = omit
        shelves["subscriptionLink"] = omit
        return StoreRules(version: 1, shelves: shelves, items: [:], openers: [#"id="serialized-server-data">"#])
    }()

    // MARK: Reading a downloaded table

    static let sizeLimit = 32_000

    /// The table in `data`, laid over the built-in one; nil unless every part of it is something this version understands.
    static func validated(_ data: Data) -> StoreRules? {
        guard data.count <= sizeLimit, let new = try? JSONDecoder().decode(StoreRules.self, from: data),
              (builtIn.version...100_000).contains(new.version),
              new.shelves.count <= 200, new.items.count <= 200, (1...5).contains(new.openers.count) else { return nil }
        func plain(_ name: String) -> Bool {
            (1...60).contains(name.count) && name.unicodeScalars.allSatisfy { $0.isASCII && CharacterSet.alphanumerics.contains($0) }
        }
        let styles = Set(StoreShelf.Kind.allCases.map(\.rawValue)).union([omit])
        guard new.shelves.allSatisfy({ plain($0.key) && styles.contains($0.value) }),
              new.items.allSatisfy({ plain($0.key) && readableItems.contains($0.value) }),
              new.openers.allSatisfy({ (8...120).contains($0.count) && $0.contains("id=") && $0.hasSuffix(">") }) else { return nil }
        var merged = new
        merged.shelves = builtIn.shelves.merging(new.shelves) { _, theirs in theirs }
        merged.openers = new.openers + builtIn.openers.filter { !new.openers.contains($0) }
        return merged
    }

    // MARK: The table in use

    private static let held = OSAllocatedUnfairLock<StoreRules?>(initialState: nil)
    private static var file: URL { StoreClient.keptDirectory.appendingPathComponent("rules.json") }
    private static let checkedKey = "store.rulesCheckedAt"
    static let address = URL(string: "https://raw.githubusercontent.com/Throckmorton69420/podskipper/main/Rules/store-rules.json")!

    static var current: StoreRules {
        if let rules = held.withLock({ $0 }) { return rules }
        let rules = (try? Data(contentsOf: file)).flatMap(validated) ?? builtIn
        held.withLock { $0 = rules }
        return rules
    }

    /// For tests.
    static func use(_ rules: StoreRules?) { held.withLock { $0 = rules } }

    /// Asks for a newer table, at most once a day. True when the rules changed.
    @discardableResult
    static func refreshIfDue(defaults: UserDefaults = .standard, now: Date = .now) async -> Bool {
        if let last = defaults.object(forKey: checkedKey) as? Date, now.timeIntervalSince(last) < 20 * 3600, last <= now { return false }
        var request = URLRequest(url: address)
        request.timeoutInterval = 15
        request.allowsConstrainedNetworkAccess = false
        guard let (data, response) = try? await StoreClient.download(request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        defaults.set(now, forKey: checkedKey)
        guard let new = validated(data) else {
            await StoreWatch.note("The table for reading Apple’s pages couldn’t be used; the built-in one stays")
            return false
        }
        guard new != current, new.version >= current.version else { return false }
        try? data.write(to: file, options: .atomic)
        held.withLock { $0 = new }
        await StoreWatch.note("Apple’s pages: reading table \(new.version) is in use")
        return true
    }
}
