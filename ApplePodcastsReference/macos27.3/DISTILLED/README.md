# Apple Podcasts for Mac, macOS 27.3 — distilled reference

**The Mac reference from Pass 89.** Podcasts 1.1.0, build 4027.300.28, minimum macOS 27.3 — the copy in
`/System/Applications/Podcasts.app` on his Mac (macOS 27.3, 26C62). Main binary SHA-256
`a7d3b61915608618a214807a5a356f4b421b1ce1d20375e9af57993accbd765a`.

| File | What it is |
|---|---|
| `Info.plist.json` | The app's Info.plist. |
| `../ios27.3/DISTILLED/en-strings.tsv` | Its strings: the Mac app's `Localizable.loctable` and the shared PodcastsUI framework's are the same 2,186 rows as iOS 27.3. |

## How it is built

- **Mac Catalyst** (`vtool`: platform MACCATALYST, minos 27.3), **Mac idiom** (`UIDeviceFamily` [6], "Optimize for Mac"),
  UIKit from `/System/iOSSupport`; several windows (`UIApplicationSupportsMultipleScenes` true).
- Extensions: widget, notification, Spotlight index, storage.
- Mac-only strings (keys ending `_MAC`/`MAC_`): the Settings window's labelled rows ("Library:", "Downloads:", "Continuous
  Playback:", "Episode Display:", "Headphone Controls:", "Skip Buttons:"), "Click the Follow button…", "on this Mac",
  menu items Find, Refresh ("Refreshing…"), Hide Played Episodes On/Off, a speed item ("%@×"), a Library menu, Close Window.

## Layout and commands (Apple's Podcasts User Guide for Mac, version 1.1.0 / macOS 27)

Computer use is blocked by policy for the Podcasts app, so the runtime layout comes from Apple's guide
(support.apple.com/guide/podcasts, "Get started", "Play podcasts", "Change settings", "Keyboard shortcuts"):

- **Window:** sidebar with Search, Home, New, then the library; followed shows are reachable from the sidebar. Pointing at a
  show or episode shows a Play button.
- **Player bar:** artwork, Playback Speed (Faster, Slower, presets), Skip Back 15 s, Play/Pause, Skip Forward 30 s, Sleep
  Timer (presets, "When episode ends"), progress handle, View Transcript, Playing Next (with chapters), AirPlay, Volume; a
  More button appears when the pointer is over the controls. Now Playing has the controls at the lower left and the
  transcript on the right.
- **Settings** (Podcasts > Settings, ⌘,): **General** — Sync Library, Download When Saving, Remove Played Downloads,
  Automatically Download; **Playback** — Continuous Playback (continue / stop when an episode ends), Skip Buttons (10–60 s),
  Headphone Controls (Next/Previous or Forward/Back); **Advanced** — Hide Played Episodes, Show Siri Suggestions.
- **Shortcuts:** ⌘, Settings · ⌘N New Station · ⌘W Close · ⌘M Minimize · ⌘R Refresh · ⌘F Search · ⌘L Go to Current Show ·
  Space Play/Pause · ⇧⌘→ / ⇧⌘← Skip Forward/Back · ⌘↑ / ⌘↓ Volume · ⌥⌘↑ / ⌥⌘↓ Speed · ⌘Q, ⌘H, ⌥⌘H as standard.

Reproduce Apple's behaviour in PodSkipper's own code. Never copy Apple's code or assets.
