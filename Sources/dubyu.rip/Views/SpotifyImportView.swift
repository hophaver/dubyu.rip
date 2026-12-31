import SwiftUI

/// The single "Add to Spotify" sheet: progress, version choices, then import steps.
struct SpotifyImportView: View {
    @ObservedObject var importer: SpotifyImportController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            if let note = importer.checkNote {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            buttons
        }
        .padding(16)
        .frame(width: 560, height: 480)
    }

    private var hasFiles: Bool { importer.batch?.files.isEmpty == false }

    private var title: String {
        switch importer.phase {
        case .idle, .checking: return "Checking Spotify"
        case .choosing: return "Already on Spotify"
        case .preparing: return "Preparing files"
        case .ready:
            if hasFiles { return "Ready to import" }
            return importer.tracksToSave.isEmpty ? "Nothing to import" : "Save on Spotify"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch importer.phase {
        case .idle:
            Color.clear
        case .checking(let done, let total):
            progress(done: done, total: total, detail: "Looking for these tracks in Spotify's catalogue")
        case .choosing:
            SpotifyChoiceList(importer: importer)
        case .preparing(let done, let total, let name):
            progress(done: done, total: total, detail: name)
        case .ready:
            ScrollView { SpotifyReadyPanel(importer: importer) }
        }
    }

    private func progress(done: Int, total: Int, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: Double(done), total: Double(max(total, 1)))
            HStack {
                Text(detail).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text("\(min(done + 1, total)) of \(total)").monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var buttons: some View {
        HStack {
            Button(importer.phase == .ready ? "Close" : "Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Spacer()
            switch importer.phase {
            case .checking:
                Button("Skip check") { importer.skipCheck() }
            case .choosing:
                Button("Continue") { importer.confirmChoices() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!importer.allChosen)
            case .ready where hasFiles:
                Button("Copy path") { importer.copyFolderPath() }
                Button("Show in Finder") { importer.revealFiles() }
                if importer.isSpotifyInstalled {
                    Button("Open Spotify") { importer.openSpotify() }
                        .buttonStyle(.borderedProminent)
                }
            default:
                EmptyView()
            }
        }
    }
}

private struct SpotifyChoiceList: View {
    @ObservedObject var importer: SpotifyImportController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Choose for each track.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text("Apply to all:").font(.caption).foregroundStyle(.secondary)
                Button("Save the Spotify version") { importer.chooseForAll(.saveSpotifyVersion) }
                Button("Upload mine") { importer.chooseForAll(.uploadMine) }
            }
            .controlSize(.small)

            List(importer.matches) { match in
                VStack(alignment: .leading, spacing: 4) {
                    Text(match.item.displayName).font(.callout.weight(.medium)).lineLimit(1)
                    Text("On Spotify: \(spotifyText(match.track))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(spotifyText(match.track))
                    HStack {
                        choice("Save the Spotify version", .saveSpotifyVersion, match)
                        choice("Upload mine", .uploadMine, match)
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, 3)
            }
        }
    }

    private func spotifyText(_ track: SpotifyCatalogueTrack) -> String {
        guard let album = track.album, !album.isEmpty else { return track.displayName }
        return "\(track.displayName) · \(album)"
    }

    private func choice(_ label: String, _ value: SpotifyChoice, _ match: SpotifyMatch) -> some View {
        Toggle(label, isOn: Binding(
            get: { importer.choices[match.id] == value },
            set: { _ in importer.choose(value, for: match) }
        ))
        .toggleStyle(.button)
    }
}

private struct SpotifyReadyPanel: View {
    @ObservedObject var importer: SpotifyImportController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let problem = importer.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            if !importer.isSpotifyInstalled {
                Text("The Spotify app is not installed on this Mac. Install it to import files.")
            }
            if let batch = importer.batch {
                if !batch.files.isEmpty { importSteps(batch) }
                if !batch.failures.isEmpty { failures(batch.failures) }
                if !batch.untagged.isEmpty {
                    Text("Title or artist tags could not be added to: \(batch.untagged.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !importer.tracksToSave.isEmpty { tracksToSave }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private func importSteps(_ batch: SpotifyBatch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(SpotifyImportGuide.steps.enumerated()), id: \.offset) { index, step in
                Text("\(index + 1). \(step)")
            }
            Text(batch.folder.path)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
            Text("\(batch.files.count == 1 ? "1 file" : "\(batch.files.count) files") · total length \(SpotifyImportGuide.totalLength(batch.files))")
                .font(.callout.weight(.medium))
            Group {
                Text(SpotifyImportGuide.capNote(batch.files))
                Text(SpotifyImportGuide.rolloutNote)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func failures(_ failures: [SpotifyStagingFailure]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Could not prepare").font(.callout.weight(.medium))
            ForEach(Array(failures.enumerated()), id: \.offset) { _, failure in
                Text("\(failure.name): \(failure.reason)").font(.caption).foregroundStyle(.red)
            }
        }
    }

    private var tracksToSave: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Save these in Spotify").font(.callout.weight(.medium))
            ForEach(Array(importer.tracksToSave.enumerated()), id: \.offset) { _, track in
                HStack {
                    Text(track.displayName).lineLimit(1)
                    Spacer()
                    Button("Open") { importer.open(track) }.controlSize(.small)
                }
            }
        }
    }
}
