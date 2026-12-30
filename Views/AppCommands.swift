import SwiftUI

/// Pass 89: the iPad's menu bar and a hardware keyboard's shortcuts, after
/// Apple Podcasts on iPad. Its 27.3 strings carry a Controls menu (play,
/// playback speed, volume), Find and Refresh; it has key commands throughout.
/// Hold ⌘ on an iPad keyboard to see these listed; on iPhone a keyboard's
/// shortcuts work the same way.
///
/// Volume is left out on iPhone and iPad: an app can't set the system volume,
/// and a second, in-app volume under the system's would be a trap. The Mac has
/// one, as Apple Podcasts for Mac does (its player bar's slider, ⌘↑/⌘↓).
struct PodSkipperCommands: Commands {
    let settings: AppSettings

    var body: some Commands {
        #if targetEnvironment(macCatalyst)
        // File › New Station, as Apple Podcasts for Mac has it.
        CommandGroup(replacing: .newItem) {
            Button("New Station") { AppRouter.shared.newStation() }
                .keyboardShortcut("n", modifiers: .command)
        }
        // Not a document app: no Duplicate, Move, Rename… or Export As… (Apple Podcasts for Mac has none).
        CommandGroup(replacing: .saveItem) {}
        CommandGroup(replacing: .importExport) {}
        #endif
        CommandMenu("Controls") {
            ControlsMenuItems(settings: settings)
        }
        // The View menu: where Apple's apps put their Go to items.
        CommandGroup(after: .sidebar) {
            Button("Home") { AppRouter.shared.requestedTab = "home" }
                .keyboardShortcut("1", modifiers: .command)
            Button("New") { AppRouter.shared.requestedTab = "new" }
                .keyboardShortcut("2", modifiers: .command)
            Button("Library") { AppRouter.shared.requestedTab = "library" }
                .keyboardShortcut("3", modifiers: .command)
            Button("Search") { AppRouter.shared.requestedTab = "discover" }
                .keyboardShortcut("4", modifiers: .command)
            Divider()
            // Search with the cursor in the field, as Apple Podcasts' Find
            // item does. Here, not in the Edit menu: iPadOS ignored a group
            // placed by or in place of the text-editing items, so ⌘F did
            // nothing (testPass89KeyboardCommands, first two runs).
            Button("Find") { AppRouter.shared.find() }
                .keyboardShortcut("f", modifiers: .command)
            Button("Refresh") {
                Task { await ProcessingPipeline.shared.refreshAllFeeds() }
            }
            .keyboardShortcut("r", modifiers: .command)
        }
        CommandGroup(replacing: .appSettings) {
            SettingsMenuItem()
        }
    }
}

/// Settings… (⌘,): the Settings page on iPhone and iPad, the Settings window on the Mac.
private struct SettingsMenuItem: View {
    #if targetEnvironment(macCatalyst)
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some View {
        Button("Settings…") {
            #if targetEnvironment(macCatalyst)
            openWindow(id: SettingsWindow.id, value: SettingsWindow.id)
            #else
            AppRouter.shared.requestedTab = "settings"
            #endif
        }
        .keyboardShortcut(",", modifiers: .command)
    }
}

/// The Controls menu's items: a view of their own so they follow what is
/// playing (Play or Pause, the skip lengths from Settings, the speed ticked).
private struct ControlsMenuItems: View {
    let settings: AppSettings
    @State private var player = PlayerEngine.shared

    var body: some View {
        let loaded = player.currentEpisode != nil
        Button(player.showsPause ? "Pause" : "Play") { player.togglePlayPause() }
            // Space, as in Apple's media apps. A text field being typed in
            // keeps its spaces (checked by `testPass89KeyboardCommands`).
            .keyboardShortcut(.space, modifiers: [])
            .disabled(!loaded)
        // Apple's Podcasts shortcut for skipping: Shift-Command-arrow
        // (support.apple.com, "Keyboard shortcuts in Podcasts").
        Button("Skip Back \(Int(settings.seekBackwardSeconds)) Seconds") { player.skipBackward() }
            .keyboardShortcut(.leftArrow, modifiers: [.command, .shift])
            .disabled(!loaded)
        Button("Skip Forward \(Int(settings.seekForwardSeconds)) Seconds") { player.skipForward() }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
            .disabled(!loaded)
        Divider()
        Picker("Playback Speed", selection: Binding(get: { player.playbackRate },
                                                    set: { player.playbackRate = $0 })) {
            ForEach(PlaybackSpeedButton.presets, id: \.self) { rate in
                Text(PlaybackSpeedButton.label(rate)).tag(rate)
            }
        }
        .pickerStyle(.menu)
        #if targetEnvironment(macCatalyst)
        // Apple Podcasts for Mac: Option-Command-Up/Down Arrow changes the speed, Command-Up/Down Arrow the volume.
        Button("Increase Speed") { step(speed: +1) }
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            .disabled(!loaded || player.playbackRate >= (PlaybackSpeedButton.presets.last ?? 3))
        Button("Decrease Speed") { step(speed: -1) }
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            .disabled(!loaded || player.playbackRate <= (PlaybackSpeedButton.presets.first ?? 0.5))
        Divider()
        Button("Volume Up") { player.volume = min(1, player.volume + Self.volumeStep) }
            .keyboardShortcut(.upArrow, modifiers: .command)
            .disabled(player.volume >= 1)
        Button("Volume Down") { player.volume = max(0, player.volume - Self.volumeStep) }
            .keyboardShortcut(.downArrow, modifiers: .command)
            .disabled(player.volume <= 0)
        Divider()
        // On the Mac ⌘L goes to the playing show's page, as in Apple Podcasts for Mac.
        Button("Go to Current Show") { AppRouter.shared.goToCurrentShow() }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(player.currentEpisode?.podcast == nil)
        if AppRouter.shared.nowPlayingShown {
            Button("Hide Now Playing") { AppRouter.shared.hideNowPlayingRequests += 1 }
                .keyboardShortcut(.escape, modifiers: [])
        } else {
            Button("Show Now Playing") { AppRouter.shared.nowPlayingRequests += 1 }
                .disabled(!loaded)
        }
        #else
        Divider()
        Button("Show Now Playing") { AppRouter.shared.nowPlayingRequests += 1 }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(!loaded)
        #endif
    }

    #if targetEnvironment(macCatalyst)
    static let volumeStep = 0.1

    /// The next preset speed up or down from the current one (a speed between presets goes to its neighbour).
    private func step(speed direction: Int) {
        let presets = PlaybackSpeedButton.presets
        let now = player.playbackRate
        let next = direction > 0 ? presets.first { $0 > now + 0.001 } : presets.last { $0 < now - 0.001 }
        if let next { player.playbackRate = next }
    }
    #endif
}
