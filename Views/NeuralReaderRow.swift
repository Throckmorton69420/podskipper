import SwiftUI
import UniformTypeIdentifiers

/// Pass 90: Settings ▸ the larger ad reader (`NeuralReaderInstaller`): add it from Files, watch it get ready, remove it.
/// Pass 95: and, once that one is ready, the second.
struct NeuralReaderRow: View {
    @State private var installer = NeuralReaderInstaller.shared

    var body: some View {
        ForEach(installer.offered) { NeuralReaderPackageRow(package: $0, installer: installer) }
            .task { installer.prepareIfNeeded() }
    }
}

private struct NeuralReaderPackageRow: View {
    let package: NeuralReaderPackage
    let installer: NeuralReaderInstaller
    @State private var choosing = false
    @State private var confirmingRemove = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch installer.state(package) {
            case .absent, .failed:
                if case .failed(let message) = installer.state(package) {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Borderless: in a List row with other content the cell took the taps, and a tap on the button's
                // own text did nothing (simulator, 15 Dec).
                Button { choosing = true } label: { tapArea(isSecond ? "Add Second Ad Reader…" : "Add Larger Ad Reader…") }
                    .buttonStyle(.borderless)
                    .padding(.vertical, -10)
                    .disabled(installer.isWorking)
                    .accessibilityIdentifier("\(identifier).add")
                Text(about)
                    .font(.subheadline).foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            case .adding:
                HStack(spacing: 8) { ProgressView(); Text("Adding the \(noun)…").fixedSize(horizontal: false, vertical: true) }
            case .preparing:
                HStack(spacing: 8) { ProgressView(); Text("Getting the \(noun) ready…").fixedSize(horizontal: false, vertical: true) }
                Text("Keep PodSkipper open. The first time takes a few minutes.")
                    .font(.subheadline).foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            case .ready(let units):
                Label("\(isSecond ? "Second" : "Larger") ad reader on · \(units)", systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
                Button(role: .destructive) { confirmingRemove = true } label: {
                    tapArea(isSecond ? "Remove Second Ad Reader" : "Remove Larger Ad Reader")
                }
                    .buttonStyle(.borderless)
                    .padding(.vertical, -10)
                    .disabled(installer.isWorking)
                    .accessibilityIdentifier("\(identifier).remove")
            }
        }
        .contentRow()
        .accessibilityIdentifier(identifier)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [UTType(filenameExtension: "aar") ?? .data, .data]) { result in
            if case .success(let url) = result { installer.add(package, from: url) }
        }
        .confirmationDialog("Remove the \(noun)?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { installer.remove(package) }
        } message: {
            Text(removal)
        }
    }

    private var isSecond: Bool { package.needs != nil }
    private var identifier: String { isSecond ? "reader.second" : "reader.larger" }
    private var noun: String { isSecond ? "second ad reader" : "larger ad reader" }

    private var about: String {
        isSecond
            ? "Optional. It reads alongside the larger one, so each episode takes longer. In tests it found ads about as well as the larger reader without it. Add its file (\(package.fileName), \(size)) from Files."
            : "A larger reader finds ads more accurately, alongside the built-in one. Add its file (\(package.fileName), \(size)) from Files."
    }

    private var removal: String {
        if isSecond { return "Episodes are read with the built-in and larger readers. You can add it again from Files." }
        let second = NeuralReaderPackage.known.contains { $0.needs == package && installer.state($0) != .absent }
        return "Episodes are read with the built-in reader only.\(second ? " The second ad reader is removed too." : "") You can add it again from Files."
    }

    /// 44 points to tap: the words alone were 19 high (the accessibility audit on the iPad, 22 Dec). The room above and below
    /// is taken back by the row, so the words stay where they were.
    private func tapArea(_ title: String) -> some View {
        // Leading: a button centres a title that wraps (largest text, 26 Dec).
        Text(title).multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
    }

    private var size: String { ByteCountFormatter.string(fromByteCount: package.bytes, countStyle: .file) }
}
