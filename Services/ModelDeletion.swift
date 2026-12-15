import Foundation
import Observation

/// Pass 82 (his 5 Dec request: delete any model, of any kind, from wherever
/// it is shown, with nothing left behind). One Delete for Core AI, MLX and
/// CPU models, used alike by Compare Models, a model's own row and Settings ›
/// Downloads & Storage › Models and Caches:
///
/// - Core AI: through `CoreAIModelLibrary.delete` — the bundle with any
///   compiled copy in it, Core AI's prepared copy of its graphs, and its
///   stopped download;
/// - MLX: through `ModelStore.delete` — the model's folder;
/// - CPU: through `CPUModelCopy.delete` — the .gguf and its resume data;
///
/// and for every kind, the staging copy an import from the drive leaves when
/// it is stopped or fails (`ModelCopier`'s `.import-<name>`) and a part file.
/// Afterwards every runtime reads its disk again and `revision` changes, so
/// sizes and free space on every screen are read again at once.
@MainActor @Observable
final class ModelDeletion {
    static let shared = ModelDeletion()

    enum Target: Hashable, Sendable {
        case coreAI(id: String), mlx(id: String), cpu(id: String)

        var key: String {
            switch self {
            case .coreAI(let id): "coreai:" + id
            case .mlx(let id): "mlx:" + id
            case .cpu(let id): "gguf:" + id
            }
        }
    }

    struct Outcome: Equatable, Sendable {
        var deleted: [String] = []
        /// Kept on purpose, with the reason.
        var retained: [String] = []
        var failures: [String] = []
        var freed: Int64 = 0

        var failed: Bool { !failures.isEmpty }

        /// What the row or page says afterwards.
        var text: String {
            var text = deleted.isEmpty ? "Nothing was deleted." : "Deleted " + deleted.joined(separator: ", ")
                + (freed > 0 ? ", freeing \(formattedBytes(freed))." : ".")
            if !retained.isEmpty { text += "\nKept: " + retained.joined(separator: "\n") }
            if !failures.isEmpty { text += "\nNot done: " + failures.joined(separator: "; ") }
            return text
        }
    }

    /// Changes after every deletion: screens showing sizes or free space read again.
    private(set) var revision = 0
    private(set) var deleting: Set<String> = []
    /// The last outcome for each model, for its row (Compare Models, the model page).
    private(set) var outcomes: [String: Outcome] = [:]
    /// What a Delete confirmation says, the same everywhere.
    static func confirmation(for target: Target) -> String {
        let what: String
        switch target {
        case .coreAI: what = "Its files on this \(Diagnostics.deviceName) are removed: the model, any compiled copy in it, Core AI's prepared copy of it, and any stopped download or import."
        case .mlx: what = "Its files on this \(Diagnostics.deviceName) are removed, with any stopped download or import."
        case .cpu: what = "Its .gguf file on this \(Diagnostics.deviceName) is removed, with any stopped download or import."
        }
        return what + " A copy on your external drive stays. Test history and results are kept."
    }

    /// What iOS says is free now, read after each deletion (and on request).
    private(set) var freeBytes: Int64? = ModelStorage.freeBytes()

    func isDeleting(_ target: Target) -> Bool { deleting.contains(target.key) }
    func outcome(for target: Target) -> Outcome? { outcomes[target.key] }

    func readFreeSpace() async {
        freeBytes = await Task.detached(priority: .utility) { ModelStorage.freeBytes() }.value
    }

    /// The display name of a target, for confirmations.
    static func name(of target: Target) -> String {
        switch target {
        case .coreAI(let id): return CoreAIModelLibrary.shared.entry(id: id)?.name ?? id
        case .mlx(let id): return LocalModelSpec.all.first { $0.id == id }?.name ?? id
        case .cpu(let id): return CPUReading.model(id: id)?.name ?? id
        }
    }

    /// Whether a job or test is using it now (then Delete waits).
    static func inUse(_ target: Target) -> Bool {
        switch target {
        case .coreAI(let id):
            guard let entry = CoreAIModelLibrary.shared.entry(id: id) else { return false }
            return CoreAIModelLibrary.shared.deleteWaits(entry)
        case .mlx(let id):
            guard let spec = LocalModelSpec.all.first(where: { $0.id == id }) else { return false }
            return ModelStore.shared.deleteWaits(spec)
        case .cpu(let id):
            guard let model = CPUReading.model(id: id) else { return false }
            return ModelBench.shared.running == model.engineID
                || (CPUReading.selected.id == id && HeavyWorkCoordinator.shared.isBusy)
        }
    }

    /// What deleting it would free on this iPhone (its files and leftovers), measured off the main thread.
    static func bytes(of target: Target) async -> Int64 {
        notePaths()
        let urls = await Task.detached(priority: .utility) { files(of: target) }.value
        return await Task.detached(priority: .utility) { urls.reduce(Int64(0)) { $0 + ModelStorage.size(of: $1) } }.value
    }

    @discardableResult
    func delete(_ target: Target) async -> Outcome {
        guard !deleting.contains(target.key) else { return Outcome(failures: ["Already being deleted"]) }
        let name = Self.name(of: target)
        if Self.inUse(target) {
            let outcome = Outcome(failures: ["\(name) is in use; delete it when the job or test finishes"])
            outcomes[target.key] = outcome
            return outcome
        }
        deleting.insert(target.key)
        defer { deleting.remove(target.key) }
        Self.notePaths()
        let before = await Task.detached(priority: .userInitiated) { Self.files(of: target) }.value
        let bytesBefore = await Task.detached(priority: .userInitiated) { before.reduce(Int64(0)) { $0 + ModelStorage.size(of: $1) } }.value
        var outcome = Outcome()
        switch target {
        case .coreAI(let id):
            #if !targetEnvironment(simulator)
            let library = CoreAIModelLibrary.shared
            if let entry = library.entry(id: id), let task = library.delete(entry) {
                let report = await task.value
                outcome.deleted = report.deleted; outcome.retained = report.retained; outcome.failures = report.failures
            } else if library.entry(id: id) != nil {
                outcome.failures.append(library.error ?? "\(name) couldn't be deleted now")
            }
            #else
            outcome.failures.append("Core AI models run on iPhone only.")
            #endif
        case .mlx(let id):
            if let spec = LocalModelSpec.all.first(where: { $0.id == id }) {
                if let task = ModelStore.shared.delete(spec) {
                    if let failure = await task.value { outcome.failures.append(failure) } else { outcome.deleted.append(name) }
                } else {
                    outcome.failures.append(ModelStore.shared.managementError ?? "\(name) couldn't be deleted now")
                }
            }
        case .cpu(let id):
            if let model = CPUReading.model(id: id) {
                CPUModelCopy.shared.delete(model)
                if FileManager.default.fileExists(atPath: model.location.path) {
                    outcome.failures.append("Couldn't remove \(model.file)")
                } else {
                    outcome.deleted.append(name)
                }
            }
        }
        // Whatever the owner left: an import's staging copy, part files.
        let leftovers = await Task.detached(priority: .userInitiated) { () -> (freed: Int64, failures: [String]) in
            let urls = Self.leftovers(of: target).filter { FileManager.default.fileExists(atPath: $0.path) }
            return ModelStorage.removeModelFiles(urls)
        }.value
        outcome.failures += leftovers.failures
        let remaining = await Task.detached(priority: .userInitiated) {
            before.filter { FileManager.default.fileExists(atPath: $0.path) }.reduce(Int64(0)) { $0 + ModelStorage.size(of: $1) }
        }.value
        outcome.freed = max(0, bytesBefore - remaining)
        if outcome.deleted.isEmpty, outcome.failures.isEmpty, outcome.freed > 0 { outcome.deleted.append("Leftover files of \(name)") }
        outcomes[target.key] = outcome
        BackgroundLog.shared.note("Delete \(name): " + outcome.text.replacingOccurrences(of: "\n", with: " "))
        afterChange()
        await readFreeSpace()
        return outcome
    }

    /// Every runtime reads its disk again; the drive's list says what is imported.
    func afterChange() {
        CPUModelPresence.shared.refresh()
        CPUModelCopy.shared.refresh()
        ModelStore.shared.refreshState()
        #if !targetEnvironment(simulator)
        CoreAIModelLibrary.shared.storeChanged()
        #endif
        if UserDefaults.standard.data(forKey: ExternalModelLibrary.bookmarkKey) != nil { ExternalModelImport.shared.refresh() }
        revision += 1
    }

    // MARK: Files (pure; off the main thread)

    /// The model's own files on this iPhone.
    nonisolated static func files(of target: Target, store: URL? = CoreAIExternal.storeDirectory,
                                  mlxRoot: URL = ModelStore.root, cpuFolder: URL = CPUReading.folder) -> [URL] {
        let fm = FileManager.default
        var out: [URL] = []
        switch target {
        case .coreAI:
            if let path = coreAIPath(target), let store { out.append(store.appending(path: path, directoryHint: .isDirectory)) }
        case .mlx(let id):
            out.append(mlxRoot.appending(path: id, directoryHint: .isDirectory))
        case .cpu(let id):
            if let model = CPUReading.model(id: id) { out.append(cpuFolder.appending(path: model.file)) }
        }
        return out.filter { fm.fileExists(atPath: $0.path) } + leftovers(of: target, store: store, mlxRoot: mlxRoot, cpuFolder: cpuFolder)
            .filter { fm.fileExists(atPath: $0.path) }
    }

    /// Staging and part files beside the model's own (an import or a download that stopped).
    nonisolated static func leftovers(of target: Target, store: URL? = CoreAIExternal.storeDirectory,
                                      mlxRoot: URL = ModelStore.root, cpuFolder: URL = CPUReading.folder) -> [URL] {
        func beside(_ url: URL) -> [URL] {
            let parent = url.deletingLastPathComponent(), name = url.lastPathComponent
            return [parent.appending(path: ".import-" + name), parent.appending(path: ".podskipper-staging-" + name),
                    parent.appending(path: name + ".part"), parent.appending(path: name + ".download")]
        }
        switch target {
        case .coreAI:
            guard let path = coreAIPath(target), let store else { return [] }
            return beside(store.appending(path: path, directoryHint: .isDirectory))
        case .mlx(let id):
            return beside(mlxRoot.appending(path: id, directoryHint: .isDirectory))
        case .cpu(let id):
            guard let model = CPUReading.model(id: id) else { return [] }
            return beside(cpuFolder.appending(path: model.file)) + [cpuFolder.appending(path: ".resume-" + model.id)]
        }
    }

    /// "repo/revision/variant" of the Core AI build this version loads.
    nonisolated static func coreAIPath(_ target: Target) -> String? {
        guard case .coreAI(let id) = target else { return nil }
        return paths.withLock { $0[id] }
    }

    /// Each Core AI build's place in the store ("repo/revision/variant"), from the catalog.
    static func notePaths() {
        let library = CoreAIModelLibrary.shared
        var found = library.storagePathsByID
        for entry in library.entries where found[entry.id] == nil {
            if let revision = entry.revision, let variant = entry.variant { found[entry.id] = entry.repo + "/" + revision + "/" + variant }
        }
        paths.withLock { $0 = found }
    }

    /// Filled on the main actor (`notePaths`).
    nonisolated static let paths = Locked<[String: String]>([:])
}

/// A value behind a lock, for reading off the main thread.
final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()
    init(_ value: Value) { self.value = value }
    func withLock<T>(_ body: (inout Value) -> T) -> T { lock.lock(); defer { lock.unlock() }; return body(&value) }
}
