import Foundation
import SQLite3

/// Pass 96: where PodSkipper keeps its library: its own folder, never one another app can open.
///
/// His iPhone, 28 Dec 2026: the played marks and listening history were gone. SwiftData puts an app's library in its App
/// Group's folder when it is signed with one, always as `default.store`. Feather signs every app with the group that came
/// with the certificate (`group.f4c6f25ba5674ecb.3`), so his apps share one folder, and another SwiftData app opened the
/// same file. SwiftData changes a file to the model it is opened with: each app's open removed the other's tables.
///
/// The library now lives at Application Support/default.store, the app's private container. The first launch copies it
/// from the shared folder when what is there is PodSkipper's. The shared file is never changed or removed: by then it may
/// be the other app's.
enum LibraryHome {
    struct Places: Sendable {
        /// Private to PodSkipper.
        var own: URL
        /// Where SwiftData puts it unasked. The same file as `own` when the app is signed with no App Group.
        var shared: URL
        /// Says the move is done. Outside Application Support and the settings, both of which a restore replaces.
        var marker: URL
        /// An older library found where the new one goes is kept here.
        var setAside: URL
    }

    struct Record: Codable, Equatable, Sendable {
        var at: Date
        var result: Result
        var shows = 0
        var episodes = 0
    }

    enum Result: String, Codable, Sendable {
        /// Copied from the shared folder.
        case moved
        /// The shared folder's file belonged to another app, or was emptied.
        case notOurs
        /// Nothing was in the shared folder.
        case nothingThere
    }

    struct Contents: Equatable, Sendable { var shows: Int; var episodes: Int }

    struct Failure: Error, CustomStringConvertible {
        var code: Int32
        var doing: String
        /// SQLite's code in the words `LibraryStore.isPassing` looks for, so a passing error is tried again.
        var description: String { "Moving the library to its own folder: \(doing) (NSSQLiteErrorDomain=\(code))" }
    }

    /// Makes sure the library is in `own` before it is opened. Returns what it did, nil when there was nothing to do.
    /// A failure leaves both files as they were and is thrown: opening an empty library instead would hide the real one.
    static func settle(_ places: Places) throws -> Record? {
        let fm = FileManager.default
        guard places.own.standardizedFileURL.path != places.shared.standardizedFileURL.path,
              !fm.fileExists(atPath: places.marker.path) else { return nil }
        var record = Record(at: .now, result: .nothingThere)
        if fm.fileExists(atPath: places.shared.path) {
            let found = try reading(places.shared) { db -> Contents? in
                guard let found = try contents(db), found.shows > 0 || found.episodes > 0 else { return nil }
                try copy(places)
                return found
            }
            if let found {
                record = Record(at: .now, result: .moved, shows: found.shows, episodes: found.episodes)
            } else {
                record.result = .notOurs
            }
        }
        try fm.createDirectory(at: places.marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: places.marker, options: .atomic)
        return record
    }

    static func record(at marker: URL) -> Record? {
        (try? Data(contentsOf: marker)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
    }

    /// Open for as long as `body` runs. For writing too, though nothing is written: a library in WAL mode needs its -shm
    /// file, which a read-only open can't make, and the copy's own connection is read-only.
    private static func reading<T>(_ file: URL, _ body: (OpaquePointer?) throws -> T) throws -> T {
        var db: OpaquePointer?
        let opened = sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE, nil)
        defer { sqlite3_close(db) }
        guard opened == SQLITE_OK else { throw Failure(code: opened, doing: "couldn't open the shared file") }
        sqlite3_busy_timeout(db, 3_000)
        return try body(db)
    }

    /// PodSkipper's shows and episodes in a library file; nil when it holds another app's tables.
    private static func contents(_ db: OpaquePointer?) throws -> Contents? {
        func number(_ sql: String) throws -> Int {
            var statement: OpaquePointer?
            let prepared = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
            defer { sqlite3_finalize(statement) }
            guard prepared == SQLITE_OK else { throw Failure(code: prepared, doing: "couldn't read the shared file") }
            let stepped = sqlite3_step(statement)
            guard stepped == SQLITE_ROW else { throw Failure(code: stepped, doing: "couldn't read the shared file") }
            return Int(sqlite3_column_int64(statement, 0))
        }
        guard try number("SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name IN ('ZPODCAST', 'ZEPISODE', 'ZADSEGMENT')") == 3
        else { return nil }
        return Contents(shows: try number("SELECT count(*) FROM ZPODCAST"), episodes: try number("SELECT count(*) FROM ZEPISODE"))
    }

    /// Copied beside its new place and checked there, then renamed into it, so a stop part-way starts again.
    private static func copy(_ places: Places) throws {
        let fm = FileManager.default
        let folder = places.own.deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let incoming = folder.appending(path: "library.incoming")
        if fm.fileExists(atPath: incoming.path) { try fm.removeItem(at: incoming) }
        try BackupService.copyDatabase(places.shared, to: incoming)
        try BackupService.validateDatabase(incoming)
        if fm.fileExists(atPath: places.own.path) {
            let kept = places.setAside.appending(path: UUID().uuidString)
            try fm.createDirectory(at: kept, withIntermediateDirectories: true)
            // The library itself last: until it has gone, the next try finds everything still to do.
            for suffix in ["-wal", "-shm", ""] where fm.fileExists(atPath: places.own.path + suffix) {
                try fm.copyItem(atPath: places.own.path + suffix, toPath: kept.appending(path: places.own.lastPathComponent + suffix).path)
            }
            for suffix in ["-wal", "-shm", ""] where fm.fileExists(atPath: places.own.path + suffix) {
                try fm.removeItem(atPath: places.own.path + suffix)
            }
        }
        try fm.moveItem(at: incoming, to: places.own)
    }
}
