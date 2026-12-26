import AppleArchive
import CryptoKit
import Foundation
import Observation
import System

/// Pass 90: a larger reader the app can add (the T400 encoder on the Neural Engine, beside S3b in the bundle).
/// Pass 95: and a second one that reads beside the first (`needs`).
///
/// Each is 733 MB, too big for the app itself, and model files stay out of the repository, so it arrives as an Apple
/// Archive the person adds from Files (iCloud Drive). Only an archive whose SHA-256 is pinned here is unpacked: the
/// file is exactly the one the lab checked (eval v9, Swift–Python parity), whatever folder it came through.
struct NeuralReaderPackage: Sendable, Equatable, Identifiable {
    let name: String
    let archiveSHA256: String
    let bytes: Int64
    var id: String { name }
    var fileName: String { name + ".aar" }
    /// The reader that has to be there first, if any.
    var needs: NeuralReaderPackage? {
        NeuralReaderStore.partners[name].flatMap { partner in Self.known.first { $0.name == partner } }
    }

    /// The readers this build accepts, in the order they are added.
    static let known: [NeuralReaderPackage] = [
        // T400 (Ettin 400M, PREREG Amendment C pair with S3b), Neural-Engine-faithful package ne16v4 (build/p90/p1).
        NeuralReaderPackage(name: "ReaderT400",
                            archiveSHA256: "cd0b28c294e81c3905583fc7a9022cd2ecc4cf350f68817f80fd687ac9f303e9",
                            bytes: 733_547_044),
        // Round 1's student stu1 (Ettin 400M): T400 + S3b + stu1 passed Amendment C as a tie with the pair (build/p91/PLAN.md).
        NeuralReaderPackage(name: "ReaderT400B",
                            archiveSHA256: "161934ee76c443a46cd4da15e486444a26bf321094c235404231a02daf4713a8",
                            bytes: 733_566_541),
    ]

    static func matching(sha256: String, bytes: Int64) -> NeuralReaderPackage? {
        known.first { $0.archiveSHA256 == sha256 && $0.bytes == bytes }
    }
}

/// Adds, prepares and removes `NeuralReaderPackage`s in `NeuralReaderStore.folder`.
@MainActor
@Observable
final class NeuralReaderInstaller {
    static let shared = NeuralReaderInstaller()

    enum State: Equatable {
        case absent
        case adding
        case preparing
        case ready(units: String)
        case failed(String)
    }

    private var states: [String: State] = [:]
    private(set) var isWorking = false
    @ObservationIgnored private var work: Task<Void, Never>? { didSet { isWorking = work != nil } }

    init() {
        for package in NeuralReaderPackage.known { states[package.name] = Self.installedState(package) }
    }

    func state(_ package: NeuralReaderPackage) -> State { states[package.name] ?? .absent }

    /// The readers to show: each whose partner is ready, and any that is already here.
    var offered: [NeuralReaderPackage] {
        NeuralReaderPackage.known.filter { package in
            guard let first = package.needs else { return true }
            if case .ready = state(first) { return true }
            return state(package) != .absent
        }
    }

    static func installedState(_ package: NeuralReaderPackage, in folder: URL = NeuralReaderStore.folder) -> State {
        if NeuralReaderStore.isReady(package.name, in: folder) {
            let units = (try? String(contentsOf: NeuralReaderStore.readyMarker(package.name, in: folder), encoding: .utf8)) ?? ""
            return .ready(units: units.isEmpty ? "Neural Engine" : units)
        }
        return NeuralReaderStore.isInstalled(package.name, in: folder) ? .preparing : .absent
    }

    /// Adds the archive the person picked in Files for `package`'s row, then prepares the reader it holds.
    func add(_ package: NeuralReaderPackage, from url: URL) {
        guard work == nil else { return }
        states[package.name] = .adding
        work = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<String, Error> in
                Result { try Self.install(archive: url) }
            }.value
            switch result {
            case .success(let name):
                // The other reader's file, picked in this row: that one was added.
                if name != package.name { states[package.name] = Self.installedState(package) }
                await prepare(name)
            case .failure(let error):
                states[package.name] = .failed(Self.message(for: error))
            }
            work = nil
        }
    }

    /// Finishes a reader that is unpacked but not yet ready (the app was closed while it was getting ready). Call
    /// while PodSkipper is on screen: the first load compiles the model for this device's Neural Engine.
    func prepareIfNeeded() {
        let waiting = NeuralReaderPackage.known.filter { Self.installedState($0) == .preparing }
        guard work == nil, !waiting.isEmpty else { return }
        work = Task {
            for package in waiting { await prepare(package.name) }
            work = nil
        }
    }

    /// Removes a reader, and any that only reads beside it.
    func remove(_ package: NeuralReaderPackage) {
        guard work == nil else { return }
        for gone in NeuralReaderPackage.known where gone == package || gone.needs == package {
            NeuralReaderStore.remove(gone.name)
            states[gone.name] = .absent
        }
        ReaderCache.shared.releaseNow()
    }

    private func prepare(_ name: String) async {
        states[name] = .preparing
        let lease = try? await HeavyWorkCoordinator.shared.acquire(owner: "Reader preparation", priority: .preparation)
        let ready = await Task.detached(priority: .userInitiated) { NeuralReaderStore.prepare(name) }.value
        if let lease { HeavyWorkCoordinator.shared.release(lease) }
        if let package = NeuralReaderPackage.known.first(where: { $0.name == name }), ready {
            states[name] = Self.installedState(package)
        } else {
            NeuralReaderStore.remove(name)
            states[name] = .failed("That reader couldn’t start on this \(Diagnostics.deviceName). Add it again.")
        }
    }

    enum Failure: LocalizedError {
        case unknownFile, incomplete, space, needsFirst(String)
        var errorDescription: String? {
            switch self {
            case .unknownFile: "That file isn’t a reader this version of PodSkipper accepts."
            case .incomplete: "The reader file is incomplete. Download it again."
            case .space: "There isn’t enough free space. The reader needs about 1.6 GB while it’s added."
            case .needsFirst(let file): "This reader works alongside the first one. Add \(file) first."
            }
        }
    }

    nonisolated static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "The reader couldn’t be added."
    }

    /// Copies the archive in while hashing it, checks the pin, and unpacks it into the readers folder. Returns the
    /// reader's name. Any failure leaves nothing behind.
    nonisolated static func install(archive source: URL, into folder: URL = NeuralReaderStore.folder) throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var folderValues = URLResourceValues(); folderValues.isExcludedFromBackup = true
        var readers = folder; try? readers.setResourceValues(folderValues)
        let staging = folder.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        let free = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? .max
        let needed = (NeuralReaderPackage.known.map(\.bytes).max() ?? 0) * 2 + 200_000_000
        guard free > needed else { throw Failure.space }

        let copy = staging.appendingPathComponent("reader.aar")
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var thrown: Error?
        var digest = ""
        var size: Int64 = 0
        NSFileCoordinator().coordinate(readingItemAt: source, options: [.withoutChanges], error: &coordinationError) { url in
            do { (digest, size) = try copyHashing(url, to: copy) } catch { thrown = error }
        }
        if let thrown { throw thrown }
        if let coordinationError { throw coordinationError }
        guard let package = NeuralReaderPackage.matching(sha256: digest, bytes: size) else { throw Failure.unknownFile }
        if let first = package.needs, !NeuralReaderStore.isInstalled(first.name, in: folder) { throw Failure.needsFirst(first.fileName) }

        let unpacked = staging.appendingPathComponent("unpacked", isDirectory: true)
        try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
        try extract(copy, to: unpacked)
        let weights = NeuralReaderStore.weightsURL(package.name, in: unpacked)
        let model = NeuralReaderStore.modelURL(package.name, in: unpacked)
        guard fm.fileExists(atPath: weights.path),
              fm.fileExists(atPath: model.appendingPathComponent("coremldata.bin").path) else { throw Failure.incomplete }
        NeuralReaderStore.remove(package.name, in: folder)
        do {
            try fm.moveItem(at: model, to: NeuralReaderStore.modelURL(package.name, in: folder))
            try fm.moveItem(at: weights, to: NeuralReaderStore.weightsURL(package.name, in: folder))
        } catch {
            NeuralReaderStore.remove(package.name, in: folder)   // Never half a reader.
            throw error
        }
        return package.name
    }

    /// Streams `source` to `destination`, returning its SHA-256 (hex) and size.
    nonisolated static func copyHashing(_ source: URL, to destination: URL) throws -> (String, Int64) {
        guard let input = InputStream(url: source) else { throw Failure.incomplete }
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        input.open(); defer { input.close() }
        var hasher = SHA256()
        var size: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: 4 << 20)
        while true {
            let read = input.read(&buffer, maxLength: buffer.count)
            if read < 0 { throw input.streamError ?? Failure.incomplete }
            if read == 0 { break }
            let chunk = Data(buffer[0..<read])
            hasher.update(data: chunk)
            try output.write(contentsOf: chunk)
            size += Int64(read)
        }
        let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (hex, size)
    }

    /// Unpacks an Apple Archive (lzfse) into `folder`.
    nonisolated static func extract(_ archive: URL, to folder: URL) throws {
        guard let file = ArchiveByteStream.fileStream(path: FilePath(archive.path), mode: .readOnly, options: [],
                                                      permissions: FilePermissions(rawValue: 0o644)) else { throw Failure.incomplete }
        defer { try? file.close() }
        guard let decompress = ArchiveByteStream.decompressionStream(readingFrom: file) else { throw Failure.incomplete }
        defer { try? decompress.close() }
        guard let decode = ArchiveStream.decodeStream(readingFrom: decompress) else { throw Failure.incomplete }
        defer { try? decode.close() }
        guard let unpack = ArchiveStream.extractStream(extractingTo: FilePath(folder.path),
                                                       flags: [.ignoreOperationNotPermitted]) else { throw Failure.incomplete }
        do {
            _ = try ArchiveStream.process(readingFrom: decode, writingTo: unpack)
            try unpack.close()
        } catch {
            try? unpack.close()
            throw Failure.incomplete
        }
    }
}
