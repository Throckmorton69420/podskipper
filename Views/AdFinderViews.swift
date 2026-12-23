import SwiftUI

/// Pass 94 (option A, 22 Dec): Ad Skipping was four and a half screens with what to skip, which finder reads and three
/// model libraries on one page. The finder has a page of its own now, and the models and their tests one behind it.
/// Pushed by value (`episodeDestinations`), so a value link inside them still opens.
enum AdFinderRoute: Hashable { case finder, models }

/// Ad Skipping's one row about the finder: its name, and the way in.
struct AdFinderRow: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        NavigationLink(value: AdFinderRoute.finder) {
            LabeledContent("Ad Finder") {
                Text((AdFinderChoice(rawValue: settings.adFinder) ?? .apple).title)
            }
        }
        .contentRow()
        .accessibilityIdentifier("settings.adFinder")
    }
}

/// Settings › Ad Skipping › Ad Finder: who finds the ads, on screen and off, and what it has learned here.
struct AdFinderView: View {
    @Environment(AppSettings.self) private var settings
    @State private var coreAILibrary = CoreAIModelLibrary.shared
    @State private var modelStore = ModelStore.shared
    @State private var cpuCopy = CPUModelCopy.shared
    /// Pass 63: When Locked or in the Background (true: the CPU model reads).
    @AppStorage(CPUReading.settingKey) private var backgroundCPU = true
    @AppStorage(CPUReading.selectionKey) private var cpuChosenID = CPUReading.qwen35_4B_q4.id

    private var choice: AdFinderChoice { AdFinderChoice(rawValue: settings.adFinder) ?? .apple }
    /// The finders that need the screen on (the graphics chip and, on battery, Apple Intelligence).
    private var needsScreen: Bool { choice == .model || choice == .coreAI || choice == .apple }

    var body: some View {
        List {
            finderSection
            readerSection
            modelsSection
            BottomClearance()
        }
        .listStyle(.plain)
        .environment(\.pageTitle, "Ad Finder")
        .navigationTitle("Ad Finder")
        .watchName("Ad Finder")
        .navigationBarTitleDisplayMode(.inline)
        .amoledScreen()
        .task { coreAILibrary.load(); modelStore.refreshState() }
    }

    @ViewBuilder
    private var finderSection: some View {
        @Bindable var settings = settings
        SectionHeader("Finding Ads")
        Picker("Find Ads With", selection: $settings.adFinder) {
            ForEach(AdFinderChoice.ordered) { Text($0.title).tag($0.rawValue) }
        }
        .feel(.selection, trigger: settings.adFinder)
        .contentRow()
        .accessibilityIdentifier("model.finder")
        Text(choice.explanation).font(.subheadline).foregroundStyle(.quiet)
            .fixedSize(horizontal: false, vertical: true).contentRow()
            .accessibilityIdentifier("model.finder.description")
        if choice == .apple, let reason = AdDetector.availability() {
            Text(reason + " PodSkipper Reader is available instead.")
                .font(.subheadline).foregroundStyle(.quiet).contentRow()
        }
        // Pass 63: what reads when PodSkipper isn't on screen, as a setting of its own right under the finder. Not on
        // the Mac: a Mac app keeps the graphics chip in the background, so the chosen finder reads on.
        if needsScreen && !Diagnostics.isMac {
            Picker("When Locked or in the Background", selection: $backgroundCPU) {
                Text("The CPU Model Reads").tag(true)
                Text("Wait for the Screen").tag(false)
            }
            .feel(.selection, trigger: backgroundCPU)
            .contentRow()
            .accessibilityIdentifier("model.background")
            Text(backgroundCPU
                 ? "The CPU model you select reads the episode on the processor while the \(Diagnostics.deviceName) is locked or another app is open."
                 : "PodSkipper Reader’s cuts are used meanwhile, and \(choice == .apple ? "Apple Intelligence" : "your chosen model") reads the episode when PodSkipper is next on screen.")
                .font(.subheadline).foregroundStyle(.quiet)
                .fixedSize(horizontal: false, vertical: true).contentRow()
        }
        Text(FinderRouting.plan(FinderRouting.current(choice: choice)).summary)
            .font(.subheadline.weight(.medium))
            .fixedSize(horizontal: false, vertical: true).contentRow()
            .accessibilityIdentifier("model.routing.summary")
        Text("Transcription downloads a separate speech model the first time it is needed. Use Wi-Fi for the initial download.")
            .font(.subheadline).foregroundStyle(.quiet)
            .fixedSize(horizontal: false, vertical: true).contentRow()
    }

    @ViewBuilder
    private var readerSection: some View {
        SectionHeader("PodSkipper Reader")
        Label(SentenceTagger.isBundled ? "Ad reader ready" : "Ad reader missing from this build",
              systemImage: SentenceTagger.isBundled ? "checkmark.circle" : "exclamationmark.triangle")
            .font(.body).foregroundStyle(SentenceTagger.isBundled ? .green : .orange).contentRow()
        NeuralReaderRow()
        NavigationLink { ReaderLearningView() } label: {
            Label("Learned on This \(Diagnostics.deviceName)", systemImage: "brain")
        }
        .contentRow()
        .accessibilityIdentifier("readerLearning.link")
    }

    @ViewBuilder
    private var modelsSection: some View {
        SectionHeader("Models")
        NavigationLink(value: AdFinderRoute.models) {
            ModelLibrarySettingsLabel(title: "Models and Tests", detail: modelsDetail)
        }
        .contentRow()
        .accessibilityIdentifier("adFinder.models")
    }

    /// The model the chosen finder needs and whether it is here: its library's row used to say so on this page.
    private var modelsDetail: String {
        let cpu = CPUReading.model(id: cpuChosenID) ?? CPUReading.selected
        let cpuLine = cpu.name + (cpuCopy.state(of: cpu) == .ready ? " · Ready" : " · Not downloaded")
        let onScreen: String? = switch choice {
        case .coreAI: coreAILibrary.isReady ? (coreAILibrary.selectedEntry?.name ?? "Model") + " · Ready" : "Core AI: choose and download a model"
        case .model: modelStore.isReady ? modelStore.selected.name + " · Ready" : "MLX: choose and download a model"
        case .cpu: cpuLine
        case .apple, .reader: nil
        }
        let offScreen = needsScreen && backgroundCPU && !Diagnostics.isMac ? "When locked: " + cpuLine : nil
        let lines = [onScreen, offScreen].compactMap { $0 }
        return lines.isEmpty ? "Download, import and compare ad finders." : lines.joined(separator: "\n")
    }
}

/// Settings › Ad Skipping › Ad Finder › Models and Tests: the three libraries, the drive they can come from, and the tests.
struct ModelsAndTestsView: View {
    @State private var coreAILibrary = CoreAIModelLibrary.shared
    @State private var modelStore = ModelStore.shared
    @State private var cpuCopy = CPUModelCopy.shared
    @AppStorage(CPUReading.selectionKey) private var cpuChosenID = CPUReading.qwen35_4B_q4.id

    var body: some View {
        let cpu = CPUReading.model(id: cpuChosenID) ?? CPUReading.selected
        List {
            SectionHeader("Tests")
            NavigationLink { ModelComparisonView() } label: {
                Label("Compare Models", systemImage: "chart.bar.xaxis")
            }
            .contentRow()
            .accessibilityIdentifier("model.compare")
            NavigationLink { PodTestPage() } label: {
                Label("The PodSkipper Test", systemImage: "checklist")
            }
            .contentRow()
            .accessibilityIdentifier("podtest.open")
            SectionHeader("Models")
            NavigationLink { LocalModelView(mode: .coreAI) } label: {
                ModelLibrarySettingsLabel(title: "Core AI Model Library", detail: coreAILibrary.isReady
                    ? (coreAILibrary.selectedEntry?.name ?? "Model") + " · Ready" : "Choose and download")
            }
            .contentRow()
            .accessibilityIdentifier("model.library.coreAI")
            NavigationLink { LocalModelView(mode: .mlx) } label: { LocalModelSettingsLabel() }
                .contentRow()
                .accessibilityIdentifier("model.library.mlx")
            NavigationLink { LocalModelView(mode: .cpu) } label: {
                ModelLibrarySettingsLabel(title: "CPU Model Library",
                                          detail: cpu.name + (cpuCopy.state(of: cpu) == .ready ? " · Ready" : " · Not downloaded"))
            }
            .contentRow()
            .accessibilityIdentifier("model.library.cpu")
            NavigationLink { ExternalModelLibraryView() } label: {
                Label("External Drive", systemImage: "externaldrive")
            }
            .contentRow()
            .accessibilityIdentifier("model.externalDrive")
            BottomClearance()
        }
        .listStyle(.plain)
        .environment(\.pageTitle, "Models and Tests")
        .navigationTitle("Models and Tests")
        .watchName("Models and Tests")
        .navigationBarTitleDisplayMode(.inline)
        .amoledScreen()
        .task { coreAILibrary.load(); modelStore.refreshState() }
    }
}

/// The PodSkipper Test on a page of its own; the same section is at the top of Compare Models.
private struct PodTestPage: View {
    var body: some View {
        List {
            PodTestSection()
            BottomClearance()
        }
        .listStyle(.plain)
        // The section's own heading says the same; it shows only where the page is called something else.
        .environment(\.pageTitle, "The PodSkipper Test")
        .navigationTitle("The PodSkipper Test")
        .watchName("The PodSkipper Test")
        .navigationBarTitleDisplayMode(.inline)
        .amoledScreen()
    }
}
