import SwiftUI
import UniformTypeIdentifiers

/// Pass 90: Settings ▸ the larger ad reader (`NeuralReaderInstaller`): add it from Files, watch it get ready, remove it.
struct NeuralReaderRow: View {
    @State private var installer = NeuralReaderInstaller.shared
    @State private var choosing = false
    @State private var confirmingRemove = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch installer.state {
            case .absent, .failed:
                if case .failed(let message) = installer.state {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Borderless: in a List row with other content the cell took the taps, and a tap on the button's
                // own text did nothing (simulator, 15 Dec).
                Button("Add Larger Ad Reader…") { choosing = true }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("reader.larger.add")
                Text("A larger reader finds ads more accurately, alongside the built-in one. Add its file (\(fileName), \(size)) from Files.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .adding:
                HStack(spacing: 8) { ProgressView(); Text("Adding the larger ad reader…") }
            case .preparing:
                HStack(spacing: 8) { ProgressView(); Text("Getting the larger ad reader ready…") }
                Text("Keep PodSkipper open. The first time takes a few minutes.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .ready(let units):
                Label("Larger ad reader on · \(units)", systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                Button("Remove Larger Ad Reader", role: .destructive) { confirmingRemove = true }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("reader.larger.remove")
            }
        }
        .contentRow()
        .accessibilityIdentifier("reader.larger")
        .fileImporter(isPresented: $choosing, allowedContentTypes: [UTType(filenameExtension: "aar") ?? .data, .data]) { result in
            if case .success(let url) = result { installer.add(from: url) }
        }
        .confirmationDialog("Remove the larger ad reader?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { installer.remove() }
        } message: {
            Text("Episodes are read with the built-in reader only. You can add it again from Files.")
        }
        .task { installer.prepareIfNeeded() }
    }

    private var fileName: String { installer.package?.fileName ?? "reader file" }
    private var size: String {
        ByteCountFormatter.string(fromByteCount: installer.package?.bytes ?? 0, countStyle: .file)
    }
}
