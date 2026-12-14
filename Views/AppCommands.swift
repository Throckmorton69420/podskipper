import SwiftUI

/// Pass 89: the iPad's menu bar and a hardware keyboard's shortcuts, after
/// Apple Podcasts on iPad. Its 27.3 strings carry a Controls menu (play,
/// playback speed, volume), Find and Refresh; it has key commands throughout.
/// Hold ⌘ on an iPad keyboard to see these listed; on iPhone a keyboard's
/// shortcuts work the same way.
///
/// Volume is left out: an app can't set the system volume, and a second,
/// in-app volume under the system's would be a trap.
struct PodSkipperCommands: Commands {
    let settings: AppSettings

    var body: some Commands {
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
            Button("Settings…") { AppRouter.shared.requestedTab = "settings" }
                .keyboardShortcut(",", modifiers: .command)
        }
    }
}

/// The Controls menu's items: a view of their own so they follow what is
/// playing (Play or Pause, the skip lengths from Settings, the speed ticked).
private struct ControlsMenuItems: View {
    let settings: AppSettings
    @State private var player = PlayerEngine.shared

    var body: some View {
        let loaded = player.currentEpisode != nil
        Button(player.isPlaying ? "Pause" : "Play") { player.togglePlayPause() }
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
        Divider()
        Button("Show Now Playing") { AppRouter.shared.nowPlayingRequests += 1 }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(!loaded)
    }
}
