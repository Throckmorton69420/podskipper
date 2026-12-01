import SwiftUI
import SwiftData
import UIKit

/// What the app decided to cut out of this episode, and a way to argue with it.
///
/// Everything else in the app tells you an ad was skipped *after* it happens,
/// in a coloured stripe two points tall. This is the other direction: the whole
/// list, before or after, with the words that were actually spoken in each one
/// — so a bad call is obvious rather than something you half-noticed while
/// driving and could never find again.
///
/// The corrections are the point. Confirming a cut, rejecting one, or dragging
/// its edges in or out is the only signal the detector will ever get about
/// whether it was right, and it is signal that costs the listener nothing to
/// give: they are already annoyed, and now there is somewhere to put it. Those
/// corrections go to the *show*, not just this episode — see `Episode.apply`.
struct SkipReportView: View {
    let episode: Episode
    /// A cut to open and scroll to on arrival — the one "That was an ad"
    /// just made (task 07), so its edges can be dragged at once.
    var focus: PersistentIdentifier? = nil

    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var player = PlayerEngine.shared
    @State private var expanded: PersistentIdentifier?
    /// The detection report being shared (pass 17): his corrections, as a
    /// test episode for the lab.
    @State private var report: ReportFile?
    /// Pass 35: one Undo for the whole page (SkipEditHistory).
    @State private var history = SkipEditHistory()
    @State private var undoNote: String?

    private var segments: [AdSegment] {
        episode.adSegments.sorted { $0.start < $1.start }
    }

    private var skipped: [AdSegment] {
        segments.filter {
            $0.userVerdict != .notAnAd && episode.skips($0.kind, settings: settings)
        }
    }

    private var totalSkipped: Double {
        skipped.reduce(0) { $0 + $1.duration }
    }

    /// The ones the detector was not sure about.
    private var unsure: [AdSegment] { segments.filter(\.needsReview) }

    var body: some View {
        ScrollViewReader { proxy in
        List {
            if segments.isEmpty {
                emptyState
            } else {
                summary
                ForEach(segments) { segment in
                    SkipRow(segment: segment,
                            episode: episode,
                            active: episode.skips(segment.kind, settings: settings) && !segment.keptByDelivery(settings),
                            isOpen: expanded == segment.persistentModelID,
                            onToggle: {
                                // Opening a different one stops whatever was
                                // playing: two previews at once is nonsense,
                                // and a preview left running behind a collapsed
                                // row is how you end up with an ad playing and
                                // nowhere obvious to stop it.
                                player.endPreview()
                                // Opening one pauses the episode, as Photos
                                // does when you start trimming: an editor
                                // whose episode plays on underneath it ends,
                                // moves to the next in the queue, and takes
                                // the open cut with it.
                                if expanded != segment.persistentModelID, player.isPlaying { player.pause() }
                                withAnimation(.snappy(duration: 0.22)) {
                                    expanded = expanded == segment.persistentModelID
                                        ? nil : segment.persistentModelID
                                }
                            },
                            onChange: {
                                context.saveOrReport()
                                player.refreshSkipRanges()
                                history.committed(episode, label: "change")
                            },
                            canUndo: history.canUndo,
                            onUndo: undoLast)
                    .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // Pass 58: short enough for the bar beside its four buttons
        // ("What was ski…" in the tour).
        .navigationTitle("Skipped")
        .watchName("What was skipped")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { addCut(proxy) } label: { Label("Add a cut", systemImage: "plus") }
                    .accessibilityIdentifier("AddCut")
            }
            ToolbarItem(placement: .topBarLeading) {
                Button { undoLast() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .disabled(!history.canUndo)
                    .accessibilityIdentifier("UndoEdit")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if let url = try? DetectionReport.file(for: episode) { report = ReportFile(url: url) }
                } label: {
                    Label("Export detection report", systemImage: "square.and.arrow.up")
                }
                .disabled(segments.isEmpty)
                .accessibilityIdentifier("ExportDetectionReport")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }
            }
        }
        .sheet(item: $report) { file in
            FileShareSheet(url: file.url).presentationDetents([.medium, .large])
        }
        // Leaving the page must not leave an ad playing.
        .onDisappear { player.endPreview() }
        .onAppear {
            history.begin(episode)
            openFocused(focus, proxy)
        }
        .safeAreaInset(edge: .top) {
            if let undoNote {
                Label(undoNote, systemImage: "arrow.uturn.backward.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .accessibilityIdentifier("UndoNote")
            }
        }
        }
    }

    /// Opens a cut and brings it into view, as tapping it would — which also
    /// pauses the episode, so it doesn't play on under the editor.
    private func openFocused(_ id: PersistentIdentifier?, _ proxy: ScrollViewProxy) {
        guard let id, expanded == nil, segments.contains(where: { $0.persistentModelID == id }) else { return }
        if player.isPlaying { player.pause() }
        expanded = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation(.snappy(duration: 0.25)) { proxy.scrollTo(id, anchor: .top) }
        }
    }

    /// Back to how every cut on this episode was before the last change.
    private func undoLast() {
        player.endPreview()
        guard history.undo(episode, context: context) != nil else { return }
        context.saveOrReport()
        player.refreshSkipRanges()
        FinderGrades.note(episode: episode)
        Haptics.select()
        withAnimation(.snappy) { undoNote = "Undid the last change" }
        Task {
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.snappy) { undoNote = nil }
        }
    }

    /// A cut the detector missed: thirty seconds at the playhead (or the
    /// start), opened for trimming. Filed as feedback once its edges are set.
    private func addCut(_ proxy: ScrollViewProxy) {
        let here = player.currentEpisode === episode ? player.currentTime : 0
        let length = max(episode.editableLength, player.currentEpisode === episode ? player.duration : 0)
        let limit = length > 0 ? max(length, here) : here + 30
        let lower = max(0, min(here, limit - 30))
        let segment = AdSegment(start: lower, end: min(limit, lower + 30), kind: .ad)
        segment.origin = "added"
        segment.userVerdict = .confirmed
        segment.episode = episode
        context.insert(segment)
        context.saveOrReport()
        history.committed(episode, label: "add")
        player.refreshSkipRanges()
        player.endPreview()
        withAnimation(.snappy(duration: 0.22)) { expanded = segment.persistentModelID }
        // It can land below the fold (the playhead is late in the episode):
        // bring it into view, opened, rather than leave it off screen.
        let id = segment.persistentModelID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.snappy(duration: 0.25)) { proxy.scrollTo(id, anchor: .top) }
        }
        Haptics.select()
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(totalSkipped >= 60
                 ? "\(Int(totalSkipped / 60)) min \(Int(totalSkipped.truncatingRemainder(dividingBy: 60))) sec cut"
                 : "\(Int(totalSkipped)) sec cut")
                .font(.system(size: UIScale.pt(26), weight: .bold))

            // One line per kind that actually occurs, rather than five rows of
            // zeroes. A show with no cross-promotion should not be told so.
            let counts = Dictionary(grouping: segments, by: \.kind)
                .mapValues { $0.count }
                .sorted { $0.key.rawValue < $1.key.rawValue }
            HStack(spacing: 12) {
                ForEach(counts, id: \.key) { kind, count in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Theme.tint(for: kind))
                            .frame(width: 7, height: 7)
                        Text("\(count) \(kind.label.lowercased())\(count == 1 ? "" : "s")")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }

            // Pass 31: his fixes as a grade, not only thumbs.
            if let grade = CorrectionLedger.episodeGrade(episode) {
                Label("Detector's grade from your fixes: \(grade.letter) (\(grade.score) %) · \(grade.count) settled",
                      systemImage: "checkmark.seal")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("EpisodeGrade")
            }

            if !unsure.isEmpty {
                Label(unsure.count == 1
                      ? "1 cut is worth a look — the detector wasn't sure"
                      : "\(unsure.count) cuts are worth a look — the detector wasn't sure",
                      systemImage: "questionmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accentHot)
                    .accessibilityIdentifier("NeedsReviewSummary")
            }

            Text("Open one to hear it and read along. Drag the handles, or use the nudge buttons, "
                 + "to change where it starts and stops; the dashed box is what was found originally. "
                 + "Every change — edges, type, thumbs — is what this show's detection learns from. "
                 + "Lock a cut to keep it exactly as it is when ads are found again.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nothing found yet")
                .font(.system(size: UIScale.pt(22), weight: .semibold))
            Text(episode.processingState == .ready
                 ? "This episode was searched and nothing was marked. That is either a clean show or a miss — if you heard an ad, the detector did not."
                 : "Ads have not been looked for in this episode yet.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 20)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

// MARK: - One segment

private struct SkipRow: View {
    let segment: AdSegment
    let episode: Episode
    let active: Bool
    let isOpen: Bool
    let onToggle: () -> Void
    let onChange: () -> Void
    var canUndo = false
    var onUndo: () -> Void = {}

    private var delivery: String {
        var parts: [String] = []
        if segment.deliveryRaw == "host" { parts.append("host-read") }
        if segment.deliveryRaw == "produced" { parts.append("produced spot") }
        if segment.isFunnyHostRead, segment.detailRaw != CutDetail.comedy.rawValue { parts.append("played for laughs") }
        if segment.insertedAtDownload { parts.append("inserted at download") }
        if let detail = CutDetail(rawValue: segment.detailRaw) { parts.insert(detail.label, at: 0) }
        return parts.isEmpty ? "" : " · " + parts.joined(separator: ", ")
    }

    @Environment(AppSettings.self) private var rowSettings

    private var keptReason: String {
        if segment.keptByDelivery(rowSettings) {
            return segment.isFunnyHostRead && rowSettings.keepComedyBitAds
                ? "Kept — ads played for laughs are kept in Settings"
                : "Kept — host-read ads are kept in Settings"
        }
        return "Kept — this kind is switched off"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(alignment: .top, spacing: 10) {
                    Capsule()
                        .fill(Theme.tint(for: segment.kind).opacity(active ? 1 : 0.3))
                        .frame(width: 4)
                        .frame(maxHeight: .infinity)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(segment.kind.label)
                                .font(.system(size: UIScale.pt(15), weight: .semibold))
                            if !segment.sponsor.isEmpty {
                                Text("· \(segment.sponsor)")
                                    .font(.system(size: UIScale.pt(15)))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Text(range + delivery)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if segment.isLocked || segment.isEdited || segment.isAdded || segment.needsReview {
                            Label(segment.status,
                                  systemImage: segment.isLocked ? "lock.fill"
                                    : segment.needsReview ? "questionmark.circle" : "pencil")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.accentHot)
                        }
                        if verdictLine != nil || !active {
                            Text(verdictLine ?? keptReason)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                // Without this the header is greedy and swallows the row.
                //
                // The coloured spine is `.frame(maxHeight: .infinity)` so it
                // matches the height of the text beside it. That makes the
                // whole header greedy in height too, and in an expanded row it
                // took about three hundred points of the space the transcript
                // needed — a screenshot showed a long orange bar next to
                // nothing, and one clipped line of transcript underneath.
                // `fixedSize` vertically pins the header to its text; the spine
                // still fills, but fills only that.
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                SegmentDetail(segment: segment, episode: episode, onChange: onChange, canUndo: canUndo, onUndo: onUndo)
                    .padding(.top, 14)
            }
        }
        .padding(.vertical, 6)
    }

    private var range: String {
        let length = Int(segment.duration.rounded())
        let readable = length >= 60 ? "\(length / 60)m \(length % 60)s" : "\(length)s"
        return "\(formatDuration(segment.start)) – \(formatDuration(segment.end))  ·  \(readable)"
    }

    private var verdictLine: String? {
        switch segment.userVerdict {
        case .confirmed:  return "You confirmed this one"
        case .notAnAd:    return "You said this was not an ad — it is being kept"
        case .unreviewed: return nil
        }
    }
}

// MARK: - The opened segment

/// The editor for one cut, built the way trimming works in Photos and Voice
/// Memos: a strip of the episode with two handles, a playhead of its own that
/// plays from wherever you put it, the words underneath following along, and
/// what the detector originally found drawn faintly behind your changes.
///
/// Its own `View` rather than a computed property of the row, because it reads
/// the playhead. Read from the row's body, five updates a second would rebuild
/// every other row in the list along with it.
private struct SegmentDetail: View {
    let segment: AdSegment
    let episode: Episode
    let onChange: () -> Void
    var canUndo = false
    var onUndo: () -> Void = {}

    @Environment(\.modelContext) private var context
    @State private var player = PlayerEngine.shared

    /// The edges being dragged, kept apart from the model: written once, on
    /// release, rather than sixty SwiftData mutations a second.
    @State private var draftStart: Double?
    @State private var draftEnd: Double?
    /// The editor's own playhead. Play starts here, not at the cut's start.
    @State private var cursor: Double?
    /// Which edge the nudge buttons move: the last one touched.
    @State private var activeStart = true
    /// 1, 2, 4 or 8. Pinch on the strip, or the magnifier.
    @State private var zoom: Double = 1
    /// Pass 31: how many of the detector's cuts the last lock took in.
    @State private var mergedCount = 0
    /// Pass 32: what the last edge drag did to the cuts next to it.
    @State private var overlapNote = ""

    private var start: Double { draftStart ?? segment.start }
    private var end: Double { draftEnd ?? segment.end }
    private var playFrom: Double { cursor ?? start }

    /// Everything the editor can reach: the cut and some of the episode
    /// either side, so an edge can be dragged outward and the ghost of the
    /// original is in view.
    private var reach: ClosedRange<Double> {
        let lo = min(segment.start, segment.originalStart)
        let hi = max(segment.end, segment.originalEnd)
        let pad = max(6, (hi - lo) * 0.35)
        let lower = max(0, lo - pad)
        let length = max(episode.editableLength, player.currentEpisode === episode ? player.duration : 0)
        let upper = length > 0 ? min(length, hi + pad) : hi + pad
        return lower...max(lower + 1, upper)
    }

    /// What the strip shows: all of `reach`, or a zoomed part of it centred
    /// on the edge being worked on.
    private var window: ClosedRange<Double> {
        guard zoom > 1 else { return reach }
        let span = (reach.upperBound - reach.lowerBound) / zoom
        let centre = activeStart ? start : end
        var lower = centre - span / 2
        lower = min(max(reach.lowerBound, lower), reach.upperBound - span)
        return lower...(lower + span)
    }

    private var previewing: Bool { player.previewRange != nil && player.currentEpisode === episode }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            EditorPicture(episode: episode)
            trimmer
            nudges
            stitches
            transport
            TranscriptPane(episode: episode,
                           range: reach,
                           selection: start...max(start, end),
                           following: previewing,
                           cursor: playFrom,
                           onTap: { moveCursor(to: $0) })
            kindAndState
            verdicts
        }
        // When a preview stops, the dot stays where it got to, so Play
        // carries on from there.
        .onChange(of: previewing) { was, now in
            if was, !now { cursor = min(max(reach.lowerBound, player.currentTime), reach.upperBound) }
        }
    }

    // MARK: Trimmer

    private var trimmer: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The playhead is read inside `PlayheadReader`, not here: read
            // here, this whole editor — transcript, buttons and all — was
            // rebuilt five times a second while a cut played.
            PlayheadReader(episode: episode, fallback: playFrom) { now in
                TrimStrip(episode: episode,
                          window: window,
                          limits: reach,
                          start: Binding(get: { start }, set: { draftStart = $0 }),
                          end: Binding(get: { end }, set: { draftEnd = $0 }),
                          original: segment.isEdited ? segment.originalStart...max(segment.originalStart + 0.1, segment.originalEnd) : nil,
                          tint: Theme.tint(for: segment.kind),
                          playhead: now,
                          locked: segment.isLocked,
                          onGrab: { activeStart = $0 },
                          onScrub: { moveCursor(to: $0) },
                          onZoom: { zoom = $0 },
                          zoom: zoom,
                          onCommit: commitEdges)
            }

            HStack {
                Text(formatPrecise(start))
                Spacer()
                Text(lengthLabel)
                Spacer()
                Text(formatPrecise(end))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)

            // Pass 32: while an edge is dragged into the next cut, say what
            // letting go will do to it; afterwards, what it did.
            if let preview = overlapPreview ?? (overlapNote.isEmpty ? nil : overlapNote.capitalizedFirst) {
                Label(preview, systemImage: "arrow.left.and.right.square")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("TrimOverlapNote")
            }

            // The playhead has a bar of its own, under the strip. Scrubbing
            // on the strip itself meant a finger that landed near a handle
            // moved the cut instead of the playhead.
            PlayheadReader(episode: episode, fallback: playFrom) { now in
                ScrubBar(window: window,
                         playhead: now,
                         selection: start...max(start, end),
                         tint: Theme.tint(for: segment.kind),
                         onScrub: { moveCursor(to: $0) })
            }
        }
    }

    /// What letting go of the dragged edge would do to the cuts it meets.
    private var overlapPreview: String? {
        guard draftStart != nil || draftEnd != nil else { return nil }
        let neighbors = episode.adSegments.filter { $0 !== segment && $0.userVerdict != .notAnAd }
        let plan = CorrectionLedger.overlapPlan(edited: start...max(start + 0.5, end),
                                                neighbors: neighbors.map { $0.start...$0.end },
                                                locked: neighbors.map(\.isLocked))
        var lines: [String] = []
        for action in plan.actions {
            switch action {
            case .absorb(let i):
                lines.append("Takes in the \(neighbors[i].kind.label.lowercased()) at \(formatDuration(neighbors[i].start))")
            case .trimStart(let i, let to):
                lines.append("The \(neighbors[i].kind.label.lowercased()) after it will start at \(formatDuration(to))")
            case .trimEnd(let i, let to):
                lines.append("The \(neighbors[i].kind.label.lowercased()) before it will end at \(formatDuration(to))")
            }
        }
        if plan.edited.upperBound < end - 0.05 || plan.edited.lowerBound > start + 0.05 {
            lines.append("Stops at the locked cut next to it")
        }
        return lines.isEmpty ? nil : lines.joined(separator: " · ")
    }

    private var lengthLabel: String {
        let seconds = Int((end - start).rounded())
        return seconds >= 60 ? "\(seconds / 60)m \(seconds % 60)s" : "\(seconds)s"
    }

    /// Tenths of a second, so a nudge shows.
    private func formatPrecise(_ t: Double) -> String {
        let tenths = Int((t * 10).rounded()) % 10
        return formatDuration(t) + ".\(tenths)"
    }

    // MARK: Nudges and zoom

    private var nudges: some View {
        HStack(spacing: 6) {
            nudge("-1", by: -1, id: activeStart ? "NudgeStartEarlierMore" : "NudgeEndEarlierMore")
            nudge("-0.1", by: -0.1, id: activeStart ? "NudgeStartEarlier" : "NudgeEndEarlier")
            Picker("Edge", selection: $activeStart) {
                Text("Start").tag(true)
                Text("End").tag(false)
            }
            .feel(.selection, trigger: activeStart)
            .pickerStyle(.segmented)
            .frame(maxWidth: 130)
            .accessibilityIdentifier("TrimEdge")
            nudge("+0.1", by: 0.1, id: activeStart ? "NudgeStartLater" : "NudgeEndLater")
            nudge("+1", by: 1, id: activeStart ? "NudgeStartLaterMore" : "NudgeEndLaterMore")
            Button {
                zoom = zoom >= 8 ? 1 : zoom * 2
                Haptics.select()
            } label: {
                Image(systemName: zoom > 1 ? "plus.magnifyingglass" : "magnifyingglass")
                    .overlay(alignment: .bottomTrailing) {
                        if zoom > 1 {
                            Text("\(Int(zoom))×").font(.system(size: 8, weight: .bold)).offset(x: 8, y: 6)
                        }
                    }
                    .frame(width: 34, height: 30)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .accessibilityLabel(zoom > 1 ? "Zoom \(Int(zoom)) times" : "Zoom in")
            .accessibilityIdentifier("TrimZoom")
        }
        .disabled(segment.isLocked)
        .font(.system(size: UIScale.pt(12), weight: .semibold).monospacedDigit())
    }

    // MARK: Stitching (Pass 35, his request: join a cut exactly to the next)

    private var neighbours: (previous: AdSegment?, next: AdSegment?) {
        let others = episode.adSegments.filter { $0 !== segment && $0.userVerdict != .notAnAd }
        let previous = others.filter { $0.end <= segment.start + 0.05 }.max { $0.end < $1.end }
        let next = others.filter { $0.start >= segment.end - 0.05 }.min { $0.start < $1.start }
        return (previous, next)
    }

    /// Buttons that put an edge exactly on the neighbouring cut's edge, so
    /// two cuts meet with no gap and no overlap. Shown only when there is a
    /// gap of up to two minutes to close.
    @ViewBuilder
    private var stitches: some View {
        let (previous, next) = neighbours
        let gapBefore = previous.map { segment.start - $0.end } ?? .infinity
        let gapAfter = next.map { $0.start - segment.end } ?? .infinity
        if !segment.isLocked, (0.05...120).contains(gapBefore) || (0.05...120).contains(gapAfter) {
            HStack(spacing: 8) {
                if let previous, (0.05...120).contains(gapBefore) {
                    Button {
                        draftStart = previous.end
                        activeStart = true
                        commitEdges(snap: false)
                    } label: {
                        Label("Meet previous (\(formatPrecise(previous.end)))", systemImage: "arrow.left.to.line")
                    }
                    .accessibilityIdentifier("StitchPrevious")
                }
                if let next, (0.05...120).contains(gapAfter) {
                    Button {
                        draftEnd = next.start
                        activeStart = false
                        commitEdges(snap: false)
                    } label: {
                        Label("Meet next (\(formatPrecise(next.start)))", systemImage: "arrow.right.to.line")
                    }
                    .accessibilityIdentifier("StitchNext")
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: UIScale.pt(12), weight: .semibold))
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
        }
    }

    private func nudge(_ title: String, by delta: Double, id: String) -> some View {
        Button {
            if activeStart {
                draftStart = min(max(reach.lowerBound, start + delta), end - 0.5)
            } else {
                draftEnd = max(min(reach.upperBound, end + delta), start + 0.5)
            }
            Haptics.select()
            commitEdges(snap: false)
        } label: {
            Text(title).frame(minWidth: 26)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .accessibilityIdentifier(id)
    }

    // MARK: Committing

    private func commitEdges() { commitEdges(snap: true) }

    /// Writes the dragged or nudged edges, snapped to the nearest word when
    /// dragged (a nudge is a deliberate tenth of a second and stays put), and
    /// files what changed as a lesson for this show.
    private func commitEdges(snap: Bool) {
        let old = segment.start...segment.end
        var newStart = draftStart ?? segment.start
        var newEnd = draftEnd ?? segment.end
        if snap {
            if draftStart != nil { newStart = episode.snapToWord(newStart, start: true) }
            if draftEnd != nil { newEnd = episode.snapToWord(newEnd, start: false) }
        }
        draftStart = nil
        draftEnd = nil
        guard abs(newStart - old.lowerBound) > 0.01 || abs(newEnd - old.upperBound) > 0.01,
              newEnd > newStart + 0.5 else { return }
        // A cut the listener added was filed as an example when it was made
        // ("That was an ad" files its first thirty seconds). Now its real
        // edges are known, that first guess goes and the new passage is
        // filed in its place, below.
        if segment.isAdded, segment.userVerdict == .confirmed {
            let guess = episode.words(in: old)
            episode.podcast?.forgetCorrection(excerpt: guess)
            GlobalCorrections.forget(excerpt: guess)
        }
        segment.start = newStart
        segment.end = newEnd
        // Pass 32: a cut it now runs into is trimmed to meet it, or taken in
        // when covered; a locked one stops it.
        overlapNote = CorrectionLedger.settleOverlaps(segment, in: episode, context: context)
        episode.recordEdit(segment, from: old)
        CorrectionLedger.edited(segment, in: episode)
        // A different click when an edge snapped onto a word than when it
        // landed where the finger left it.
        if snap { Haptics.detent() } else { Haptics.select() }
        onChange()
    }

    private func setKind(_ kind: SegmentKind) {
        guard kind != segment.kind else { return }
        segment.kind = kind
        if !segment.isAdded { segment.sponsor = kind == .ad ? segment.sponsor : "" }
        episode.recordEdit(segment, from: segment.start...segment.end)
        Haptics.select()
        onChange()
    }

    /// Pass 31: what a locked cut took in, what it holds, and the grade the
    /// detector got for it.
    private var mergeLine: String? {
        var parts: [String] = []
        let absorbed = (segment.mergedFromData.flatMap { try? JSONDecoder().decode([CutGrade.Piece].self, from: $0) })?.count ?? 0
        if absorbed > 0 {
            parts.append("Took in \(absorbed) of the detector's cuts (what they said is kept for learning)")
        } else if mergedCount > 0 {
            parts.append("Took in \(mergedCount) of the detector's cuts")
        }
        let held = segment.containsRaw.split(separator: ",").compactMap { SegmentKind(rawValue: String($0))?.label.lowercased() }
        if !held.isEmpty { parts.append("also holds: " + held.joined(separator: ", ")) }
        if segment.isLocked || segment.isEdited || segment.userVerdict != .unreviewed,
           let delta = CorrectionLedger.deltas(for: episode).last(where: { $0.key == CorrectionLedger.key(segment) }) {
            parts.append("detector's grade here: \(delta.grade.letter) (\(delta.grade.score) %)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Pass 31: a kind and, where it applies, what exactly it is.
    private func setChoice(_ choice: CutChoice) {
        guard !choice.matches(segment) else { return }
        let kindChanged = choice.kind != segment.kind
        segment.kind = choice.kind
        segment.detailRaw = choice.detail?.rawValue ?? ""
        if let delivery = choice.delivery { segment.deliveryRaw = delivery }
        // Pass 56: what kind of read it is, as he says: a comedy bit or not.
        if choice.kind == .ad { segment.isComedyBit = choice.detail == .comedy }
        if kindChanged, !segment.isAdded { segment.sponsor = choice.kind == .ad ? segment.sponsor : "" }
        episode.recordEdit(segment, from: segment.start...segment.end)
        CorrectionLedger.edited(segment, in: episode)
        Haptics.select()
        onChange()
    }

    // MARK: Transport

    /// Five seconds either way from wherever the playhead is now.
    private func step(_ seconds: Double) {
        moveCursor(to: (previewing ? player.currentTime : playFrom) + seconds)
        Haptics.select()
    }

    private func moveCursor(to time: Double) {
        let t = min(max(reach.lowerBound, time), reach.upperBound)
        cursor = t
        if previewing { play(from: t) }
    }

    /// From the playhead (the dot) to the cut's end mark, with skipping
    /// suspended, so it stops exactly where the cut stops (Pass 35, his
    /// request). From at or past the end mark it plays five seconds on, to
    /// hear what follows.
    private func play(from t: Double) {
        let from = min(max(reach.lowerBound, t), reach.upperBound)
        let stop = from < end - 0.05 ? end : min(reach.upperBound, from + 5)
        guard stop > from + 0.05 else { return }
        player.startPreview(from...stop, of: episode, from: from)
    }

    private var transport: some View {
        HStack(spacing: 14) {
            Button {
                if previewing { player.endPreview() } else { play(from: playFrom) }
                Haptics.select()
            } label: {
                Image(systemName: previewing ? "pause.fill" : "play.fill")
                    .font(.system(size: UIScale.pt(16), weight: .bold))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.tint(for: segment.kind).opacity(0.22)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(previewing ? "Stop preview" : "Hear what was cut")

            VStack(alignment: .leading, spacing: 2) {
                Text(previewing ? "Playing from the playhead" : "Hear what was cut")
                    .font(.system(size: UIScale.pt(14), weight: .semibold))
                PlayheadReader(episode: episode, fallback: playFrom) { now in
                    Text(previewing
                         ? "\(formatPrecise(now)) · stops at the end mark (\(formatPrecise(end)))"
                         : "Plays from the dot (\(formatPrecise(playFrom))) to the end mark. Drag the dot, tap the strip or a line to move it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Button { step(-5) } label: {
                Image(systemName: "gobackward.5").frame(width: 30, height: 30)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
            .accessibilityLabel("Back five seconds")
            .accessibilityIdentifier("EditorBack5")
            Button { step(5) } label: {
                Image(systemName: "goforward.5").frame(width: 30, height: 30)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
            .accessibilityLabel("Forward five seconds")
            .accessibilityIdentifier("EditorForward5")
            Button {
                cursor = start
                Haptics.select()
                if previewing { play(from: start) }
            } label: {
                Image(systemName: "backward.end.fill").frame(width: 30, height: 30)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.small)
            .accessibilityLabel("Playhead to the start of the cut")
        }
    }

    // MARK: Kind, status, undo

    private var kindAndState: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    // Pass 31 (his 6 Oct question: what is "Other Show"?):
                    // the five switches, each with the finer kinds he and
                    // the spec named, so a guest's tour plug or a network
                    // trailer can be said exactly.
                    ForEach(SegmentKind.allCases) { kind in
                        Section(kind.name) {
                            ForEach(CutChoice.choices(for: kind)) { choice in
                                Button { setChoice(choice) } label: {
                                    if choice.matches(segment) {
                                        Label(choice.title, systemImage: "checkmark")
                                    } else {
                                        Text(choice.title)
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    Label(CutChoice.title(for: segment), systemImage: "tag")
                        .font(.system(size: UIScale.pt(13), weight: .semibold))
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .disabled(segment.isLocked)
                .accessibilityIdentifier("CutKind")

                Button {
                    segment.isLocked.toggle()
                    // Pass 31: locking it over the detector's fragments
                    // merges them into it, and grades what was found.
                    if segment.isLocked {
                        mergedCount = CorrectionLedger.locked(segment, in: episode, context: context)
                    }
                    Haptics.select()
                    onChange()
                } label: {
                    Label(segment.isLocked ? "Locked" : "Lock", systemImage: segment.isLocked ? "lock.fill" : "lock.open")
                        .font(.system(size: UIScale.pt(13), weight: .semibold))
                }
                // Pass 31 (seen in the simulator): pink "Locked" on the pink
                // sheet was hard to read; locked is now a filled capsule.
                .modifier(LockButtonStyle(locked: segment.isLocked))
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .accessibilityIdentifier("LockCut")

                if canUndo {
                    Button { onUndo() } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward").font(.system(size: UIScale.pt(13), weight: .semibold))
                    }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.small)
                    .accessibilityIdentifier("UndoCut")
                }
                Spacer(minLength: 0)
            }
            if let merged = mergeLine {
                Text(merged)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("CutMerged")
            }
            if !segment.evidenceText.isEmpty {
                Text((segment.needsReview ? "Not sure. What's there: " : "Why: ") + segment.evidenceText)
                    .font(.caption)
                    .foregroundStyle(segment.needsReview ? Theme.accentHot : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("CutEvidence")
            }
            HStack(spacing: 8) {
                Text(segment.status)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(segment.isEdited || segment.isAdded ? Theme.accentHot : Color.secondary)
                    .accessibilityIdentifier("EditorStatus")
                if segment.isEdited {
                    Text("· found \(formatDuration(segment.originalStart))–\(formatDuration(segment.originalEnd))\(segment.originalKind != segment.kind ? " as \(segment.originalKind.label.lowercased())" : "")")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Button("Revert") {
                                        segment.revertToDetected()
                        onChange()
                    }
                    .font(.caption.weight(.semibold))
                    .disabled(segment.isLocked)
                    .accessibilityIdentifier("RevertCut")
                }
                if segment.isAdded {
                    Button("Remove", role: .destructive) {
                        player.endPreview()
                        context.delete(segment)
                        onChange()   // recorded: Undo brings it back
                    }
                    .font(.caption.weight(.semibold))
                    .accessibilityIdentifier("RemoveCut")
                }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Verdicts

    private var verdicts: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                verdictButton("Right call", symbol: "hand.thumbsup",
                              on: segment.userVerdict == .confirmed) { set(.confirmed) }
                notAnAdMenu
                Spacer(minLength: 0)
            }
            if let line = notAdLine {
                Text(line)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("NotAdReasonLine")
            }
        }
    }

    /// Pass 79: "Not an ad" asks what it was. Each answer teaches the
    /// detectors something different (`NotAdReason`); skipping it still works.
    private var notAnAdMenu: some View {
        let on = segment.userVerdict == .notAnAd
        return Menu {
            Section("What was it?") {
                ForEach(NotAdReason.allCases) { reason in
                    Button {
                        reject(reason)
                    } label: {
                        Label(reason.title, systemImage: on && segment.notAdReason == reason ? "checkmark" : reason.symbol)
                    }
                    .accessibilityIdentifier("NotAdReason-" + reason.rawValue)
                }
            }
            if on {
                Button("Undo Not an ad", systemImage: "arrow.uturn.backward") { set(.notAnAd) }
                    .accessibilityIdentifier("NotAdUndo")
            } else {
                Button("Not an ad, skip the question", systemImage: "hand.thumbsdown") { set(.notAnAd) }
                    .accessibilityIdentifier("NotAdNoReason")
            }
        } label: {
            Label("Not an ad", systemImage: on ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                .font(.system(size: UIScale.pt(14), weight: .semibold))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .tint(on ? Theme.accentHot : .secondary)
        .foregroundStyle(on ? Theme.accentHot : Color.primary)
        .accessibilityIdentifier("NotAnAdMenu")
    }

    private var notAdLine: String? {
        guard segment.userVerdict == .notAnAd else { return nil }
        guard let reason = segment.notAdReason else {
            return "Tap Not an ad to say what it was. It learns more from that."
        }
        if reason == .mostlyShow {
            return "Mostly the show, so it's kept. To skip only the ad, undo this and drag the edges in."
        }
        return "You said: " + reason.title.prefix(1).lowercased() + reason.title.dropFirst() + "."
    }

    private func reject(_ reason: NotAdReason) {
        if segment.userVerdict == .notAnAd {
            episode.setNotAdReason(segment.notAdReason == reason ? nil : reason, on: segment)
        } else {
            episode.apply(.notAnAd, to: segment, reason: reason)
        }
        Haptics.success()
        onChange()
    }

    private func verdictButton(_ title: String,
                               symbol: String,
                               on: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: on ? symbol + ".fill" : symbol)
                .font(.system(size: UIScale.pt(14), weight: .semibold))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .tint(on ? Theme.accentHot : .secondary)
        // `.tint` colours the capsule but leaves the symbol on the system
        // accent, so both thumbs rendered blue whether they were on or not.
        .foregroundStyle(on ? Theme.accentHot : Color.primary)
    }

    private func set(_ verdict: UserVerdict) {
        // Tapping the one that is already on turns it back off. Through
        // `Episode.apply`, never by assigning `userVerdict`: that is what files
        // the passage against the show so the next episode is judged
        // differently.
        episode.apply(segment.userVerdict == verdict ? .unreviewed : verdict, to: segment)
        Haptics.success()
        onChange()
    }
}

/// The picture, for a video episode that is loaded and showing video.
private struct EditorPicture: View {
    let episode: Episode
    @State private var player = PlayerEngine.shared
    @State private var pip = false

    var body: some View {
        if player.currentEpisode === episode, let output = player.videoOutput {
            // Small: it is there to see which shot an edge lands on, and at
            // full width it pushed the strip and controls off the screen.
            VideoSurface(player: output, pictureInPictureActive: $pip)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Trim strip

/// Two draggable handles over a strip of the episode, as in Photos and Voice
/// Memos, with a playhead of its own.
///
/// - Tap or drag the strip itself to move the playhead.
/// - Drag a handle to move an edge. Move the finger down, away from the strip,
///   to drag more finely — half speed, a quarter, a tenth — the way iOS's own
///   scrubbers work.
/// - Pinch, or the magnifier, to zoom in on the edge you touched last.
/// - The faint dashed box is what the detector originally found.
///
/// There is no waveform — the audio is not decoded here and often isn't on
/// disk — so the texture is how densely words were spoken, which is the same
/// information: where the talking is, and the gaps where a cut should land.
struct TrimStrip: View {
    let episode: Episode
    let window: ClosedRange<Double>
    /// How far a handle may go.
    let limits: ClosedRange<Double>
    @Binding var start: Double
    @Binding var end: Double
    var original: ClosedRange<Double>?
    let tint: Color
    var playhead: Double?
    var locked: Bool
    var onGrab: (Bool) -> Void
    var onScrub: (Double) -> Void
    var onZoom: (Double) -> Void
    var zoom: Double
    let onCommit: () -> Void

    @State private var bars: [CGFloat] = []
    @State private var grabbed: (start: Double, end: Double)?
    @State private var lastX: CGFloat?
    @State private var dragged = false
    @State private var pinchBase: Double?

    private static let height: CGFloat = 58
    private static let handleWidth: CGFloat = 16
    private static let minimumLength: Double = 1

    private var span: Double { max(0.001, window.upperBound - window.lowerBound) }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let startX = x(for: start, width: width)
            let endX = x(for: end, width: width)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.05))

                speechTexture(width: width)

                Rectangle().fill(Color.black.opacity(0.45)).frame(width: max(0, startX))
                Rectangle().fill(Color.black.opacity(0.45)).frame(width: max(0, width - endX)).offset(x: endX)

                if let original {
                    let ox = x(for: original.lowerBound, width: width)
                    let ow = max(2, x(for: original.upperBound, width: width) - ox)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .frame(width: ow, height: Self.height - 12)
                        .offset(x: ox, y: 6)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("OriginalGhost")
                }

                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(tint, lineWidth: 2.5)
                    .frame(width: max(4, endX - startX))
                    .offset(x: startX)

                if let playhead, playhead >= window.lowerBound, playhead <= window.upperBound {
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2)
                        .offset(x: x(for: playhead, width: width) - 1)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .allowsHitTesting(false)
                }

                if !locked {
                    handle(at: startX, leading: true, width: width)
                    handle(at: endX, leading: false, width: width)
                }
            }
            .frame(width: width, height: Self.height)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            // A tap on the strip moves the playhead, but not within a
            // thumb's width of either handle: that space belongs to the
            // handles, and the playhead has its own bar underneath.
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let x = value.location.x
                        guard abs(x - startX) > 26, abs(x - endX) > 26 else { return }
                        onScrub(time(atX: x, width: width))
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        if pinchBase == nil { pinchBase = zoom }
                        let next = min(8, max(1, (pinchBase ?? 1) * value.magnification))
                        onZoom(next)
                    }
                    .onEnded { _ in pinchBase = nil }
            )
        }
        .frame(height: Self.height)
        .accessibilityIdentifier("TrimStrip")
        .task(id: "\(episode.guid)|\(Int(window.lowerBound * 10))|\(Int(window.upperBound * 10))") {
            bars = Self.speechBars(episode: episode, window: window)
        }
    }

    private func x(for time: Double, width: CGFloat) -> CGFloat {
        let fraction = (time - window.lowerBound) / span
        return min(width, max(0, width * CGFloat(fraction)))
    }

    private func time(atX value: CGFloat, width: CGFloat) -> Double {
        let fraction = Double(min(max(0, value), width) / max(1, width))
        return window.lowerBound + fraction * span
    }

    /// Finer the further the finger has moved down, off the strip.
    private static func rate(forDrop dy: CGFloat) -> Double {
        switch abs(dy) {
        case ..<40: 1
        case ..<90: 0.5
        case ..<150: 0.25
        default: 0.1
        }
    }

    private func handle(at position: CGFloat, leading: Bool, width: CGFloat) -> some View {
        let centre = leading ? position + Self.handleWidth / 2 : position - Self.handleWidth / 2
        return ZStack {
            Color.clear
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(tint)
                .frame(width: Self.handleWidth, height: Self.height)
                .overlay { Capsule().fill(Color.black.opacity(0.45)).frame(width: 2, height: 18) }
        }
        .frame(width: 44, height: Self.height)
        .contentShape(Rectangle())
        .position(x: centre, y: Self.height / 2)
        .accessibilityIdentifier(leading ? "TrimStartHandle" : "TrimEndHandle")
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if grabbed == nil {
                        grabbed = (start, end)
                        lastX = value.location.x
                        dragged = false
                        onGrab(leading)
                        Haptics.select()
                    }
                    guard let previous = lastX else { return }
                    let dx = value.location.x - previous
                    lastX = value.location.x
                    if abs(value.translation.width) > 6 { dragged = true }
                    guard dragged else { return }
                    let shift = Double(dx / max(1, width)) * span * Self.rate(forDrop: value.translation.height)
                    if leading {
                        start = min(max(limits.lowerBound, start + shift), end - Self.minimumLength)
                    } else {
                        end = max(min(limits.upperBound, end + shift), start + Self.minimumLength)
                    }
                }
                .onEnded { _ in
                    let original = grabbed
                    grabbed = nil
                    lastX = nil
                    if dragged {
                        onCommit()
                    } else if let original {
                        // A touch that didn't move leaves the cut as it was.
                        start = original.start
                        end = original.end
                    }
                }
        )
    }

    private func speechTexture(width: CGFloat) -> some View {
        Canvas { context, size in
            guard !bars.isEmpty else { return }
            let slot = size.width / CGFloat(bars.count)
            for (index, value) in bars.enumerated() {
                let barHeight = max(2, size.height * 0.72 * value)
                let rect = CGRect(x: CGFloat(index) * slot + slot * 0.2,
                                  y: (size.height - barHeight) / 2,
                                  width: max(1, slot * 0.6),
                                  height: barHeight)
                context.fill(Path(roundedRect: rect, cornerRadius: min(1.5, slot * 0.3)),
                             with: .color(.white.opacity(0.35)))
            }
        }
        .frame(width: width, height: Self.height)
        .allowsHitTesting(false)
    }

    /// Words per slice, normalised to 0...1. Uses each word's own time when
    /// the transcript has it, so zooming in shows the real gaps.
    private static func speechBars(episode: Episode, window: ClosedRange<Double>) -> [CGFloat] {
        let lines = episode.lines(in: window)
        guard !lines.isEmpty else { return [] }
        let count = 64
        let span = max(0.001, window.upperBound - window.lowerBound)
        var slots = [Double](repeating: 0, count: count)
        func mark(_ from: Double, _ to: Double, _ value: Double) {
            let a = Int(((from - window.lowerBound) / span) * Double(count))
            let b = Int(((to - window.lowerBound) / span) * Double(count))
            // Both clamped before the range is formed: an inverted
            // ClosedRange is a crash, not an empty loop.
            let lower = min(max(0, a), count - 1)
            let upper = min(max(0, b), count - 1)
            for index in min(lower, upper)...max(lower, upper) { slots[index] = max(slots[index], value) }
        }
        for line in lines {
            if let words = line.words, !words.isEmpty {
                for w in words where w.end > window.lowerBound && w.start < window.upperBound {
                    mark(w.start, w.end, 1)
                }
            } else {
                let words = Double(max(1, line.text.split(separator: " ").count))
                mark(line.start, line.end, words / max(0.2, line.end - line.start))
            }
        }
        let peak = slots.max() ?? 0
        guard peak > 0 else { return [] }
        return slots.map { CGFloat($0 / peak) }
    }
}

// MARK: - Transcript

/// The words around a cut, large enough to read. Lines inside the cut are
/// bright, lines outside it dim; the line at the playhead is bold and kept
/// in view. Tap a line to put the playhead at its start.
private struct TranscriptPane: View {
    let episode: Episode
    let range: ClosedRange<Double>
    let selection: ClosedRange<Double>
    let following: Bool
    let cursor: Double
    var onTap: (Double) -> Void

    /// Read once per stretch, not once per use: `lines(in:)` filters the
    /// whole transcript, and this view used it four times per body.
    @State private var lines: [TimedLine] = []
    @State private var loaded = false
    @State private var activeIndex: Int?

    private var estimatedHeight: CGFloat {
        let rows = lines.reduce(0) { $0 + max(1, ($1.text.count + 37) / 38) }
        return min(260, max(84, CGFloat(rows) * 24 + CGFloat(lines.count) * 10 + 24))
    }

    private var currentIndex: Int? {
        following ? activeIndex : (PlayheadLineWatcher.line(at: cursor, in: lines)
                                   ?? lines.lastIndex { $0.start <= cursor })
    }

    var body: some View {
        content
            .task(id: "\(Int(range.lowerBound * 10))-\(Int(range.upperBound * 10))") {
                lines = episode.lines(in: range)
                loaded = true
            }
            .background {
                if following {
                    PlayheadLineWatcher(episode: episode, lines: lines, activeIndex: $activeIndex)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if !loaded {
            Color.clear.frame(height: 84)
        } else if lines.isEmpty {
            Text(episode.timedTranscript.isEmpty
                 ? "No transcript was kept for this episode, so there are no words to show."
                 : "Nothing was said here — this stretch is music, a sting or silence.")
                .font(.system(size: UIScale.pt(15)))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.06)))
        } else {
            let current = currentIndex
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                            let inside = line.end > selection.lowerBound + 0.2 && line.start < selection.upperBound - 0.2
                            Button { onTap(line.start) } label: {
                                Text(line.text)
                                    .font(.system(size: UIScale.pt(17), weight: index == current ? .semibold : .regular))
                                    .foregroundStyle(index == current ? Color.primary
                                                     : inside ? Color.secondary : Color.secondary.opacity(0.45))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("TranscriptLine\(index)")
                            .id(index)
                        }
                    }
                    .padding(12)
                }
                // A fixed height, not a maximum: `maxHeight` on a ScrollView in
                // a List row is a negotiation it loses.
                .frame(height: estimatedHeight)
                .scrollBounceBehavior(.basedOnSize)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.06)))
                .onAppear {
                    if let first = lines.firstIndex(where: { $0.end > selection.lowerBound }) {
                        proxy.scrollTo(first, anchor: .top)
                    }
                }
                .onChange(of: current) { _, index in
                    guard let index else { return }
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(index, anchor: .center) }
                }
            }
        }
    }
}

// MARK: - Share

/// The system share sheet.
///
/// Wrapped rather than using `ShareLink`, because the thing being shared is a
/// timestamp read at the moment of tapping — and a `ShareLink` needs its item
/// up front, which meant reading the playhead while building a menu. That is
/// what made the player's menu render itself twice.
/// A file to hand to the share sheet; Identifiable for `.sheet(item:)`.
struct ReportFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct FileShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ShareSheet: UIViewControllerRepresentable {
    let text: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Scrub bar

/// The playhead's own bar, under the trim strip.
///
/// The handles and the playhead were sharing one surface, so a finger that
/// landed near an edge moved the cut when it meant to move the playhead. This
/// is a separate control: a thin track with a knob, the cut's stretch drawn
/// brighter on it, and nothing on it can change the cut.
private struct ScrubBar: View {
    let window: ClosedRange<Double>
    var playhead: Double
    let selection: ClosedRange<Double>
    let tint: Color
    var onScrub: (Double) -> Void

    @State private var dragging = false

    private var span: Double { max(0.001, window.upperBound - window.lowerBound) }

    static func precise(_ t: Double) -> String {
        formatDuration(t) + ".\(Int((max(0, t) * 10).rounded()) % 10)"
    }

    private func x(_ t: Double, _ width: CGFloat) -> CGFloat {
        min(width, max(0, width * CGFloat((t - window.lowerBound) / span)))
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let headX = x(playhead, width)
            let fromX = x(selection.lowerBound, width)
            let toX = x(selection.upperBound, width)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18)).frame(height: dragging ? 8 : 5)
                Capsule().fill(tint.opacity(0.55))
                    .frame(width: max(2, toX - fromX), height: dragging ? 8 : 5)
                    .offset(x: fromX)
                Circle()
                    .fill(.white)
                    .frame(width: dragging ? 20 : 15, height: dragging ? 20 : 15)
                    .shadow(color: .black.opacity(0.4), radius: 3)
                    .offset(x: headX - (dragging ? 10 : 7.5))
                // Pass 35: the time at the dot, live while it moves.
                Text(Self.precise(playhead))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.75)))
                    .fixedSize()
                    .offset(x: min(max(0, headX - 34), max(0, width - 68)), y: dragging ? -26 : -22)
                    .opacity(dragging ? 1 : 0.85)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(height: 30)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !dragging {
                            dragging = true
                            Haptics.select()
                        }
                        onScrub(window.lowerBound + Double(min(max(0, value.location.x), width) / max(1, width)) * span)
                    }
                    .onEnded { _ in
                        dragging = false
                        Haptics.commit()
                    }
            )
            .animation(.easeOut(duration: 0.15), value: dragging)
        }
        .frame(height: 30)
        .padding(.top, 22)
        .accessibilityIdentifier("ScrubBar")
        .accessibilityLabel("Playhead")
        .accessibilityValue(Self.precise(playhead))
    }
}

// MARK: - Playhead reader

/// Reads the playhead for one small piece of the editor.
///
/// The playhead changes five times a second while a cut plays. Whatever body
/// reads it is rebuilt at that rate, so it is read here, around the few
/// things that draw it, and nowhere else in the editor.
private struct PlayheadReader<Content: View>: View {
    let episode: Episode
    let fallback: Double
    @ViewBuilder let content: (Double) -> Content
    @State private var player = PlayerEngine.shared

    var body: some View {
        let live = player.previewRange != nil && player.currentEpisode === episode
        content(live ? player.currentTime : fallback)
    }
}

extension CutChoice {
    func matches(_ segment: AdSegment) -> Bool {
        matches(kind: segment.kind, detailRaw: segment.detailRaw, deliveryRaw: segment.deliveryRaw)
    }
    static func title(for segment: AdSegment) -> String {
        title(kind: segment.kind, detailRaw: segment.detailRaw, deliveryRaw: segment.deliveryRaw)
    }
}


/// Lock is a quiet glass capsule; Locked is a filled one, readable on any sheet.
private struct LockButtonStyle: ViewModifier {
    let locked: Bool
    func body(content: Content) -> some View {
        if locked {
            content.buttonStyle(.glassProminent).tint(Theme.accentHot)
        } else {
            content.buttonStyle(.glass).tint(.secondary)
        }
    }
}

private extension String {
    /// "Trimmed 1 cut…" from "trimmed 1 cut…".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
