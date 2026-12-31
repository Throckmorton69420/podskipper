import SwiftUI
import SwiftData
import Charts

// MARK: - Statistics

struct StatsView: View {
    @Query(sort: \ListeningSession.startedAt, order: .reverse) private var sessions: [ListeningSession]
    @Environment(\.modelContext) private var context
    @Environment(ProcessingPipeline.self) private var pipeline

    /// `summarize` walks every session and every episode. As a computed
    /// property fed by a `@Query` it re-ran on every render of a scrolling
    /// screen with charts on it.
    @State private var summary = StatsService.Summary()
    @State private var offersRestore = false

    private func reload() {
        let episodes = (try? context.fetch(FetchDescriptor<Episode>())) ?? []
        summary = StatsService.summarize(sessions: sessions, episodes: episodes)
        offersRestore = HistoryCare.offersRestore(context)
    }

    var body: some View {
        Group {
            if sessions.isEmpty {
                // Pass 97: History has more than sessions in it, so it is reached from here too.
                ContentUnavailableView {
                    Label("No Listening Yet", systemImage: "chart.bar")
                } description: {
                    Text("Play something and this fills in.")
                } actions: {
                    NavigationLink("Listening History") { HistoryView() }
                }
            } else {
                content
            }
        }
        .navigationTitle("Statistics")
        .watchName("Statistics")
        .navigationBarTitleDisplayMode(.large)
        .amoledScreen()
        .processingBanner(pipeline, publisher: FeedPublisher.shared)
        .task { reload() }
        .onChange(of: sessions.count) { _, _ in reload() }
    }

    private var content: some View {
        List {
            if offersRestore { MissingHistoryRow() }
            Section {
                VStack(spacing: 14) {
                    HStack {
                        bigStat(formatMinutes(summary.totalListened), "listened", .green)
                        Divider().frame(height: 40)
                        bigStat(summary.timeSavedText, "saved", Theme.accentHot)
                    }
                    HStack {
                        bigStat("\(summary.episodesFinished)", "finished", Theme.accentWarm)
                        Divider().frame(height: 40)
                        bigStat("\(summary.currentStreak)", "day streak", .blue)
                    }
                }
                .frame(maxWidth: .infinity)
                .contentRow()
            }

            if !summary.byDay.isEmpty {
                Section {
                    Chart(summary.byDay) { entry in
                        BarMark(
                            x: .value("Day", entry.day, unit: .day),
                            y: .value("Minutes", entry.seconds / 60)
                        )
                        .foregroundStyle(Theme.accentGradient)
                        .cornerRadius(3)
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { _ in
                            AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 160)
                    .contentRow()
                }
            }

            if !summary.topShows.isEmpty {
                Section {
                    ForEach(summary.topShows) { entry in
                        HStack {
                            Text(entry.show).font(.subheadline).lineLimit(1)
                            Spacer()
                            Text(formatMinutes(entry.seconds))
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.quiet)
                        }
                        .contentRow()
                    }
                }
            }

            Section {
                HStack {
                    Text("Longest streak")
                    Spacer()
                    Text("\(summary.longestStreak) day\(summary.longestStreak == 1 ? "" : "s")").foregroundStyle(.quiet)
                }
                .contentRow()
                HStack {
                    Text("Ads skipped")
                    Spacer()
                    Text(formatMinutes(summary.adsSkipped)).foregroundStyle(.quiet)
                }
                .contentRow()
                HStack {
                    Text("Silence trimmed")
                    Spacer()
                    Text(formatMinutes(summary.silenceSkipped)).foregroundStyle(.quiet)
                }
                .contentRow()
            }

            Section {
                NavigationLink("Listening History") { HistoryView() }
                    .contentRow()
            }
        }
        .listStyle(.plain)
    }

    private func bigStat(_ value: String, _ label: String, _ tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold()).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.footnote).foregroundStyle(.quiet)
        }
        .frame(maxWidth: .infinity)
    }
}

/// What the History page lists, read off the main thread: every session, and each episode played on a day no session
/// covers. Pass 97: it listed sessions only, so marks brought back by an import or by sync showed nowhere by date.
struct HistoryLog: Sendable, Equatable {
    struct Row: Identifiable, Sendable, Equatable {
        var id: String
        var at: Date
        var title: String
        var show: String
        /// Nil for an episode known only by when it was played.
        var seconds: Double?
        var adSeconds: Double = 0
        var finished = false
    }
    struct Day: Identifiable, Sendable, Equatable {
        var day: Date
        var rows: [Row]
        var id: Date { day }
    }
    var days: [Day] = []
    var sessions = 0
    /// Played, but nothing says when.
    var undated = 0
    /// Pass 98: heads the page, so it says for itself how much is here and how far back it goes.
    var reach = HistoryKeeper.Reach()

    static func read(_ context: ModelContext, clearedAt: Date? = nil, calendar: Calendar = .current) throws -> HistoryLog {
        var log = HistoryLog()
        log.reach = try HistoryKeeper.reach(context)
        var rows: [Row] = []
        var covered = Set<String>()
        func key(_ title: String, _ day: Date) -> String { "\(day.timeIntervalSince1970)|\(title)" }
        for (n, s) in try context.fetch(FetchDescriptor<ListeningSession>()).enumerated() {
            rows.append(Row(id: "s\(n)", at: s.startedAt, title: s.episodeTitle, show: s.showTitle, seconds: s.seconds, adSeconds: s.adSecondsSkipped))
            // A session that began before midnight ends the next day.
            covered.insert(key(s.episodeTitle, calendar.startOfDay(for: s.startedAt)))
            covered.insert(key(s.episodeTitle, calendar.startOfDay(for: s.startedAt.addingTimeInterval(max(0, s.seconds)))))
        }
        log.sessions = rows.count
        var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.isPlayed || $0.lastPlayedAt != nil })
        descriptor.propertiesToFetch = [\.guid, \.title, \.isPlayed, \.lastPlayedAt]
        descriptor.relationshipKeyPathsForPrefetching = [\.podcast]
        for e in try context.fetch(descriptor) {
            guard let at = e.lastPlayedAt else { log.undated += 1; continue }
            if let clearedAt, at <= clearedAt { continue }
            guard !covered.contains(key(e.title, calendar.startOfDay(for: at))) else { continue }
            rows.append(Row(id: "e" + e.guid, at: at, title: e.title, show: e.podcast?.title ?? "", finished: e.isPlayed))
        }
        let byDay = Dictionary(grouping: rows) { calendar.startOfDay(for: $0.at) }
        log.days = byDay.keys.sorted(by: >).map { day in Day(day: day, rows: (byDay[day] ?? []).sorted { $0.at > $1.at }) }
        return log
    }
}

/// Heads Statistics and History while listening from before 28 December is missing.
private struct MissingHistoryRow: View {
    var body: some View {
        Section {
            NavigationLink { HistoryCopiesView(picksFile: true) } label: {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Some history is missing").font(.subheadline.weight(.semibold))
                        Text("What you played before December 28 isn't all here. Choose your history file to add it back.")
                            .font(.footnote).foregroundStyle(.quiet)
                    }
                } icon: { Image(systemName: "clock.arrow.circlepath").foregroundStyle(Theme.accentHot) }
            }
            .accessibilityIdentifier("history.missing")
            .contentRow()
        }
    }
}

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @State private var log: HistoryLog?
    @State private var confirm: Confirmation?
    @State private var showsCopies = false
    @State private var offersRestore = false

    var body: some View {
        Group {
            if let log, log.days.isEmpty {
                ContentUnavailableView {
                    Label("No History Yet", systemImage: "clock")
                } description: {
                    Text("What you listen to is listed here by day.")
                } actions: {
                    Button("Restore History") { showsCopies = true }
                }
            } else if let log {
                list(log)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("History")
        .watchName("History")
        .navigationBarTitleDisplayMode(.inline)
        .amoledScreen()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Restore History", systemImage: "clock.arrow.circlepath") { showsCopies = true }
                    Button("Clear History", systemImage: "trash", role: .destructive) { askToClear() }
                        .disabled(log?.days.isEmpty ?? true)
                } label: { PageMenuLabel(title: "History Options") }
                .accessibilityIdentifier("history.menu")
            }
        }
        .confirmation($confirm)
        .navigationDestination(isPresented: $showsCopies) { HistoryCopiesView() }
        // Again each time the page shows, so what was restored a page further in is here on the way back.
        .onAppear { Task { await reload() } }
        .refreshable { await reload() }
    }

    private func list(_ log: HistoryLog) -> some View {
        List {
            if offersRestore { MissingHistoryRow() }
            if log.reach.played > 0 {
                Text(log.reach.sentence)
                    .font(.footnote).foregroundStyle(.quiet)
                    .accessibilityIdentifier("history.reach")
                    .contentRow()
            }
            ForEach(log.days) { group in
                Section {
                    ForEach(group.rows) { row in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.title).font(.subheadline).lineLimit(2)
                            HStack(spacing: 6) {
                                Text(row.show).lineLimit(1)
                                Text("·").accessibilityHidden(true)
                                Text(row.seconds.map(formatMinutes) ?? (row.finished ? "Played" : "Started"))
                                if row.adSeconds > 30 {
                                    Text("· \(Int(row.adSeconds / 60))m ads cut")
                                        .foregroundStyle(.green)
                                }
                            }
                            .font(.footnote)
                            .foregroundStyle(.quiet)
                        }
                        .contentRow()
                    }
                } header: {
                    Text(group.day, format: Calendar.current.isDate(group.day, equalTo: .now, toGranularity: .year)
                         ? .dateTime.weekday(.wide).month().day() : .dateTime.weekday(.wide).month().day().year())
                        .font(.subheadline.weight(.semibold))
                        .textCase(nil)
                        .foregroundStyle(.quiet)
                }
            }
            if log.undated > 0 {
                Text("\(log.undated) more episode\(log.undated == 1 ? " is" : "s are") marked played with no date.")
                    .font(.footnote).foregroundStyle(.quiet)
                    .contentRow()
            }
        }
        .listStyle(.plain)
    }

    private func reload() async {
        let container = context.container
        context.saveOrReport()
        let at = UserDefaults.standard.double(forKey: HistoryCare.clearedKey)
        let read = await Task.detached(priority: .userInitiated) {
            try? HistoryLog.read(ModelContext(container), clearedAt: at > 0 ? Date(timeIntervalSince1970: at) : nil)
        }.value
        if let read, read != log { log = read }
        offersRestore = HistoryCare.offersRestore(context)
    }

    private func askToClear() {
        confirm = Confirmation(title: "Clear your listening history?",
                               message: "Empties this page and your listening totals. Episodes stay marked played. A copy is kept under Restore History.",
                               actionTitle: "Clear History") {
            await HistoryCare.shared.keepNow(context)
            guard let sessions = try? context.fetch(FetchDescriptor<ListeningSession>()) else { return }
            for session in sessions { context.delete(session) }
            context.saveOrReport()
            UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: HistoryCare.clearedKey)
            HistoryCare.shared.changedByHand(context, "cleared here")
            await reload()
        }
    }
}

/// Pass 97: the copies of the history (`HistoryKeeper`), and putting one back.
struct HistoryCopiesView: View {
    /// Opens the file picker as the page comes up.
    var picksFile = false
    @State private var picked = false
    @Environment(\.modelContext) private var context
    @State private var here: [HistoryKeeper.Copy]?
    @State private var away: [HistoryCare.AwayCopy]?
    @State private var awayProblem: String?
    @State private var confirm: Confirmation?
    @State private var note: ResultNote?
    @State private var step: String?

    private var busy: Bool { step != nil }

    var body: some View {
        List {
            Section {
                Text("PodSkipper copies what you've played, your listening sessions, bookmarks and stations every day you use it. Restoring adds what's missing and never removes anything.")
                    .font(.footnote).foregroundStyle(.quiet)
                    .contentRow()
                if let step {
                    HStack(spacing: 10) { ProgressView(); Text(step).font(.footnote) }.contentRow()
                }
                if let note { ResultNoteRow(note: note).contentRow() }
            }
            Section {
                Button { pickFile() } label: { Label("Restore From a File", systemImage: "folder") }
                .accessibilityIdentifier("history.fromFile")
                .contentRow()
            }
            Section {
                if let here, here.isEmpty { Text("None yet. The first is made when you next leave PodSkipper.").foregroundStyle(.quiet).contentRow() }
                ForEach(here ?? []) { copy in
                    row(copy.at, copy.counts) { try HistoryKeeper.unpack(try Data(contentsOf: copy.url)) }
                        .swipeActions { Button { SharePresenter.present([copy.url]) } label: { Label("Share", systemImage: "square.and.arrow.up") } }
                }
            } header: { SectionHeader("On This \(Diagnostics.deviceName)") }
            if HistoryCare.shared.hasAway {
                Section {
                    if let awayProblem { Text(awayProblem).font(.footnote).foregroundStyle(.quiet).contentRow() }
                    else if away == nil { ProgressView().contentRow() }
                    else if away?.isEmpty == true { Text("None yet").foregroundStyle(.quiet).contentRow() }
                    ForEach(away ?? []) { copy in
                        row(copy.at, HistoryKeeper.counts(copy.file), from: copy.file.device) { copy.file }
                    }
                } header: { SectionHeader("In Your Cloudflare Storage") }
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .disabled(busy)
        .navigationTitle("Restore History")
        .watchName("Restore History")
        .navigationBarTitleDisplayMode(.inline)
        .amoledScreen()
        .confirmation($confirm)
        .task { await reload() }
        .onAppear {
            guard picksFile, !picked else { return }
            picked = true
            // Once the page has finished sliding in: a picker presented during it is dropped.
            Task { try? await Task.sleep(for: .milliseconds(600)); pickFile() }
        }
    }

    private func pickFile() {
        DocumentPicker.present(types: [.json, .data]) { urls in
            guard let url = urls.first else { return }
            Task { await run(from: url.lastPathComponent) { try HistoryKeeper.unpack(try OPMLService.readPicked(url)) } }
        }
    }

    private func row(_ at: Date, _ counts: HistoryKeeper.Counts, from device: String? = nil,
                     _ file: @escaping @Sendable () throws -> HistoryImport.File) -> some View {
        Button {
            confirm = Confirmation(title: "Restore this history?",
                                   message: "Adds what's missing from \(at.formatted(date: .abbreviated, time: .shortened)). Nothing you have now is removed.",
                                   actionTitle: "Restore", destructive: false) { await run(from: "\(device ?? "this device")'s copy of \(at.formatted(date: .abbreviated, time: .shortened))", file) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(at, format: .dateTime.weekday(.wide).month().day().hour().minute())
                Text([device, "\(counts.played) played", "\(counts.sessions) session\(counts.sessions == 1 ? "" : "s")"].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.quiet)
            }
        }
        .contentRow()
    }

    private func run(from source: String, _ file: @escaping @Sendable () throws -> HistoryImport.File) async {
        step = "Reading"
        note = nil
        do {
            let read = try await Task.detached(priority: .userInitiated) { try file() }.value
            let result = try await HistoryCare.shared.restore(read, from: source, into: context) { step = $0 }
            let container = context.container
            let reach = await Task.detached { try? HistoryKeeper.reach(ModelContext(container)) }.value
            note = ResultNote(text: result.summary + (reach.map { " Your history now: \($0.sentence)." } ?? ""))
            Haptics.success()
        } catch {
            note = ResultNote(text: "Couldn't restore it. \(error.localizedDescription)", failed: true)
        }
        step = nil
        await reload()
    }

    private func reload() async {
        here = await Task.detached(priority: .userInitiated) { HistoryKeeper.copies() }.value
        guard HistoryCare.shared.hasAway else { return }
        do { away = try await HistoryCare.shared.awayCopies(); awayProblem = nil }
        catch { awayProblem = "Couldn't be reached. \(error.localizedDescription)" }
    }
}

// MARK: - Bookmarks

struct BookmarksView: View {
    @Query(sort: \Bookmark.createdAt, order: .reverse) private var bookmarks: [Bookmark]
    @Environment(\.modelContext) private var context
    @Environment(ProcessingPipeline.self) private var pipeline
    @State private var player = PlayerEngine.shared
    /// The episodes behind the bookmarks, fetched once by guid for artwork
    /// and Go to Episode (not a `@Query` over every episode).
    @State private var episodes: [String: Episode] = [:]
    @AppStorage("bookmarks.sort") private var sortRaw = Sort.added.rawValue
    @State private var selecting = false
    @State private var selection: Set<PersistentIdentifier> = []
    @State private var drag = SelectionDrag()
    @State private var confirmDelete: [Bookmark] = []
    @State private var labelling: Bookmark?
    @State private var labelText = ""

    enum Sort: String, CaseIterable {
        case added, show, time
        var title: String {
            switch self {
            case .added: "Date Added"
            case .show: "Show"
            case .time: "Time in Episode"
            }
        }
    }

    private var sorted: [Bookmark] {
        switch Sort(rawValue: sortRaw) ?? .added {
        case .added: return bookmarks
        case .show:
            return bookmarks.sorted {
                ($0.showTitle, $0.episodeTitle, $0.timestamp) < ($1.showTitle, $1.episodeTitle, $1.timestamp)
            }
        case .time:
            return bookmarks.sorted { ($0.episodeTitle, $0.timestamp) < ($1.episodeTitle, $1.timestamp) }
        }
    }

    private var chosen: [Bookmark] { bookmarks.filter { selection.contains($0.persistentModelID) } }

    var body: some View {
        Group {
            if bookmarks.isEmpty {
                ContentUnavailableView("No Bookmarks",
                    systemImage: "bookmark",
                    description: Text("Tap the bookmark button in the player to save the moment. Touch and hold it to see and label this episode’s bookmarks."))
            } else {
                list
            }
        }
        .navigationTitle(selecting ? selectionTitle(selection.count) : "Bookmarks")
        .navigationBarTitleDisplayMode(selecting ? .inline : .large)
        .navigationBarBackButtonHidden(selecting)
        .amoledScreen()
        .processingBanner(pipeline, publisher: FeedPublisher.shared)
        .safeAreaBar(edge: .bottom) {
            if selecting {
                Button(role: .destructive) { confirmDelete = chosen } label: {
                    GlassButtonLabel(title: selection.isEmpty ? "Delete" : "Delete \(selection.count)", systemImage: "trash")
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .disabled(selection.isEmpty)
                .padding(.horizontal, Metrics.gutter)
                .padding(.bottom, 8)
                .accessibilityIdentifier("bookmarks.deleteSelected")
            }
        }
        .toolbar {
            if selecting {
                SelectionToolbar(allSelected: !bookmarks.isEmpty && selection.count == bookmarks.count,
                                 selectAll: { selection = Set(bookmarks.map(\.persistentModelID)) },
                                 selectNone: { selection.removeAll() },
                                 done: endSelection)
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Select", systemImage: "checkmark.circle") { beginSelection(nil) }
                            .disabled(bookmarks.isEmpty)
                        Picker(selection: $sortRaw) {
                            ForEach(Sort.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                        } label: { Label("Sort By", systemImage: "arrow.up.arrow.down") }
                        .pickerStyle(.menu)
                        if !bookmarks.isEmpty {
                            Divider()
                            Button("Delete All", systemImage: "trash", role: .destructive) { confirmDelete = bookmarks }
                        }
                    } label: { PageMenuLabel(title: "Bookmarks Options") }
                    .accessibilityIdentifier("bookmarks.menu")
                }
            }
        }
        .confirmationDialog(confirmDelete.count == 1 ? "Delete this bookmark?" : "Delete \(confirmDelete.count) bookmarks?",
                            isPresented: Binding(get: { !confirmDelete.isEmpty }, set: { if !$0 { confirmDelete = [] } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete(confirmDelete) }
        } message: {
            Text("The episodes stay in your Library.")
        }
        .alert("Label", isPresented: Binding(get: { labelling != nil }, set: { if !$0 { labelling = nil } })) {
            TextField("What happens here", text: $labelText)
            Button("Save") {
                labelling?.note = labelText.trimmingCharacters(in: .whitespacesAndNewlines)
                context.saveOrReport()
                labelling = nil
            }
            Button("Cancel", role: .cancel) { labelling = nil }
        }
        .task(id: bookmarks.count) { loadEpisodes() }
    }

    private var list: some View {
        let rows = sorted
        let order = selecting ? rows.map(\.persistentModelID) : []
        return List {
            ForEach(rows) { bookmark in
                if selecting {
                    SelectionRow(isSelected: selection.contains(bookmark.persistentModelID),
                                 drag: drag.handle(bookmark.persistentModelID, order: order, selection: $selection)) {
                        let id = bookmark.persistentModelID
                        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
                        Haptics.select()
                    } content: { LibraryBookmarkRow(bookmark: bookmark, episode: episodes[bookmark.episodeGUID]) }
                    .contentRow()
                } else {
                    Button { jump(to: bookmark) } label: {
                        LibraryBookmarkRow(bookmark: bookmark, episode: episodes[bookmark.episodeGUID])
                    }
                    .buttonStyle(.plain)
                    .contentRow()
                    .contextMenu { menu(for: bookmark) }
                    .swipeActions {
                        Button(role: .destructive) { delete([bookmark]) } label: { Label("Delete", systemImage: "trash") }
                        Button { startLabel(bookmark) } label: { Label("Label", systemImage: "pencil") }
                            .tint(.indigo)
                    }
                }
            }
            BottomClearance()
        }
        .listStyle(.plain)
        .selectionDragArea(drag)
        .accessibilityIdentifier("bookmarks.list")
    }

    /// A bookmark's own actions: nothing about the whole episode beyond
    /// opening it.
    @ViewBuilder
    private func menu(for bookmark: Bookmark) -> some View {
        Button("Play from Here", systemImage: "play.fill") { jump(to: bookmark) }
        Button(bookmark.note.isEmpty ? "Add Label" : "Edit Label", systemImage: "pencil") { startLabel(bookmark) }
        if let episode = episodes[bookmark.episodeGUID] {
            NavigationLink(value: EpisodeRoute(episode)) { Label("Go to Episode", systemImage: "info.circle") }
        }
        Button("Select", systemImage: "checkmark.circle") { beginSelection(bookmark) }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) { delete([bookmark]) }
    }

    private func loadEpisodes() {
        let guids = Array(Set(bookmarks.map(\.episodeGUID)))
        guard !guids.isEmpty else { episodes = [:]; return }
        let found = (try? context.fetch(FetchDescriptor<Episode>(predicate: #Predicate { guids.contains($0.guid) }))) ?? []
        episodes = Dictionary(found.map { ($0.guid, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func startLabel(_ bookmark: Bookmark) {
        labelText = bookmark.note
        labelling = bookmark
    }

    private func delete(_ marks: [Bookmark]) {
        Feel.warning.play()
        for mark in marks { context.delete(mark) }
        context.saveOrReport()
        LibraryTotals.shared.invalidate()
        confirmDelete = []
        if selecting { endSelection() }
    }

    private func beginSelection(_ bookmark: Bookmark?) {
        if let bookmark { selection = [bookmark.persistentModelID] }
        withAnimation(.snappy(duration: 0.25)) { selecting = true }
    }

    private func endSelection() {
        withAnimation(.snappy(duration: 0.25)) { selecting = false }
        selection.removeAll()
    }

    private func jump(to bookmark: Bookmark) {
        guard let episode = episodes[bookmark.episodeGUID] ?? fetch(bookmark.episodeGUID) else { return }
        if player.currentEpisode !== episode {
            player.load(episode, autoplay: false)
        }
        player.seek(to: bookmark.timestamp)
        player.play()
    }

    private func fetch(_ guid: String) -> Episode? {
        var descriptor = FetchDescriptor<Episode>(predicate: #Predicate { $0.guid == guid })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }
}

/// One bookmark, laid out like the Library's episode rows: cover, show,
/// episode, then the moment and its label.
struct LibraryBookmarkRow: View {
    let bookmark: Bookmark
    let episode: Episode?

    var body: some View {
        HStack(spacing: 11) {
            Artwork(url: episode?.artworkURL ?? episode?.podcast?.artworkURL, size: Metrics.artRow)
            VStack(alignment: .leading, spacing: 3) {
                Text(bookmark.showTitle).font(.footnote).foregroundStyle(.quiet).lineLimit(1)
                Text(bookmark.episodeTitle).font(.system(size: Metrics.bodySize, weight: .medium)).lineLimit(2)
                    .foregroundStyle(.primary)
                HStack(spacing: 6) {
                    Label(formatDuration(bookmark.timestamp), systemImage: "bookmark.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.footnote.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.accentHot)
                    if !bookmark.note.isEmpty {
                        Text(bookmark.note).font(.footnote).foregroundStyle(.quiet).lineLimit(2)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bookmark.row")
    }
}

// MARK: - Chapters

struct ChapterListView: View {
    let episode: Episode
    var body: some View { ChapterBrowserView(episode: episode) }
}
