import SwiftUI
import SwiftData

/// App-wide automatic downloads. Shows follow this unless they say otherwise.
struct AutoDownloadSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Environment(ProcessingPipeline.self) private var pipeline

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                Picker("Automatically Download", selection: $settings.autoDownloadMode) {
                    ForEach(AutoDownloadMode.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .feel(.selection, trigger: settings.autoDownloadMode)
            } footer: {
                Text("Only New downloads episodes released from now on. All Unplayed also downloads ones you haven’t heard.")
            }
            .listRowBackground(Color.white.opacity(0.06))

            // Pass 93, C2: one long paragraph explained four settings at once; each note now sits under its own.
            if settings.autoDownloadMode != AutoDownloadMode.off.rawValue {
                Section {
                    Picker("Limit Downloads", selection: $settings.autoDownloadLimit) {
                        ForEach(AutoDownloadLimit.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .feel(.selection, trigger: settings.autoDownloadLimit)
                } footer: {
                    Text("Older automatic downloads are removed. Episodes you downloaded, starred or added to Up Next stay.")
                }
                .listRowBackground(Color.white.opacity(0.06))

                Section {
                    // Pass 58: Apple Podcasts 27.3's "Use Cellular Data".
                    Toggle("Use Cellular Data", isOn: Binding(get: { !settings.autoDownloadWiFiOnly },
                                                              set: { settings.autoDownloadWiFiOnly = !$0 }))
                    Toggle("Find Ads Right Away", isOn: $settings.autoDownloadFindAds)
                } footer: {
                    Text("With Find Ads Right Away, new episodes are ad-free by the time you press play.")
                }
                .listRowBackground(Color.white.opacity(0.06))
            }

            Section {
                Button("Apply Now", systemImage: "arrow.down.circle") {
                    Haptics.select()
                    Task { await AutoDownload.apply(context: context, settings: settings, pipeline: pipeline) }
                }
            } footer: {
                Text("Downloads also update when your shows refresh. A show can have its own rule in its settings.")
            }
            .listRowBackground(Color.white.opacity(0.06))
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Automatic Download Options")
        .watchName("Automatic Download Options")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One show's rule: follow the default, or its own — plus filters.
struct ShowAutoDownloadView: View {
    @Bindable var podcast: Podcast
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Environment(ProcessingPipeline.self) private var pipeline

    private var modeBinding: Binding<String> {
        Binding(get: { podcast.autoDownloadModeRaw ?? (podcast.autoDownloadNew ? AutoDownloadMode.onlyNew.rawValue : "default") },
                set: { value in
                    podcast.autoDownloadNew = false
                    podcast.autoDownloadModeRaw = value == "default" ? nil : value
                    if value == AutoDownloadMode.onlyNew.rawValue { podcast.autoDownloadSince = .now }
                })
    }

    private var limitBinding: Binding<String> {
        Binding(get: { podcast.autoDownloadLimitRaw ?? "default" },
                set: { podcast.autoDownloadLimitRaw = $0 == "default" ? nil : $0 })
    }

    private var findAdsBinding: Binding<String> {
        Binding(get: { podcast.autoDownloadFindAds.map { $0 ? "on" : "off" } ?? "default" },
                set: { podcast.autoDownloadFindAds = $0 == "default" ? nil : $0 == "on" })
    }

    private var defaultMode: AutoDownloadMode { AutoDownloadMode(rawValue: settings.autoDownloadMode) ?? .off }
    private var defaultLimit: AutoDownloadLimit { AutoDownloadLimit(rawValue: settings.autoDownloadLimit) ?? .recent3 }

    var body: some View {
        List {
            Section {
                Picker("Automatically Download", selection: modeBinding) {
                    Text("Default (\(defaultMode.label))").tag("default")
                    ForEach(AutoDownloadMode.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .feel(.selection, trigger: modeBinding.wrappedValue)
                if podcast.effectiveAutoDownloadMode(settings) != .off {
                    Picker("Limit Downloads", selection: limitBinding) {
                        Text("Default (\(defaultLimit.label))").tag("default")
                        ForEach(AutoDownloadLimit.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .feel(.selection, trigger: limitBinding.wrappedValue)
                    Picker("Find Ads Right Away", selection: findAdsBinding) {
                        Text("Default (\(settings.autoDownloadFindAds ? "On" : "Off"))").tag("default")
                        Text("On").tag("on")
                        Text("Off").tag("off")
                    }
                    .feel(.selection, trigger: findAdsBinding.wrappedValue)
                }
            }
            .listRowBackground(Color.white.opacity(0.06))

            if podcast.effectiveAutoDownloadMode(settings) != .off {
                Section {
                    Picker("Skip Shorter Than", selection: $podcast.autoDownloadMinMinutes) {
                        Text("Don’t Skip").tag(0)
                        Text("5 Minutes").tag(5)
                        Text("10 Minutes").tag(10)
                        Text("20 Minutes").tag(20)
                        Text("30 Minutes").tag(30)
                    }
                    .feel(.selection, trigger: podcast.autoDownloadMinMinutes)
                    TextField("Skip titles containing (comma-separated)", text: $podcast.autoDownloadExcludeWords)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Filters")
                } footer: {
                    Text("Keeps trailers, bonus clips and reruns off your \(Diagnostics.deviceName). For example: trailer, rerun, best of.")
                }
                .listRowBackground(Color.white.opacity(0.06))

                Section("Would download now") {
                    let list = (try? AutoDownload.wanted(for: podcast, settings: settings, context: context)) ?? []
                    if list.isEmpty {
                        Text("Nothing matches yet.").foregroundStyle(.secondary)
                    } else {
                        ForEach(list) { episode in
                            HStack {
                                Text(episode.title).lineLimit(1)
                                Spacer()
                                if episode.isDownloaded {
                                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green)
                                }
                            }
                            .font(.subheadline)
                        }
                    }
                }
                .listRowBackground(Color.white.opacity(0.06))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Automatic Downloads")
        .watchName("Automatic Downloads")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            context.saveOrReport()
            Task { await AutoDownload.apply(context: context, settings: settings, pipeline: pipeline) }
        }
    }
}

/// Pass 66: Apple Podcasts 27.3's Video Streaming Options (Settings), with its
/// one switch: whether a video's picture streams over cellular. The sound
/// plays either way; downloads have their own switch in Automatic Download Options.
struct VideoStreamingSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                Toggle("Use Cellular Data", isOn: $settings.videoStreamingOverCellular)
                    .accessibilityIdentifier("videoStreaming.cellular")
            } footer: {
                Text("When this is off, video episodes play their sound and show the picture only on Wi‑Fi.")
            }
            .listRowBackground(Color.white.opacity(0.06))
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Video Streaming Options")
        .watchName("Video Streaming Options")
        .navigationBarTitleDisplayMode(.inline)
    }
}
