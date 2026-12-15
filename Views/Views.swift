import SwiftUI
import SwiftData
import UIKit

// MARK: - App entry

@main
struct PodSkipperApp: App {
    #if targetEnvironment(macCatalyst)
    @UIApplicationDelegateAdaptor(MacMenus.self) private var macMenus
    #endif
    /// Restore/recovery must succeed before any live database is opened.
    /// A failed swap shows a recoverable screen instead of creating an empty
    /// replacement library or crashing during SwiftData initialization.
    @State private var startup = AppStartup.initial()
    private var settings: AppSettings { startup.settings }

    init() {
        // Overnight: check the feeds first, so what gets processed includes
        // anything that came out since the app was last open. Feeds were
        // never checked here before — new episodes only arrived when the
        // Library was pulled down.
        // His own unfinished job first; heavy work the app starts for
        // itself only on a charger. See `backgroundWindow`.
        ProcessingPipeline.registerBackgroundTask {
            await ProcessingPipeline.shared.backgroundWindow()
        }
        ProcessingPipeline.registerRefreshTask {
            await ProcessingPipeline.shared.refreshFeedsInBackground()
            // Apple's New and Search pages too, so they're current when opened.
            await StoreClient.refreshHome()
        }
        BackgroundWork.shared.register()
        // Before launch finishes, so a tap that launched the app still lands.
        NotificationRouter.shared.install()
        // iOS's own reports on battery, heat, hangs and crashes (Settings →
        // Diagnostics). As early as possible: reports are delivered once.
        MetricsSubscriber.shared.subscribe()
        // Pass 40: iOS's heat states as they change, with times (Diagnostics).
        HeatLog.start()
        // Pass 55: a screen that stops responding, with which screen it was.
        MainThreadWatch.noteEarlierStall()
        MainThreadWatch.shared.start()
        ReaderPacing.start()
        // Pass 38: what the reader learned on this iPhone, back in use.
        Task.detached(priority: .utility) { await OnDeviceReaderLearner.shared.restore() }
        // Pass 63: work folders a Core AI preparation left behind when an
        // earlier launch closed part-way (3.6 GB on his 10 Nov phone).
        _ = ModelStorage.launchedAt
        Task.detached(priority: .utility) {
            // Pass 64: and model-compiler scratch an earlier launch left.
            let freed = ModelStorage.removeLeftoverWork(context: "At launch: work folders an earlier launch left behind",
                                                        kinds: [.leftoverWork, .modelCompileScratch])
            if freed > 0 {
                await MainActor.run {
                    BackgroundLog.shared.note("Removed \(ByteCountFormatter.string(fromByteCount: freed, countStyle: .file)) of work folders an earlier launch had left in temporary files")
                }
            }
        }
        LaunchTiming.observeWindow()
        // So a timing can say whether the phone was plugged in.
        UIDevice.current.isBatteryMonitoringEnabled = true
        // Where video is found, checked against sample feeds. Debug builds only.
        VideoSelfCheck.runInDebugBuilds()
    }

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            if let container = startup.container {
            RootView()
                .modelContainer(container)
                .environment(settings)
                .environment(ProcessingPipeline.shared)
                #if targetEnvironment(macCatalyst)
                // Pass 89: room for the sidebar, a page and the player bar.
                .frame(minWidth: 780, minHeight: 560)
                #endif
                // Every switch in the app ticks when it flips (task 10).
                .toggleStyle(.feel)
                .task {
                    // Pass 89: once per process. Each Mac window is a scene of this group, and iOS can reconnect a
                    // scene it discarded; neither may configure the pipeline or restore the last session twice.
                    guard !LaunchSetup.done else { return }
                    LaunchSetup.done = true
                    LaunchTiming.firstScreen()
                    #if targetEnvironment(macCatalyst)
                    AudioOutputWarmup.start()
                    #endif
                    let setupStarted = Date.now
                    let context = container.mainContext
                    #if DEBUG
                    LabStoreWrites.startIfAsked(container: container)
                    LabDownloadedLibrary.runIfAsked(container: container)
                    #endif

                    // One directory listing, before anything can ask an
                    // episode whether it is downloaded.
                    FileIndex.loadIfNeeded()
                    NetworkStatus.shared.start()
                    // The on-device ad model: the first launch after it was
                    // added starts its download on Wi-Fi; after that, an
                    // unfinished download carries on. A few seconds after
                    // the first screen is up, not during launch; its disk
                    // and network work runs off the main thread.
                    // Not in the demo library (Pass 89): it needs no network, and on the Mac its first launch
                    // started a 1.9 GB model download into the test copy's container.
                    if !DemoData.isEnabled {
                        Task.detached(priority: .utility) {
                            try? await Task.sleep(for: .seconds(5))
                            await ModelStore.shared.startAtLaunch()
                        }
                    }
                    NowPlayingActivityController.shared.start()
                    // Counts and catalogue indexing, in their own background
                    // context — see `LibraryIndex`.
                    LibraryIndexStatus.shared.configure(container: container)

                    // Only does anything under the screenshot launch argument.
                    // Without it the workflow photographs an empty library and
                    // never reaches the screens worth reviewing.
                    await DemoData.seed(into: context)
                    await DemoData.seedHLSDemo(into: context)
                    DemoData.seedExternalDrive()
                    ModelBench.shared.seedDemoHistoryIfAsked(engines: [
                        ("reader", "PodSkipper reader"),
                        (CoreAIQwen3.benchmarkID(for: CoreAIModelLibrary.shared.selectedID), "Core AI"),
                        (ModelStore.shared.selected.id, ModelStore.shared.selected.name)])

                    ProcessingPipeline.shared.configure(context: context, settings: settings)
                    FeedPublisher.shared.configure(context: context)
                    // So Siri and Shortcuts act on the same objects the
                    // screens are watching, not a detached second copy.
                    AppLibrary.use(context)
                    // Shows and positions from your other devices, when this
                    // build has iCloud (a paid account). Otherwise nothing.
                    CloudSync.shared.settings = settings
                    CloudSync.shared.start()
                    WidgetPublisher.shared.setNeedsUpdate()
                    PlayerEngine.shared.configure(settings: settings)
                    PlayerEngine.shared.queueProvider = { current in
                        NextUpProvider.next(in: context, after: current)
                    }
                    PlayerEngine.shared.upcomingProvider = { current, limit in
                        NextUpProvider.upcoming(in: context, after: current, limit: limit)
                    }
                    // Autoplay moving on to an episode whose ads have not been
                    // found asks the same question a tap does — when someone
                    // can see it. In the background there is no sheet to show,
                    // and a countdown the app may be suspended half way
                    // through would stall playback between episodes, so it
                    // just plays.
                    PlayerEngine.shared.autoplayRouter = { next in
                        if UIApplication.shared.applicationState == .active {
                            PlayCoordinator.play(next, settings: settings,
                                                 pipeline: .shared, reason: .autoplay)
                        } else {
                            PlayerEngine.shared.load(next, autoplay: true)
                        }
                    }
                    // Quietly get the next episode or two ready in the
                    // background while this one plays. `enqueueBackground`
                    // never pre-empts a job someone is watching, so this cannot
                    // make a deliberate "Find Ads" wait behind a speculative
                    // one.
                    PlayerEngine.shared.preprocessProvider = { _ in
                        PrepareAhead.shared.refresh()
                    _ = ModelBench.shared  // notes a model that got the app closed last time
                    }
                    PrepareAhead.shared.configure(context: context, settings: settings)
                    PublishQueue.shared.configure(context: context)
                    AppRouter.shared.libraryReady = true
                    // What the Lock Screen shows while a job carries on after
                    // you leave the app: the publish queue if it is working,
                    // otherwise whatever is finding ads.
                    BackgroundWork.shared.status = {
                        if let queued = PublishQueue.shared.snapshot { return queued }
                        let pipeline = ProcessingPipeline.shared
                        // Only his own jobs are shown on the Lock Screen and
                        // carried on: continued processing is for work a
                        // person started.
                        if pipeline.isRunning, pipeline.currentOrigin == .user {
                            return .init(title: pipeline.currentEpisodeTitle ?? "Finding ads",
                                         subtitle: (pipeline.batchLabel.map { $0 + " · " } ?? "") + pipeline.stage.label,
                                         fraction: pipeline.overallFraction,
                                         completed: pipeline.batchCompleted,
                                         jobs: max(1, pipeline.batchTotal))
                        }
                        let publisher = FeedPublisher.shared
                        if publisher.isPublishing {
                            return .init(title: publisher.currentEpisodeTitle ?? "Publishing",
                                         subtitle: "Publishing · \(publisher.stage.label)",
                                         fraction: publisher.overallFraction)
                        }
                        return nil
                    }
                    BackgroundWork.shared.moreToCome = {
                        let pipeline = ProcessingPipeline.shared
                        return pipeline.waitingToProcess != nil || !pipeline.unfinishedJobs.isEmpty
                            || PublishQueue.shared.snapshot != nil
                    }
                    PlayerEngine.shared.sessionRecorder = { session in
                        context.insert(session)
                        context.saveOrReport()
                    }

                    // Put the mini player back where it was. After a crash or
                    // a force-quit this is the difference between tapping play
                    // and going to find the episode again.
                    PlayerEngine.shared.restoreLastSession(context: context)
                    PrepareAhead.shared.refresh()

                    SmartFilterSeeder.seedIfNeeded(context: context)
                    BackgroundLog.shared.note("Launch: setup took \(LaunchTiming.milliseconds(since: setupStarted)) ms")

                    // Housekeeping, once the first screen has had a moment to
                    // settle and take touches (task 09: slow start). None of
                    // it shows on screen; it all ran in the same breath as
                    // the first frame before.
                    try? await Task.sleep(for: .seconds(1.5))
                    // Fill in back catalogues that are not in yet, one show at
                    // a time in the background — see `LibraryIndex`. Resumes
                    // where it stopped if the app was closed part-way.
                    ProcessingPipeline.shared.catchUpAfterOpening(queueNewEpisodes: settings.autoQueueNewEpisodes)
                    DownloadManager.tidy(context: context, settings: settings)
                    await VideoAudio.removeSavedVideos(context: context)
                    ProcessingPipeline.scheduleNext()
                    // A job of his that iOS stopped, or that closing the app
                    // cut off: carried on from its transcript and answers.
                    ProcessingPipeline.shared.resumeUnfinished()
                    await NotificationService.requestPermissionIfNeeded(settings: settings)
                }
            } else if startup.error == nil {
                // Pass 31: the library opens off the main thread (see
                // AppStartup.openLibrary), so a slow open or an upgrade of
                // the library's format can't freeze the first screen until
                // iOS's launch watchdog closes the app.
                LibraryOpeningView()
                    .task { startup = await AppStartup.open(settings: startup.settings) }
            } else {
                LibraryRecoveryView(message: startup.error ?? "", details: startup.failure ?? "", waitsForSpace: startup.lowStorage) {
                    startup = AppStartup(settings: startup.settings)
                }
            }
        }
        // Pass 89: the iPad's menu bar and keyboard shortcuts (Apple Podcasts
        // on iPad has a Controls menu, Find and Refresh).
        .commands { PodSkipperCommands(settings: settings) }
        .onChange(of: scenePhase) { _, phase in
            guard let container = startup.container else { return }
            switch phase {
            case .background:
                PlayerEngine.shared.isInBackground = true
                PlayerEngine.shared.handleAppWillResignActive()
                ProcessingPipeline.shared.applicationDidEnterBackground()
                ProcessingPipeline.scheduleRefresh()
                container.mainContext.saveOrReport()
                WidgetPublisher.shared.setNeedsUpdate()
                CloudSync.shared.relayWhileActive(false)
                CloudSync.shared.push()
            case .inactive:
                // Covers the app switcher and incoming calls, where a
                // termination can follow without another callback.
                PlayerEngine.shared.handleAppWillResignActive()
            case .active:
                PlayerEngine.shared.isInBackground = false
                ProcessingPipeline.shared.applicationWillEnterForeground()
                // Pass 70: a drive plugged in while PodSkipper was away shows its models at once.
                ExternalModelImport.shared.rediscover()
                PublishQueue.shared.resume()
                // Like opening Podcasts: if nothing has checked the feeds for
                // half an hour, check them now, quietly — then back
                // catalogues, then older episodes re-labelled by the current
                // ad finder while plugged in (D22). Spaced out, not all in
                // the first second (see `catchUpAfterOpening`).
                ProcessingPipeline.shared.catchUpAfterOpening(queueNewEpisodes: settings.autoQueueNewEpisodes)
                PrepareAhead.shared.refresh()
                // A job iOS stopped while we were away: open on it.
                AppRouter.shared.openInterruptedIfAny()
                if !DemoData.isEnabled { Task { await StoreClient.refreshHome() } }
                Task { await CloudSync.shared.pull() }
                CloudSync.shared.relayWhileActive(true)
            @unknown default:
                break
            }
        }
        // iOS relaunches the app when the ad model's background download
        // finishes a file; this hands the session's events over.
        .backgroundTask(.urlSession(ModelStore.wifiSessionID)) {
            await ModelStore.shared.handleBackgroundEvents(ModelStore.wifiSessionID)
        }
        .backgroundTask(.urlSession(ModelStore.cellularSessionID)) {
            await ModelStore.shared.handleBackgroundEvents(ModelStore.cellularSessionID)
        }
        #if targetEnvironment(macCatalyst)
        // Pass 89: the Mac's Settings window (PodSkipper › Settings…, ⌘,), as Apple Podcasts for Mac has one; the
        // sidebar has no Settings page there. Keyed on one value so ⌘, again brings the open window forward.
        WindowGroup("Settings", id: SettingsWindow.id, for: String.self) { _ in
            Group {
                if let container = startup.container {
                    SettingsWindow()
                        .modelContainer(container)
                        .environment(settings)
                        .environment(ProcessingPipeline.shared)
                        .toggleStyle(.feel)
                } else {
                    // Restored at launch, before the library has opened: an empty window sized itself to its title
                    // bar (32 points) and stayed that way.
                    ProgressView().preferredColorScheme(.dark)
                }
            }
            .frame(minWidth: 680, minHeight: 520)
        }
        .defaultSize(width: 860, height: 760)
        .windowResizability(.contentMinSize)
        #endif
    }
}

enum SmartFilterSeeder {
    @MainActor
    static func seedIfNeeded(context: ModelContext) {
        let existing = (try? context.fetchCount(FetchDescriptor<SmartFilter>())) ?? 0
        // Demo runs keep an in-memory store, so the flag from an earlier run
        // must not stop this one having its stations.
        guard existing == 0, DemoData.isEnabled || !UserDefaults.standard.bool(forKey: "seededFilters") else { return }
        for filter in SmartFilter.defaults() { context.insert(filter) }
        context.saveOrReport()
        UserDefaults.standard.set(true, forKey: "seededFilters")
    }
}

/// Picks what plays next: highest-priority show first, then queue order.
enum NextUpProvider {

    /// What plays when the current episode ends.
    ///
    /// The explicit queue wins — if someone has lined episodes up, that is an
    /// instruction. Only when the queue is empty does it continue through the
    /// show, and there it asks `NextEpisode` rather than taking the next row in
    /// the list: a show displayed newest-first puts the *earlier* episode at
    /// the following index, so walking the list played a back catalogue
    /// backwards. Following publication order in the direction the listener is
    /// travelling is what "the next one" actually means.
    @MainActor
    static func next(in context: ModelContext, after current: Episode? = nil) -> Episode? {
        upcoming(in: context, after: current, limit: 1).first
    }

    /// The next several, in the order autoplay would reach them.
    ///
    /// "Prepare 2 episodes ahead" used to ask `next` twice in a row, and `next`
    /// only knows how to exclude the one episode it is handed — so the second
    /// call came back with the first answer, was rejected as a duplicate, and
    /// the list was never longer than one. It also only ever considered
    /// downloaded episodes, which on a phone is usually none.
    ///
    /// Pass 55: not tied to the main thread — it reads only `context`, and
    /// the widgets ask it on a context of their own.
    static func upcoming(in context: ModelContext, after current: Episode?, limit: Int) -> [Episode] {
        guard limit > 0 else { return [] }
        let descriptor = FetchDescriptor<Episode>(
            predicate: #Predicate { $0.isInQueue },
            sortBy: [SortDescriptor(\.queueOrder)]
        )
        let queued = ((try? context.fetch(descriptor)) ?? [])
            .filter { $0.guid != current?.guid && !$0.isArchived }
            .sorted { a, b in
                (a.podcast?.priority ?? 0, -a.queueOrder) > (b.podcast?.priority ?? 0, -b.queueOrder)
            }

        // Up Next first, always, then on through the show.
        //
        // This is Apple Podcasts' model: what you queued by hand plays before
        // anything chosen for you. An earlier version put the show's own run
        // first when the episode had been started from its show page, so the
        // "Getting the next 2 ready" card listed two older episodes of that
        // show and left out the two just added to Up Next — which read as
        // random. After the queue it continues through the current show in
        // that show's sort order, skipping anything already played.
        var found: [Episode] = Array(queued.prefix(limit))
        var cursor = current
        while found.count < limit, let from = cursor,
              let next = NextEpisode.following(from, in: context),
              next.guid != current?.guid,
              !found.contains(where: { $0.guid == next.guid }) {
            found.append(next)
            cursor = next
        }
        return found
    }

    /// Where autoplay goes once Up Next runs out: on through the playing
    /// episode's show, in that show's order, skipping what is played. Shown
    /// at the foot of Up Next so what plays next is never a surprise — the
    /// way Apple Podcasts lists the episodes it will continue with.
    @MainActor
    static func continuation(in context: ModelContext, after current: Episode?, limit: Int) -> [Episode] {
        guard let current, limit > 0 else { return [] }
        var found: [Episode] = []
        var cursor = current
        var seen: Set<String> = [current.guid]
        while found.count < limit, seen.count < 30, let next = NextEpisode.following(cursor, in: context),
              !seen.contains(next.guid) {
            seen.insert(next.guid)
            if !next.isInQueue { found.append(next) }
            cursor = next
        }
        return found
    }
}

// MARK: - Root

@MainActor
private struct AppStartup {
    var settings: AppSettings
    var container: ModelContainer?
    var error: String?
    /// The full report behind `error`, for the Details fold.
    var failure: String?
    /// Pass 56: the open failed with storage nearly full.
    var lowStorage = false

    static func initial() -> AppStartup { AppStartup(settings: AppSettings()) }

    /// Pass 31 (the open launch-watchdog crash, his 5 Oct MetricKit: "scene-
    /// create watchdog transgression … 19.92 seconds", the main thread inside
    /// SQLite): the library used to be opened synchronously while the app's
    /// first scene was being made, and any slow open — a big library, a
    /// format upgrade after an update — counted against iOS's launch limit.
    /// Now it opens on a background thread while a plain screen shows.
    static func open(settings: AppSettings) async -> AppStartup {
        let started = Date.now
        do {
            // Pass 33: one owner opens the store once, with the full schema;
            // App Intents ask the same owner (see `LibraryStore`).
            let container = try await LibraryStore.shared.container()
            let ms = Int(Date.now.timeIntervalSince(started) * 1000)
            BackgroundLog.shared.note("Launch: library opened in \(ms) ms (off the main thread)")
            return AppStartup(settings: settings, container: container)
        } catch {
            LaunchTiming.recoveryShown = true
            // Pass 56 (his 31 Oct phone: 105 MB actually free, SQLite 4618
            // on the library's shared-memory file): when storage is the
            // likely reason, say so and what to do.
            if let free = LibraryStore.shortOfSpace() {
                var startup = AppStartup(settings: settings, error: "Your \(Diagnostics.deviceName) is almost out of storage (\(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) free right now), so your library can’t be opened just now. Nothing has been deleted or replaced. Free some space in Settings → General → iPhone Storage; PodSkipper opens your library by itself when there’s room.")
                startup.failure = (error as? LibraryStore.OpenFailure)?.report ?? LibraryStore.describe(error)
                startup.lowStorage = true
                return startup
            }
            var startup = AppStartup(settings: settings, error: "Your library couldn’t be opened just now. Nothing has been deleted or replaced.")
            startup.failure = (error as? LibraryStore.OpenFailure)?.report ?? LibraryStore.describe(error)
            return startup
        }
    }
}

/// What shows for the moment the library takes to open.
private struct LibraryOpeningView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ProgressView()
                .controlSize(.large)
                .tint(.secondary)
                .accessibilityLabel("Opening your library")
        }
    }
}

/// Shown when the library could not be opened (Pass 33). The store is left
/// exactly where it was: nothing here deletes, resets or replaces it.
///
/// A store opened while the phone is still locked after a restart, or while
/// iOS has the app in the background, can fail for reasons that clear by
/// themselves; when the phone unlocks or the app comes to the front this
/// tries once more on its own. Otherwise it waits for Try Again.
private struct LibraryRecoveryView: View {
    let message: String
    let details: String
    /// Pass 56: storage was nearly full; tries again by itself once there's room.
    var waitsForSpace = false
    let retry: () -> Void
    @State private var showDetails = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ContentUnavailableView {
                    Label("Library Recovery", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again", action: retry)
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("libraryRecovery.tryAgain")
                }
                if !details.isEmpty {
                    DisclosureGroup("Details", isExpanded: $showDetails) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(details)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button("Copy Details") { UIPasteboard.general.string = details }
                        }
                        .padding(.top, 8)
                    }
                    .padding(.horizontal)
                }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            retry()
        }
        .onChange(of: scenePhase) { old, new in
            if new == .active, old == .background { retry() }
        }
        .task {
            // Checked every 5 s; only reads how much is free.
            while waitsForSpace, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if LibraryStore.shortOfSpace() == nil { retry(); return }
            }
        }
    }
}

#if targetEnvironment(macCatalyst)
/// Pass 89: UIKit gives a Mac Catalyst app File › Duplicate, Move, Rename… and Export As… (its document group);
/// Apple Podcasts for Mac has none, and PodSkipper has no documents for them to act on. SwiftUI's commands can't
/// reach that group, nor did `UIMainMenuSystem`'s document preference.
final class MacMenus: UIResponder, UIApplicationDelegate {
    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .main else { return }
        builder.remove(menu: .document)
    }
}
#endif

/// Pass 89: the launch setup's once-per-process flag (see the WindowGroup's task).
@MainActor
enum LaunchSetup {
    static var done = false
}

#if targetEnvironment(macCatalyst)
/// Pass 89: the Mac's Settings window — the same Settings pages as on iPhone and iPad, with the groups in a sidebar
/// beside the page (as the Mac's own System Settings), Diagnostics last.
struct SettingsWindow: View {
    static let id = "settings"
    @State private var selection: SettingsWindowPage? = .pane(.overview)

    enum SettingsWindowPage: Hashable {
        case pane(SettingsPane)
        case diagnostics
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                NavigationLink(value: SettingsWindowPage.pane(.overview)) {
                    SettingsGroupLabel(title: "PodSkipper", symbol: "waveform", tint: Theme.accentHot)
                }
                Section {
                    ForEach(SettingsGroup.onThisDevice) { group in
                        NavigationLink(value: SettingsWindowPage.pane(.group(group))) {
                            SettingsGroupLabel(title: group.title, symbol: group.symbol, tint: group.tint)
                        }
                        .accessibilityIdentifier("settings.group.\(group.rawValue)")
                        .accessibilityHint(group.blurb)
                    }
                }
                Section {
                    NavigationLink(value: SettingsWindowPage.diagnostics) {
                        SettingsGroupLabel(title: "Diagnostics", symbol: "stethoscope", tint: .gray)
                    }
                    .accessibilityIdentifier("DiagnosticsLink")
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
            .navigationTitle("Settings")
        } detail: {
            NavigationStack {
                switch selection ?? .pane(.overview) {
                case .pane(let pane): SettingsView(page: pane).id(pane).episodeDestinations()
                case .diagnostics: DiagnosticsView()
                }
            }
        }
        .tint(Theme.accentHot)
        .preferredColorScheme(.dark)
    }
}
#endif

struct RootView: View {
    @Environment(\.dynamicTypeSize) private var systemTypeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var player = PlayerEngine.shared
    @State private var playbackRequest = PlaybackRequest.shared
    @State private var showOnboarding = !OnboardingView.hasBeenSeen
    @State private var activeSheet: ActiveSheet?
    @State private var router = AppRouter.shared
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var modelContext

    /// The sheet shows everything `activeSheet` can be, except Now Playing on the Mac (its own cover, below).
    private var sheetItem: Binding<ActiveSheet?> {
        Binding(get: {
            #if targetEnvironment(macCatalyst)
            if activeSheet == .player { return nil }
            #endif
            return activeSheet
        }, set: { new in
            #if targetEnvironment(macCatalyst)
            // A sheet closing as Now Playing takes over says nil; that must not close Now Playing too.
            if new == nil, activeSheet == .player { return }
            #endif
            activeSheet = new
        })
    }
    /// Held here, outside the view that is rebuilt when the interface size
    /// changes, so changing it in Settings leaves you in Settings.
    @State private var selectedTab = "home"
    /// Each tab's navigation path, so a page can be opened from outside the
    /// tab (the player's Go to Show).
    @State private var paths: [String: NavigationPath] = [:]

    private func path(_ tab: String) -> Binding<NavigationPath> {
        Binding(get: { paths[tab] ?? NavigationPath() }, set: { paths[tab] = $0 })
    }

    /// Pass 89: choosing the tab (or sidebar page) you are already on goes
    /// back to its first page, as Apple's tab bars and sidebars do. SwiftUI did
    /// it for Home but not for the Library's pages, so on the iPad choosing
    /// Shows again left an episode page open.
    private var tabSelection: Binding<String> {
        Binding(get: { selectedTab }, set: { tab in
            if tab == selectedTab, !(paths[tab]?.isEmpty ?? true) {
                paths[tab] = NavigationPath()
            }
            selectedTab = tab
        })
    }

    /// The Library's order and hidden pages (its Edit), for the sidebar.
    @AppStorage("libraryCollectionOrder") private var libraryOrder = ""
    @AppStorage("libraryCollectionHidden") private var libraryHidden = ""

    /// A sidebar Library page shown under the iPad's top tab bar (its
    /// "Library" stands for the whole section and reopens the last page): show
    /// it as Library › page instead, with the way back to the Library's menu
    /// the phone has.
    private func openFromTabBar(_ tab: String, _ route: LibraryRoute) {
        guard selectedTab == tab else { return }
        var path = NavigationPath()
        path.append(route)
        paths["library.shows"] = path
        selectedTab = "library.shows"
    }

    /// The Library's root (its menu and shows) on the given tab's own path.
    private func libraryStack(_ tab: String) -> some View {
        NavigationStack(path: path(tab)) { LibraryView().episodeDestinations() }
            .environment(\.pushLibraryRoute) { route in
                var path = paths[tab] ?? NavigationPath()
                path.append(route)
                paths[tab] = path
            }
    }

    var body: some View {
        let step = settings.interfaceSizeFollowsSystem
            ? UIScale.step(for: systemTypeSize)
            : (UIScale.steps.first { $0.id == settings.interfaceSize } ?? UIScale.steps[2])
        // Before any point size below is computed (see `UIScale.systemStepID`).
        let _ = (UIScale.systemStepID = settings.interfaceSizeFollowsSystem ? step.id : nil)
        content
            // The Lock Screen card, and anything else that links to the player.
            .overlay { BackupOverlay() }
            // Under test only: every hero-card look on one screen (Pass 72).
            .overlay { if HeroCardGallery.isRequested { HeroCardGallery() } }
            .onOpenURL { url in
                // A backup tapped in Files (pass 21).
                if url.isFileURL, url.pathExtension == BackupService.fileExtension {
                    BackupCenter.shared.offer(url)
                    return
                }
                guard url.scheme == "podskipper" else { return }
                // The finding-ads card on the Lock Screen (pass 21).
                if url.host() == "activity" {
                    if activeSheet == .player { activeSheet = nil }
                    var path = paths[selectedTab] ?? NavigationPath()
                    path.append(ActivityRoute())
                    paths[selectedTab] = path
                    return
                }
                if url.host() == "player", PlayerEngine.shared.currentEpisode != nil {
                    activeSheet = .player
                }
                // A widget's episode: podskipper://play/<guid>.
                if url.host() == "play", let guid = url.pathComponents.dropFirst().first {
                    router.playEpisodeGUID = guid
                    openRequestedPlayback()
                }
            }
            // Every point size is computed when a body runs, so a new size
            // needs the tree rebuilt — `id` does that. Text styles follow
            // `dynamicTypeSize`.
            .id(step.id)
            .dynamicTypeSize(systemTypeSize.isAccessibilitySize ? systemTypeSize : step.typeSize)
    }

    private var content: some View {
        TabView(selection: tabSelection) {
            // Pass 58 (Apple Podcasts 27.2–27.3): Home first — Continue
            // Playing and New Episodes, with PodSkipper's Up Next queue under
            // them — then New and Library, as Apple orders its tabs.
            Tab("Home", systemImage: "house", value: "home") {
                NavigationStack(path: path("home")) { HomeView(active: selectedTab == "home").episodeDestinations() }
            }
            // New and Search are separate, as they are in the Podcasts app:
            // the shelves in New, and the categories plus the search field in
            // Search — which takes the search role, so it sits on its own
            // beside the tab bar.
            Tab("New", systemImage: "square.grid.2x2", value: "new") {
                NavigationStack(path: path("new")) { DiscoverView(mode: .new, active: selectedTab == "new").episodeDestinations() }
            }
            Tab("Library", systemImage: "square.stack", value: "library") {
                libraryStack("library")
            }
            // Pass 89 (Apple Podcasts on iPad): with the sidebar showing, the
            // Library is a section of its own pages — Shows, then the pages
            // from the Library's menu in the order he chose, without the ones
            // he hid. Each is a tab with its own path, so the sidebar keeps
            // where you were in each. The tab bar (iPhone, or the iPad's top
            // bar) keeps the single Library tab.
            .defaultVisibility(.hidden, for: .sidebar)
            // Built only with an iPad's width. Hidden from the tab bar is not
            // enough on iPhone: the tabs still counted, and past five the
            // bar grew a More tab that took Settings (Pass 89 screenshot).
            if sizeClass == .regular {
            TabSection("Library") {
                Tab("Shows", systemImage: "square.stack", value: "library.shows") {
                    libraryStack("library.shows")
                        .environment(\.libraryShowsOnly, true)
                }
                ForEach(LibraryRoute.visibleCollections(order: libraryOrder, hidden: libraryHidden), id: \.self) { route in
                    let tab = "library." + (route.key ?? "")
                    Tab(route.title, systemImage: route.symbol, value: tab) {
                        NavigationStack(path: path(tab)) { LibraryPage(route: route).episodeDestinations() }
                            .modifier(SidebarOnlyPage { openFromTabBar(tab, route) })
                    }
                }
            }
            .defaultVisibility(.hidden, for: .tabBar)
            }
            #if !targetEnvironment(macCatalyst)
            Tab("Settings", systemImage: "gearshape", value: "settings") {
                NavigationStack(path: path("settings")) { SettingsView().episodeDestinations() }
            }
            #endif
            Tab("Search", systemImage: "magnifyingglass", value: "discover", role: .search) {
                NavigationStack(path: path("discover")) { DiscoverView(mode: .search, active: selectedTab == "discover").episodeDestinations() }
            }
        }
        .feel(.selection, trigger: selectedTab)
        // On iPad this turns the tab bar into a collapsible sidebar that the
        // user can flip back to a top tab bar. It is the supported adaptive
        // path — hand-rolling a NavigationSplitView would fight the platform.
        .tabViewStyle(.sidebarAdaptable)
        .tint(Theme.accentHot)
        .preferredColorScheme(.dark)
        // The system places this above the tab bar and gives it glass for
        // free — which is why the old hand-rolled bar covered the tabs.
        //
        // Unconditional on purpose. Returning nothing from inside the
        // accessory does not remove it: the container reserves the capsule
        // regardless, so the app carried an empty glass bar across the bottom
        // of every screen. `MiniPlayer` always has something to say instead —
        // what is playing, or what would play next.
        #if targetEnvironment(macCatalyst)
        // Pass 89: on the Mac the player bar comes with an episode, as Apple Podcasts for Mac's ("when an episode
        // plays, the playback controls and show art appear at the bottom of the window"), and the accessory can
        // be switched off whole there.
        .tabViewBottomAccessory(isEnabled: player.currentEpisode != nil) {
            MiniPlayer(onTap: { activeSheet = .player })
        }
        #else
        .tabViewBottomAccessory {
            MiniPlayer(onTap: { activeSheet = .player })
        }
        #endif
        // On scroll down, as Apple Podcasts (B42, Pass 4: what the Podcasts
        // binary sets). It was `.never` before that, for the reasons below,
        // which B42 overrode:
        //
        // Collapsing is what made both reports from the phone: scrolled, the
        // tab bar shrank to a button and the now-playing bar was squeezed into
        // a pill beside it with room for about twenty characters of title
        // (B16); and every scroll up and down animated the whole bottom stack
        // — and the translucent band behind it — between two heights (B17).
        // A screen recording of the simulator shows the pill clearly. With
        // `.never` the bottom of the screen was one size, always, and the
        // now-playing bar always the full-width one with cover and controls.
        .tabBarMinimizeBehavior(.onScrollDown)
        // One sheet modifier, not three.
        //
        // SwiftUI honours a single `.sheet` per view: stack two more on the
        // same one and the extras silently never present — no warning, no
        // crash, the sheet simply does not appear. This view had three, and the
        // play-without-processing prompt was the last of them. That is why
        // pressing play on an unprocessed episode did nothing at all: the
        // request was raised, the sheet was never shown, and playback waited
        // forever for an answer nobody could give. It was never an audio bug.
        .sheet(item: sheetItem) { sheet in
            Group {
            switch sheet {
            case .player:
                PlayerView()
            case .onboarding:
                OnboardingView()
            case .playPrompt(let episode):
                PlaybackPromptView(request: playbackRequest, episode: episode)
            case .episodeStatus(let guid):
                EpisodeStatusView(guid: guid)
            case .newStation(let station):
                NavigationStack { FilterEditor(filter: station) }.glassSheet()
            }
            }
            // Handed on by name (Pass 89): on the Mac this sheet's content came up without the settings the window
            // has, and Now Playing stopped the app ("No Observable object of type AppSettings").
            .environment(settings)
            .environment(ProcessingPipeline.shared)
            .modelContext(modelContext)
        }
        #if targetEnvironment(macCatalyst)
        // Pass 89: on the Mac, Now Playing covers the window, as it takes the whole window on iPad. A sheet there is
        // a window of its own: page-sized it ran past the bottom of a 768-point window, and sized to the window it
        // had no window to measure.
        .fullScreenCover(isPresented: Binding(get: { activeSheet == .player },
                                              set: { if !$0, activeSheet == .player { activeSheet = nil } })) {
            PlayerView()
                .environment(settings)
                .environment(ProcessingPipeline.shared)
                .modelContext(modelContext)
        }
        #endif
        // Narrowed to compact (Split View, Slide Over) on a sidebar Library
        // page: those tabs go with the sidebar, so land on the Library tab.
        .onChange(of: sizeClass) { _, size in
            if size != .regular, selectedTab.hasPrefix("library.") { selectedTab = "library" }
        }
        // Pass 89: the menu bar's and keyboard's Go to items (⌘1–⌘4, Find,
        // Settings) and Show Now Playing (⌘L). With the sidebar, Library is
        // its Shows page.
        .onChange(of: router.requestedTab) { _, tab in
            guard let tab else { return }
            router.requestedTab = nil
            if activeSheet == .player { activeSheet = nil }
            selectedTab = tab == "library" && sizeClass == .regular ? "library.shows" : tab
        }
        .onChange(of: router.nowPlayingRequests) { _, _ in
            if activeSheet == nil, player.currentEpisode != nil { activeSheet = .player }
        }
        #if targetEnvironment(macCatalyst)
        .onChange(of: activeSheet == .player) { _, shown in router.nowPlayingShown = shown }
        .onChange(of: router.hideNowPlayingRequests) { _, _ in
            if activeSheet == .player { activeSheet = nil }
        }
        #endif
        // File › New Station (⌘N): made, then edited, as the Library's own New Station does.
        .onChange(of: router.newStationRequests) { _, _ in
            guard activeSheet == nil || activeSheet == .player else { return }
            let count = (try? modelContext.fetchCount(FetchDescriptor<SmartFilter>())) ?? 0
            let station = SmartFilter(name: "New Station", order: count)
            modelContext.insert(station)
            modelContext.saveOrReport()
            activeSheet = .newStation(station)
        }
        // A notification about one episode was tapped.
        .onChange(of: router.statusEpisodeGUID) { _, guid in openStatus(guid) }
        .onChange(of: router.libraryReady) { _, _ in openRequestedPlayback() }
        .onChange(of: router.playEpisodeGUID) { _, _ in openRequestedPlayback() }
        // The player's Go to Show / Episode Details: close the player, then
        // open the page in the tab behind it (Settings has no episode pages
        // worth landing on, so that goes to the Library).
        .onChange(of: router.pendingRoute) { _, route in
            guard let route else { return }
            router.pendingRoute = nil
            activeSheet = nil
            if selectedTab == "settings" { selectedTab = "library" }
            let tab = selectedTab
            Task { @MainActor in
                // After the sheet has started closing, so the push animates.
                try? await Task.sleep(for: .milliseconds(250))
                var path = paths[tab] ?? NavigationPath()
                switch route {
                case .show(let show): path.append(show)
                case .episode(let episode): path.append(episode)
                }
                paths[tab] = path
            }
        }
        // The Home Screen widgets follow what is playing.
        .onChange(of: player.currentEpisode?.guid) { _, _ in WidgetPublisher.shared.setNeedsUpdate() }
        .onChange(of: player.isPlaying) { _, _ in WidgetPublisher.shared.setNeedsUpdate() }
        // The prompt is raised from the model layer — autoplay can raise it
        // with no screen involved — so it is mirrored into the sheet here
        // rather than being presented by whoever happened to tap play.
        .onChange(of: playbackRequest.pending?.guid) { _, guid in
            if let episode = playbackRequest.pending, guid != nil {
                activeSheet = .playPrompt(episode)
            } else if case .playPrompt = activeSheet {
                activeSheet = nil
            }
        }
        .onChange(of: activeSheet) { old, new in
            if old == .onboarding, new == nil { openRequestedPlayback() }
            // Swiped away without choosing: stops the countdown and plays
            // nothing, unless Settings says a swipe should play it.
            if case .playPrompt = old, new == nil, playbackRequest.pending != nil {
                playbackRequest.dismiss(cancels: settings.promptSwipeCancels)
            }
        }
        .onAppear {
            if showOnboarding { activeSheet = .onboarding }
            openStatus(router.statusEpisodeGUID)
            openRequestedPlayback()
        }
    }

    private func openRequestedPlayback() {
        guard router.libraryReady, let guid = router.playEpisodeGUID,
              let context = AppLibrary.context, activeSheet != .onboarding else { return }
        var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
        descriptor.fetchLimit = 1
        guard let episodes = try? context.fetch(descriptor) else { return }
        router.playEpisodeGUID = nil
        guard let episode = episodes.first else { return }
        PlayCoordinator.play(episode, settings: settings, pipeline: .shared)
        if playbackRequest.pending == nil { activeSheet = .player }
    }

    private func openStatus(_ guid: String?) {
        guard let guid else { return }
        router.statusEpisodeGUID = nil
        activeSheet = .episodeStatus(guid)
    }

    /// Everything this screen can present, as one value.
    enum ActiveSheet: Identifiable, Equatable {
        case player
        case onboarding
        case playPrompt(Episode)
        case episodeStatus(String)
        case newStation(SmartFilter)

        var id: String {
            switch self {
            case .player:                return "player"
            case .onboarding:            return "onboarding"
            case .playPrompt(let episode): return "prompt-\(episode.guid)"
            case .episodeStatus(let guid): return "status-\(guid)"
            case .newStation(let station): return "station-\(station.persistentModelID.hashValue)"
            }
        }

        static func == (a: ActiveSheet, b: ActiveSheet) -> Bool { a.id == b.id }
    }
}

/// `sheet(item:)` needs something `Identifiable`, and an `Episode` identified by
/// its model ID would re-present the sheet whenever SwiftData touched the row.
/// Keyed on the guid, which does not change.
struct PendingPlay: Identifiable {
    let episode: Episode
    var id: String { episode.guid }
}

// MARK: - Adding a show by RSS

struct AddPodcastView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [PodcastSearchResult] = []
    @State private var isSearching = false
    @State private var isAdding = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Group {
                if results.isEmpty && !isSearching {
                    ContentUnavailableView("Find a show",
                        systemImage: "magnifyingglass",
                        description: Text("Type a name, or paste an RSS address."))
                } else {
                    List {
                        ForEach(results) { result in
                            Button {
                                Task { await add(feedURL: result.feedURL, art: result.artworkURL) }
                            } label: {
                                SearchResultRow(show: result, isSubscribed: false)
                            }
                            .buttonStyle(.plain)
                            .contentRow()
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .amoledScreen()
            .searchable(text: $query, prompt: "Show name or RSS address")
            .onChange(of: query) { _, value in
                searchTask?.cancel()
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("http") {
                    results = []
                    return
                }
                guard trimmed.count >= 2 else { results = []; return }
                searchTask = Task {
                    try? await Task.sleep(for: .milliseconds(320))
                    guard !Task.isCancelled else { return }
                    await runSearch()
                }
            }
            .onSubmit(of: .search) {
                let trimmed = query.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("http") {
                    Task { await add(feedURL: trimmed, art: nil) }
                } else {
                    searchTask = Task { await runSearch() }
                }
            }
            .navigationTitle("Follow a Show")
            .watchName("Follow a Show")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .overlay(alignment: .bottom) {
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.orange)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .glassCapsule()
                        .padding()
                }
            }
            .overlay { if isAdding { ProgressView().controlSize(.large) } }
        }
    }

    private func runSearch() async {
        isSearching = true
        errorMessage = nil
        defer { isSearching = false }
        do {
            let found = try await PodcastSearch.search(query)
            guard !Task.isCancelled else { return }
            results = found
        } catch is CancellationError {
            return
        } catch {
            results = []
            if case PodcastSearch.SearchError.noResults = error { errorMessage = nil }
            else { errorMessage = error.localizedDescription }
        }
    }

    private func add(feedURL: String, art: String?) async {
        isAdding = true
        errorMessage = nil
        defer { isAdding = false }

        let existing = (try? context.fetch(FetchDescriptor<Podcast>())) ?? []
        if existing.contains(where: { $0.feedURL == feedURL }) {
            errorMessage = "You're already subscribed to that show."
            return
        }
        do {
            let feed = try await FeedParser.fetch(feedURL)
            let podcast = Podcast(feedURL: feedURL, title: feed.title, author: feed.author,
                                  summary: feed.summary, artworkURL: feed.artworkURL ?? art)
            context.insert(podcast)
            await EpisodeCatalogue.fill(podcast, from: feed, context: context)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Shared between Add-by-RSS and Discover.
struct SearchResultRow: View {
    let show: PodcastSearchResult
    let isSubscribed: Bool
    var onAdd: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: show.artworkURL, size: Metrics.artRow)
            VStack(alignment: .leading, spacing: 3) {
                Text(show.title).font(.system(size: Metrics.bodySize, weight: .semibold))
                    .lineLimit(2).multilineTextAlignment(.leading)
                    .foregroundStyle(.primary)
                Text(show.author)
                    .font(.system(size: Metrics.subtitleSize))
                    .foregroundStyle(.secondary).lineLimit(1)
                if let genre = show.genre {
                    Text(genre).font(.footnote).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
            if isSubscribed {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            } else if let onAdd {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.footnote.weight(.bold))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                        .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 0.8))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Shared pieces

extension Episode {
    var stateSummary: String {
        switch processingState {
        case .ready:        return foundSummary
        case .failed:       return "failed"
        case .notStarted:   return ""
        case .downloading:  return "downloading…"
        case .transcribing: return "transcribing…"
        case .detecting:    return "finding ads…"
        case .analyzing:    return "analysing…"
        }
    }

    /// "3 ads, 1 promo · 4m cut".
    ///
    /// It used to say "4 ads" whatever it had found, which was wrong the
    /// moment self-promotion became its own kind — and the breakdown is the
    /// quickest way to see that the detector caught the tour-dates segment.
    private var foundSummary: String {
        let live = adSegments.filter { $0.userVerdict != .notAnAd }
        guard !live.isEmpty else { return "nothing found" }

        let counts = Dictionary(grouping: live, by: \.kind).mapValues(\.count)
        let parts = SegmentKind.allCases.compactMap { kind -> String? in
            guard let n = counts[kind], n > 0 else { return nil }
            let word = kind.label.lowercased()
            return "\(n) \(word)\(n == 1 ? "" : "s")"
        }
        let minutes = Int(adSecondsRemoved / 60)
        let cut = minutes > 0 ? " · \(minutes)m cut" : ""
        return parts.joined(separator: ", ") + cut
    }

    var stateColor: Color {
        switch processingState {
        case .ready:  return .green
        case .failed: return .red
        default:      return .orange
        }
    }
}

func formatDuration(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) / 2 else { return "—" }
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds)
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

func formatMinutes(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) / 2 else { return "—" }
    let minutes = Int(seconds / 60)
    if minutes < 60 { return "\(minutes)m" }
    return "\(minutes / 60)h \(minutes % 60)m"
}

/// Pass 89: time left, a part minute counted as a minute — 59 seconds to go read "0m left" on Continue Playing,
/// the words his report had for an episode that was over.
func formatMinutesLeft(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0, seconds < Double(Int.max) / 2 else { return formatMinutes(seconds) }
    return formatMinutes((seconds / 60).rounded(.up) * 60)
}

/// How long the app takes to open, for Settings → Diagnostics' log (task 09).
enum LaunchTiming {
    /// When iOS started the process — before any of the app's own code, so
    /// the figure includes loading the app itself, not just what runs after.
    /// Nil if the system won't say.
    static let processStart: Date? = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&query, u_int(query.count), &info, &size, nil, 0) == 0 else { return nil }
        let started = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(started.tv_sec) + Double(started.tv_usec) / 1_000_000)
    }()

    @MainActor private static var logged = false
    /// When the app's window was first connected — the moment a person's
    /// launch starts. A process iOS started earlier in the background (a
    /// finished download, a background task, prewarming) and opened later
    /// would otherwise report its whole idle time as launch time: his 9 Oct
    /// Diagnostics said "first screen in 3750328 ms".
    @MainActor static var windowOpened: Date?
    /// The Library Recovery screen was shown before the library opened, so
    /// the time includes however long it waited for Try Again.
    @MainActor static var recoveryShown = false

    @MainActor
    static func observeWindow() {
        NotificationCenter.default.addObserver(forName: UIScene.willConnectNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if windowOpened == nil { windowOpened = .now } }
        }
    }

    /// Once per launch, when the first screen is up.
    @MainActor
    static func firstScreen() {
        guard !logged, let processStart else { return }
        logged = true
        var text = "Launch: first screen in \(milliseconds(since: windowOpened ?? processStart)) ms"
        if let windowOpened, windowOpened.timeIntervalSince(processStart) > 5 {
            text += " (\(Diagnostics.systemName) had started the app in the background \(Int(windowOpened.timeIntervalSince(processStart))) s earlier)"
        }
        if recoveryShown { text += ", after Library Recovery" }
        BackgroundLog.shared.note(text)
    }

    static func milliseconds(since start: Date) -> Int {
        Int((Date.now.timeIntervalSince(start) * 1000).rounded())
    }
}

/// Pass 89: runs `onTabBar` when a sidebar-only page is on screen without the
/// sidebar (the iPad's top tab bar), on arrival and when the sidebar closes.
private struct SidebarOnlyPage: ViewModifier {
    @Environment(\.tabBarPlacement) private var placement
    let onTabBar: () -> Void

    private var inTabBar: Bool { placement != nil && placement != .sidebar }

    func body(content: Content) -> some View {
        content
            .onAppear { if inTabBar { onTabBar() } }
            .onChange(of: placement) { _, _ in if inTabBar { onTabBar() } }
    }
}
