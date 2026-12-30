import SwiftUI
import SwiftData
import UIKit
import AVKit
import MediaPlayer

// MARK: - Mini player
//
// Placed by the system via .tabViewBottomAccessory, which puts it above the
// tab bar and gives it glass automatically. The old hand-rolled version sat
// on top of the tab bar and blocked it.

struct MiniPlayer: View {
    var onTap: () -> Void
    @State private var player = PlayerEngine.shared
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    @Environment(\.modelContext) private var context
    /// What would play if you pressed go. Resolved once when the bar appears
    /// rather than on every render, because it is a fetch.
    @State private var upNext: Episode?

    /// Never empty, and never useless.
    ///
    /// It started as a permanent "Nothing playing" bar. Returning nothing
    /// from here instead left the system's glass capsule on screen with
    /// nothing in it, which is worse — the accessory's height is reserved by
    /// the container, not by its content. So when nothing is loaded it offers
    /// the next thing in the queue, which is the only useful thing a player
    /// with nothing playing can say.
    var body: some View {
        Group {
            if let episode = player.currentEpisode {
                #if targetEnvironment(macCatalyst)
                MacPlayerBar(episode: episode, onTap: onTap)
                #else
                content(for: episode)
                #endif
            } else if let next = upNext {
                idle(next: next)
            } else {
                HStack(spacing: 8) {
                    // Pass 58: secondary, not tertiary — tertiary on the glass
                    // failed the accessibility audit's contrast check.
                    Image(systemName: "waveform").font(.footnote).foregroundStyle(.quiet)
                        .accessibilityHidden(true)
                    Text("Nothing playing").font(.footnote).foregroundStyle(.quiet)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
            }
        }
        .legibleOnTint()
        // The bar's height is the system's: its words stop growing where they still fit, and holding the bar shows them
        // large, as Apple's bars do at the largest text sizes (Pass 93).
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityShowsLargeContentViewer {
            Label((player.currentEpisode ?? upNext)?.title ?? "Nothing playing", systemImage: "play.fill")
        }
        .task(id: player.currentEpisode?.guid) {
            guard player.currentEpisode == nil else { upNext = nil; return }
            upNext = NextUpProvider.next(in: context)
        }
    }

    /// Nothing loaded, but something ready to go.
    private func idle(next: Episode) -> some View {
        HStack(spacing: 10) {
            Artwork(url: next.artworkURL ?? next.podcast?.artworkURL, size: Metrics.artMiniLarge)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(next.title).font(.system(size: UIScale.pt(15), weight: .semibold)).lineLimit(1)
                if placement != .inline {
                    Text("Up Next").font(.footnote).foregroundStyle(.quiet)
                }
            }

            Spacer(minLength: 0)

            Button {
                player.load(next)
            } label: {
                Image(systemName: "play.fill")
                    .font(.body)
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(next.title)")
        }
        .padding(.horizontal, 14)
        .background(Color.black.opacity(0.001))   // the whole bar takes the tap on iOS 27.3 (see content(for:))
        .contentShape(Rectangle())
        .onTapGesture { player.load(next) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("MiniPlayer")
    }

    /// The bar itself.
    ///
    /// Rebuilt after actually looking at it on a device. The previous version
    /// was sized for a box that does not exist: `tabViewBottomAccessory` gives
    /// its content a fixed, fairly short height that the container decides, and
    /// a 44pt cover plus 44pt controls plus a progress line on its own row does
    /// not fit in it. The cover was clipped away entirely and the 17pt title
    /// filled what was left.
    ///
    /// So: 38pt cover, 36pt controls, 15pt title, and the progress line back
    /// under the content but only 2pt tall with 4pt of clearance — enough to
    /// read, small enough to fit. The rule still has its own line rather than
    /// being painted across the artwork, which was the original complaint.
    private func content(for episode: Episode) -> some View {
        // The collapsed pill is a different design, not a squeezed version of
        // the expanded bar.
        //
        // Reported as "so tiny it's hard to see anything there", and it was:
        // the same 15pt title and the same 38pt cover were being asked to live
        // in a pill about a third of the width, with the artwork taking most of
        // it. Collapsed, the cover goes — it is the least informative thing
        // there, because whatever is playing you already know what show it is —
        // the title gets the whole width, and the play button stays full size
        // because it is the only control left.
        let inline = placement == .inline

        return VStack(spacing: 3) {
            HStack(spacing: inline ? 8 : 10) {
                // The cover in both placements, the way Apple Podcasts does
                // it — smaller when collapsed beside the tab bar. It was left
                // out of the collapsed pill to give the title room, and was
                // reported missing.
                Artwork(url: episode.artworkURL ?? episode.podcast?.artworkURL,
                        size: inline ? UIScale.pt(28) : Metrics.artMiniLarge)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 0) {
                    // Scrolls itself when the title is too long. Apple does not
                    // do this — there is no marquee anywhere in its app — but
                    // it was asked for, and this version waits two seconds at
                    // each end and honours Reduce Motion.
                    Marquee(text: episode.title,
                            font: .system(size: UIScale.pt(inline ? 13 : 15)),
                            weight: .semibold,
                            moving: player.isPlaying)
                    if inline {
                        Text(episode.publishedAt, format: .dateTime.month(.abbreviated).day())
                            .font(.system(size: UIScale.pt(11)))
                            .foregroundStyle(.quiet)
                            .lineLimit(1)
                    } else {
                        MiniSubtitle(published: episode.publishedAt)
                    }
                }
                // One item to VoiceOver, which opens the player. The scrolling title was one of its own, 17 points high and
                // reaching under the buttons (Pass 93, the accessibility audit on every page).
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens the player")
                .accessibilityAction { onTap() }

                Spacer(minLength: 4)

                if !inline {
                    transportButton("gobackward.15", label: "Skip back", size: 15)
                        { player.skipBackward(); Haptics.select() }
                }

                Button {
                    player.togglePlayPause()
                    Haptics.select()
                } label: {
                    Image(systemName: player.showsPause ? "pause.fill" : "play.fill")
                        .font(.system(size: UIScale.pt(19)))
                        // Pass 58: 44 points, as the skip buttons beside it
                        // (accessibility audit: 36 was too small a target).
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.showsPause ? "Pause" : "Play")

                // Only where there is room. In the inline placement the
                // accessory is a narrow pill beside the tab bar and a third
                // control crowds the title out of it.
                if !inline {
                    transportButton("goforward.30", label: "Skip forward", size: 15)
                        { player.skipForward(); Haptics.select() }
                }
            }
            .padding(.horizontal, inline ? 10 : 12)

            if !inline { ProgressLine() }
        }
        .padding(.vertical, 4)
        // Pass 89e (iOS 27.3): an invisible but drawn backing, so the empty space in the bar — the gap between the
        // title and Skip back, its middle — opens the player too. In the tab bar's accessory on 27.3 only drawn views
        // took the tap; `contentShape` alone left that gap dead (testPass89eMiniPlayerOpensPlayer: a tap there did
        // nothing; it opened the player on 27.2).
        .background(Color.black.opacity(0.001))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        // The whole bar is one tap target that opens the player, so it is one
        // element to VoiceOver and one element to find in a test. Without an
        // identifier the screenshot run had nothing to tap and never reached
        // the full player at all.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("MiniPlayer")
        .accessibilityLabel(episode.title)
    }

    private func transportButton(_ symbol: String,
                                 label: String,
                                 size: CGFloat,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                // 44 square. The old 34 was under Apple's minimum touch target
                // and these are controls people reach for without looking.
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// A rule showing how far through you are.
    ///
    /// It used to be an overlay on the row, which meant it was drawn across the
    /// bottom of the artwork and the bottom of the title. It now has its own
    /// line under the content, and a faint track behind it so the bar reads as
    /// a proportion rather than as a stray mark.
    ///
    /// Its own `View`, along with `MiniSubtitle`, for the reason set out on
    /// `ScrubberBlock`: these two are the only things in the mini player that
    /// read the playhead, and read from `MiniPlayer`'s body they rebuilt the
    /// whole bar — artwork, marquee, three buttons — five times a second, on
    /// every screen in the app, including while a list was being scrolled.
    private struct ProgressLine: View {
        @State private var player = PlayerEngine.shared

        var body: some View {
            GeometryReader { proxy in
                let fraction = player.duration > 0
                    ? min(1, max(0, player.currentTime / player.duration))
                    : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule()
                        .fill(Theme.accentHot)
                        .frame(width: max(0, proxy.size.width * fraction))
                }
                .frame(height: 2)
            }
            .frame(height: 2)
            .padding(.horizontal, 12)
            .allowsHitTesting(false)
        }
    }

    private struct MiniSubtitle: View {
        /// The release date leads the line, as it does in Apple Podcasts.
        let published: Date
        @State private var player = PlayerEngine.shared

        var body: some View {
            Text(text)
                .font(.system(size: UIScale.pt(12)))
                .foregroundStyle(tint)
                .lineLimit(1)
        }

        private var text: String {
            if player.isWaitingForConnection { return "No connection" }   // the longer words of the player don't fit here
            if let skip = player.lastSkip {
                return "Skipped \(Int(skip.seconds))s\(skip.sponsor.isEmpty ? "" : " · \(skip.sponsor)")"
            }
            if player.smartSpeedSavedSeconds > 1 {
                return "Smart Speed saved \(Int(player.smartSpeedSavedSeconds))s"
            }
            let date = published.formatted(.dateTime.month(.abbreviated).day())
            return date + " · " + formatDuration(max(0, player.duration - player.currentTime)) + " left"
        }

        private var tint: AnyShapeStyle {
            if player.lastSkip != nil { return AnyShapeStyle(.green) }
            if player.smartSpeedSavedSeconds > 1 { return AnyShapeStyle(Theme.accentWarm) }
            return AnyShapeStyle(.quiet)
        }
    }
}

#if targetEnvironment(macCatalyst)
extension MiniPlayer {
    /// Pass 89: the Mac's player bar, as Apple Podcasts for Mac's — playback speed, skip back, play, skip forward and
    /// the sleep timer; the episode and how far through it; then the transcript, Playing Next, AirPlay and volume.
    /// A narrower window drops the right-hand group first, then the speed and sleep timer. The episode opens Now
    /// Playing; the Transcript and Playing Next buttons open it with that panel.
    fileprivate struct MacPlayerBar: View {
        let episode: Episode
        let onTap: () -> Void
        @State private var player = PlayerEngine.shared

        var body: some View {
            ViewThatFits(in: .horizontal) {
                row(full: true, extras: true)
                row(full: true, extras: false)
                row(full: false, extras: false)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("MiniPlayer")
        }

        private func row(full: Bool, extras: Bool) -> some View {
            HStack(spacing: 4) {
                if full { speedMenu }
                button("gobackward.15", label: "Skip back") { player.skipBackward() }
                Button {
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.showsPause ? "pause.fill" : "play.fill")
                        .font(.system(size: 18))
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.showsPause ? "Pause" : "Play")
                button("goforward.30", label: "Skip forward") { player.skipForward() }
                if full {
                    SleepTimerButton(options: [5, 10, 15, 30, 45, 60])
                        .scaleEffect(0.8)
                        .frame(width: 42, height: 36)
                }
                // An ideal width, or ViewThatFits measures the whole title on one line and every wider row
                // "doesn't fit" (a 1024-point window showed only the narrow row).
                episodeArea
                    .frame(minWidth: 200, idealWidth: 200, maxWidth: .infinity)
                    .padding(.horizontal, 6)
                if extras {
                    button("quote.bubble", label: "Transcript") { open(.transcript) }
                    button("list.bullet", label: "Playing Next") { open(.playingNext) }
                    RoutePickerButton(size: 30)
                        .frame(width: 34, height: 34)
                        .accessibilityLabel("AirPlay")
                    volume
                }
            }
        }

        /// The episode and how far through it: the part of the bar that opens Now Playing.
        private var episodeArea: some View {
            VStack(spacing: 3) {
                HStack(spacing: 8) {
                    Artwork(url: episode.artworkURL ?? episode.podcast?.artworkURL, size: 30)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(episode.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        MiniSubtitle(published: episode.publishedAt)
                    }
                    Spacer(minLength: 0)
                }
                ProgressLine()
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(episode.title)
            .accessibilityHint("Opens Now Playing")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
        }

        private var speedMenu: some View {
            Menu {
                Section("Playback Speed") {
                    ForEach(PlaybackSpeedButton.presets, id: \.self) { rate in
                        Button {
                            player.playbackRate = rate
                        } label: {
                            if abs(player.playbackRate - rate) < 0.001 {
                                Label(PlaybackSpeedButton.label(rate), systemImage: "checkmark")
                            } else {
                                Text(PlaybackSpeedButton.label(rate))
                            }
                        }
                    }
                }
            } label: {
                Text(PlaybackSpeedButton.label(player.playbackRate))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(abs(player.playbackRate - 1) < 0.001 ? AnyShapeStyle(.quiet) : AnyShapeStyle(Theme.accentHot))
                    .frame(minWidth: 38, minHeight: 36)
                    .contentShape(Rectangle())
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Playback Speed")
            .accessibilityValue(PlaybackSpeedButton.label(player.playbackRate))
        }

        /// PodSkipper's own volume, as the Mac app's bar has; the Mac's stays the menu bar's.
        private var volume: some View {
            HStack(spacing: 4) {
                Image(systemName: player.volume <= 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.quiet)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                Slider(value: Binding(get: { player.volume }, set: { player.volume = $0 }), in: 0...1)
                    .frame(width: 84)
                    .accessibilityLabel("Volume")
                    .accessibilityValue("\(Int((player.volume * 100).rounded())) percent")
            }
        }

        private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 14))
                    .frame(width: 34, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        }

        private func open(_ panel: AppRouter.NowPlayingPanel) {
            AppRouter.shared.nowPlayingPanel = panel
            onTap()
        }
    }
}
#endif

// MARK: - Full player

/// Taps anywhere on the player page, so the timeline label closes on any tap
/// (his 24 Sep report) — not only on itself.
@MainActor @Observable
final class SegmentTagDismiss {
    static let shared = SegmentTagDismiss()
    private(set) var taps = 0
    func tap() { taps &+= 1 }
}

struct PlayerView: View {
    @State private var player = PlayerEngine.shared
    @Environment(\.dynamicTypeSize) private var actionTextSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(ProcessingPipeline.self) private var pipeline
    @Environment(\.dismiss) private var dismiss

    /// One sheet modifier, one enum.
    ///
    /// There were two `.sheet(isPresented:)` on this view, which is this
    /// project's oldest trap: the second one silently never presents. Chapters
    /// has almost certainly never opened from here.
    private enum PlayerSheet: Identifiable {
        case effects
        case chapters
        /// With a cut to open on arrival ("That was an ad").
        case skipReport(focus: PersistentIdentifier?)
        case bookmarks
        case clip(around: Double)
        case share(String)
        case youtube(YouTubeVideo, start: Double, wasPlaying: Bool)
        /// Pass 46: Apple's Playing Next — the queue, and what plays after it.
        case playingNext

        var id: String {
            switch self {
            case .playingNext:  return "playingNext"
            case .youtube(let video, _, _): return "yt-\(video.id)"
            case .effects:      return "effects"
            case .chapters:     return "chapters"
            case .skipReport:   return "report"
            case .clip:         return "clip"
            case .bookmarks:    return "bookmarks"
            case .share(let s): return "share-\(s)"
            }
        }
    }

    @State private var activeSheet: PlayerSheet?
    /// Sheets opened from a button grow out of that button.
    @Namespace private var sheetSource
    @State private var showBookmarkNote = false
    @State private var bookmarkNote = ""
    @State private var bookmarkAt: Double = 0
    @State private var showTranscript = false
    /// Pass 51: while you read back through the transcript (or search it)
    /// it takes the player's page, as Apple's does, and the controls shrink
    /// to one row.
    @State private var transcriptReading = false
    @State private var pictureInPicture = false
    @State private var fullScreenVideo = false

    private let sleepOptions = [5, 10, 15, 30, 45, 60]

    var body: some View {
        // The GeometryReader is outermost, and the backdrop is a background
        // rather than a sibling in a ZStack.
        //
        // As a ZStack sibling the backdrop ignored the safe area, which sized
        // the stack to the whole display — so inside a sheet the reader
        // measured the screen, laid out for the screen, and iPad clipped the
        // overflow. The entire bottom row of controls, AirPlay included, was
        // simply not on screen.
        GeometryReader { geo in
            let inlineVideo = player.hasVideo && player.prefersVideo && !showTranscript
            // Pass 89 (Apple Podcasts on iPad): a wide iPad window puts the
            // cover (or transcript) beside the controls instead of using
            // the phone's landscape layout, which shrank the cover to a
            // 240-pt strip above a scrolling column. The video too (the Mac,
            // Pass 89): full width, a 1024 × 768 window's video was 576 pt
            // tall and play and pause were below the bottom edge.
            // Pass 93: a phone on its side as well. Its cover sat across the top and play, pause and skip were below the
            // bottom edge. A video keeps the full width there.
            let onItsSide = geo.size.height < 500 && geo.size.width >= 560 && !inlineVideo
            let wide = !actionTextSize.isAccessibilitySize && geo.size.width > geo.size.height
                && (onItsSide || (sizeClass == .regular && geo.size.width >= 820))
            VStack(spacing: 0) {
                topBar
                if wide {
                    let left = (geo.size.width * (onItsSide ? 0.44 : 0.54)).rounded()
                    HStack(spacing: 0) {
                        stage(artSize: min(560, left - (onItsSide ? 48 : 88), geo.size.height - (onItsSide ? 90 : 150)), width: left - 48, inset: true)
                            .overlay(alignment: .bottom) {
                                if !(player.hasVideo && player.prefersVideo && player.videoSync.problem != nil) {
                                    SkipNotice(onNotAnAd: markNotAnAd).padding(.bottom, 8)
                                }
                            }
                            .frame(width: left)
                            .frame(maxHeight: .infinity)
                        ScrollView {
                            playbackControls
                                .frame(minHeight: geo.size.height - 90)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxWidth: .infinity)
                    }
                    // Without this the name replaced those of everything inside it.
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("player.wide")
                } else if actionTextSize.isAccessibilitySize || geo.size.width > geo.size.height || inlineVideo {
                    ScrollView {
                        VStack(spacing: 8) {
                            playerStage(in: geo.size)
                                .frame(
                                    width: geo.size.width,
                                    height: inlineVideo
                                        ? geo.size.width * 9 / 16
                                        : min(240, max(140, geo.size.height * 0.35))
                                )
                            playbackControls
                        }
                    }
                    .accessibilityIdentifier("player.scroll")
                } else {
                    // The artwork gives way before playback controls do.
                    let reading = showTranscript && transcriptReading
                    playerStage(in: geo.size)
                        // Reading: the transcript takes every point the
                        // one-row controls leave.
                        .frame(maxHeight: reading ? .infinity : nil)
                        .layoutPriority(reading ? 2 : 0.5)
                    if !reading { Spacer(minLength: 4) }
                    if reading {
                        TranscriptReadingBar()
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                            .transition(.slideIn(.bottom))
                    } else {
                        playbackControls.layoutPriority(1)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            // For the UI test: the area the page has to fit inside.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("PlayerPage")
        }
        // The keyboard covers the controls instead of squeezing the page.
        // Typing in the transcript's search box shrank everything above the
        // keyboard until the transcript itself — what was being searched —
        // had no height left and vanished.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // Pass 58: secondary text bright enough on the ambient colour.
        .legibleOnTint()
        // A tap anywhere on the page closes the timeline label (pass 20).
        .simultaneousGesture(TapGesture().onEnded { SegmentTagDismiss.shared.tap() })
        .background { background }
        // On iPad a sheet is otherwise a small fixed-size card. Pass 89
        // (Apple Podcasts on iPad): Now Playing takes the whole window, as
        // Apple's does, rather than a page-sized card over the sidebar.
        // A phone keeps the system's page sizing (the sheet is the whole
        // screen there anyway).
        .presentationSizing(PlayerSheetSizing(wholeWindow: UIDevice.current.userInterfaceIdiom == .pad))
        .presentationDetents([.large])
        .fullScreenCover(isPresented: $fullScreenVideo) {
            FullScreenVideo(pictureInPictureActive: $pictureInPicture)
        }
        .sheet(item: $activeSheet) { which in
            switch which {
            case .effects:
                // As high as it goes while staying glass (5 Oct: 0.86 was "way
                // too low"; 0.97 stopped ~20 pt short and half covered the
                // player's corner buttons). Only the system's full-height
                // .large detent turns a sheet opaque, so the tall detent is
                // the full height less a point (pass 30); the corner buttons
                // fade while it is up.
                NavigationStack { EffectsView().amoledScreen() }
                    .glassSheet(detents: [.medium, .custom(TallGlassDetent.self)], interaction: .automatic)
                    .navigationTransition(.zoom(sourceID: "audio", in: sheetSource))
            case .chapters:
                if let episode = player.currentEpisode {
                    NavigationStack { ChapterListView(episode: episode) }
                        .glassSheet()
                }
            case .skipReport(let focus):
                if let episode = player.currentEpisode {
                    NavigationStack { SkipReportView(episode: episode, focus: focus) }
                        .glassSheet()
                }
            case .clip(let around):
                if let episode = player.currentEpisode {
                    NavigationStack { ClipShareView(episode: episode, around: around) }
                        .glassSheet()
                }
            case .bookmarks:
                if let episode = player.currentEpisode {
                    NavigationStack { EpisodeBookmarksView(episode: episode) }
                        .glassSheet()
                        .navigationTransition(.zoom(sourceID: "bookmarks", in: sheetSource))
                }
            case .playingNext:
                NavigationStack { PlayingNextView() }
                    .glassSheet()
                    .navigationTransition(.zoom(sourceID: "playingNext", in: sheetSource))
            case .share(let text):
                ShareSheet(text: text)
            case .youtube(let video, let start, let wasPlaying):
                if let episode = player.currentEpisode {
                    YouTubeWatchView(episode: episode, video: video, startAt: start) { videoTime, resume in
                        // Back to the ad-free audio at the same moment.
                        if let videoTime {
                            player.seek(to: YouTubeLink.audioTime(fromVideo: videoTime,
                                                                  insertedAds: Self.insertedAds(episode)))
                        }
                        // Not when the video went on to another app: two
                        // things talking at once.
                        if wasPlaying && resume { player.play() }
                    }
                }
            }
        }
        .alert("Bookmark", isPresented: $showBookmarkNote) {
            TextField("What was this?", text: $bookmarkNote)
            Button("Save") { saveBookmark(note: bookmarkNote) }
            Button("Cancel", role: .cancel) { bookmarkNote = "" }
        } message: {
            Text("Saved at \(formatDuration(bookmarkAt)).")
        }
        // Pass 89: opened from the Mac player bar's Transcript or Playing Next button.
        .onAppear {
            switch AppRouter.shared.nowPlayingPanel {
            case .transcript: showTranscript = true
            case .playingNext: activeSheet = .playingNext
            case nil: break
            }
            AppRouter.shared.nowPlayingPanel = nil
        }
    }

    private func playerStage(in size: CGSize) -> some View {
        stage(artSize: artworkSize(in: size), width: size.width)
            .overlay(alignment: .bottom) {
                // Not over the video problem's Retry / Listen to Audio.
                if !(player.hasVideo && player.prefersVideo && player.videoSync.problem != nil) {
                    SkipNotice(onNotAnAd: markNotAnAd).padding(.bottom, 8)
                }
            }
    }

    /// Pass 46: Apple Podcasts 27.2's order (its iOS 27 user guide and
    /// Now Playing screenshot): the title with ⋯ beside it, the timeline,
    /// speed · back · play · forward · sleep timer, the volume, and
    /// Transcript · AirPlay · Playing Next along the bottom. PodSkipper's own
    /// rows keep their places: Find Ads and the skip switches under the
    /// timeline, Speed and Audio beside the transcript.
    private var playbackControls: some View {
        VStack(spacing: 12) {
            titleBlock
            ScrubberBlock(onThatWasAnAd: thatWasAnAd, onShareClip: shareClip)
            skipRow
            transport
            VolumeRow()
            actionBar
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 16)
        .readableWidth(560)
    }

    /// Always-present handle and close button. With the transcript open the
    /// scroll view swallows a downward drag, so there has to be a control
    /// that doesn't depend on finding a dead spot.
    /// The grabber, and PodSkipper's Video/Audio switch or YouTube link.
    /// Pass 46: Apple's player has no corner buttons — a grabber at the top
    /// and ⋯ with the title. The grabber is a button here ("Close player"),
    /// because the transcript's scroll view can take the drag down.
    private var topBar: some View {
        VStack(spacing: 4) {
            Button { dismiss() } label: {
                Capsule().fill(Color.white.opacity(0.32))
                    .frame(width: 40, height: 5)
                    // Pass 58: a 44-point target (accessibility audit) that
                    // still takes 16 points of the layout.
                    .frame(width: 88, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, -14)
            .accessibilityLabel("Close player")
            .accessibilityIdentifier("PlayerClose")
            topAccessory
        }
        // Pass 30: a sheet over the player rises to its full height; the
        // row fades while one is up instead of peeking out from under it.
        .opacity(activeSheet == nil ? 1 : 0)
        .animation(.easeOut(duration: 0.2), value: activeSheet == nil)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 2)
    }

    /// The middle of the top row: the Video/Audio switch for a video episode,
    /// or "Watch on YouTube" when the show's channel has this episode.
    ///
    /// It used to sit above the cover, costing a row of height the controls
    /// needed; here it uses space the top row had spare.
    @ViewBuilder
    private var topAccessory: some View {
        if showTranscript {
            EmptyView()
        } else if player.hasVideo {
            VideoModeToggle(showsProblem: false)
        } else if let episode = player.currentEpisode {
            HStack(spacing: 8) {
                YouTubeWatchButton(episode: episode) { video in watchOnYouTube(video, episode: episode) }
                VideoLimitationButton(guid: episode.guid)
            }
        }
    }

    // MARK: Background
    //
    // Glass refracts what's behind it. Over flat black there is nothing to
    // refract and every control renders as grey — which is why the controls
    // looked dead. This wash gives the glass something to work with.

    private var background: some View {
        ZStack {
            Theme.background
            // Derived from the episode's own artwork rather than a fixed pink
            // wash, so the player reads as belonging to the show you are
            // listening to — and so the glass controls have real colour and
            // texture to refract instead of flat black.
            ArtworkBackdrop(url: player.currentEpisode?.artworkURL
                            ?? player.currentEpisode?.podcast?.artworkURL,
                            variant: .player,
                            // Nothing behind a full-screen sheet is visible,
                            // and the drift is the most expensive thing on
                            // this screen. Freeze it while one is up.
                            // …and while the video is up: it covers the
                            // backdrop's busiest part, and decoding video and
                            // animating a blur at once is the hottest this
                            // screen gets.
                            paused: activeSheet != nil || showBookmarkNote
                                || fullScreenVideo || player.videoOutput != nil
                                || !player.isPlaying)
        }
        .ignoresSafeArea()
    }

    // MARK: Stage — artwork or transcript

    /// How big the cover can be here. Never wider than the screen allows,
    /// never taller than about a third of it, never smaller than 150 —
    /// below that it stops reading as artwork.
    private func artworkSize(in size: CGSize) -> CGFloat {
        let byWidth = size.width - 88
        let byHeight = size.height * 0.34
        // The cap rises with the space. Held at 296 on iPad the cover floated
        // in the middle of a screen with 250pt of nothing above and below it.
        let cap = size.width > 700 ? 460 : Metrics.artPlayer
        return max(150, min(cap, min(byWidth, byHeight)))
    }

    /// The cover, the picture or the transcript: whatever height the top row
    /// and the controls leave, and never more.
    ///
    /// This is the one flexible part of the screen. Before pass 16 the cover
    /// had a size worked out from the screen alone and the picture was a fixed
    /// 16:9 of the full width, so when the controls were tall (a Skip Intro /
    /// Skip Outro row, a loading-error line) the page came out taller than the
    /// sheet and the top of it — the corner buttons — went off screen.
    @ViewBuilder
    private func stage(artSize: CGFloat, width: CGFloat, inset: Bool = false) -> some View {
        if showTranscript {
            LiveTranscript(episode: player.currentEpisode, shareFrom: shareFrom(_:)) { reading in
                withAnimation(.snappy) { transcriptReading = reading }
            }
            .transition(.opacity)
            .onDisappear { transcriptReading = false }
        } else {
            // The picture stays in place under the cover while Audio is
            // chosen (task 06): its layer is already showing the paused
            // frame, so switching to Video is a fade rather than a new layer
            // waiting for its first frame.
            let showing = player.videoOutput != nil
            ZStack {
                if player.hasVideo, player.prefersVideo, let problem = player.videoSync.problem {
                    videoProblem(problem)
                } else if let loaded = player.loadedVideoPlayer {
                    videoStage(loaded, width: width, showing: showing)
                        // Beside the controls (a wide iPad window) the picture has the page's margin; it touched the left edge.
                        .clipShape(RoundedRectangle(cornerRadius: inset ? 12 : 0, style: .continuous))
                        .opacity(showing ? 1 : 0)
                        .allowsHitTesting(showing)
                        .accessibilityHidden(!showing)
                }
                if !showing && !(player.hasVideo && player.prefersVideo && player.videoSync.problem != nil) {
                    // The cover at its preferred size, or smaller if that is
                    // all the room there is. A GeometryReader here is safe:
                    // this is not a List row, and taking all the offered
                    // height is the point.
                    GeometryReader { box in
                        let side = max(96, min(artSize, box.size.height - 16, box.size.width - 88))
                        cover(size: side)
                            .frame(width: box.size.width, height: box.size.height)
                    }
                    .transition(.opacity)
                }
            }
        }
    }

    private func videoProblem(_ message: String) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "video.slash").font(.title)
                Text("Video unavailable").font(.headline)
                Text(message).font(.subheadline).multilineTextAlignment(.center)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { videoRecoveryActions }
                    VStack(spacing: 12) { videoRecoveryActions }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        .accessibilityIdentifier("PlayerVideoProblem")
    }

    @ViewBuilder private var videoRecoveryActions: some View {
        Button("Retry video") { player.retryVideo() }
            .buttonStyle(.bordered).tint(.white).accessibilityIdentifier("PlayerVideoRetry")
        Button("Listen to audio") { player.prefersVideo = false }
            .buttonStyle(.bordered).tint(.white).accessibilityIdentifier("PlayerVideoFallback")
    }

    /// Edge to edge, as Apple Podcasts shows it, and tapping it goes full
    /// screen. The parent gives video its exact 16:9 height and scrolls the
    /// controls below it. Letting this aspect-fit inside a flexible artwork
    /// stage made SwiftUI reduce the picture's width whenever the controls
    /// needed more height.
    private func videoStage(_ output: AVPlayer, width: CGFloat, showing: Bool) -> some View {
        VideoSurface(player: output, pictureInPictureActive: $pictureInPicture)
            .frame(width: width, height: width * 9 / 16)
            .contentShape(Rectangle())
            .onTapGesture {
                Haptics.select()
                fullScreenVideo = true
            }
            .accessibilityIdentifier("PlayerVideo")
            .accessibilityLabel("Video. Double tap for full screen.")
    }

    private func cover(size: CGFloat) -> some View {
        // No drag gesture on the artwork.
        //
        // Scrubbing by dragging across the cover sounded good, but the
        // artwork is the biggest target on the screen and it sits right where
        // you grab to pull the player down — so half the time a dismiss
        // became an accidental thirty-second jump. The scrubber below is the
        // only place that seeks now.
        Artwork(url: player.currentEpisode?.artworkURL
                ?? player.currentEpisode?.podcast?.artworkURL,
                size: size)
            .shadow(color: .black.opacity(0.65), radius: 30, y: 16)
            .scaleEffect(player.isPlaying ? 1.0 : 0.92)
            .motion(.spring(response: 0.45, dampingFraction: 0.78),
                    value: player.isPlaying)
            // As in Apple Podcasts: when the episode has a picture, tapping
            // the cover shows it.
            .onTapGesture {
                guard player.hasVideo, !player.prefersVideo else { return }
                Haptics.select()
                withAnimation(.easeInOut(duration: 0.25)) { player.prefersVideo = true }
            }
            // One accessibility element, so VoiceOver (and the UI test) can
            // find it: a decorative image on its own isn't.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Cover")
            .accessibilityAddTraits(player.hasVideo ? .isButton : [])
            .accessibilityHint(player.hasVideo ? "Shows the video" : "")
            .accessibilityIdentifier("PlayerArtwork")
    }

    // MARK: Title — fixed height so nothing jumps

    private var showAndDate: String {
        guard let episode = player.currentEpisode else { return "" }
        let show = episode.podcast?.title ?? ""
        let date = RelativeDate.release(episode.publishedAt)
        return show.isEmpty ? date : "\(show) · \(date)"
    }

    private var dateLine: String {
        player.currentEpisode.map { RelativeDate.release($0.publishedAt) } ?? ""
    }

    /// Pass 46: as Apple's Now Playing — the date, the title, the show, left
    /// aligned, with ⋯ in a glass circle beside them. The show line speaks
    /// "show · date" (the date above it is not read twice).
    private var titleBlock: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dateLine)
                    .font(.caption).foregroundStyle(.quiet).lineLimit(1)
                    .accessibilityHidden(true)
                Text(player.currentEpisode?.title ?? "Nothing playing")
                    .accessibilityIdentifier("PlayerEpisodeTitle")
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.9)
                    .fixedSize(horizontal: false, vertical: true)
                Text(player.currentEpisode?.podcast?.title ?? "")
                    .font(.subheadline).foregroundStyle(.quiet).lineLimit(1)
                    .accessibilityLabel(showAndDate)
                    .accessibilityIdentifier("PlayerShowAndDate")
                statusLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            moreButton
        }
    }

    /// The chapter, a loading problem, or the streaming note, under the show.
    @ViewBuilder
    private var statusLine: some View {
        if player.isWaitingForConnection {
            Label("Waiting for a connection", systemImage: "wifi.slash")
                .font(.footnote)
                .foregroundStyle(.quiet)
                .lineLimit(actionTextSize.isAccessibilitySize ? 3 : 1)
                .accessibilityIdentifier("WaitingForConnection")
        } else if let chapter = player.currentChapter {
            Button { activeSheet = .chapters } label: {
                HStack(spacing: 4) {
                    Image(systemName: "list.bullet.indent").font(.footnote)
                    Text(chapter.title).font(.footnote).lineLimit(1)
                }
                .foregroundStyle(Theme.accentWarm)
            }
            .buttonStyle(.plain)
        } else if let error = player.loadError {
            Text(error).font(.footnote).foregroundStyle(.orange).lineLimit(actionTextSize.isAccessibilitySize ? 4 : 1)
        } else if player.isStreaming {
            // Task 07: playing before the download is in. The equaliser and
            // repairs can't reach a stream (`StreamEngine`), so it says when
            // they start.
            Label(player.streamCutsDiffer ? "Streaming · different copy, ads not skipped"
                                          : "Streaming · EQ and fixes start once downloaded",
                  systemImage: "antenna.radiowaves.left.and.right")
                .font(.footnote)
                .foregroundStyle(.quiet)
                .lineLimit(1)
                .accessibilityIdentifier("StreamingNote")
        }
    }

    @ViewBuilder
    private var moreButton: some View {
        if let episode = player.currentEpisode {
            Menu {
                moreMenuContent
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: UIScale.pt(15), weight: .semibold))
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("More")
            .accessibilityIdentifier("PlayerMore")
            .id(episode.guid)
        }
    }

    // MARK: Scrubber

    /// One track, not two.
    ///
    /// This was a marker bar with a `Slider` stacked underneath it, which read
    /// as two unrelated progress bars and put a system thumb — drawn at its
    /// natural size in a squeezed row — half off the left edge of the screen.
    /// Everything lives on one track now: what was found, what has played,
    /// and where you are.
    ///
    /// It is a separate `View` type, and that is the important part rather than
    /// a tidiness preference.
    ///
    /// `player.currentTime` changes five times a second. Read from a computed
    /// property of `PlayerView`, that read belongs to *`PlayerView`'s* body, so
    /// the whole screen — title, transport, action bar and, fatally, the
    /// contents of the ⋯ menu — was rebuilt five times a second for as long as
    /// an episode was playing. An open `UIMenu` whose contents are replaced
    /// that often draws the new copy over the old one (the ghosting), never
    /// settles long enough to scroll, and drops taps that land mid-rebuild —
    /// which is why a button had to be pressed two or three times.
    ///
    /// Moving the read into its own `View` confines the invalidation to this
    /// subtree. Nothing else on the screen depends on the playhead.
    private struct ScrubberBlock: View {
        /// The time labels' touch-and-hold menu (task 07).
        let onThatWasAnAd: () -> Void
        let onShareClip: () -> Void
        @State private var player = PlayerEngine.shared
        @State private var scrubbing = false
        @State private var scrubValue: Double = 0

        private var displayTime: Double {
            scrubbing ? scrubValue : player.currentTime
        }

        var body: some View {
            VStack(spacing: 6) {
                SeekBar(episode: player.currentEpisode,
                        current: displayTime,
                        duration: player.duration,
                        jumpOrigin: player.jumpOrigin,
                        scrubbing: $scrubbing,
                        onScrub: { scrubValue = $0 },
                        onCommit: { player.seek(to: $0) })

                HStack {
                    Text(formatDuration(displayTime))
                        .accessibilityIdentifier("PlayerElapsedTime")
                        .accessibilityValue(String(format: "%.3f", player.currentTime))
                    Spacer()
                    Text("−" + formatDuration(max(0, player.duration - displayTime)))
                }
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.quiet)
                // The times were being squeezed out of existence when the
                // layout above ran out of room. A floor means they are
                // always there.
                .frame(minHeight: 14)
                // Touch and hold where you are. Not on the bar itself: it
                // takes a drag from the first touch, and a hold there would
                // fight the scrub. The menu's rows never read the playhead
                // (see `moreMenuContent`), so it doesn't flicker.
                .contentShape(Rectangle())
                .contextMenu {
                    Button("That Was an Ad", systemImage: "megaphone", action: onThatWasAnAd)
                    Button("Share Clip", systemImage: "waveform", action: onShareClip)
                }
            }
        }
    }

    // MARK: Speed

    /// PodSkipper's own row under the timeline: Find Ads, or the skip
    /// switches once something was found, and what Smart Speed saved.
    /// Pass 46: the five-speed panel that sat above it is the speed button
    /// beside Skip Back now (`PlaybackSpeedButton`), as in Apple Podcasts.
    private var skipRow: some View {
        VStack(spacing: 8) {
            // Switches reachable without leaving the player.
            //
            // Ad skipping leads, because it is the one people reach for
            // mid-episode: something got cut that should not have been, or a
            // guest is being introduced over what the detector thought was a
            // read. Turning it off here empties the jump list and leaves the
            // detection intact, so switching it back on is instant and nothing
            // has to be transcribed twice.
            // Nothing to skip until something has been found.
            //
            // The three skip switches used to sit here on every episode,
            // including ones that had never been looked at — three bright
            // pills promising to remove ads from an episode with no ads
            // marked in it. Now the row is either the work or the switches,
            // never both, and never the switches before the work.
            switch skipControlsState {
            case .unprocessed:
                findAdsInPlayer
            case .working:
                processingInPlayer
            case .ready:
                // Restored to the pre-Build 301 row (4 Oct): equal-width,
                // 44-point capsules made the player look broken on the phone.
                ViewThatFits(in: .horizontal) {
                    // Pass 93: all four where they fit; an iPad had room and still left Skip Outro out.
                    HStack(spacing: 8) { adSkipToggle; smartSpeedToggle; introToggle; outroToggle }
                    VStack(spacing: 8) {
                        HStack(spacing: 8) { adSkipToggle; smartSpeedToggle }
                        HStack(spacing: 8) { introToggle; outroToggle }
                    }
                    // Pass 65: one a line at the largest text sizes (two a
                    // line broke "Skip Ads" into "Ski p Ad s").
                    VStack(alignment: .leading, spacing: 8) { adSkipToggle; smartSpeedToggle; introToggle; outroToggle }
                }
            }

            SavedLine()
        }
    }

    private enum SkipControls { case unprocessed, working, ready }

    private var skipControlsState: SkipControls {
        guard let episode = player.currentEpisode else { return .ready }
        if pipeline.isProcessing(episode) { return .working }
        return episode.processingState == .ready ? .ready : .unprocessed
    }

    /// Find the ads from here, without going back to the library to do it.
    ///
    /// Smart Speed stays available beside it, because it works off measured
    /// silence and needs no detection at all.
    private var findAdsInPlayer: some View {
        HStack(spacing: 8) {
            Button {
                guard let episode = player.currentEpisode else { return }
                Haptics.success()
                Task { await pipeline.processNow(episode) }
            } label: {
                Label(pipeline.isWaiting(player.currentEpisode?.guid) ? "Starting…" : "Find Ads",
                      systemImage: "wand.and.sparkles")
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                    .fixedSize()
                    .font(.system(size: UIScale.pt(15), weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Theme.accentHot))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("player.findAds")
            smartSpeedToggle
        }
    }

    /// The same progress the library row shows, where you are standing.
    private var processingInPlayer: some View {
        VStack(alignment: .leading, spacing: 6) {
            InlineProcessingRow(pipeline: pipeline)
            Text("You can keep listening while this runs.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 2)
        .transition(.opacity)
    }

    /// Hear the episode as broadcast, without undoing anything.
    private var adSkipToggle: some View {
        quickToggle(title: "Skip Ads",
                    symbol: "scissors",
                    isOn: player.autoSkipEnabled,
                    tint: .green) {
            player.autoSkipEnabled.toggle()
            Haptics.success()
        }
    }

    private var smartSpeedToggle: some View {
        quickToggle(title: "Smart Speed",
                    symbol: "hare.fill",
                    isOn: settings.smartSpeed(for: player.playingShowSound).on,
                    tint: Theme.accentWarm) {
            // Pass 33: a show with its own Smart Speed switches its own; any
            // other show switches the default. Pass 58: only while the show's
            // own settings are the ones playing.
            if let show = player.playingShowSound, show.smartSpeedOverride != nil {
                show.smartSpeedOverride?.toggle()
            } else {
                settings.smartSpeedEnabled.toggle()
            }
            player.applyAudioSettings()
            Haptics.success()
        }
    }

    private var introToggle: some View {
        quickToggle(title: "Skip Intro",
                    symbol: "forward.end.alt.fill",
                    isOn: introActive,
                    tint: Theme.accentHot) {
            toggleIntro()
        }
    }

    private var outroToggle: some View {
        quickToggle(title: "Skip Outro",
                    symbol: "backward.end.alt.fill",
                    isOn: outroActive,
                    tint: Theme.accentHot) {
            toggleOutro()
        }
    }

    private var introActive: Bool {
        player.currentEpisode?.skipsIntro(default: settings.skipIntro) ?? settings.skipIntro
    }

    private var outroActive: Bool {
        player.currentEpisode?.skipsOutro(default: settings.skipOutro) ?? settings.skipOutro
    }

    private func toggleIntro() {
        guard let episode = player.currentEpisode else {
            settings.skipIntro.toggle(); return
        }
        episode.skipIntroOverride = !introActive
        context.saveOrReport()
        player.refreshSkipRanges()
        Haptics.success()
    }

    private func toggleOutro() {
        guard let episode = player.currentEpisode else {
            settings.skipOutro.toggle(); return
        }
        episode.skipOutroOverride = !outroActive
        context.saveOrReport()
        player.refreshSkipRanges()
        Haptics.success()
    }

    /// Compact on/off pill. Filled when active so the state is readable at a
    /// glance rather than needing the label to be read.
    private func quickToggle(title: String, symbol: String, isOn: Bool,
                             tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.footnote)
                Text(title).font(.subheadline.weight(.medium))
            }
            .foregroundStyle(isOn ? AnyShapeStyle(Color.black) : AnyShapeStyle(.quiet))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background {
                Capsule().fill(isOn ? tint : Color.white.opacity(0.09))
            }
            .overlay {
                Capsule().strokeBorder(isOn ? .clear : Theme.hairline, lineWidth: 0.8)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
    }

    /// Its own `View` for the same reason the scrubber is: the running total
    /// of seconds Smart Speed has saved ticks up whenever a pause is jumped,
    /// and read from `PlayerView`'s body that would rebuild the ⋯ menu every
    /// time it moved.
    private struct SavedLine: View {
        @State private var player = PlayerEngine.shared
        @Environment(AppSettings.self) private var settings

        var body: some View {
            let showsSmartSpeed = settings.smartSpeed(for: player.playingShowSound).on && player.smartSpeedSavedSeconds > 1
            let showsRate = abs(player.playbackRate - 1.0) > 0.001
            if showsSmartSpeed || showsRate {
                HStack(spacing: 5) {
                    if showsSmartSpeed {
                        Text("Smart Speed saved \(Int(player.smartSpeedSavedSeconds))s")
                    }
                    if showsSmartSpeed && showsRate { Text("·").accessibilityHidden(true) }
                    if showsRate {
                        Text("\(player.playbackRate, specifier: "%g")×").monospacedDigit()
                    }
                }
                .font(.footnote)
                .foregroundStyle(.quiet)
            }
        }
    }

    // MARK: Transport — large targets

    /// Pass 46: Apple's row — the speed at the left, Skip Back, Play,
    /// Skip Forward, the sleep timer at the right; plain symbols, large
    /// targets (44 pt and more), no discs behind them.
    private var transport: some View {
        HStack(spacing: 0) {
            PlaybackSpeedButton(openSound: { activeSheet = .effects })
                .frame(maxWidth: .infinity)
            transportButton(symbol: "gobackward.15", size: UIScale.pt(30), label: "Skip back") {
                player.skipBackward()
            }
            .simultaneousGesture(LongPressGesture().onEnded { _ in player.seekChapter(-1) })
            .accessibilityHint("Long press for previous chapter")
            Button {
                player.togglePlayPause()
                Haptics.select()
            } label: {
                Image(systemName: player.showsPause ? "pause.fill" : "play.fill")
                    .font(.system(size: UIScale.pt(44), weight: .regular))
                    .foregroundStyle(.primary)
                    .frame(width: 76, height: 72)
                    .contentShape(Rectangle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.showsPause ? "Pause" : "Play")
            .frame(maxWidth: .infinity)
            transportButton(symbol: "goforward.30", size: UIScale.pt(30), label: "Skip forward") {
                player.skipForward()
            }
            .simultaneousGesture(LongPressGesture().onEnded { _ in player.seekChapter(1) })
            .accessibilityHint("Long press for next chapter")
            SleepTimerButton(options: sleepOptions)
                .frame(maxWidth: .infinity)
        }
    }

    private func transportButton(symbol: String, size: CGFloat, label: String,
                                 action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.select()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(.primary)
                .frame(width: 56, height: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .frame(maxWidth: .infinity)
    }

    // MARK: Actions

    /// Pass 46: Apple's bottom row — View Transcript, AirPlay, Playing Next —
    /// with PodSkipper's Speed and Audio beside the transcript. Bookmarks and
    /// Save moved to ⋯ (Save was there already, as on every episode menu).
    private var actionBar: some View {
        HStack(spacing: 0) {
            actionButton(symbol: showTranscript ? "quote.bubble.fill" : "quote.bubble",
                         label: showTranscript ? "Hide Transcript" : "Transcript") {
                withAnimation(.snappy) { showTranscript.toggle() }
            }
            actionButton(symbol: "slider.horizontal.3", label: "Audio") {
                activeSheet = .effects
            }
            // Press and slide up opens it in the same motion (his 23 Sep
            // ask, pass 21): past 28 pt upward the panel comes up with a
            // tick, as a sheet pulled from its button would.
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { drag in
                        guard activeSheet == nil, drag.translation.height < -28,
                              abs(drag.translation.width) < 60 else { return }
                        Haptics.select()
                        activeSheet = .effects
                    })
            .matchedTransitionSource(id: "audio", in: sheetSource)
            // The system route picker: AirPlay, CarPlay and headphones.
            RoutePickerButton(size: 44)
                .frame(maxWidth: .infinity)
            actionButton(symbol: "list.bullet", label: "Playing Next") {
                activeSheet = .playingNext
            }
            .matchedTransitionSource(id: "playingNext", in: sheetSource)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("PlayerActionBar")
    }

    private func actionButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: UIScale.pt(19), weight: .regular))
                .foregroundStyle(.quiet)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .frame(maxWidth: .infinity)
    }

    /// Menus use Buttons with checkmarks, never Toggles. A Toggle inside a
    /// Menu, driven by a custom Binding, is what made Smart Speed need two or
    /// three taps before it registered.
    @ViewBuilder
    private var moreMenuContent: some View {
        if let episode = player.currentEpisode {
            // The same episode actions as its row and its page (his rule:
            // one set, everywhere) — Find Ads Again among them.
            // Nothing in this menu may read the playhead.
            //
            // This was `ShareLink(item:)` with "Share at 20:43" in its label,
            // and that is what made the menu ghost. `player.currentTime`
            // changes five times a second; reading it while building the menu
            // made SwiftUI rebuild the menu five times a second; UIKit drew
            // each new copy over the last without taking the old one away. The
            // photograph of it shows every row twice, a second apart — "Share
            // at 20:43" sitting directly on top of "Share at 20:44" — and a
            // menu being rebuilt that fast cannot be scrolled either.
            //
            // A button's *action* may read it freely: closures are not part of
            // the body, so nothing is observed until the moment it is tapped.
            // Apple's "Share from 12:34…": a podcasts.apple.com link that
            // opens the episode at this moment. The time is read when tapped
            // (see above), and the link found in Apple's directory then —
            // falling back to the title and time when it isn't listed.
            EpisodeMenuItems(episode: episode, player: .init(
                shareFromHere: { shareFrom(player.currentTime) },
                whatWasSkipped: { activeSheet = .skipReport(focus: nil) },
                chapters: { activeSheet = .chapters }))
        }

        // Task 07. Both read the playhead only when tapped (see above).
        Section("Where You Are") {
            Button("That Was an Ad", systemImage: "megaphone") { thatWasAnAd() }
                .accessibilityIdentifier("ThatWasAnAd")
            Button("Share Clip", systemImage: "waveform") { shareClip() }
                .accessibilityIdentifier("ShareClip")
            // Pass 46: the bookmark button moved here from the bottom row.
            Button("Add Bookmark", systemImage: "bookmark") {
                bookmarkNote = ""
                bookmarkAt = player.currentTime
                showBookmarkNote = true
            }
            .accessibilityIdentifier("PlayerAddBookmark")
            Button("Bookmarks", systemImage: "bookmark.square") { activeSheet = .bookmarks }
        }

        Section("Effects") {
            Button {
                settings.setRepair(.dialogue, on: !settings.isOn(.dialogue))
                player.applyAudioSettings()
            } label: {
                Label(Repair.dialogue.title,
                      systemImage: settings.isOn(.dialogue) ? "checkmark" : Repair.dialogue.symbol)
            }
            Button {
                settings.volumeNormalizationEnabled.toggle()
                player.applyAudioSettings()
            } label: {
                // "Volume Normalization" wrapped mid-word in the menu (D9).
                Label("Normalize Volume",
                      systemImage: settings.volumeNormalizationEnabled ? "checkmark" : "speaker.wave.2")
            }
        }

        if let skip = player.lastSkip {
            Section("Last Skip") {
                Button("Undo (\(Int(skip.seconds))s)", systemImage: "arrow.uturn.backward") {
                    player.rewindLastSkip()
                }
                Button("Not an Ad", systemImage: "exclamationmark.triangle") {
                    markNotAnAd(start: skip.segmentStart)
                }
            }
        }

    }

    /// Ads PodSkipper found that were produced spots, stitched into the feed's
    /// audio — the ones a YouTube upload of the same episode won't have.
    static func insertedAds(_ episode: Episode) -> [(start: Double, end: Double)] {
        episode.insertedAdRanges
    }

    private func watchOnYouTube(_ video: YouTubeVideo, episode: Episode) {
        let wasPlaying = player.showsPause
        let start = YouTubeLink.videoTime(fromAudio: player.currentTime, insertedAds: Self.insertedAds(episode))
        if wasPlaying { player.pause() }
        activeSheet = .youtube(video, start: start, wasPlaying: wasPlaying)
    }

    /// Apple's "Share from 12:34…", from the menu (where you are) or a
    /// transcript paragraph (where it starts).
    private func shareFrom(_ at: Double) {
        guard let episode = player.currentEpisode else { return }
        let text = shareText(for: episode, at: at)
        Task {
            let link = await EpisodeLink.apple(for: episode, at: at)
            activeSheet = .share(link.map { text + "\n" + $0.absoluteString } ?? text)
        }
    }

    private func shareText(for episode: Episode, at seconds: Double) -> String {
        "\(episode.title) — \(episode.podcast?.title ?? "") from \(formatDuration(seconds))"
    }

    private func saveBookmark(note: String) {
        guard let episode = player.currentEpisode else { return }
        context.insert(Bookmark(timestamp: bookmarkAt, note: note, episode: episode))
        context.saveOrReport()
        LibraryTotals.shared.invalidate()
        bookmarkNote = ""
        Haptics.toggle(on: true)
    }

    /// "That was an ad": the last thirty seconds become a cut, and the
    /// editor opens on it so its edges can be dragged to the real ad.
    private func thatWasAnAd() {
        guard let segment = player.markMissedAd() else { return }
        activeSheet = .skipReport(focus: segment.persistentModelID)
    }

    private func shareClip() {
        guard player.currentEpisode != nil else { return }
        activeSheet = .clip(around: player.currentTime)
    }

    private func markNotAnAd(start: Double) {
        guard let episode = player.currentEpisode else { return }
        if let segment = episode.adSegments.min(by: {
            abs($0.start - start) < abs($1.start - start)
        }) {
            episode.apply(.notAnAd, to: segment)
            context.saveOrReport()
            player.refreshSkipRanges()
            player.seek(to: max(0, start - 1))
        }
    }
}

// MARK: - Skip notice

/// "Skipped 45s · Squarespace  [Skip back] [👎]" over the artwork for eight
/// seconds after a skip (task 07).
///
/// Skip back plays that one cut through once, without skipping it again.
/// While it plays, the bar stays with only the thumbs-down, so hearing it and
/// saying "that wasn't an ad" is one more tap — the same correction as the
/// "…" menu's Not an Ad.
///
/// Its own view: it reads the player, and the page around it shouldn't
/// rebuild when a skip happens.
private struct SkipNotice: View {
    let onNotAnAd: (Double) -> Void
    @State private var player = PlayerEngine.shared
    /// The skip being shown, by its time; nil once its eight seconds are up.
    @State private var showing: Date?

    private static let seconds: Double = 8

    var body: some View {
        Group {
            if let replay = player.replayRange {
                bar {
                    Text("Playing what was skipped")
                        .lineLimit(1)
                    thumbsDown(replay.lowerBound)
                }
            } else if let skip = player.lastSkip, showing == skip.at {
                bar {
                    Text("Skipped \(Int(skip.seconds))s\(skip.sponsor.isEmpty ? "" : " · \(skip.sponsor)")")
                        .lineLimit(1)
                    Button {
                        Haptics.select()
                        player.replayLastSkip()
                    } label: {
                        Label("Skip back", systemImage: "gobackward")
                            .labelStyle(.titleAndIcon)
                            .fixedSize()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accentHot)
                    .accessibilityIdentifier("SkipBack")
                    thumbsDown(skip.segmentStart)
                }
            }
        }
        .animation(.easeOut(duration: 0.25), value: showing)
        .animation(.easeOut(duration: 0.25), value: player.replayRange)
        .task(id: player.lastSkip?.at) {
            guard let at = player.lastSkip?.at else { return }
            let left = Self.seconds - Date.now.timeIntervalSince(at)
            guard left > 0 else { return }
            showing = at
            try? await Task.sleep(for: .seconds(left))
            if showing == at { showing = nil }
        }
    }

    private func bar<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 14) { content() }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: Capsule())
            .transition(.slideIn(.bottom))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("SkipNotice")
    }

    private func thumbsDown(_ start: Double) -> some View {
        Button {
            Haptics.select()
            showing = nil
            player.endReplay()
            onNotAnAd(start)
        } label: {
            Image(systemName: "hand.thumbsdown")
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Not an ad")
        .accessibilityIdentifier("SkipNoticeNotAnAd")
    }
}

// MARK: - Live transcript

struct LiveTranscript: View {
    let episode: Episode?
    @State private var player = PlayerEngine.shared
    @Environment(ProcessingPipeline.self) private var pipeline

    /// Index of the line the playhead is inside, or nil.
    ///
    /// The old version ran `lines.first(where:)` on every tick of the playhead
    /// and called `isCurrent` once per line on every body evaluation — an O(n)
    /// scan five times a second over a transcript that can be thousands of
    /// lines long, all on the main thread. Now it's a binary search, and the
    /// view only redraws when the result actually changes.
    @State private var activeIndex: Int?

    /// Pass 50: Apple's layout — timed paragraphs, chapter titles, silences —
    /// worked out once per transcript (`TranscriptLayout`).
    @State private var layout = TranscriptLayout.Layout()
    @State private var texts: [String] = []
    /// Where each paragraph's lines begin in its text, in characters.
    @State private var lineOffsets: [Int: Int] = [:]
    /// "Share from 12:34…": the player builds the link.
    var shareFrom: (Double) -> Void = { _ in }
    /// Told when you start and stop reading on your own (scrolled away from
    /// the playhead, or searching), so the player can give the transcript
    /// its page.
    var onReading: (Bool) -> Void = { _ in }

    /// Searching inside the transcript. Hidden until the transcript is
    /// scrolled, as Apple's is ("swipe up on the transcript, then tap
    /// Search"); while it is open the list stops following the playhead.
    @State private var query = ""
    @State private var searchOpen = false
    @State private var matchCase = false
    @State private var wholeWords = false
    @State private var occurrences: [(block: Int, range: Range<String.Index>)] = []
    @State private var occurrencesByBlock: [Int: [Int]] = [:]
    @State private var matchPosition = 0
    @FocusState private var searchFocused: Bool
    /// Off while you scroll the transcript yourself; back on a few seconds
    /// after you stop, or at once with Back to Now.
    @State private var following = true
    @State private var resume: Task<Void, Never>?

    private var searching: Bool { searchOpen && query.trimmingCharacters(in: .whitespaces).count >= 2 }

    private var lines: [TimedLine] { episode?.timedTranscript ?? [] }
    private var activeBlock: Int? {
        guard let activeIndex, layout.blockOfLine.indices.contains(activeIndex) else { return nil }
        return layout.blockOfLine[activeIndex]
    }

    var body: some View {
        Group {
            if lines.isEmpty {
                emptyState
            } else {
                transcript
            }
        }
        // All the height the player leaves it. Held at 340 while following, it stopped a third of the way down an iPad, over an
        // empty gap as tall again (Pass 94).
        .frame(maxHeight: .infinity)
        .task(id: "\(episode?.guid ?? "")-\(lines.count)") { buildLayout() }
    }

    private func buildLayout() {
        let lines = self.lines
        let chapters = (episode?.chapters ?? []).map { (start: $0.start, title: $0.title) }
        layout = TranscriptLayout.layout(lines: lines, chapters: chapters)
        var texts: [String] = [], offsets: [Int: Int] = [:]
        for block in layout.blocks {
            var text = ""
            for index in block.lines {
                if !text.isEmpty { text += " " }
                offsets[index] = text.count
                text += lines[index].text
            }
            texts.append(text)
        }
        self.texts = texts
        lineOffsets = offsets
        findMatches()
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.quiet)
            TextField("Search Transcript", text: $query)
                .focused($searchFocused)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("TranscriptSearch")
            if searching {
                Text(occurrences.isEmpty ? "None" : "\(matchPosition + 1) of \(occurrences.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.quiet)
                Button { step(-1) } label: { Image(systemName: "chevron.up") }
                    .disabled(occurrences.isEmpty)
                    .accessibilityLabel("Previous Match")
                Button { step(1) } label: { Image(systemName: "chevron.down") }
                    .disabled(occurrences.isEmpty)
                    .accessibilityLabel("Next Match")
            }
            // Apple's search options: whole words, and matching case.
            Menu {
                optionButton("Match Case", on: $matchCase)
                optionButton("Whole Words", on: $wholeWords)
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .foregroundStyle(matchCase || wholeWords ? Theme.accentHot : Color.quietLabel)
            }
            .accessibilityLabel("Search Options")
            .accessibilityIdentifier("TranscriptSearchOptions")
            Button("Done") { closeSearch() }
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("TranscriptSearchDone")
        }
        .font(.subheadline)
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: Capsule())
        .padding(.horizontal, 20)
    }

    /// Menus use Buttons with checkmarks, never Toggles (see the player's
    /// More menu).
    @ViewBuilder
    private func optionButton(_ title: String, on: Binding<Bool>) -> some View {
        if on.wrappedValue {
            Button(title, systemImage: "checkmark") { on.wrappedValue.toggle() }
        } else {
            Button(title) { on.wrappedValue.toggle() }
        }
    }

    private func closeSearch() {
        query = ""; searchFocused = false
        withAnimation(.snappy) { searchOpen = false }
        follow()
    }

    private func findMatches() {
        guard searching else { occurrences = []; occurrencesByBlock = [:]; matchPosition = 0; return }
        var found: [(block: Int, range: Range<String.Index>)] = []
        var byBlock: [Int: [Int]] = [:]
        for (block, text) in texts.enumerated() where !text.isEmpty {
            for range in TranscriptLayout.matches(of: query, in: text, matchCase: matchCase, wholeWords: wholeWords) {
                byBlock[block, default: []].append(found.count)
                found.append((block, range))
            }
        }
        occurrences = found
        occurrencesByBlock = byBlock
        // Start from the first match after where you are, as a find-in-page does.
        let now = player.currentTime
        matchPosition = found.firstIndex { layout.blocks[$0.block].start >= now } ?? 0
    }

    private func step(_ by: Int) {
        guard !occurrences.isEmpty else { return }
        matchPosition = (matchPosition + by + occurrences.count) % occurrences.count
        Haptics.select()
    }

    private func follow() {
        resume?.cancel()
        following = true
    }

    private var transcript: some View {
        VStack(spacing: 8) {
            if searchOpen { searchBar.transition(.slideIn(.top)) }
            transcriptList
                .overlay(alignment: .bottom) {
                    if !following && !searchOpen { readingControls.transition(.opacity) }
                }
        }
        .onChange(of: query) { findMatches() }
        .onChange(of: following) { onReading(!following || searchOpen) }
        .onChange(of: searchOpen) { onReading(!following || searchOpen) }
        .onChange(of: matchCase) { findMatches() }
        .onChange(of: wholeWords) { findMatches() }
    }

    /// What scrolling the transcript brings up: Search, and the way back to
    /// the line being said.
    private var readingControls: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.snappy) { searchOpen = true }
                resume?.cancel()
                searchFocused = true
            } label: {
                Label("Search", systemImage: "magnifyingglass")
                    .padding(.horizontal, 14).padding(.vertical, 9)
            }
            .accessibilityIdentifier("TranscriptSearchButton")
            Button { withAnimation(.snappy) { follow() } } label: {
                Label("Back to Now", systemImage: "arrow.down.to.line")
                    .padding(.horizontal, 14).padding(.vertical, 9)
            }
            .accessibilityIdentifier("TranscriptBackToNow")
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
        .glassEffect(.regular, in: Capsule())
        .padding(.bottom, 6)
    }

    private var transcriptList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(Array(layout.blocks.enumerated()), id: \.element.id) { index, block in
                        blockView(index, block)
                    }
                    Text("Transcript made on device")
                        .font(.footnote)
                        .foregroundStyle(.quiet)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 34)
            }
            .mask(
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.12),
                    .init(color: .black, location: 0.88),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            )
            // Apple's VoiceOver actions on its transcript (27.2
            // `TRANSCRIPT_ACCESSIBILITY_ACTION_HIDE/SHOW_CONTROLS`).
            .accessibilityAction(named: following ? "Hide Playback Controls" : "Show Playback Controls") {
                resume?.cancel()
                withAnimation(.snappy) { following.toggle() }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting {
                    resume?.cancel()
                    if following { withAnimation(.snappy) { following = false } }
                } else if phase == .idle, !following, !searchOpen {
                    // Apple's transcript goes back to following after a
                    // while without a touch.
                    resume?.cancel()
                    resume = Task {
                        try? await Task.sleep(for: .seconds(6))
                        guard !Task.isCancelled else { return }
                        withAnimation(.snappy) { following = true }
                    }
                }
            }
            // The playhead is watched by a view of its own, which draws
            // nothing. Here, `.onChange(of: player.currentTime)` made this
            // whole list depend on the playhead: every line of the transcript
            // was rebuilt and diffed five times a second for as long as it was
            // open.
            .background {
                PlayheadLineWatcher(episode: episode, lines: lines, activeIndex: $activeIndex)
            }
            .onChange(of: activeBlock) { _, block in
                guard following, !searchOpen, let block, layout.blocks.indices.contains(block) else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(layout.blocks[block].id, anchor: .center)
                }
            }
            .onChange(of: following) { _, now in
                guard now, let block = activeBlock, layout.blocks.indices.contains(block) else { return }
                withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(layout.blocks[block].id, anchor: .center) }
            }
            .onChange(of: matchPosition) { _, position in
                guard searching, occurrences.indices.contains(position) else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(layout.blocks[occurrences[position].block].id, anchor: .center)
                }
            }
            .onChange(of: occurrences.count) {
                guard searching, occurrences.indices.contains(matchPosition) else { return }
                proxy.scrollTo(layout.blocks[occurrences[matchPosition].block].id, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ index: Int, _ block: TranscriptLayout.Block) -> some View {
        switch block.kind {
        case .chapter(let title):
            Text(title)
                .font(.system(size: UIScale.pt(15), weight: .bold))
                .foregroundStyle(.quiet)
                .padding(.top, 6)
                .id(block.id)
                .accessibilityAddTraits(.isHeader)
        case .silence:
            Text("· · ·")
                .font(.system(size: UIScale.pt(20), weight: .semibold))
                .foregroundStyle(Color.secondary.opacity(0.5))
                .id(block.id)
                .accessibilityLabel("Silence")
        case .paragraph:
            let isActive = index == activeBlock
            let clock = formatDuration(block.start)
            VStack(alignment: .leading, spacing: 6) {
                Text(clock)
                    .font(.system(size: Metrics.metaSize, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.quiet)
                if isActive {
                    ActiveParagraph { now in attributed(index, now: now) }
                } else {
                    Text(attributed(index, now: nil))
                        .foregroundStyle(Color.secondary.opacity(0.5))
                }
            }
            .font(.system(size: UIScale.pt(20), weight: .semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(block.id)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityValue(isActive ? "Active" : "")
            .accessibilityIdentifier("TranscriptLine")
            .accessibilityAddTraits(.isButton)
            .onTapGesture { play(from: block.start) }
            // Apple's touch-and-hold choices: play from here, share from
            // here, copy (27.2 `SMART_PLAY_BUTTON_PLAY_FROM_TIMESTAMP`,
            // `SHARE_FROM_TIMESTAMP`, `COPY`).
            .contextMenu {
                Button("Play from \(clock)", systemImage: "play") { play(from: block.start) }
                Button("Share from \(clock)…", systemImage: "square.and.arrow.up") { shareFrom(block.start) }
                Button("Copy", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = texts.indices.contains(index) ? texts[index] : ""
                }
            }
        }
    }

    private func play(from start: Double) {
        // `jump`, not `seek`: the scrubber below marks where you were, for a
        // while, and a tap on the mark takes you back.
        player.jump(to: start)
        if !player.isPlaying { player.play() }
        if searchOpen { closeSearch() } else { follow() }
    }

    /// A paragraph's text: in the one being said, the words said so far at
    /// full brightness and the rest dimmer (Apple's primary and secondary
    /// highlight); searched words in the accent, the current match marked.
    private func attributed(_ index: Int, now: Double?) -> AttributedString {
        guard texts.indices.contains(index) else { return AttributedString() }
        let text = texts[index]
        var result = AttributedString(text)
        let block = layout.blocks[index]
        if let now, let line = activeIndex, block.lines.contains(line) {
            let tokens = lines[line].text.split(separator: " ", omittingEmptySubsequences: true)
            let said = TranscriptLayout.wordsSpoken(of: lines[line], at: now, total: tokens.count)
            var upTo = lineOffsets[line] ?? 0
            if said > 0 {
                upTo += lines[line].text.distance(from: lines[line].text.startIndex, to: tokens[said - 1].endIndex)
            }
            let split = result.characters.index(result.startIndex, offsetBy: min(upTo, result.characters.count))
            result[result.startIndex..<split].foregroundColor = .primary
            result[split..<result.endIndex].foregroundColor = Color.primary.opacity(0.45)
        }
        if searching, let hits = occurrencesByBlock[index] {
            for hit in hits {
                guard let range = Range(occurrences[hit].range, in: result) else { continue }
                result[range].foregroundColor = Theme.accentHot
                result[range].inlinePresentationIntent = .stronglyEmphasized
                if hit == matchPosition { result[range].backgroundColor = Color.white.opacity(0.2) }
            }
        }
        return result
    }

    /// The transcript button used to be disabled with no explanation when an
    /// episode hadn't been processed. Now it says why, and offers to fix it.
    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "text.alignleft")
                .font(.system(size: UIScale.pt(40))).foregroundStyle(.tertiary)
            Text("No transcript for this episode")
                .font(.headline)
            Text("Transcription runs on your \(Diagnostics.deviceName) when an episode is processed. It takes a few minutes for an hour of audio.")
                .font(.footnote)
                .foregroundStyle(.quiet)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            if let episode, !pipeline.isRunning {
                Button {
                    Task { await pipeline.processNow(episode) }
                } label: {
                    GlassButtonLabel(title: "Transcribe now", systemImage: "wand.and.sparkles", fills: false)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(Theme.accentHot)
            } else if pipeline.isRunning {
                VStack(spacing: 6) {
                    ProgressView(value: pipeline.overallFraction)
                        .frame(width: 180)
                    Text(pipeline.stage.label).font(.footnote).foregroundStyle(.quiet)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Video

/// The picture, and nothing else.
///
/// `AVKit`'s `VideoPlayer` brings its own transport controls, which would sit
/// on top of ours and disagree with them — its scrubber knows nothing about
/// ad segments, and its skip buttons ignore the per-show settings. This is an
/// `AVPlayerLayer` and a Picture in Picture controller, so every control on
/// screen is still the app's own.
struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer
    /// Bound so the player screen can show whether PiP is running.
    @Binding var pictureInPictureActive: Bool

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.observeReadiness()
        context.coordinator.attach(to: view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
            context.coordinator.attach(to: uiView.playerLayer)
        }
    }

    static func dismantleUIView(_ uiView: PlayerLayerView, coordinator: Coordinator) {
        coordinator.controller = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    /// A plain UIView whose backing layer is the player layer, so the layer
    /// resizes with the view instead of needing manual frame bookkeeping.
    final class PlayerLayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        private var readiness: NSKeyValueObservation?

        func observeReadiness() {
            isAccessibilityElement = true
            accessibilityLabel = "Video. Double tap for full screen."
            readiness = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    accessibilityValue = playerLayer.isReadyForDisplay ? "Frame ready" : "Waiting for frame"
                }
            }
        }
    }

    final class Coordinator: NSObject, AVPictureInPictureControllerDelegate {
        private let parent: VideoSurface
        var controller: AVPictureInPictureController?

        init(parent: VideoSurface) { self.parent = parent }

        func attach(to layer: AVPlayerLayer) {
            guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
            let controller = AVPictureInPictureController(playerLayer: layer)
            controller?.delegate = self
            // The whole point of a podcast app: you put the phone down and it
            // keeps going. For video that means the picture follows you out
            // of the app rather than stopping.
            controller?.canStartPictureInPictureAutomaticallyFromInline = true
            self.controller = controller
        }

        func start() {
            guard let controller, controller.isPictureInPicturePossible else { return }
            controller.startPictureInPicture()
        }

        // These are `pictureInPictureController…`, not `pictureInPicture…`.
        // Named the short way they compile, conform to nothing, and are never
        // called, so the app's idea of whether Picture in Picture is running
        // stayed permanently false. The compiler says so — "nearly matches
        // optional requirement" is the warning to read rather than skim.
        func pictureInPictureControllerDidStartPictureInPicture(_: AVPictureInPictureController) {
            parent.pictureInPictureActive = true
            Task { @MainActor in PlayerEngine.shared.pictureInPictureActive = true }
        }

        func pictureInPictureControllerDidStopPictureInPicture(_: AVPictureInPictureController) {
            parent.pictureInPictureActive = false
            Task { @MainActor in PlayerEngine.shared.pictureInPictureActive = false }
        }
    }
}

// MARK: - Output routing

/// The system AirPlay button, dressed to match the circles beside it.
///
/// `AVRoutePickerView` is the only way to get the real picker — the one that
/// lists AirPlay speakers, CarPlay and whatever is connected over Bluetooth,
/// and that keeps showing the right icon as routes change. Drawing our own
/// button and presenting something else would give a worse list and a wrong
/// icon.
struct RoutePickerButton: UIViewRepresentable {
    var size: CGFloat

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        // The highlight when a route is active. Left as the default blue it
        // is the only thing on the screen in the wrong accent.
        picker.activeTintColor = UIColor(Theme.accentHot)
        picker.prioritizesVideoDevices = false
        picker.backgroundColor = .clear
        picker.setContentHuggingPriority(.required, for: .horizontal)
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize,
                      uiView: AVRoutePickerView,
                      context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

// MARK: - Timeline

/// The one thing you drag, and everything it needs to say.
///
/// The track carries what was found (an orange block is an ad, pink the
/// show's own promotion, blue another show, teal an intro or outro, faded
/// means found but not being skipped under your switches), how far through
/// you are, and the handle itself. It replaced a marker bar with a system
/// `Slider` stacked under it — two bars that looked unrelated, and a thumb
/// that rendered half off the screen when the row got squeezed.
///
/// The markers are drawn into a single `Canvas` rather than one `Capsule`
/// view per range. An hour-long episode can have hundreds of measured
/// silences, and a view each meant several hundred view identities recreated
/// five times a second, which showed up as stutter during playback.
struct SeekBar: View {
    let episode: Episode?
    let current: Double
    let duration: Double
    /// A jump made from elsewhere — the transcript — that should leave the
    /// same "where you were" ring a drag leaves.
    var jumpOrigin: PlayerEngine.JumpOrigin? = nil
    @Binding var scrubbing: Bool
    /// Called continuously while dragging, so the times above update live.
    var onScrub: (Double) -> Void
    /// Called once, on release. Seeking on every drag frame is what makes a
    /// scrub sound like a machine gun.
    var onCommit: (Double) -> Void

    /// Needed to know which kinds are actually being skipped, so a found-but
    /// -ignored segment can be drawn faded rather than as if it were a cut.
    @Environment(AppSettings.self) private var settings

    /// Snapshotted when the episode changes, so the per-tick redraw below
    /// doesn't touch the SwiftData relationship at all.
    private struct Marker {
        var start: Double
        var end: Double
        var color: Color
        /// Nil for a measured silence, which is drawn but is not a thing
        /// anyone wants named.
        var kind: SegmentKind?
        /// Found, but not being skipped under the current switches.
        var ignored: Bool = false
        var sponsor: String = ""
        var rejected: Bool = false
    }

    @State private var markers: [Marker] = []
    /// The marked stretch last tapped, named in a glass tag above the bar
    /// (his request, 23 Sep: the marks didn't say what they were).
    @State private var tagged: Int?
    /// So the tap that opened the label doesn't also close it.
    @State private var tagShownAt = Date.distantPast
    @State private var tagTask: Task<Void, Never>?

    /// How much of the episode the bar is showing. 1 is all of it. Pinch to
    /// change it; double-tap to go back to the whole episode.
    @State private var zoom: Double = 1
    @State private var zoomAtGestureStart: Double = 1
    @State private var pinching = false
    @State private var lastTapAt: Date = .distantPast

    // MARK: The loupe, the tether and the break
    //
    // What the bar has to do at once: let you *look* at a 15-second segment
    // in a two-hour episode — two points wide on the phone — without ever
    // losing your place by brushing it. Two layers, never in each other's way.
    //
    // Looking (spatial). Touch the bar and a glass loupe rises above it,
    // showing ninety seconds around the finger with the segments drawn wide,
    // tick marks every ten seconds and the segment named. Drag along the bar
    // and you move at the whole bar's scale; slide up onto the loupe and you
    // move at the loupe's scale — fine enough to put the dot on a single
    // second — and further up, a quarter of that. Near a segment's edge the
    // dot catches on it, with a soft click, so skipping to exactly where an ad
    // ends is easy. Pinch still zooms the bar itself.
    //
    // Deciding (kinetic). Everything you do while dragging is a *preview*:
    // playback is untouched and a thin tether stretches from the dot back to
    // where you were. Let go and it springs back — nothing changed. To move,
    // stop and hold still: after 0.4 s the tether breaks with a firm click and
    // playback jumps there. A ring left where you came from stays for five
    // seconds; tap it to go back. A plain tap shows the time at that spot and
    // moves nothing; a press held still on a spot jumps there.
    //
    // Every value is relative (the value moves by the finger's distance times
    // the current scale), and the window is frozen while a finger is down, so
    // nothing about a scale change can make the dot jump — the defect behind
    // the reports of 6:03 becoming 6:37 and 13:38 becoming 13:32.

    @State private var frozenWindow: ClosedRange<Double>?
    /// The previewed value, after edge-catching.
    @State private var dragValue: Double = 0
    /// The value before edge-catching, so a caught dot can be pulled free.
    @State private var rawValue: Double = 0
    @State private var lastX: CGFloat = 0
    @State private var moved = false
    @State private var zone: Zone = .bar
    @State private var touchTime: Double?
    /// Where playback was when the finger came down.
    @State private var origin: Double?
    /// Set once the tether has broken during this touch.
    @State private var committed: Double?
    @State private var dwellTask: Task<Void, Never>?
    @State private var tension: Double = 0
    @State private var caughtEdge: Double?
    @State private var loupeOpen = false
    /// Where playback was before the last commit, for five seconds.
    @State private var ghost: Double?
    @State private var ghostTask: Task<Void, Never>?
    /// A jump whose ring has timed out or been tapped.
    @State private var expiredJump: UUID?
    @State private var mark: Double?
    @State private var markTask: Task<Void, Never>?
    @State private var lean: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Zone: Equatable { case bar, loupe, fine }

    private static let dwell: Duration = .milliseconds(400)
    private static let loupeSpan: Double = 90
    private static let loupeHeight: CGFloat = 58
    private static let loupeGap: CGFloat = 14

    private var trackHeight: CGFloat { scrubbing ? 12 : 8 }
    private var knobSize: CGFloat { scrubbing ? 18 : 14 }
    private static let tightestSpan: Double = 20

    private var maxZoom: Double {
        guard duration > Self.tightestSpan else { return 1 }
        return duration / Self.tightestSpan
    }

    private func window(around time: Double) -> ClosedRange<Double> {
        guard duration > 0 else { return 0...1 }
        let span = min(duration, duration / max(1, zoom))
        var start = time - span / 2
        start = min(max(0, start), duration - span)
        return start...(start + span)
    }

    private var visible: ClosedRange<Double> { frozenWindow ?? window(around: current) }

    private var loupeWindow: ClosedRange<Double> {
        let span = min(duration, Self.loupeSpan)
        let centre = scrubbing ? dragValue : current
        var start = centre - span / 2
        start = min(max(0, start), max(0, duration - span))
        return start...(start + span)
    }

    private var zoneLabel: String? {
        switch zone {
        case .loupe: return "Fine Scrubbing"
        case .fine:  return "Quarter-Speed Scrubbing"
        case .bar:   return nil
        }
    }

    private func marker(at time: Double) -> Marker? {
        markers.first { $0.kind != nil && $0.start <= time && $0.end >= time }
    }

    private func x(for time: Double, width: CGFloat, in window: ClosedRange<Double>) -> CGFloat {
        let span = max(0.001, window.upperBound - window.lowerBound)
        let fraction = CGFloat(min(1, max(0, (time - window.lowerBound) / span)))
        return (knobSize / 2) + (width - knobSize) * fraction
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let window = visible
            let span = max(0.001, window.upperBound - window.lowerBound)
            let fraction: CGFloat = duration > 0
                ? CGFloat(min(1, max(0, (current - window.lowerBound) / span)))
                : 0
            let knobX = (knobSize / 2) + (width - knobSize) * fraction

            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))

                Capsule()
                    .fill(Theme.accentHot.opacity(0.55))
                    .frame(width: max(0, width * fraction))
                    .allowsHitTesting(false)

                Canvas { context, size in
                    guard duration > 0 else { return }
                    for marker in markers where marker.end > window.lowerBound
                                             && marker.start < window.upperBound {
                        let x = size.width * ((marker.start - window.lowerBound) / span)
                        let markerWidth = max(1.5, size.width * ((marker.end - marker.start) / span))
                        let left = max(0, x)
                        let right = min(size.width, x + markerWidth)
                        guard right > left else { continue }
                        let rect = CGRect(x: left, y: 0, width: right - left, height: size.height)
                        context.fill(Path(roundedRect: rect, cornerRadius: size.height / 2),
                                     with: .color(marker.color))
                    }
                }
                .allowsHitTesting(false)

                Circle()
                    .fill(.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 1)
                    .position(x: knobX + lean, y: trackHeight / 2)
            }
            .frame(height: trackHeight)
            .clipShape(Capsule())
            .frame(height: 44)
            .contentShape(Rectangle())
            .gesture(scrubGesture(width: width, window: window, knobX: knobX))
            .simultaneousGesture(pinchGesture)
            .overlay { tickMarks(window: window, span: span) }
            .overlay { tether(width: width, window: window) }
            .overlay { originRing(width: width, window: window) }
            .overlay { markView(width: width, window: window) }
            .overlay(alignment: .topLeading) { segmentTag(width: width, window: window) }
            .overlay(alignment: .top) {
                if loupeOpen, duration > 0 {
                    loupe(width: width)
                        .offset(y: -(Self.loupeHeight + Self.loupeGap))
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                } else if zoom > 1.05, duration > 0 {
                    HStack {
                        Text(formatDuration(window.lowerBound))
                        Spacer(minLength: 4)
                        Text(formatDuration(window.upperBound))
                    }
                    .font(.system(size: UIScale.pt(10), weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.45))
                    .allowsHitTesting(false)
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.78), value: loupeOpen)
            .animation(.easeOut(duration: 0.15), value: scrubbing)
        }
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityIdentifier("SeekBar")
        .accessibilityLabel("Playback position")
        .accessibilityValue(spokenValue)
        .accessibilityHint("Drag to preview; hold still to jump there. Slide up onto the loupe for finer control. Pinch to zoom.")
        .accessibilityAdjustableAction { direction in
            let span = visible.upperBound - visible.lowerBound
            let step = max(1, min(15, span / 20))
            let target = direction == .increment ? current + step : current - step
            onCommit(min(max(0, target), duration))
        }
        .task(id: episode?.guid) {
            rebuildMarkers()
            zoom = 1
            lastTapAt = .distantPast
            // A still of a gesture cannot be taken mid-gesture, so a test run
            // can ask for the loupe to be shown open.
            if DemoData.isEnabled, ProcessInfo.processInfo.arguments.contains("-LoupePreview") { loupeOpen = true }
            // …and for the tag a tap on a marked stretch shows.
            if DemoData.isEnabled, ProcessInfo.processInfo.arguments.contains("-SegmentTagPreview") {
                tagged = markers.firstIndex { $0.kind != nil && !$0.ignored }
            }
        }
        // A jump from the transcript leaves the ring for a while. Worked out
        // from the jump itself rather than copied into `ghost` on change, so
        // it is there however this bar came to be on screen.
        .task(id: jumpOrigin?.id) {
            guard let jump = jumpOrigin else { return }
            let left = Self.jumpRingSeconds - Date.now.timeIntervalSince(jump.at)
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.8)) { expiredJump = jump.id }
        }
        .onChange(of: episode?.adSegments.count ?? 0) { _, _ in rebuildMarkers() }
        .onChange(of: settings.autoSkipEnabled) { _, _ in rebuildMarkers() }
        .onChange(of: settings.skipSelfPromo) { _, _ in rebuildMarkers() }
        .onChange(of: settings.skipCrossPromo) { _, _ in rebuildMarkers() }
        .onChange(of: settings.skipIntroOutro) { _, _ in rebuildMarkers() }
    }

    // MARK: Gestures

    private func scrubGesture(width: CGFloat, window: ClosedRange<Double>, knobX: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard !pinching, duration > 0, width > knobSize else { return }
                let usable = max(1, width - knobSize)
                if !scrubbing {
                    origin = current
                    committed = nil
                    frozenWindow = window
                    dragValue = current
                    rawValue = current
                    lastX = value.location.x
                    moved = false
                    zone = .bar
                    caughtEdge = nil
                    touchTime = time(at: value.startLocation.x, width: width, in: window)
                    scrubbing = true
                    onScrub(current)
                    Haptics.select()
                    loupeOpen = true
                    restartDwell()
                }
                if !moved, abs(value.translation.width) > 6 || abs(value.translation.height) > 24 {
                    moved = true
                    lastX = value.location.x
                }
                guard moved, let frame = frozenWindow else { return }

                // Which scale the finger is on: the bar, the loupe above it,
                // or higher still.
                let above = -(value.location.y - 22)
                let newZone: Zone = above < 34 ? .bar : (above < 120 ? .loupe : .fine)
                if newZone != zone {
                    zone = newZone
                    Haptics.select()
                }
                let frameSpan = frame.upperBound - frame.lowerBound
                let secondsPerPoint: Double
                switch zone {
                case .bar:   secondsPerPoint = frameSpan / Double(usable)
                case .loupe: secondsPerPoint = min(frameSpan, Self.loupeSpan) / Double(usable)
                case .fine:  secondsPerPoint = min(frameSpan, Self.loupeSpan) / Double(usable) / 4
                }
                let dx = value.location.x - lastX
                lastX = value.location.x
                if abs(dx) > 0.5 { restartDwell() }
                rawValue = min(max(0, rawValue + Double(dx) * secondsPerPoint), duration)

                // Catch on a segment edge within six points at the current
                // scale — the end of an ad is the spot people are aiming for.
                let catchRadius = 6 * secondsPerPoint
                let edge = markers.lazy
                    .filter { $0.kind != nil }
                    .flatMap { [$0.start, $0.end] }
                    .min { abs($0 - rawValue) < abs($1 - rawValue) }
                if let edge, abs(edge - rawValue) <= catchRadius {
                    if caughtEdge != edge { Haptics.detent() }
                    caughtEdge = edge
                    dragValue = edge
                } else {
                    caughtEdge = nil
                    dragValue = rawValue
                }

                if frameSpan < duration {
                    var lower = frame.lowerBound
                    if dragValue < lower { lower = dragValue }
                    if dragValue > lower + frameSpan { lower = dragValue - frameSpan }
                    lower = min(max(0, lower), duration - frameSpan)
                    if lower != frame.lowerBound { frozenWindow = lower...(lower + frameSpan) }
                }
                touchTime = dragValue
                onScrub(dragValue)
            }
            .onEnded { value in
                dwellTask?.cancel()
                dwellTask = nil
                withAnimation(.easeOut(duration: 0.15)) { tension = 0 }
                let wasMoved = moved
                let tapAt = touchTime
                let kept = committed
                defer {
                    frozenWindow = nil
                    touchTime = nil
                    moved = false
                    zone = .bar
                    caughtEdge = nil
                    committed = nil
                    loupeOpen = false
                }
                guard !pinching, duration > 0, width > knobSize else {
                    scrubbing = false
                    return
                }

                if !wasMoved {
                    // A tap on the "where you were" ring goes back there.
                    if let ring = ringSpot, abs(value.location.x - x(for: ring, width: width, in: window)) < 22 {
                        scrubbing = false
                        onCommit(ring)
                        Haptics.commit()
                        clearGhost()
                        if let jumpOrigin { expiredJump = jumpOrigin.id }
                        return
                    }
                    if kept != nil {
                        // A press held still on a spot: it already jumped.
                        scrubbing = false
                        return
                    }
                    scrubbing = false
                    let toward = max(-26, min(26, (value.location.x - knobX) * 0.3))
                    // The knob's wobble toward the tap is decoration; none
                    // under Reduce Motion.
                    if !reduceMotion {
                        withAnimation(.easeOut(duration: 0.1)) { lean = toward }
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.45).delay(0.1)) { lean = 0 }
                    }
                    Haptics.recoil()
                    let now = Date()
                    if zoom > 1, now.timeIntervalSince(lastTapAt) < 0.35 {
                        withAnimation(.easeOut(duration: 0.25)) { zoom = 1 }
                        lastTapAt = .distantPast
                        return
                    }
                    lastTapAt = now
                    // On a marked stretch: say what it is. Anywhere else: the time.
                    if let tapAt, let index = markers.firstIndex(where: {
                        $0.kind != nil && $0.start <= tapAt && $0.end >= tapAt
                    }) {
                        showTag(index)
                    } else if let tapAt {
                        showMark(at: tapAt)
                    }
                    return
                }

                if let kept, abs(kept - dragValue) < 0.5 {
                    // Broke the tether and let go where it broke: stay.
                    scrubbing = false
                    return
                }

                // A preview that was never committed: spring back.
                let home = kept ?? PlayerEngine.shared.currentTime
                withAnimation(.spring(response: 0.45, dampingFraction: 0.62)) {
                    onScrub(home)
                    scrubbing = false
                }
                Haptics.recoil()
            }
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                guard duration > Self.tightestSpan else { return }
                if !pinching {
                    pinching = true
                    zoomAtGestureStart = zoom
                    dwellTask?.cancel()
                    loupeOpen = false
                }
                let next = min(maxZoom, max(1, zoomAtGestureStart * value.magnification))
                if (next <= 1) != (zoom <= 1) || (next >= maxZoom) != (zoom >= maxZoom) {
                    Haptics.select()
                }
                zoom = next
                frozenWindow = nil
            }
            .onEnded { _ in
                pinching = false
                zoomAtGestureStart = zoom
            }
    }

    /// Starts, or starts again, the hold-still clock. When it runs out the
    /// tether breaks and playback moves to the previewed spot — or, for a
    /// press that never moved, to the spot under the finger.
    private func restartDwell() {
        dwellTask?.cancel()
        if tension > 0 { withAnimation(.easeOut(duration: 0.1)) { tension = 0 } }
        dwellTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, scrubbing else { return }
            let target = moved ? dragValue : (touchTime ?? current)
            let from = committed ?? origin ?? current
            guard abs(target - from) > 1 else { return }
            withAnimation(.linear(duration: 0.28)) { tension = 1 }
            try? await Task.sleep(for: Self.dwell - .milliseconds(120))
            guard !Task.isCancelled, scrubbing else { return }
            if let origin { showGhost(at: origin) }
            committed = target
            dragValue = target
            rawValue = target
            onScrub(target)
            onCommit(target)
            Haptics.commit()
            withAnimation(.easeOut(duration: 0.2)) { tension = 0 }
        }
    }

    // MARK: Drawing

    /// The loupe: ninety seconds around the dot, segments drawn wide.
    private func loupe(width: CGFloat) -> some View {
        let lw = loupeWindow
        let span = max(0.001, lw.upperBound - lw.lowerBound)
        let value = scrubbing ? dragValue : current
        let segment = marker(at: value)
        return VStack(spacing: 3) {
            HStack {
                Text(formatDuration(lw.lowerBound))
                Spacer(minLength: 4)
                if let segment {
                    HStack(spacing: 4) {
                        Circle().fill(segment.color).frame(width: 6, height: 6)
                        Text(segment.kind?.label ?? "Segment").fontWeight(.semibold)
                        Text("· \(formatDuration(max(0, segment.end - value))) left")
                            .foregroundStyle(.white.opacity(0.6))
                    }
                } else if let zoneLabel {
                    Text(zoneLabel).fontWeight(.semibold)
                } else {
                    Text(formatDuration(value)).fontWeight(.semibold).monospacedDigit()
                }
                Spacer(minLength: 4)
                Text(formatDuration(lw.upperBound))
            }
            .font(.system(size: UIScale.pt(10), weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 12)

            Canvas { context, size in
                let track = CGRect(x: 0, y: size.height / 2 - 7, width: size.width, height: 14)
                context.fill(Path(roundedRect: track, cornerRadius: 7), with: .color(.white.opacity(0.14)))
                for marker in markers where marker.end > lw.lowerBound && marker.start < lw.upperBound {
                    let left = max(0, size.width * ((marker.start - lw.lowerBound) / span))
                    let right = min(size.width, size.width * ((marker.end - lw.lowerBound) / span))
                    guard right > left else { continue }
                    let rect = CGRect(x: left, y: track.minY, width: right - left, height: track.height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(marker.color))
                }
                // Ticks every ten seconds, taller every thirty.
                var tick = (lw.lowerBound / 10).rounded(.up) * 10
                while tick <= lw.upperBound {
                    let x = size.width * ((tick - lw.lowerBound) / span)
                    let tall = Int(tick) % 30 == 0
                    let rect = CGRect(x: x - 0.5, y: track.maxY + 2, width: 1, height: tall ? 7 : 4)
                    context.fill(Path(rect), with: .color(.white.opacity(tall ? 0.7 : 0.4)))
                    tick += 10
                }
                // Where you were.
                if let origin, origin >= lw.lowerBound, origin <= lw.upperBound {
                    let x = size.width * ((origin - lw.lowerBound) / span)
                    context.stroke(Path(ellipseIn: CGRect(x: x - 5, y: size.height / 2 - 5, width: 10, height: 10)),
                                   with: .color(.white.opacity(0.8)), lineWidth: 1.5)
                }
                // The dot.
                let x = size.width * ((value - lw.lowerBound) / span)
                let head = CGRect(x: x - 1.5, y: track.minY - 6, width: 3, height: track.height + 12)
                context.fill(Path(roundedRect: head, cornerRadius: 1.5), with: .color(.white))
            }
            .frame(height: 30)
            .padding(.horizontal, 12)
            .overlay {
                if tension > 0 {
                    Circle()
                        .trim(from: 0, to: tension)
                        .stroke(Color.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 26, height: 26)
                        .position(x: 12 + (width - 24) * CGFloat((value - lw.lowerBound) / span), y: 15)
                }
            }
        }
        .frame(width: width, height: Self.loupeHeight)
        // Solid underneath, glass on top. Plain regular glass is mostly
        // clear by design, and the loupe opens over the episode title — the
        // lettering read straight through it. A near-opaque dark fill under a
        // dark-tinted glass keeps the Liquid Glass edge and highlight while
        // hiding what is behind.
        // Reported as a little too solid after the first fix: 0.86 black
        // under the glass. 0.62 still hides the title's letters behind it but
        // lets the colour of the page through, so it reads as glass again.
        .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
        .glassEffect(.regular.tint(.black.opacity(0.35)), in: RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
    }

    /// The small ticks over each cut on the bar.
    private func tickMarks(window: ClosedRange<Double>, span: Double) -> some View {
        Canvas { context, size in
            guard duration > 0 else { return }
            let trackTop = (size.height - trackHeight) / 2
            for marker in markers where marker.kind != nil
                                     && !marker.ignored
                                     && marker.end > window.lowerBound
                                     && marker.start < window.upperBound {
                let mid = (marker.start + marker.end) / 2
                let x = size.width * ((mid - window.lowerBound) / span)
                let cx = min(size.width - 5, max(5, x))
                let tip = trackTop - 2.5
                var arrow = Path()
                arrow.move(to: CGPoint(x: cx, y: tip))
                arrow.addLine(to: CGPoint(x: cx - 4.5, y: tip - 6))
                arrow.addLine(to: CGPoint(x: cx + 4.5, y: tip - 6))
                arrow.closeSubpath()
                context.fill(arrow, with: .color(marker.color.opacity(1)))
            }
        }
        .allowsHitTesting(false)
    }

    /// A line from the previewed dot back to where you were, thinning as it
    /// stretches. Gone the moment the tether breaks.
    @ViewBuilder
    private func tether(width: CGFloat, window: ClosedRange<Double>) -> some View {
        if scrubbing, moved, committed == nil, let origin {
            let from = x(for: origin, width: width, in: window)
            let to = x(for: dragValue, width: width, in: window)
            let stretch = abs(to - from)
            if stretch > 4 {
                Path { path in
                    path.move(to: CGPoint(x: from, y: 22))
                    path.addQuadCurve(to: CGPoint(x: to, y: 22),
                                      control: CGPoint(x: (from + to) / 2, y: 22 + min(12, stretch / 10)))
                }
                .stroke(Color.white.opacity(0.55),
                        style: StrokeStyle(lineWidth: max(1, 3.5 - stretch / 90), lineCap: .round))
                .allowsHitTesting(false)
            }
        }
    }

    /// The ring left where you were, while a touch is down or for five seconds
    /// after a jump. Tapping it goes back.
    @ViewBuilder
    private func originRing(width: CGFloat, window: ClosedRange<Double>) -> some View {
        let spot = ringSpot ?? (scrubbing ? origin : nil)
        if let spot, spot >= window.lowerBound, spot <= window.upperBound {
            Circle()
                .strokeBorder(Color.white.opacity(0.85), lineWidth: 2)
                .background(Circle().fill(.ultraThinMaterial))
                .frame(width: 18, height: 18)
                .position(x: x(for: spot, width: width, in: window), y: 22)
                .allowsHitTesting(false)
                .transition(.opacity)
                .accessibilityElement()
                .accessibilityLabel("Where you were, \(formatDuration(spot))")
                .accessibilityIdentifier("WhereYouWere")
        }
    }

    @ViewBuilder
    private func markView(width: CGFloat, window: ClosedRange<Double>) -> some View {
        if let mark, duration > 0, mark >= window.lowerBound, mark <= window.upperBound {
            VStack(spacing: 2) {
                Text(formatDuration(mark))
                    .font(.system(size: UIScale.pt(10), weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize()
                Capsule()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 2.5, height: trackHeight + 10)
            }
            .position(x: x(for: mark, width: width, in: window), y: 22 - 6)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    /// The name of what is under the finger, and how long it lasts.
    private func segmentLabel(_ marker: Marker) -> some View {
        let seconds = Int((marker.end - marker.start).rounded())
        let length = seconds >= 60
            ? "\(seconds / 60)m \(seconds % 60)s"
            : "\(seconds)s"
        return HStack(spacing: 5) {
            Circle()
                .fill(marker.color.opacity(marker.ignored ? 0.35 : 1))
                .frame(width: 6, height: 6)
            Text(marker.kind?.label ?? "Segment")
                .fontWeight(.semibold)
            Text(length)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.6))
            if marker.ignored {
                Text("· kept")
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .font(.system(size: UIScale.pt(11)))
        .foregroundStyle(.white)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(.black.opacity(0.55)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.7))
        .fixedSize()
        .offset(y: -20)
    }

    /// How long the ring stays after a jump from the transcript. Longer than
    /// after a drag: you are reading, not looking at the bar.
    ///
    /// Longer under the screenshot run: the simulator's test driver waits for
    /// the app to go idle after every tap, and with a video and a scrolling
    /// title on screen that wait alone can use up ten seconds.
    private static let jumpRingSeconds: Double = DemoData.isEnabled ? 40 : 10

    /// "0:53 of 1:59", and ", was at 0:41" while the ring is up.
    private var spokenValue: String {
        var value = "\(formatDuration(current)) of \(formatDuration(duration))"
        if let ring = ringSpot { value += ", was at \(formatDuration(ring))" }
        return value
    }

    /// Where the ring is: after a drag, or after a jump made elsewhere that
    /// has not timed out or been used.
    private var ringSpot: Double? {
        if let ghost { return ghost }
        guard let jump = jumpOrigin, jump.id != expiredJump,
              Date.now.timeIntervalSince(jump.at) < Self.jumpRingSeconds else { return nil }
        return jump.time
    }

    private func showGhost(at time: Double, for seconds: Double = 5) {
        ghostTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { ghost = time }
        ghostTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.8)) { ghost = nil }
        }
    }

    private func clearGhost() {
        ghostTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { ghost = nil }
    }

    private func showTag(_ index: Int) {
        tagTask?.cancel()
        markTask?.cancel()
        mark = nil
        Haptics.select()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) { tagged = index }
        tagShownAt = .now
        tagTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.35)) { tagged = nil }
        }
    }

    /// The glass tag over a tapped stretch: what kind, whose ad, how long,
    /// and whether it is being skipped. Liquid Glass, as the system draws its
    /// own floating labels; it rises from the mark it names.
    @ViewBuilder
    private func segmentTag(width: CGFloat, window: ClosedRange<Double>) -> some View {
        if let tagged, markers.indices.contains(tagged), duration > 0, !scrubbing {
            let marker = markers[tagged]
            let seconds = Int((marker.end - marker.start).rounded())
            let length = seconds >= 60 ? "\(seconds / 60)m \(seconds % 60)s" : "\(seconds)s"
            let status = marker.rejected ? "Not an ad — plays" : (marker.ignored ? "Kept — plays" : "Skipped")
            let centre = x(for: (marker.start + marker.end) / 2, width: width, in: window)
            // Larger and set well above the track (pass 20): at 15/12 pt,
            // just over the scrubber, it was hard to read and sat under the
            // finger that had tapped.
            let tagWidth: CGFloat = min(width, 320)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(marker.color.opacity(1))
                        .frame(width: 8, height: 8)
                    Text(marker.kind?.label ?? "Segment")
                        .fontWeight(.semibold)
                    if !marker.sponsor.isEmpty {
                        Text(marker.sponsor)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                }
                .font(.system(size: UIScale.pt(18)))
                Text("\(formatDuration(marker.start))–\(formatDuration(marker.end)) · \(length) · \(status)")
                    .font(.system(size: UIScale.pt(15)).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(width: tagWidth, alignment: .leading)
            // Tinted dark: it floats over the episode title, and clear glass
            // over text read as two lines of text on top of each other.
            // Pass 20: at 0.5 the title behind still read through the label;
            // darker, so the label reads on its own.
            .glassEffect(.regular.tint(.black.opacity(0.78)), in: RoundedRectangle(cornerRadius: Metrics.cardCorner, style: .continuous))
            .offset(x: min(max(0, centre - tagWidth / 2), max(0, width - tagWidth)), y: -96)
            .transition(.scale(scale: 0.5, anchor: .bottom).combined(with: .opacity))
            .onTapGesture {
                tagTask?.cancel()
                withAnimation(.easeOut(duration: 0.2)) { self.tagged = nil }
            }
            // Any other tap on the player page closes it too.
            .onChange(of: SegmentTagDismiss.shared.taps) { _, _ in
                guard Date().timeIntervalSince(tagShownAt) > 0.4 else { return }
                tagTask?.cancel()
                withAnimation(.easeOut(duration: 0.2)) { self.tagged = nil }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("SegmentTag")
        }
    }

    private func showMark(at time: Double) {
        markTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { mark = time }
        markTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.8)) { mark = nil }
        }
    }

    /// Where a finger at `x` points to, in seconds.
    ///
    /// The knob is inset by half its width at both ends so it never hangs off
    /// the bar, which means the usable track is `width - knobSize` and the
    /// arithmetic has to match — getting this wrong is what used to make the
    /// last few seconds of an episode unreachable by dragging.
    private func time(at x: CGFloat, width: CGFloat, in window: ClosedRange<Double>) -> Double {
        let usable = max(1, width - knobSize)
        let clamped = min(max(x - knobSize / 2, 0), usable)
        let span = window.upperBound - window.lowerBound
        return min(max(0, window.lowerBound + Double(clamped / usable) * span), duration)
    }

    private func rebuildMarkers() {
        guard let episode else {
            markers = []
            return
        }
        var built: [Marker] = []
        // Measured silences are deliberately NOT drawn.
        //
        // They used to be, as thin blue bars, and the result was a timeline
        // that looked like a barcode on an episode where a single 46-second
        // intro had been cut. Every natural pause between sentences became a
        // stripe, so the bar appeared to be reporting hundreds of removals
        // when it was reporting one. Silences are an input to Smart Speed, not
        // a thing that was taken out of the episode, and the timeline is a map
        // of what was taken out.
        for segment in episode.adSegments {
            // Three states, and they are worth telling apart at a glance:
            // rejected, found-but-not-being-skipped under the current
            // switches, and about to be jumped.
            let rejected = segment.userVerdict == .notAnAd
            let active = !rejected && episode.skips(segment.kind, settings: settings)
                && !segment.keptByDelivery(settings)
            let colour: Color = rejected
                ? Color.gray.opacity(0.30)
                : Theme.tint(for: segment.kind).opacity(active ? 0.9 : 0.32)
            built.append(Marker(start: segment.start, end: segment.end,
                                color: colour, kind: segment.kind, ignored: !active,
                                sponsor: segment.kind == .ad ? segment.sponsor : "", rejected: rejected))
        }
        // Left in drawing order — silences underneath, segments over them.
        // `marker(at:)` skips the unnamed ones on its own, so there is no
        // need to reorder this and every reason not to.
        markers = built
        tagged = nil
    }
}

// MARK: - Audio effects

struct EffectsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var player = PlayerEngine.shared
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var headerHeight: CGFloat = 0
    @State private var showChartKey = false
    /// Pass 32 (his 7 Oct request): the chart can be folded to one line,
    /// made taller or shorter with the grabber under it, and kept at the top
    /// while the controls scroll (when the sheet has room for that).
    @AppStorage("sound.chart.pinned") private var chartPinPreferred = true
    @AppStorage("sound.chart.collapsed") private var chartCollapsed = false
    @AppStorage("sound.chart.plotHeight") private var chartPlotHeight: Double = 96
    @State private var resizingFrom: Double?
    /// The pinned header's height less its plot, measured (≈140 points at
    /// the default text size).
    @State private var headerOverhead: CGFloat = 150
    /// Pass 33 (A04): what the controls edit — the app default, or the
    /// playing show's own settings.
    enum Scope: Hashable { case allShows, show }
    @State private var scope: Scope = .allShows
    @State private var scopeChosen = false
    /// Pass 58: the scope was set to what is playing (on opening, or when
    /// the speakers changed), not chosen — so nothing is written.
    @State private var scopeFollowsPlayer = false
    @State private var confirmReset = false
    @State private var confirmNeutral = false
    @State private var resetUndo: SoundResetUndo?
    @Environment(\.modelContext) private var context

    /// The controls that aren't part of the sound model, as one comparable
    /// value. Strings rather than a struct so no `Equatable` conformance has
    /// to be written or kept in step.
    private var otherFingerprint: String {
        [settings.smartSpeedEnabled, settings.monoDownmix,
         settings.volumeNormalizationEnabled, settings.evenOutVolumeEnabled].map { $0 ? "1" : "0" }.joined()
        + String(format: "|%.2f|%.2f", settings.smartSpeedAggressiveness, settings.evenOutVolumeStrength)
    }

    // The body is split into small pieces on purpose. A single List with a
    // dozen children and a couple of conditionals is enough to make Swift's
    // type checker give up — which is exactly what it did here.
    var body: some View {
        GeometryReader { geometry in
            let canPin = Self.chartCanPin(size: geometry.size, accessibilityText: dynamicTypeSize.isAccessibilitySize)
            let pinChart = canPin && chartPinPreferred
                // Never more than ~40 % of the sheet, so the equalizer and
                // the fixes keep the larger share (his 2 Oct note).
                && headerHeight <= geometry.size.height * 0.42
            let tallest = Self.tallestPlot(sheetHeight: geometry.size.height, pinned: pinChart, overhead: headerOverhead)
            List {
                scopeSection
                if !pinChart {
                    chartHeader(compact: false, canPin: canPin, tallest: tallest).plainRow(top: 0, bottom: 0)
                }
                // Pass 30 (his request): the chart's key sits right under the
                // chart, folded away until asked for, instead of at the very
                // bottom of the sheet. Same in landscape, where the chart
                // scrolls with the list instead of being pinned.
                DisclosureGroup(isExpanded: $showChartKey) {
                    chartDetails.plainRow(top: 0, bottom: 0)
                } label: {
                    Label("What the Chart Shows", systemImage: "chart.xyaxis.line")
                        .font(.subheadline.weight(.semibold))
                }
                .tint(.secondary)
                .accessibilityIdentifier("sound.chartKeyDisclosure")
                .contentRow()
                speechSection
                SoundEditorSections(state: binding(\.sound))
                listeningSection
                resetSection
                BottomClearance()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .all)
            .legibleOnTint()
            .accessibilityIdentifier("sound.settings")
            .accessibilityValue(DemoData.isEnabled ? testState(size: geometry.size, pinned: pinChart) : "")
            .onChange(of: geometry.size) { headerHeight = 0 }
            .onChange(of: dynamicTypeSize) { headerHeight = 0 }
            .safeAreaInset(edge: .top, spacing: 0) {
                if pinChart {
                    chartHeader(compact: true, canPin: true, tallest: tallest)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("sound.pinnedHeader")
                        .glassEffect(.regular.tint(.black.opacity(0.18)),
                                     in: .rect(cornerRadius: Metrics.panelCorner))
                        .padding(.horizontal, 6)
                }
            }
        }
        .navigationTitle("Speed and Audio")
        .watchName("Speed and Audio")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") { dismiss() } }
        // Two observers, not thirteen. Each `.onChange` wraps the whole view
        // in another generic type, and a stack of them is what once made the
        // compiler give up here. The sound model is one Equatable value; a
        // slider drag changes it many times a second, so it is applied at
        // most ~30 times a second.
        .onChange(of: settings.sound(normalizationGain: nil)) { _, _ in player.applyAudioSettingsSoon() }
        .onChange(of: otherFingerprint) { _, _ in player.applyAudioSettings() }
        .onDisappear { player.applyAudioSettings() }
        .onAppear {
            // It opens on what is playing.
            guard !scopeChosen else { return }
            scopeChosen = true
            followPlayer()
        }
        // Pass 58 (his 6 Nov report: "when that page is minimized, it
        // reverts back to the This Show settings"): the scope chosen is what
        // plays for this show from now on, and stays after closing. Both
        // sets are kept. With "Remember for Each Speaker" on, the choice is
        // for the speakers or headphones in use.
        .onChange(of: scope) { _, new in
            if scopeFollowsPlayer { scopeFollowsPlayer = false; return }
            guard let show else { return }
            show.chooseOwnSound(new == .show, on: SoundOutputs.current)
            DeferredSave.request(context)
            player.refreshShowSound(force: true)
            BackgroundLog.shared.note("Speed and Audio: \(show.title) plays \(new == .show ? "its own settings" : "your default")"
                + (show.ownSoundUse == .outputs ? " on \(SoundOutputs.name(SoundOutputs.current))" : ""))
        }
        // Another speaker: show what plays on it.
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: RunLoop.main)) { _ in
            player.refreshShowSound()
            followPlayer()
        }
        .alert("Reset \(show?.title ?? "this show")?", isPresented: $confirmNeutral) {
            if let show {
                Button("Reset \(show.title)", role: .destructive) { resetShowToNeutral(show) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(show?.title ?? "This show") keeps its own settings, set to how PodSkipper starts: 1×, with Smart Speed, Volume Normalization, Even Out Volume, the equalizer and every sound fix off, and the equalizer flat. Your default doesn't change. You can undo this until you close Speed and Audio.")
        }
        .alert(scope == .show ? "Use your default for this show?" : "Reset Speed and Audio?",
               isPresented: $confirmReset) {
            if scope == .show, let show {
                Button("Use My Default for \(show.title)", role: .destructive) { reset(shows: [show], app: false) }
            } else {
                Button("Reset My Default", role: .destructive) { reset(shows: [], app: true) }
                let own = showsWithOwnSound
                if !own.isEmpty {
                    Button("Reset My Default and \(own.count) Show\(own.count == 1 ? "" : "s")", role: .destructive) {
                        reset(shows: own, app: true)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(resetMessage)
        }
    }

    // MARK: Pass 33 — which settings, and putting them back

    private var show: Podcast? { player.currentEpisode?.podcast }

    /// The demo library's UI tests read the sheet's state from here.
    private func testState(size: CGSize, pinned: Bool) -> String {
        let layout = "layout \(Int(size.width))x\(Int(size.height)) header \(Int(headerHeight)) pinned \(pinned ? "true" : "false")"
        let own: String = show?.hasOwnSound == true ? "true" : "false"
        let scoped = " scope \(scope == .show ? "show" : "all") own \(own) speed \(current.speed)"
        let hearing: String = player.playingShowSound == nil ? "default" : "episode"
        let use: String = show?.ownSoundUse.rawValue ?? "-"
        return layout + scoped + " playing \(player.playbackRate) hearing \(hearing) use \(use)"
    }

    /// The scope of what is playing, set without writing anything.
    private func followPlayer() {
        let playing: Scope = player.playingShowSound != nil ? .show : .allShows
        guard scope != playing else { return }
        scopeFollowsPlayer = true
        scope = playing
    }
    private var editingShow: Podcast? { scope == .show ? show : nil }

    /// What the controls show: the show's settings (own, or inherited until
    /// changed), or the app default.
    private var current: SoundProfile { settings.profile(for: editingShow) }

    private func binding<T>(_ path: WritableKeyPath<SoundProfile, T>) -> Binding<T> {
        Binding(get: { current[keyPath: path] }, set: { value in
            var changed = current
            changed[keyPath: path] = value
            write(changed)
        })
    }

    /// The first change for a show saves a complete copy as its own; after
    /// that the default no longer reaches it.
    private func write(_ profile: SoundProfile) {
        resetUndo = nil
        if let show = editingShow {
            show.setOwnSound(profile)
            // Edited on This Show: these are what play here now.
            if !show.ownSoundPlays(on: SoundOutputs.current) { show.chooseOwnSound(true, on: SoundOutputs.current) }
            DeferredSave.request(context)
        } else {
            settings.profile = profile
        }
        // Pass 55: the set being edited is the set being heard, so its saved
        // speed is what plays.
        if abs(player.playbackRate - profile.speed) > 0.001 { player.playbackRate = profile.speed }
        player.applyAudioSettingsSoon()
    }

    @ViewBuilder
    private var scopeSection: some View {
        if let show {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Settings for", selection: $scope) {
                    Text("All Shows").tag(Scope.allShows)
                    Text("This Show").tag(Scope.show)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("sound.scope")
                Text(scopeNote(show))
                    .font(.footnote).foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("sound.scopeNote")
            }
            .contentRow()
            if show.hasOwnSound {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Remember for Each Speaker", isOn: Binding(
                        get: { show.ownSoundUse == .outputs },
                        set: { on in
                            show.rememberOwnSoundPerOutput(on, current: SoundOutputs.current)
                            DeferredSave.request(context)
                            player.refreshShowSound(force: true)
                            followPlayer()
                        }))
                    .accessibilityIdentifier("sound.perOutput")
                    Text(outputNote(show))
                        .font(.footnote).foregroundStyle(.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("sound.perOutputNote")
                }
                .contentRow()
            }
        }
    }

    /// Pass 58: what "Remember for Each Speaker" does, with the outputs.
    private func outputNote(_ show: Podcast) -> String {
        let now = SoundOutputs.name(SoundOutputs.current)
        guard show.ownSoundUse == .outputs else {
            return "On: This Show or All Shows is remembered for \(now), and other speakers and headphones play your default until you choose."
        }
        let saved = Array(Set(show.ownSoundOutputs.map(\.displayName))).sorted()
        return saved.isEmpty
            ? "\(show.title)'s own settings play on no speaker yet: choose This Show while listening on one. Now: \(now)."
            : "\(show.title)'s own settings play on \(ListFormatter.localizedString(byJoining: saved)); everything else plays your default. Now: \(now)."
    }

    private func scopeNote(_ show: Podcast) -> String {
        switch (scope, show.hasOwnSound) {
        case (.show, true): "\(show.title)'s own settings are playing, and stay after you close this. Changes here apply only to it."
        case (.show, false): "\(show.title) follows your default. A change here gives it its own settings, starting from your default."
        case (.allShows, true): "Your default is playing for \(show.title), and stays after you close this. Its own settings are kept: choose This Show to play them. Changes here apply to every show using your default."
        case (.allShows, false): "Your default for every show, including \(show.title)."
        }
    }

    @ViewBuilder
    private var resetSection: some View {
        SectionHeader("Reset")
        if let undo = resetUndo {
            Button("Undo Reset") {
                undo.restore(settings: settings)
                DeferredSave.request(context)
                resetUndo = nil
                player.applyAudioSettings()
            }
            .accessibilityIdentifier("sound.undoReset")
            .contentRow()
        }
        if scope == .show, let show {
            Button("Reset This Show…", role: .destructive) { confirmNeutral = true }
                .disabled(show.hasOwnSound && settings.profile(for: show).isNeutral)
                .accessibilityIdentifier("sound.resetShow")
                .contentRow()
            Button("Use My Default for This Show", role: .destructive) { confirmReset = true }
                .disabled(!show.hasOwnSound)
                .accessibilityIdentifier("sound.useDefault")
                .contentRow()
        } else {
            Button("Reset Speed and Audio…", role: .destructive) { confirmReset = true }
                .accessibilityIdentifier("sound.resetAll")
                .contentRow()
        }
    }

    private var showsWithOwnSound: [Podcast] {
        ((try? context.fetch(FetchDescriptor<Podcast>())) ?? []).filter(\.hasOwnSound)
    }

    private var resetMessage: String {
        if scope == .show, let show {
            return "\(show.title)'s own speed, Smart Speed, levels, equalizer and fixes are removed, and it plays with your default. You can undo this until you close Speed and Audio."
        }
        let own = showsWithOwnSound.count
        return "Speed 1×, with Smart Speed, Volume Normalization, Even Out Volume, Mono, the equalizer and every sound fix off, and the equalizer flat — how PodSkipper starts."
            + (own > 0 ? " \(own) show\(own == 1 ? " has" : "s have") \(own == 1 ? "its" : "their") own settings; they keep them unless you reset them too." : "")
            + " You can undo this until you close Speed and Audio."
    }

    private func reset(shows: [Podcast], app: Bool) {
        resetUndo = SoundResetUndo(settings: settings, shows: shows)
        if app { settings.resetSoundToDefaults() }
        for show in shows { show.useDefaultSound() }
        DeferredSave.request(context)
        player.playbackRate = settings.profile(for: editingShow).speed
        player.applyAudioSettings()
        Feel.warning.play()
        BackgroundLog.shared.note("Speed and Audio reset" + (app ? " (default)" : "") + (shows.isEmpty ? "" : " · \(shows.count) show\(shows.count == 1 ? "" : "s") back to the default"))
    }

    /// Pass 55: the show keeps settings of its own, set to how PodSkipper
    /// starts — unlike Use My Default, which makes it follow the default.
    private func resetShowToNeutral(_ show: Podcast) {
        resetUndo = SoundResetUndo(settings: settings, shows: [show])
        show.setOwnSound(.neutral)
        DeferredSave.request(context)
        player.playbackRate = settings.profile(for: editingShow).speed
        player.applyAudioSettings()
        Feel.warning.play()
        BackgroundLog.shared.note("Speed and Audio: \(show.title) reset to how PodSkipper starts (its own settings)")
    }

    /// Pinning needs a tall portrait sheet: the large detent (~610 points of
    /// content on an iPhone 16 Pro) has room for the chart and the controls;
    /// landscape, the medium detent and accessibility text sizes don't.
    static func chartCanPin(size: CGSize, accessibilityText: Bool) -> Bool {
        !accessibilityText && size.height > size.width && size.height >= 560
    }

    /// The tallest the plot may be made: pinned, the whole header (plot plus
    /// `overhead`, the measured speed line, zone names, change line and
    /// grabber) stays inside the 42 % pinning allows — otherwise making the
    /// chart taller silently unpinned it (Pass 32 simulator run); scrolling
    /// with the list, up to 220.
    static func tallestPlot(sheetHeight: CGFloat, pinned: Bool, overhead: CGFloat) -> Double {
        pinned ? Double(max(chartShortest, min(200, sheetHeight * 0.42 - overhead - 6))) : 220
    }
    static let chartShortest = 64.0

    private func chartHeader(compact: Bool, canPin: Bool, tallest: Double) -> some View {
        let height = min(tallest, max(Self.chartShortest, chartPlotHeight))
        return VStack(spacing: 0) {
            HStack(spacing: 2) {
                PlaybackSpeedLine()
                Button {
                    withAnimation(.smooth(duration: 0.25)) { chartCollapsed.toggle() }
                } label: {
                    Image(systemName: chartCollapsed ? "chevron.down" : "chevron.up")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 36, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.quiet)
                .accessibilityLabel(chartCollapsed ? "Show Chart" : "Hide Chart")
                .accessibilityIdentifier("sound.chart.collapse")
                if canPin {
                    Button {
                        withAnimation(.smooth(duration: 0.25)) { chartPinPreferred.toggle() }
                    } label: {
                        Image(systemName: compact ? "pin.fill" : "pin")
                            .font(.footnote.weight(.semibold))
                            .frame(width: 36, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(compact ? Theme.accentHot : Color.quietLabel)
                    .accessibilityLabel(compact ? "Let the Chart Scroll" : "Keep the Chart at the Top")
                    .accessibilityHint(compact ? "The chart scrolls away with the controls." : "The chart stays in view while you scroll the controls.")
                    .accessibilityIdentifier("sound.chart.pin")
                    .padding(.trailing, 8)
                }
            }
            if chartCollapsed {
                Text(SoundGuide.summary(settings.sound(for: editingShow, normalizationGain: player.currentEpisode?.normalizationGain),
                                        levelling: current.normalize))
                    .font(.footnote)
                    .foregroundStyle(.quiet)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("sound.chart.collapsedSummary")
            } else {
                EQCurvePanel(sound: settings.sound(for: editingShow, normalizationGain: player.currentEpisode?.normalizationGain),
                             presetName: current.sound.equalizerOn ? current.sound.preset : nil,
                             levelling: current.normalize,
                             evenOut: current.evenOut,
                             // Plot and the one-line change note only: the key
                             // lives in the "What the Chart Shows" fold below.
                             presentation: .compactPlot,
                             plotHeight: CGFloat(height),
                             onStrength: { repair, value in
                                 var changed = current
                                 changed.sound.setStrength(repair, value)
                                 write(changed)
                             })
                resizeGrabber(height: height, tallest: tallest)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
            if compact {
                headerHeight = $0
                if !chartCollapsed, $0 > height { headerOverhead = $0 - CGFloat(height) }
            }
        }
    }

    /// The grabber under the chart: drag it down for a taller chart, up for
    /// a shorter one. VoiceOver adjusts it with swipes up and down.
    private func resizeGrabber(height: Double, tallest: Double) -> some View {
        Capsule()
            .fill(.secondary.opacity(resizingFrom == nil ? 0.5 : 0.9))
            .frame(width: 40, height: 5)
            .frame(maxWidth: .infinity, minHeight: 22)
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 3)
                .onChanged { value in
                    let start = resizingFrom ?? height
                    if resizingFrom == nil { resizingFrom = height }
                    chartPlotHeight = min(tallest, max(Self.chartShortest, start + Double(value.translation.height)))
                }
                .onEnded { _ in resizingFrom = nil })
            .sensoryFeedback(.selection, trigger: Int(chartPlotHeight / 24))
            .accessibilityElement()
            .accessibilityLabel("Chart height")
            .accessibilityValue("\(Int(height)) points")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: chartPlotHeight = min(tallest, height + 24)
                case .decrement: chartPlotHeight = max(Self.chartShortest, height - 24)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("sound.chart.resize")
    }

    private var chartDetails: some View {
        EQCurvePanel(sound: settings.sound(for: editingShow, normalizationGain: player.currentEpisode?.normalizationGain),
                     presetName: current.sound.equalizerOn ? current.sound.preset : nil,
                     levelling: current.normalize,
                     evenOut: current.evenOut,
                     presentation: .details)
    }

    @ViewBuilder
    private var speechSection: some View {
        @Bindable var settings = settings

        SectionHeader("Speech")


        ToggleRow(title: "Smart Speed",
                  subtitle: "Shortens pauses using the silence map measured during processing.",
                  symbol: "hare.fill", tint: Theme.accentWarm,
                  isOn: binding(\.smartSpeed))
            .contentRow()

        if current.smartSpeed {
            smartSpeedSlider
        }

        ToggleRow(title: "Volume Normalization",
                  subtitle: "Keeps every show at the same overall loudness.",
                  symbol: "speaker.wave.2.fill", tint: .green,
                  isOn: binding(\.normalize))
            .contentRow()

        // Pass 29: the fix that was missing. Every other control shapes tone;
        // none brought a quiet guest and a loud host closer together within
        // an episode. A gentle compressor does that (what radio and podcast
        // engineers ride faders or use a leveller for). Not a tone change, so
        // the chart describes it rather than drawing it.
        ToggleRow(title: "Even Out Volume",
                  subtitle: "Brings loud and quiet voices in the same episode closer together, so you don't keep reaching for the volume.",
                  symbol: "waveform.path", tint: .green,
                  isOn: binding(\.evenOut))
            .contentRow()

        if current.evenOut {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Gentle").font(.footnote).foregroundStyle(.quiet)
                    Spacer()
                    Text("Strong").font(.footnote).foregroundStyle(.quiet)
                }
                Slider(value: binding(\.evenOutStrength), in: 0...1)
                    .feelSteps(current.evenOutStrength, step: 0.25)
                    .tint(.green)
                    .accessibilityLabel("Even Out Volume strength")
            }
            .padding(.leading, 38)
            .contentRow()
        }

        // Pass 33 (A04): the speed episodes start at, saved for all shows or
        // this show. The player's speed buttons change only what is playing.
        Stepper(value: binding(\.speed), in: 0.5...3, step: 0.05) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Starting Speed  \(current.speed, specifier: "%g")×").font(.body.monospacedDigit())
                    .accessibilityIdentifier("sound.startingSpeed.value")
                Text("Where each episode starts. The player's speed buttons change only what's playing.")
                    .font(.footnote).foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("sound.startingSpeed")
        .contentRow()
    }

    private var smartSpeedSlider: some View {
        @Bindable var settings = settings
        // Computed outside the Text. Arithmetic inside a string interpolation
        // inside a ViewBuilder is a reliable way to stall the type checker.
        let percent = Int(current.smartSpeedAmount * 100)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Shorten pauses by").font(.footnote)
                Spacer()
                Text("\(percent)%")
                    .font(.footnote.monospacedDigit().weight(.semibold))
            }
            Slider(value: binding(\.smartSpeedAmount), in: 0.2...1.0)
                .feelSteps(current.smartSpeedAmount, step: 0.1)
                .tint(Theme.accentWarm)
        }
        .contentRow()
    }

    @ViewBuilder
    private var listeningSection: some View {
        @Bindable var settings = settings

        SectionHeader("Listening")

        ToggleRow(title: "Mono",
                  subtitle: "For one-earbud listening.",
                  symbol: "circle.lefthalf.filled", tint: .purple,
                  isOn: $settings.monoDownmix)
            .contentRow()
    }
}

/// One consistent row for every audio switch.
struct ToggleRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    @Binding var isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: UIScale.pt(16)))
                    .foregroundStyle(isOn ? AnyShapeStyle(tint) : AnyShapeStyle(.quiet))
                    .frame(width: 26)
                Text(title).font(.body)
                Spacer()
                Toggle("", isOn: $isOn).labelsHidden().tint(tint).accessibilityLabel(title)
            }
            Text(subtitle)
                .font(.footnote)
                .foregroundStyle(.quiet)
                .padding(.leading, 38)
        }
    }
}

// MARK: - Standalone transcript screen

struct TranscriptView: View {
    let episode: Episode
    @State private var search = ""
    @State private var player = PlayerEngine.shared

    private var lines: [TimedLine] {
        let all = episode.timedTranscript
        guard !search.isEmpty else { return all }
        return all.filter { $0.text.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        Group {
            if episode.timedTranscript.isEmpty {
                ContentUnavailableView("No transcript yet",
                    systemImage: "text.alignleft",
                    description: Text("Process this episode and the transcript is saved automatically."))
            } else {
                List {
                    ForEach(lines) { line in
                        Button {
                            if player.currentEpisode !== episode { player.load(episode, autoplay: false) }
                            player.jump(to: line.start)
                            player.play()
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Text(formatDuration(line.start))
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.quiet)
                                    .frame(width: 44, alignment: .leading)
                                Text(line.text).font(.callout)
                                    .multilineTextAlignment(.leading)
                                    .foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.plain)
                        .contentRow()
                    }
                    BottomClearance()
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Transcript")
        .watchName("Transcript")
        .navigationBarTitleDisplayMode(.inline)
        .amoledScreen()
        .searchable(text: $search, prompt: "Search this episode")
    }
}

// MARK: - AirPlay

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(Theme.accentHot)
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: - Speech repairs

/// The equalizer and the speech repairs: every control that shapes the
/// sound, editing one `SoundState`. Used for the app default (Speed and
/// Audio) and for a show's own sound, so both are exactly the same controls.
///
/// A real `View` rather than more `@ViewBuilder` children of `EffectsView`:
/// with these inline the compiler gave up on that `List` with "unable to
/// type-check this expression in reasonable time". Splitting a section into a
/// real `View` cuts it out of the enclosing body's inference entirely.
///
/// One row per problem. The De-esser and Voice Boost used to have rows of
/// their own as well; they are Reduce Sibilance and Enhance Dialogue now.
struct SoundEditorSections: View {
    @Binding var state: SoundState

    var body: some View {
        Group {
            SectionHeader(title: "Equalizer") {
                Toggle("", isOn: $state.equalizerOn).labelsHidden()
                    .accessibilityLabel("Equalizer")
                    .accessibilityIdentifier("sound.eq.enabled")
            }

            EQPresetPicker(state: $state)
                .contentRow()
                .disabled(!state.equalizerOn)

            EQBandSliders(state: $state)
                .frame(height: 200)
                .plainRow(top: 4, bottom: 12)

            SectionHeader("Fix How It Sounds")

            Text("Each fix is added on top of the equalizer preset, and the equalizer's sliders move with it. On the chart, each fix is drawn in the colour of the part of the sound it changes.")
                .font(.footnote)
                .foregroundStyle(.quiet)
                .plainRow(top: 0, bottom: 4)

            ForEach(Repair.allCases) { repair in
                row(repair)
            }
        }
    }

    private func row(_ repair: Repair) -> some View {
        let strength: Binding<Double>? = repair.range == nil ? nil : Binding(
            get: { state.strength(repair) },
            set: { state.setStrength(repair, $0) })
        return RepairRow(title: repair.title,
                         plain: repair.plain,
                         technical: repair.technical,
                         symbol: repair.symbol,
                         isOn: Binding(get: { state.isOn(repair) },
                                       set: { state.setRepair(repair, on: $0) }),
                         strength: strength,
                         range: repair.range ?? 0...1,
                         tint: repair.chartColor)
    }
}


/// The player's star.
///
/// Reported as lagging before it filled. The icon waited on the save: the tap
/// changed the episode, saved the whole store on the spot — which also sets
/// every list watching episodes re-fetching — and only then drew. Now the icon
/// flips from its own state the instant it is pressed, and the save follows a
/// moment later, off the tap.
///
/// White when filled, like the bookmark beside it. Every control on the Now
/// Playing screen is one colour, and on/off is carried by the filled glyph —
/// a yellow star was the only coloured control there.
struct StarButton: View {
    let episode: Episode
    let size: CGFloat
    @Environment(\.modelContext) private var context
    @State private var starred: Bool?

    private var isOn: Bool { starred ?? episode.isStarred }

    var body: some View {
        GlassIconButton(symbol: isOn ? "star.fill" : "star",
                        size: size,
                        label: isOn ? "Unsave" : "Save Episode") {
            let new = !isOn
            starred = new
            Haptics.toggle(on: new)
            episode.isStarred = new
            DeferredSave.request(context)
        }
        .symbolEffect(.bounce.up, options: .speed(1.6), value: isOn)
        .onChange(of: episode.guid) { _, _ in starred = nil }
        .onChange(of: episode.isStarred) { _, value in
            if starred != nil, starred != value { starred = value }
        }
    }
}

/// A save a moment after the last change, rather than on the tap.
@MainActor
enum DeferredSave {
    private static var pending: Task<Void, Never>?

    static func request(_ context: ModelContext, after delay: Duration = .milliseconds(700)) {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            context.saveOrReport()
            LibraryIndexStatus.shared.refreshCounts()
        }
    }
}


/// Video or audio only, for a video episode.
///
/// The sound is always the audio engine's — every audio setting applies —
/// and the picture follows it (`VideoSync`). Switching never touches the
/// sound, so it is instant and cannot fall out of step; with Audio chosen the
/// picture is not decoded at all. Ad skipping is seeking, so the picture
/// jumps with the sound.
struct VideoModeToggle: View {
    /// False in the player's top bar, which has one row of height to give;
    /// the player shows the problem line under the picture instead.
    var showsProblem = true
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var player = PlayerEngine.shared
    @Namespace private var glass

    var body: some View {
        VStack(spacing: 6) {
            toggle
            if showsProblem, let problem = player.videoSync.problem, player.prefersVideo {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
    }

    private var toggle: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 4) {
                option("Video", symbol: "play.rectangle.fill", selected: player.prefersVideo) {
                    player.prefersVideo = true
                }
                option("Audio", symbol: "waveform", selected: !player.prefersVideo) {
                    player.prefersVideo = false
                }
            }
            .padding(3)
            .glassEffect(.regular, in: Capsule())
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("VideoModeToggle")
    }

    private func option(_ title: String, symbol: String, selected: Bool,
                        action: @escaping () -> Void) -> some View {
        Button {
            guard !selected else { return }
            Haptics.select()
            withAnimation(.snappy(duration: 0.3)) { action() }
        } label: {
            Group {
                if typeSize.isAccessibilitySize {
                    Image(systemName: symbol)
                        .font(.system(size: 22, weight: .semibold))
                        .frame(width: 44, height: 44)
                } else {
                    Label(title, systemImage: symbol)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
            }
                .foregroundStyle(selected ? Color.black : Color.white)
                .background {
                    if selected {
                        Capsule().fill(.white).matchedGeometryEffect(id: "pick", in: glass)
                    }
                }
                .contentShape(TapTarget())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        // Not just "Audio": the Speed and Audio button already answers to
        // that, and a test tapping "Audio" opened the wrong thing.
        .accessibilityLabel(title == "Audio" ? "Audio Only" : "Show Video")
        .accessibilityIdentifier(title == "Audio" ? "VideoModeAudio" : "VideoModeVideo")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Full screen video

/// The picture, filling the screen, with the app's own transport over it.
///
/// Not `AVPlayerViewController`: its controls would drive the muted video
/// player, which follows the sound rather than leading it, so its scrubber
/// would fight `VideoSync` and know nothing about the ad cuts. These are the
/// same controls as the player screen, drawn over the picture, and they act on
/// the sound as everything else in the app does.
struct FullScreenVideo: View {
    @Binding var pictureInPictureActive: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var player = PlayerEngine.shared
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    /// How far the picture has been pulled down, in points. Zero at rest.
    @State private var pull: CGFloat = 0
    /// Whether the current drag is a pull-down (decided once, on its first
    /// movement), so a sideways drag never starts one halfway through.
    @State private var pulling: Bool?

    /// Past this, or with a fast enough flick, letting go leaves full screen.
    private static let dismissDistance: CGFloat = 120
    private static let dismissFlick: CGFloat = 900

    /// 0 at rest, 1 when pulled about a third of the way down the screen.
    private var pullProgress: CGFloat { min(1, pull / 320) }

    var body: some View {
        ZStack {
            // Fades as the picture is pulled, so the player shows through
            // behind it — the same cue Apple's video player gives.
            Color.black
                .opacity(1 - 0.85 * pullProgress)
                .ignoresSafeArea()
            if let output = player.videoOutput {
                VideoSurface(player: output, pictureInPictureActive: $pictureInPictureActive)
                    .accessibilityIdentifier("FullscreenVideo")
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    // Follows the finger down and shrinks a little.
                    .scaleEffect(1 - 0.18 * pullProgress)
                    .offset(y: pull)
            } else {
                ProgressView().tint(.white)
            }
            if showControls && pull == 0 { controls.transition(.opacity) }
        }
        .presentationBackground(.clear)
        .statusBarHidden(!showControls)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeOut(duration: 0.2)) { showControls.toggle() }
            Haptics.select()
            if showControls { scheduleHide() }
        }
        // A plain `.gesture`, not simultaneous: the transport buttons still
        // take their taps (a drag needs 12pt of movement to begin), and a
        // pull that starts on a button pulls the picture rather than also
        // pressing it.
        .gesture(pullToDismiss)
        .onAppear { scheduleHide() }
        .onDisappear { hideTask?.cancel() }
        .persistentSystemOverlays(showControls ? .automatic : .hidden)
        // VoiceOver's two-finger scrub leaves, as the chevron does.
        .accessibilityAction(.escape) { dismiss() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("FullScreenVideo")
    }

    /// Swipe down to leave full screen (pass 16). A `.fullScreenCover` has no
    /// interactive dismissal of its own; only the chevron worked.
    private var pullToDismiss: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                if pulling == nil {
                    let t = value.translation
                    pulling = t.height > 0 && t.height > abs(t.width)
                }
                guard pulling == true else { return }
                // A little resistance upward, none downward.
                let dy = value.translation.height
                pull = dy > 0 ? dy : dy / 4
            }
            .onEnded { value in
                defer { pulling = nil }
                guard pulling == true else { return }
                let flick = value.predictedEndTranslation.height - value.translation.height
                if pull > Self.dismissDistance || (pull > 30 && flick > Self.dismissFlick) {
                    Haptics.select()
                    dismiss()
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { pull = 0 }
                }
            }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { showControls = false }
        }
    }

    private var controls: some View {
        VStack {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Leave full screen")
                .accessibilityIdentifier("LeaveFullScreen")
                Spacer()
                Text(player.currentEpisode?.title ?? "")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16)
            Spacer()
            FullScreenTransport()
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
        }
        .foregroundStyle(.white)
    }
}

/// Pass 51: the player's controls in one row while the transcript has the
/// page — the episode, back, play/pause, forward, and how far along.
/// Its own view, since it reads the playhead.
struct TranscriptReadingBar: View {
    @State private var player = PlayerEngine.shared

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                Text(player.currentEpisode?.title ?? "")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { player.skipBackward(); Haptics.select() } label: {
                    Image(systemName: "gobackward.15").font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Skip back")
                Button { player.togglePlayPause(); Haptics.select() } label: {
                    Image(systemName: player.showsPause ? "pause.fill" : "play.fill")
                        .font(.title2.weight(.bold))
                        .frame(width: 44, height: 44)
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(player.showsPause ? "Pause" : "Play")
                .accessibilityIdentifier("TranscriptBarPlay")
                Button { player.skipForward(); Haptics.select() } label: {
                    Image(systemName: "goforward.30").font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Skip forward")
            }
            HStack(spacing: 8) {
                Text(formatDuration(player.currentTime))
                Capsule().fill(.white.opacity(0.2))
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule().fill(.white)
                                .frame(width: proxy.size.width * CGFloat(player.duration > 0
                                    ? min(1, max(0, player.currentTime / player.duration)) : 0))
                        }
                    }
                    .frame(height: 3)
                Text("-" + formatDuration(max(0, player.duration - player.currentTime)))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.quiet)
            .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("TranscriptReadingBar")
    }
}

/// Its own view: it reads the playhead, which changes five times a second.
private struct FullScreenTransport: View {
    @State private var player = PlayerEngine.shared

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 28) {
                Button { player.skipBackward(); Haptics.select() } label: {
                    Image(systemName: "gobackward.15").font(.title2.weight(.semibold))
                }
                Button { player.togglePlayPause(); Haptics.select() } label: {
                    Image(systemName: player.showsPause ? "pause.fill" : "play.fill")
                        .font(.system(size: 30, weight: .bold))
                        .frame(width: 60, height: 60)
                }
                Button { player.skipForward(); Haptics.select() } label: {
                    Image(systemName: "goforward.30").font(.title2.weight(.semibold))
                }
            }
            HStack(spacing: 10) {
                Text(formatDuration(player.currentTime)).font(.caption.monospacedDigit())
                Capsule().fill(.white.opacity(0.25)).frame(height: 4)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule().fill(.white)
                                .frame(width: proxy.size.width * CGFloat(min(1, max(0, player.duration > 0 ? player.currentTime / player.duration : 0))))
                        }
                    }
                    .frame(height: 4)
                Text(formatDuration(player.duration)).font(.caption.monospacedDigit())
            }
        }
        .foregroundStyle(.white)
    }
}


/// Watches the playhead for the live transcript and reports which line it is
/// in. Draws nothing: it exists so that the five-times-a-second read of
/// `currentTime` belongs to this body and not to the transcript's.
/// The paragraph being said. Only this one view reads the playhead, so only
/// it redraws as the words light up — not the whole transcript.
struct ActiveParagraph: View {
    let text: (Double) -> AttributedString
    @State private var player = PlayerEngine.shared

    var body: some View {
        Text(text(player.currentTime))
    }
}

struct PlayheadLineWatcher: View {
    let episode: Episode?
    let lines: [TimedLine]
    @Binding var activeIndex: Int?
    @State private var player = PlayerEngine.shared

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: player.currentTime, initial: true) { _, now in
                let found = player.currentEpisode === episode ? Self.line(at: now, in: lines) : nil
                if found != activeIndex { activeIndex = found }
            }
    }

    /// Lines are in time order: a binary search, not a walk.
    static func line(at time: Double, in lines: [TimedLine]) -> Int? {
        var low = 0, high = lines.count - 1
        while low <= high {
            let mid = (low + high) / 2
            if time < lines[mid].start { high = mid - 1 }
            else if time >= lines[mid].end { low = mid + 1 }
            else { return mid }
        }
        return nil
    }
}

// MARK: - Pass 46: Apple Podcasts 27.2's player controls

/// The speed, at the left of the transport row, as Apple Podcasts shows it:
/// the current speed as its label; a tap opens the speeds and Enhance
/// Dialogue; touch, hold and slide up or down changes it in 0.05 steps
/// (Apple's iOS 27 guide: "touch and hold … then slide your finger up or
/// down to choose a speed").
struct PlaybackSpeedButton: View {
    let openSound: () -> Void
    @State private var player = PlayerEngine.shared
    @State private var showing = false
    @State private var dragFrom: Double?
    /// A hold-and-slide ends with the button's own tap; that one is ignored.
    @State private var slid = false

    static let presets: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]

    static func label(_ rate: Double) -> String {
        let rounded = (rate * 100).rounded() / 100
        return abs(rounded - 1) < 0.001 ? "1×" : String(format: "%g×", rounded)
    }

    static func clamped(_ rate: Double) -> Double { min(3, max(0.5, (rate * 20).rounded() / 20)) }

    var body: some View {
        Button {
            if slid { slid = false; return }
            showing = true
        } label: {
            Text(Self.label(player.playbackRate))
                .font(.system(size: UIScale.pt(16), weight: .semibold).monospacedDigit())
                .foregroundStyle(abs(player.playbackRate - 1) < 0.001 ? AnyShapeStyle(.quiet) : AnyShapeStyle(Theme.accentHot))
                .frame(minWidth: 52, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.35)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .onChanged { value in
                    guard case .second(true, let drag?) = value else { return }
                    let from = dragFrom ?? player.playbackRate
                    if dragFrom == nil { dragFrom = from; slid = true; Haptics.select() }
                    let rate = Self.clamped(from + (-drag.translation.height / 14).rounded() * 0.05)
                    if abs(rate - player.playbackRate) > 0.001 {
                        player.playbackRate = rate
                        Haptics.select()
                    }
                }
                .onEnded { _ in dragFrom = nil })
        .popover(isPresented: $showing) {
            SpeedPanel(openSound: {
                showing = false
                openSound()
            })
            .presentationCompactAdaptation(.popover)
        }
        .accessibilityLabel("Playback Speed")
        .accessibilityValue(Self.label(player.playbackRate))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: player.playbackRate = Self.clamped(player.playbackRate + 0.25)
            case .decrement: player.playbackRate = Self.clamped(player.playbackRate - 0.25)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("PlayerSpeed")
    }
}

/// What the speed button opens: Apple's "Adjust Speed and Clarity" — the
/// speed from 0.5× to 3×, Enhance Dialogue, and PodSkipper's Speed and
/// Audio for everything else.
struct SpeedPanel: View {
    let openSound: () -> Void
    @State private var player = PlayerEngine.shared
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 14) {
            Text("Playback Speed").font(.headline)
            Text(PlaybackSpeedButton.label(player.playbackRate))
                .font(.system(.largeTitle, design: .rounded).weight(.semibold).monospacedDigit())
                .contentTransition(.numericText(value: player.playbackRate))
                .accessibilityHidden(true)
            Slider(value: Binding(get: { player.playbackRate },
                                  set: { player.playbackRate = PlaybackSpeedButton.clamped($0) }),
                   in: 0.5...3.0, step: 0.05) {
                Text("Playback Speed")
            } minimumValueLabel: {
                Text("0.5×").font(.caption)
            } maximumValueLabel: {
                Text("3×").font(.caption)
            }
            .tint(Theme.accentHot)
            .accessibilityIdentifier("speed.slider")
            // Pass 58: every preset in view, two rows of equal chips. A
            // sideways-scrolling strip cut "1.5×" in half at the edge.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                ForEach(PlaybackSpeedButton.presets, id: \.self) { rate in
                    let chosen = abs(player.playbackRate - rate) < 0.001
                    Button {
                        player.playbackRate = rate
                        Haptics.select()
                    } label: {
                        Text(PlaybackSpeedButton.label(rate))
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(chosen ? Color.black : Color.primary)
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Capsule().fill(chosen ? AnyShapeStyle(Theme.accentGradient)
                                                               : AnyShapeStyle(Color.white.opacity(0.1))))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            Divider()
            Toggle(isOn: Binding(get: { settings.isOn(.dialogue) },
                                 set: { on in
                                     settings.setRepair(.dialogue, on: on)
                                     player.applyAudioSettings()
                                 })) {
                Label(Repair.dialogue.title, systemImage: "person.wave.2")
            }
            .tint(Theme.accentHot)
            .accessibilityIdentifier("speed.enhanceDialogue")
            Button(action: openSound) {
                Label("Speed and Audio Settings", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            // Not pink: over the player's own colour it was 2 to 1.
            .foregroundStyle(.primary)
        }
        .padding(20)
        .frame(width: 320)
    }
}

/// Apple's sleep timer, at the right of the transport row: the moon, filled
/// while a timer runs.
struct SleepTimerButton: View {
    let options: [Int]
    @State private var player = PlayerEngine.shared

    var body: some View {
        let active = player.sleepTimerEndsAt != nil || player.sleepAtEpisodeEnd
        Menu {
            Section("Sleep Timer") {
                ForEach(options, id: \.self) { minutes in
                    Button("\(minutes) Minutes") { player.setSleepTimer(minutes: minutes) }
                }
                Button("End of Episode") { player.sleepAtEndOfEpisode() }
                if active {
                    Button("Turn Off Timer", role: .destructive) { player.setSleepTimer(minutes: nil) }
                }
            }
        } label: {
            Image(systemName: active ? "moon.zzz.fill" : "moon.zzz")
                .font(.system(size: UIScale.pt(20), weight: .regular))
                .foregroundStyle(active ? AnyShapeStyle(Theme.accentHot) : AnyShapeStyle(.quiet))
                .frame(width: 52, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Sleep Timer")
        .accessibilityValue(active ? (player.sleepAtEpisodeEnd ? "End of Episode"
            : player.sleepTimerEndsAt.map { "\(max(1, Int($0.timeIntervalSinceNow / 60))) minutes left" } ?? "On") : "Off")
        .accessibilityIdentifier("PlayerSleepTimer")
    }
}

/// The system volume, between two speakers, as Apple's Now Playing has it.
/// `MPVolumeView` is the only way to set the device's volume. On the Mac it is
/// PodSkipper's own volume (Pass 89), as Apple Podcasts for Mac's player bar
/// has: the Mac's volume stays the menu bar's.
struct VolumeRow: View {
    #if targetEnvironment(macCatalyst)
    @State private var player = PlayerEngine.shared
    #endif

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").font(.caption2).foregroundStyle(.quiet)
                .accessibilityHidden(true)
            #if targetEnvironment(macCatalyst)
            Slider(value: Binding(get: { player.volume }, set: { player.volume = $0 }), in: 0...1)
                .accessibilityLabel("Volume")
                .accessibilityValue("\(Int((player.volume * 100).rounded())) percent")
            #else
            SystemVolumeSlider().frame(height: 30)
            #endif
            Image(systemName: "speaker.wave.3.fill").font(.caption2).foregroundStyle(.quiet)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("PlayerVolume")
    }
}

struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.tintColor = .white
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

/// Pass 89: on iPad, a sheet as large as the window allows (Now Playing over
/// the whole window, as Apple Podcasts on iPad). On iPhone, the system's page
/// sizing, as before.
struct PlayerSheetSizing: PresentationSizing {
    let wholeWindow: Bool

    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        wholeWindow
            ? ProposedViewSize(width: .infinity, height: .infinity)
            : PagePresentationSizing.page.proposedSize(for: root, context: context)
    }
}
