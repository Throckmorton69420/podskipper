import SwiftUI
import UniformTypeIdentifiers

enum ModelLibraryMode { case mlx, coreAI, cpu }

struct LocalModelView: View {
    let mode: ModelLibraryMode
    init(mode: ModelLibraryMode = .mlx) { self.mode = mode }
    @State private var store = ModelStore.shared
    @State private var coreAI = CoreAIModelLibrary.shared
    @State private var riskyTest: Confirmation?

    var body: some View {
        List {
            Text(mode == .coreAI ? AdFinderChoice.coreAI.explanation
                 : mode == .cpu ? AdFinderChoice.cpu.explanation : AdFinderChoice.model.explanation)
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .contentRow()
            // Pass 63: the CPU library has each model's Basic and Hard, its
            // latest results and its earlier runs in the row, as Compare has.
            // Pass 64: models on an external drive, read there or imported.
            NavigationLink { ExternalModelLibraryView() } label: {
                Label("External Drive", systemImage: "externaldrive")
            }.contentRow().accessibilityIdentifier("model.externalDrive")
            ModelCatalogContent(mode: mode, showsTests: mode == .cpu, riskyTest: $riskyTest)
            NavigationLink { ModelComparisonView() } label: {
                Label("Compare models", systemImage: "chart.bar.xaxis")
            }.contentRow().accessibilityIdentifier("model.compare")
            if mode != .cpu {
                SectionHeader("Downloads")
                ModelCellularControl().contentRow()
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .navigationTitle(mode == .coreAI ? "Core AI models" : mode == .cpu ? "CPU models" : "MLX models")
        .navigationBarTitleDisplayMode(.inline)
        .amoledScreen()
        .task { coreAI.load(); store.refreshState() }
        .confirmation($riskyTest)
        .modelRowImports()
        .driveWatch()
    }
}

/// The very same model rows appear in the libraries and comparison disclosures.
struct ModelCatalogContent: View {
    let mode: ModelLibraryMode
    /// Pass 32: in Compare models, each usable model has its own Basic and
    /// Hard buttons, latest results and earlier runs.
    var showsTests = false
    @State private var store = ModelStore.shared
    @State private var coreAI = CoreAIModelLibrary.shared
    @State private var bench = ModelBench.shared
    @State private var search = ""
    /// Pass 63: CPU models, in the same rows as the other two kinds.
    @State private var cpuCopy = CPUModelCopy.shared
    /// Pass 65 (his 15 Nov request): every model can come from the external
    /// drive instead of the internet — Import beside Download in its row.
    @State private var external = ExternalModelImport.shared
    /// Pass 66: what removing a compiled copy said, per Core AI model.
    @State private var graphMessage: [String: String] = [:]
    @State private var deletion = ModelDeletion.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(CPUReading.selectionKey) private var cpuChosenID = CPUReading.qwen35_4B_q4.id
    /// Pass 35: owned by the screen's List, which is always on screen; a
    /// row-level alert exists only while its row is (List rows are lazy).
    @Binding var riskyTest: Confirmation?

    var body: some View {
        Text(mode == .coreAI
             ? "Core AI uses compiled Apple-runtime files. MLX versions of the same models use separate weights and need their own download."
             : mode == .cpu
             ? "A CPU model is its own download (one GGUF file), separate from the MLX and Core AI copies of the same model. The one you select reads for the other finders when the \(Diagnostics.deviceName) is locked, and everywhere when CPU models are chosen in Find Ads With."
             : "MLX uses GPU weights. A Core AI download of the same model cannot be used by this runtime.")
            .font(.subheadline).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true).contentRow()
        TextField("Search models", text: $search)
            .font(.body).accessibilityIdentifier("model.\(prefix).search").contentRow()
        if mode == .coreAI {
            // Pass 30: say plainly what a Core AI model reads.
            Text("A Core AI model reads the stretches PodSkipper's reader and the audio flagged (with a minute and a half either side, and the first and last three minutes), not every line: reading whole episodes, these models called ordinary talk an ad. Every cut a model makes is checked against the episode's own words before it is kept.")
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .contentRow()
                .accessibilityIdentifier("model.coreAI.howItReads")
                .task(id: coreAI.entries.count) { await coreAI.refreshPrepared() }
            if coreAI.loading { ProgressView("Loading models…").contentRow() }
            // Pass 64: models this iPhone can't run, or that are too big for
            // it, or that need a Mac-compiled copy, fold away under the rest.
            let all = coreAI.entries(matching: search)
            let folded = all.filter { coreAIFolded($0) }
            ForEach(all.filter { !coreAIFolded($0) }) { entry in coreAIRow(entry) }
            if !folded.isEmpty {
                FoldRow(title: "Unsupported or Heavy on This \(Diagnostics.deviceName) (\(folded.count))", key: "catalog.heavy.coreAI",
                        identifier: "model.coreAI.heavy")
                if BenchDisclosure.shared.isOpen("catalog.heavy.coreAI") {
                    ForEach(folded) { entry in coreAIRow(entry) }
                }
            }
            if let error = coreAI.error { downloadMessage(error) }
            // Pass 63: the models he asked for that nobody has published.
            downloadMessage(CoreAIExtraModels.notPublishedNote)
        } else if mode == .cpu {
            cpuRows
        } else {
            mlxRows
        }
    }

    /// Pass 64: a Core AI model folded away — it can't run here, it's too
    /// big for this iPhone, or it closed PodSkipper unless compiled on a Mac
    /// (and isn't downloaded with such a copy yet).
    private func coreAIFolded(_ entry: CoreAIModelDescriptor) -> Bool {
        if !entry.isCompatible { return true }   // Pass 66: heavy ones too, downloaded or not
        if coreAI.isDownloaded(entry) || coreAI.selectedID == entry.id { return false }
        if CoreAILoadGate.needsCompiledCopy.contains(entry.id) { return true }
        return ModelFit.isHeavy(bytes: Int64(entry.sizeMB ?? 0) * 1_000_000)
    }

    @ViewBuilder
    private func coreAIRow(_ entry: CoreAIModelDescriptor) -> some View {
                let compiled = coreAI.compiledCopies[entry.id]
                let driveCompiled = external.item(coreAIRepo: entry.repo, revision: entry.revision, variant: entry.variant)
                let drivePortable = external.portableItem(coreAIRepo: entry.repo, revision: entry.revision, variant: entry.variant)
                let fromDrive = coreAI.isDownloaded(entry) && !coreAI.isOnPhone(entry)
                row(id: entry.id, benchmarkID: CoreAIQwen3.benchmarkID(for: entry.id), name: entry.name,
                    description: CoreAIModelLibrary.displaySize(entry),
                    downloaded: coreAI.isDownloaded(entry), compatible: entry.isCompatible, heavy: entry.isHeavy,
                    selected: coreAI.selectedID == entry.id, downloading: coreAI.downloadingID == entry.id, removing: coreAI.removingIDs.contains(entry.id),
                    inUse: coreAI.deleteWaits(entry), unsupported: entry.unsupportedReason,
                    note: [fromDrive ? "Reads the copy compiled on your Mac for this \(Diagnostics.deviceName) from your external drive." : nil,
                           CoreAILoadGate.needsCompiledCopy.contains(entry.id) && compiled == nil && !fromDrive
                           ? "Preparing it on this \(Diagnostics.deviceName) closed PodSkipper before: it runs best from a copy compiled on your Mac. Import it from your external drive, or try preparing it here anyway from its test." : nil,
                           compiled.map { "Loads the copy compiled on a Mac (\($0))." },
                           CoreAIStability.summary(for: entry.id), preparedNote(entry), entry.portableNote, entry.memoryNote, entry.canRun ? entry.readsAtATime : nil]
                        .compactMap { $0 }.joined(separator: " ").nilIfEmpty,
                    onPhone: coreAI.isOnPhone(entry), drive: driveCompiled, drivePortable: drivePortable,
                    compiled: compiled != nil || fromDrive,
                    target: ModelImportTarget(kind: .coreAI, modelID: entry.id, name: entry.name,
                                              bundlePath: entry.revision.flatMap { r in entry.variant.map { entry.repo + "/" + r + "/" + $0 } },
                                              bundleTail: entry.revision.flatMap { r in entry.variant.map { r + "/" + $0 } },
                                              onPhone: coreAI.isOnPhone(entry)),
                    extra: coreAIGraphControls(entry, compiled: compiled, driveCompiled: driveCompiled, drivePortable: drivePortable),
                    select: {
                        // Pass 66: a heavy model is chosen only after he says so.
                        if entry.isHeavy {
                            riskyTest = Self.heavyConfirmation(entry, doing: "Choose") { _ = coreAI.select(entry, allowHeavy: true) }
                            return false
                        }
                        return coreAI.select(entry)
                    }, download: { coreAI.download(entry) },
                    test: { sample in
                        let run = { ModelBench.shared.clearRequestError(); ModelBench.shared.testCoreAI(entry, sample: sample) }
                        // Pass 66: a heavy model asks first.
                        if entry.isHeavy { riskyTest = Self.heavyConfirmation(entry, doing: "Test") { run() }; return }
                        // Pass 66 (his 16 Nov request): a model whose on-phone
                        // preparation closed PodSkipper, with no compiled copy,
                        // asks whether to try preparing it here anyway.
                        if CoreAILoadGate.needsCompiledCopy.contains(entry.id), compiled == nil, coreAI.prepared(entry) != true {
                            riskyTest = Self.preparationConfirmation(entry) { run() }
                            return
                        }
                        // Pass 33: a model that has closed the app asks first.
                        if CoreAIStability.record(for: entry.id) != nil { riskyTest = CoreAIStability.confirmation(entry: entry, sample: sample); return }
                        run()
                    })
    }

    /// Pass 66: what to say before a heavy model runs or is chosen.
    static func heavyConfirmation(_ entry: CoreAIModelDescriptor, doing: String, perform: @escaping @MainActor () -> Void) -> Confirmation {
        Confirmation(title: "\(doing) \(entry.name)?",
                     message: "\(entry.name)'s \(CoreAIModelLibrary.displaySize(entry)) of weights are more than iOS lets PodSkipper hold on this \(Diagnostics.deviceName). Reading with it will likely close PodSkipper; nothing else is lost.",
                     actionTitle: doing == "Choose" ? "Choose Anyway" : "Test Anyway", destructive: false) { perform() }
    }

    /// Pass 66 (his 16 Nov request): the load gate's refusal as a choice. The
    /// Mac-compiled copy stays the way recommended; "Try Preparing on iPhone"
    /// lets Core AI prepare it on the phone this once (only with room for it:
    /// the gate still refuses without).
    static func preparationConfirmation(_ entry: CoreAIModelDescriptor, perform: @escaping @MainActor () -> Void) -> Confirmation {
        Confirmation(title: "Prepare \(entry.name) on this \(Diagnostics.deviceName)?",
                     message: "Preparing \(entry.name) on this \(Diagnostics.deviceName) closed PodSkipper before, and Core AI's compiler can use many gigabytes while it works. The safer way is a copy compiled on your Mac (Scripts/ssd_models.sh), imported from your external drive. Try preparing it here anyway? Keep PodSkipper open until it finishes.",
                     actionTitle: "Try Preparing on \(Diagnostics.deviceName)", destructive: false) {
            CoreAILoadGate.allowOnPhonePreparation(entry.id)
            perform()
        }
    }

    /// Pass 66 (his 16 Nov request): both graphs of a Core AI model, from its
    /// row — import the Mac-compiled copy or the portable build from the
    /// drive, and remove the compiled copy (back to the portable build).
    private func coreAIGraphControls(_ entry: CoreAIModelDescriptor, compiled: String?,
                                     driveCompiled: ExternalModelInventory.Item?,
                                     drivePortable: ExternalModelInventory.Item?) -> AnyView? {
        let onPhone = coreAI.isOnPhone(entry)
        let compiledOnDrive = driveCompiled.flatMap { $0.graph != .portable ? $0 : nil }
        // The drive's compiled copy when the phone has none; the portable
        // build when the phone has the compiled one (or nothing).
        let addCompiled = onPhone && compiled == nil ? compiledOnDrive : nil
        // Pass 70: with nothing on the phone, the row's Import offers both graphs.
        let portable = drivePortable.flatMap { compiled != nil ? $0 : nil }
        let removable = compiled != nil && !coreAI.compiledOnly.contains(entry.id)
        guard entry.canRun, addCompiled != nil || portable != nil || removable else { return nil }
        let busy = external.isImporting || coreAI.inUse.contains(entry.id)
        return AnyView(VStack(alignment: .leading, spacing: 8) {
          WrappingRow(spacing: 10) {
            if let addCompiled {
                Button { external.importItem(addCompiled) } label: { PodTestButtonLabel("Import Compiled Copy") }
                    .buttonStyle(.glass).disabled(busy)
                    .accessibilityLabel("Import the copy of \(entry.name) compiled on your Mac")
                    .accessibilityIdentifier("model.coreAI.importCompiled." + entry.id)
            }
            if let portable {
                Button { external.importItem(portable) } label: { PodTestButtonLabel(onPhone ? "Use Portable Build" : "Import Portable Build") }
                    .buttonStyle(.glass).disabled(busy)
                    .accessibilityLabel("Import \(entry.name)'s portable build from your drive, without the compiled copy")
                    .accessibilityIdentifier("model.coreAI.importPortable." + entry.id)
            }
            if compiled != nil, !coreAI.compiledOnly.contains(entry.id) {
                Button {
                    Task { graphMessage[entry.id] = await coreAI.removeCompiledCopy(entry) }
                } label: { PodTestButtonLabel("Remove Compiled Copy") }
                    .buttonStyle(.glass).disabled(busy)
                    .accessibilityLabel("Remove the compiled copy of \(entry.name)")
                    .accessibilityIdentifier("model.coreAI.removeCompiled." + entry.id)
            }
          }
          if let message = graphMessage[entry.id] {
              Text(message).font(.subheadline).foregroundStyle(.secondary)
                  .fixedSize(horizontal: false, vertical: true)
                  .accessibilityIdentifier("model.coreAI.graphMessage." + entry.id)
          }
        })
    }

    @ViewBuilder
    private var cpuRows: some View {
            if !CPUReading.engineIncluded && !CPUReading.isDemo {
                downloadMessage("CPU models run on iPhone only: this build can list them but not download or run them.")
            }
            ForEach(CPUReading.catalog.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { model in
                let state = cpuCopy.state(of: model)
                let onDrive = state == .ready && Self.readsFromDrive(model)
                row(id: model.id, benchmarkID: model.engineID, name: model.name,
                    description: ModelStore.gigabytes(model.bytes),
                    downloaded: state == .ready, compatible: CPUReading.engineIncluded || CPUReading.isDemo,
                    selected: cpuChosenID == model.id, downloading: cpuCopy.downloadingID == model.id || state == .checking,
                    removing: deletion.isDeleting(.cpu(id: model.id)), inUse: ModelDeletion.inUse(.cpu(id: model.id)), unsupported: "Runs on iPhone only",
                    note: [onDrive ? "Reads from your external drive." : nil, model.summary,
                           state == .ready ? Self.howAsked(model) : nil,
                           Self.failure(state)].compactMap { $0 }.joined(separator: " "),
                    onPhone: state == .ready && !onDrive, drive: external.item(gguf: model.id),
                    target: ModelImportTarget(kind: .gguf, modelID: model.id, name: model.name),
                    select: { cpuChosenID = model.id; return true }, download: { cpuCopy.download(model) },
                    test: { sample in ModelBench.shared.clearRequestError(); ModelBench.shared.testCPU(model, sample: sample) })
            }
    }

    /// Pass 64: an MLX model too big for this iPhone, not downloaded.
    private func mlxFolded(_ spec: LocalModelSpec) -> Bool {
        !store.isDownloaded(spec) && store.selected != spec && ModelFit.isHeavy(bytes: spec.memoryNeeded)
    }

    @ViewBuilder
    private var mlxRows: some View {
            let all = LocalModelSpec.all.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
            let folded = all.filter(mlxFolded)
            ForEach(all.filter { !mlxFolded($0) }) { spec in mlxRow(spec) }
            if !folded.isEmpty {
                FoldRow(title: "Heavy on This \(Diagnostics.deviceName) (\(folded.count))", key: "catalog.heavy.mlx", identifier: "model.mlx.heavy")
                if BenchDisclosure.shared.isOpen("catalog.heavy.mlx") {
                    ForEach(folded) { spec in mlxRow(spec) }
                }
            }
            if case .failed(let message) = store.phase { downloadMessage(message) }
            if case .paused(let message) = store.phase { downloadMessage(message) }
            if let note = store.memoryNote { downloadMessage(note) }
            if let error = store.managementError { downloadMessage(error) }
    }

    @ViewBuilder
    private func mlxRow(_ spec: LocalModelSpec) -> some View {
                row(id: spec.id, benchmarkID: spec.id, name: spec.name,
                    description: ModelStore.bytes(spec.downloadBytes),
                    downloaded: store.isDownloaded(spec), compatible: true,
                    selected: store.selected == spec,
                    downloading: store.downloadTarget == spec && isMLXDownloading, removing: store.removingIDs.contains(spec.id),
                    inUse: store.deleteWaits(spec), unsupported: nil,
                    // Pass 31: how this model is asked, once it's on the phone.
                    note: [store.isOnlyExternal(spec) ? "Reads from your external drive." : nil,
                           store.isDownloaded(spec) ? ModelPromptPlan.cached(for: spec).summary : nil]
                        .compactMap { $0 }.joined(separator: " ").nilIfEmpty,
                    onPhone: store.isDownloaded(spec) && !store.isOnlyExternal(spec), drive: external.item(mlx: spec.id),
                    target: ModelImportTarget(kind: .mlx, modelID: spec.id, name: spec.name),
                    select: { store.select(spec) }, download: { store.download(spec) },
                    test: { sample in ModelBench.shared.clearRequestError(); ModelBench.shared.testModel(spec, sample: sample) })
    }

    private var prefix: String { mode == .coreAI ? "coreAI" : mode == .cpu ? "cpu" : "mlx" }

    private func deletionTarget(_ id: String) -> ModelDeletion.Target {
        switch mode {
        case .coreAI: .coreAI(id: id)
        case .cpu: .cpu(id: id)
        case .mlx: .mlx(id: id)
        }
    }

    /// How a CPU model is asked, with the stretch the processor is shown at a time.
    private static func howAsked(_ model: CPUModel) -> String {
        let plan = ModelPromptPlan.cpu(model)
        return plan.summary(stretch: CPUJudge.windowTokens(plan))
    }

    /// Pass 65: a CPU model found only on the external drive (it reads from there).
    private static func readsFromDrive(_ model: CPUModel) -> Bool {
        guard let url = CPUModelPresence.shared.location(of: model) else { return false }
        return url.standardizedFileURL.path != model.location.standardizedFileURL.path
    }

    private static func failure(_ state: CPUModelCopy.State) -> String? {
        if case .failed(let message) = state { return "The download failed: " + message }
        return nil
    }

    /// Pass 36: whether the first use still has to prepare it.
    private func preparedNote(_ entry: CoreAIModelDescriptor) -> String? {
        guard entry.isCompatible, coreAI.isDownloaded(entry) else { return nil }
        switch coreAI.prepared(entry) {
        case true?: return "Prepared for this \(Diagnostics.deviceName)."
        case false?:
            let last = CoreAIPreparation.shared.lastDuration(entry.id).map { " It took " + CoreAIPreparation.clock($0) + " last time." } ?? ""
            return "Not prepared for this \(Diagnostics.deviceName) yet: its first test or Find Ads prepares it once (minutes for large models; keep PodSkipper open until it finishes)." + last
        case nil: return nil
        }
    }

    private static var deviceOnly: String? {
        #if targetEnvironment(simulator)
        if CPUReading.isDemo { return nil }
        return "Model tests run on iPhone only."
        #else
        return nil
        #endif
    }
    private var isMLXDownloading: Bool {
        switch store.phase { case .listing, .downloading: return true; default: return false }
    }

    private func downloadMessage(_ message: String) -> some View {
        Text(message).font(.subheadline).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true).contentRow()
    }

    @ViewBuilder
    private func row(id: String, benchmarkID: String, name: String, description: String,
                     downloaded: Bool, compatible: Bool, heavy: Bool = false, selected: Bool, downloading: Bool, removing: Bool,
                     inUse: Bool, unsupported: String?, note: String?,
                     onPhone: Bool? = nil, drive: ExternalModelInventory.Item? = nil,
                     drivePortable: ExternalModelInventory.Item? = nil, compiled: Bool = false,
                     target: ModelImportTarget, extra: AnyView? = nil,
                     select: @escaping () -> Bool, download: @escaping () -> Void,
                     test: @escaping (BenchSample) -> Void) -> some View {
        let enabled = bench.isEnabled(benchmarkID)
        // Pass 65: `downloaded` is "usable" (a CPU or MLX model also reads
        // straight from the drive); `local` is a copy in this iPhone's own
        // storage — the only thing Delete removes and Download or Import adds.
        let local = onPhone ?? downloaded
        let importing = external.isImporting(target)
        let onDrive = drive != nil || drivePortable != nil
        let state = ModelRowState.make(downloaded: downloaded, local: local, compatible: compatible, heavy: heavy,
                                       enabled: enabled, downloading: downloading, removing: removing, importing: importing,
                                       inUse: inUse, onDrive: onDrive, anotherDownload: anotherDownload(id),
                                       unsupported: unsupported, compiled: compiled)
        let offersImport = state.offersImport
        let usable = state.usable
        let selectionSymbol = selected && usable ? "checkmark.circle.fill" : "circle"
        let selectionColor: Color = selected && usable ? Theme.accentHot : .secondary
        let actionTitle = state.actionTitle
        let actionSymbol = downloading ? "stop.fill" : local ? "trash" : "arrow.down"
        let actionLabel = downloading ? "Stop downloading " + name : local ? "Delete " + name : "Download " + name
        let detail = description + " · " + state.availability
        let actionDisabled = state.actionDisabled
        VStack(alignment: .leading, spacing: 10) {
            Button { if select() { Feel.selection.play() } } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: selectionSymbol)
                        .foregroundStyle(selectionColor)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(name).font(.body.weight(.semibold))
                            Spacer(minLength: 8)
                            Text(description).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        // Pass 82: where it is, as badges (the words stay in the label for VoiceOver).
                        ModelBadgeStrip(badges: state.badges).accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }.fixedSize(horizontal: false, vertical: true).frame(minHeight: 44)
            }
            .buttonStyle(.plain).disabled(!usable || bench.isRunning)
            .accessibilityLabel(name + ", " + detail + (state.badges.isEmpty ? "" : ", " + state.badges.map(\.title).joined(separator: ", ")))
            .accessibilityIdentifier("model.\(prefix).select." + id)
            let action = Button {
                if downloading {
                    switch mode {
                    case .coreAI: coreAI.stopDownload()
                    case .cpu: cpuCopy.stop()
                    case .mlx: store.pause()
                    }
                }
                else if local {
                    // Pass 82: the one Delete every screen uses (ModelDeletion).
                    riskyTest = Confirmation(title: "Delete " + name + "?",
                                             message: ModelDeletion.confirmation(for: deletionTarget(id)),
                                             actionTitle: "Delete Download") {
                        await deletion.delete(deletionTarget(id))
                    }
                }
                else { download() }
            } label: {
                SharedActionLabel(actionTitle, symbol: actionSymbol)
                    .foregroundStyle(actionDisabled ? Color.secondary : (local ? Color.red : Theme.accentHot))
                    // Pass 65: as wide as its words at accessibility sizes
                    // (118 points broke "Delete" into letters).
                    .padding(.horizontal, typeSize.isAccessibilitySize ? 16 : 0)
                    .frame(width: typeSize.isAccessibilitySize ? nil : 118)
                    .frame(minHeight: 44)
                    .contentShape(Capsule())
                    .glassEffect(.regular, in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(actionDisabled)
            .accessibilityLabel(actionLabel)
            .accessibilityIdentifier("model.\(prefix).download." + id)
            let toggle = Toggle("Enable " + name, isOn: Binding(
                get: { downloaded && bench.isEnabled(benchmarkID) },
                set: { bench.setEnabled(benchmarkID, $0) }))
                .labelsHidden().tint(Theme.accentHot)
                .disabled(bench.isRunning || !downloaded || !(compatible || heavy))
                .accessibilityLabel("Enable " + name)
                .accessibilityIdentifier("model.\(prefix).enabled." + id)
            if typeSize.isAccessibilitySize {
                // Pass 65: at accessibility sizes each control has a line of
                // its own, so none breaks its word ("Down-load" beside the switch).
                VStack(alignment: .trailing, spacing: 10) {
                    if offersImport || importing {
                        importButton(id: id, name: name, target: target, drive: drive, portable: drivePortable,
                                     importing: importing)
                    }
                    action
                    toggle
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                HStack(spacing: 12) {
                    Spacer(minLength: 0)
                    if offersImport || importing {
                        importButton(id: id, name: name, target: target, drive: drive, portable: drivePortable,
                                     importing: importing)
                    }
                    action
                    toggle
                }
            }
            if downloading {
                // Pass 64 (his 13 Nov request): every download says how much of
                // how much, and how fast.
                if mode == .coreAI {
                    ProgressView(value: coreAI.downloadFraction)
                    Text(coreAI.downloadTotalBytes > 0
                         ? TransferText.line(done: Int64(coreAI.downloadFraction * Double(coreAI.downloadTotalBytes)),
                                             total: coreAI.downloadTotalBytes, bytesPerSecond: coreAI.downloadBytesPerSecond)
                         : "Downloading \(Int(coreAI.downloadFraction * 100))% of " + description)
                        .font(.subheadline.monospacedDigit())
                        .accessibilityIdentifier("model.coreAI.transfer." + id)
                } else if mode == .cpu {
                    if let model = CPUReading.model(id: id), case .downloading(let fraction) = cpuCopy.state(of: model) {
                        ProgressView(value: fraction)
                        Text((cpuCopy.transfer.map { TransferText.line(done: $0.done, total: $0.total, bytesPerSecond: $0.bytesPerSecond) }
                              ?? "Downloading \(Int(fraction * 100))% of " + description)
                             + ". Keep PodSkipper open until it finishes; it carries on from where it stopped if you leave.")
                            .font(.subheadline.monospacedDigit())
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("model.cpu.transfer." + id)
                    } else { ProgressView("Checking the download…") }
                } else if case .downloading(let done, let total, let speed) = store.phase {
                    ProgressView(value: total > 0 ? Double(done) / Double(total) : 0)
                    Text(TransferText.line(done: done, total: total, bytesPerSecond: speed))
                        .font(.subheadline.monospacedDigit())
                        .accessibilityIdentifier("model.mlx.transfer." + id)
                } else { ProgressView("Starting download…") }
            }
            if importing, let p = external.progress {
                ProgressView(value: p.total > 0 ? Double(p.done) / Double(p.total) : 0)
                Text(TransferText.line(done: p.done, total: p.total, bytesPerSecond: p.bytesPerSecond)
                     + ". Keep the drive connected until it finishes.")
                    .font(.subheadline.monospacedDigit())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("model.\(prefix).importTransfer." + id)
            } else if let message = external.message(for: target) {
                Text(message).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("model.\(prefix).importMessage." + id)
            }
            if let extra { extra }
            if let outcome = deletion.outcome(for: deletionTarget(id)), !local || outcome.failed {
                Text(outcome.text).font(.subheadline).foregroundStyle(outcome.failed ? Color.orange : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("model.\(prefix).deleted." + id)
            }
            if local, inUse, !removing {
                Text("In use by a job or a test. Delete comes back when it finishes.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("model.\(prefix).inUse." + id)
            }
            if let note {
                Text(note).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showsTests, usable {
                BenchModelTests(engineID: benchmarkID, title: name, unavailable: Self.deviceOnly,
                                identifierStem: prefix + "." + id, run: test)
            } else if showsTests {
                // Pass 63: a model that isn't downloaded (or was deleted)
                // keeps its results in view, with its runs under the row.
                ForEach(BenchSample.allCases, id: \.self) { sample in
                    if let latest = bench.result(benchmarkID, sample) {
                        BenchLatestLine(result: latest, lastScored: bench.lastScored(benchmarkID, sample))
                    }
                }
            } else if !showsTests, let summary = bench.latestSummary(benchmarkID) {
                Text(summary).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Pass 31: how it did on his own episodes, from his fixes — the
            // number the two samples can't give.
            if let real = FinderGrades.summary(for: name) {
                Text("Your fixes on real episodes: \(CutGrade.letter(real.score)) (\(real.score) %) over \(real.episodes) episode\(real.episodes == 1 ? "" : "s")")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("model.\(prefix).realGrade." + id)
            }
        }
        .contentRow(top: 12, bottom: 12)
        // Pass 33: the runs are rows of their own under the model's row, so
        // opening them never resizes (and cross-fades) the row itself.
        if showsTests { BenchHistoryList(engineID: benchmarkID, title: nil) }
    }

    /// Pass 65: copy the drive's copy into this iPhone (Stop while it copies).
    /// Pass 70 (his 25 Nov request): always beside Download — with no drive
    /// linked or holding it, Import opens Files for this model.
    private func importButton(id: String, name: String, target: ModelImportTarget, drive: ExternalModelInventory.Item?,
                              portable: ExternalModelInventory.Item?, importing: Bool) -> some View {
        let disabled = !importing && external.isImporting
        let fromDrive = drive != nil || portable != nil
        return Button {
            if importing { external.stop() } else { external.importFromRow(target, drive: drive, portable: portable) }
        } label: {
            SharedActionLabel(importing ? "Stop" : "Import", symbol: importing ? "stop.fill" : fromDrive ? "externaldrive" : "folder")
                .foregroundStyle(disabled ? Color.secondary : Theme.accentHot)
                .padding(.horizontal, typeSize.isAccessibilitySize ? 16 : 0)
                .frame(width: typeSize.isAccessibilitySize ? nil : 118)
                .frame(minHeight: 44)
                .contentShape(Capsule())
                .glassEffect(.regular, in: .capsule)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(importing ? "Stop importing " + name
                            : "Import " + name + (fromDrive ? " from your external drive" : " from Files"))
        .accessibilityHint(importing ? "" : fromDrive ? "Copies it from the drive into this \(Diagnostics.deviceName), without downloading"
                           : "Choose " + target.wanted + " in Files: on this \(Diagnostics.deviceName), in iCloud Drive, another app or a drive")
        .accessibilityIdentifier("model.\(prefix).import." + id)
    }

    private func anotherDownload(_ id: String) -> Bool {
        if mode == .coreAI { return coreAI.downloadingID != nil && coreAI.downloadingID != id }
        if mode == .cpu { return cpuCopy.downloadingID != nil && cpuCopy.downloadingID != id }
        return isMLXDownloading && store.downloadTarget.id != id
    }
}

struct ModelCellularControl: View {
    @State private var store = ModelStore.shared
    var body: some View {
        @Bindable var store = store
        Toggle("Allow cellular downloads", isOn: $store.allowCellular)
            .tint(Theme.accentHot).accessibilityIdentifier("model.allowCellular")
    }
}

struct LocalModelSettingsLabel: View {
    @State private var store = ModelStore.shared
    var body: some View {
        ModelLibrarySettingsLabel(title: "MLX model library", detail: store.isReady
            ? store.selected.name + " · Ready" : "Choose and download")
    }
}

struct ModelLibrarySettingsLabel: View {
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.body)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension JudgeLabel {
    /// Plain words for the screen.
    var plainName: String {
        switch self {
        case .paidAd:           return "Ad"
        case .hostReadAd:       return "Host-read ad"
        case .networkPromo:     return "Other podcast's promo"
        case .selfPromo:        return "Their own plug"
        case .guestPlug:        return "Guest's plug"
        case .intro:            return "Intro"
        case .outro:            return "Outro"
        case .credits:          return "Credits"
        case .recurringSegment: return "Regular segment (kept)"
        case .mockAd:           return "Joke ad (kept)"
        case .show:             return "The show (kept)"
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Pass 66 (his 16 Nov request): what a model row offers — Download, Import,
/// Delete, choosing and testing — from what is known about the model, for
/// every runtime alike (CPU GGUF, MLX, Core AI compiled or portable, and
/// Core AI models heavier than this iPhone lets PodSkipper hold, which can
/// be downloaded and imported and ask before they run). Pure; unit-tested.
struct ModelRowState: Equatable {
    var offersImport: Bool
    /// Pass 70: Import copies the linked drive's copy (else it opens Files).
    var importsFromDrive: Bool
    var usable: Bool
    var actionDisabled: Bool
    var availability: String
    var actionTitle: String
    /// Pass 82 (his Pass 82 request): where the model is, at a glance — On iPhone, Compiled, On Drive, Not Downloaded —
    /// and whether it is off, heavy or can't run here.
    var badges: [ModelBadge] = []

    static func make(downloaded: Bool, local: Bool, compatible: Bool, heavy: Bool, enabled: Bool,
                     downloading: Bool, removing: Bool, importing: Bool, inUse: Bool,
                     onDrive: Bool, anotherDownload: Bool, unsupported: String?, compiled: Bool = false) -> ModelRowState {
        let canStore = compatible || heavy
        let availability: String = !canStore
            ? (unsupported ?? "Unavailable on iOS") + (downloaded ? " · downloaded" : "")
            : downloading ? "Downloading"
            : importing ? "Importing from your drive"
            : !downloaded ? (heavy ? "Heavy for this \(Diagnostics.deviceName) · " : "") + (onDrive ? "Not downloaded · on your drive" : "Not downloaded")
            : !local ? (enabled ? "Ready · on your drive" : "Turned off · on your drive")
            : (enabled ? "Ready" : "Turned off") + (heavy ? " · heavy for this \(Diagnostics.deviceName)" : "")
        return ModelRowState(
            // Pass 70 (his 25 Nov request): Import is always beside Download —
            // from the drive when it holds the model, otherwise from Files.
            offersImport: canStore && !local && !downloading && !removing,
            importsFromDrive: onDrive,
            usable: downloaded && canStore && enabled,
            // Pass 30: a downloaded model can always be deleted unless it is
            // the one in use; Pass 66: a heavy one can be downloaded too.
            actionDisabled: removing || (local && inUse) || (!local && !canStore)
                || (!local && !downloading && anotherDownload) || importing,
            availability: availability,
            actionTitle: removing ? "Removing…" : downloading ? "Stop" : local ? "Delete" : "Download",
            badges: ModelBadge.badges(downloaded: downloaded, local: local, canStore: canStore, heavy: heavy,
                                      enabled: enabled, downloading: downloading, importing: importing,
                                      onDrive: onDrive, compiled: compiled))
    }
}

/// Pass 82: one status badge on a model row. Pure; the row's `ModelRowState` lists them.
enum ModelBadge: String, Equatable, CaseIterable {
    case onIPhone, compiled, onDrive, notDownloaded, downloading, importing, turnedOff, heavy, unsupported

    var title: String {
        switch self {
        case .onIPhone: "On \(Diagnostics.deviceName)"
        case .compiled: "Compiled"
        case .onDrive: "On Drive"
        case .notDownloaded: "Not Downloaded"
        case .downloading: "Downloading"
        case .importing: "Importing"
        case .turnedOff: "Off"
        case .heavy: "Heavy"
        case .unsupported: "Can’t Run Here"
        }
    }

    var symbol: String {
        switch self {
        case .onIPhone: "iphone"
        case .compiled: "cpu"
        case .onDrive: "externaldrive"
        case .notDownloaded: "icloud.and.arrow.down"
        case .downloading: "arrow.down.circle"
        case .importing: "square.and.arrow.down"
        case .turnedOff: "pause.circle"
        case .heavy: "exclamationmark.triangle"
        case .unsupported: "xmark.circle"
        }
    }

    /// Ready to read (green), where it is (blue), not here yet or off (grey), a warning (orange).
    var tone: Tone {
        switch self {
        case .onIPhone, .compiled: .ready
        case .onDrive, .downloading, .importing: .place
        case .notDownloaded, .turnedOff: .absent
        case .heavy, .unsupported: .warning
        }
    }
    enum Tone { case ready, place, absent, warning }

    static func badges(downloaded: Bool, local: Bool, canStore: Bool, heavy: Bool, enabled: Bool,
                       downloading: Bool, importing: Bool, onDrive: Bool, compiled: Bool) -> [ModelBadge] {
        var out: [ModelBadge] = []
        if downloading { out.append(.downloading) } else if importing { out.append(.importing) }
        if local { out.append(.onIPhone) }
        if compiled && downloaded { out.append(.compiled) }
        // Reads from the drive (usable, not copied in) or a copy waits there to import.
        if onDrive || (downloaded && !local) { out.append(.onDrive) }
        if !downloaded && !downloading && !importing { out.append(.notDownloaded) }
        if !canStore { out.append(.unsupported) } else if heavy { out.append(.heavy) }
        if downloaded && canStore && !enabled { out.append(.turnedOff) }
        return out
    }
}

/// Pass 82: a row's badges, a line of small capsules that wraps at large text sizes.
struct ModelBadgeStrip: View {
    let badges: [ModelBadge]

    var body: some View {
        if !badges.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { chips }
                VStack(alignment: .leading, spacing: 4) { chips }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(badges.map(\.title).joined(separator: ", "))
            .accessibilityIdentifier("model.badges")
        }
    }

    @ViewBuilder private var chips: some View {
        ForEach(badges, id: \.self) { badge in
            Label(badge.title, systemImage: badge.symbol)
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Self.color(badge.tone))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Self.color(badge.tone).opacity(0.14), in: .capsule)
                .fixedSize()
        }
    }

    static func color(_ tone: ModelBadge.Tone) -> Color {
        switch tone {
        case .ready: .green
        case .place: .blue
        case .absent: .secondary
        case .warning: .orange
        }
    }
}

/// Pass 70: the Files picker and the compiled-or-portable choice a row's
/// Import opens, owned by the screen's List (rows are lazy: a presentation
/// owned by a row would go away with it).
private struct ModelRowImports: ViewModifier {
    @State private var external = ExternalModelImport.shared
    @State private var picking: ModelImportTarget?

    func body(content: Content) -> some View {
        content
            .onChange(of: external.pickerTarget) { _, target in if let target { picking = target } }
            .fileImporter(isPresented: Binding(get: { external.pickerTarget != nil },
                                               set: { if !$0 { external.pickerTarget = nil } }),
                          allowedContentTypes: Self.types(external.pickerTarget ?? picking),
                          allowsMultipleSelection: false) { result in
                guard let target = picking else { return }
                picking = nil
                if case .success(let urls) = result, let url = urls.first { external.importPicked(url, for: target) }
            } onCancellation: {
                picking = nil
            }
            .confirmationDialog(external.graphChoice.map { "Import " + $0.name } ?? "Import",
                                isPresented: Binding(get: { external.graphChoice != nil },
                                                     set: { if !$0 { external.graphChoice = nil } }),
                                titleVisibility: .visible, presenting: external.graphChoice) { choice in
                Button("Compiled Copy") { external.graphChoice = nil; external.importItem(choice.compiled) }
                    .accessibilityIdentifier("model.importChoice.compiled")
                Button("Portable Build") { external.graphChoice = nil; external.importItem(choice.portable) }
                    .accessibilityIdentifier("model.importChoice.portable")
                Button("Cancel", role: .cancel) { external.graphChoice = nil }
            } message: { choice in
                Text("The compiled copy was built on your Mac for \(Self.chip(choice.compiled.graph)) and loads without preparing. The portable build is smaller; Core AI prepares it on this \(Diagnostics.deviceName) the first time.")
            }
    }

    static func chip(_ graph: CoreAIGraph?) -> String {
        if case .compiled(let chip)? = graph { return chip }
        return "this \(Diagnostics.deviceName)"
    }

    /// What Files offers for a row: a CPU model's file, or a folder
    /// (an MLX model, a Core AI build or a compiled .aimodelc).
    static func types(_ target: ModelImportTarget?) -> [UTType] {
        switch target?.kind {
        case .gguf?: [UTType(filenameExtension: "gguf") ?? .data, .data, .item]
        case .mlx?: [.folder]
        case .coreAI?, nil: [.folder, .package]
        }
    }
}

/// Pass 70: reads the drive again while the screen is up — on appearing and
/// whenever the folder becomes reachable or unreachable.
private struct DriveWatch: ViewModifier {
    func body(content: Content) -> some View {
        content
            .task { ExternalModelImport.shared.rediscover() }
            .onAppear { ExternalModelImport.shared.watchDrive() }
            .onDisappear { ExternalModelImport.shared.unwatchDrive() }
    }
}

extension View {
    func modelRowImports() -> some View { modifier(ModelRowImports()) }
    func driveWatch() -> some View { modifier(DriveWatch()) }
}
