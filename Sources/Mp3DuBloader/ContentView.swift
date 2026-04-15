import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Playlist downloader")
                .font(.title2.weight(.semibold))

            Picker("Source", selection: $model.source) {
                ForEach(PlaylistSource.allCases) { s in
                    Text(s.title).tag(s)
                }
            }
            .pickerStyle(.segmented)

            TextField("Public playlist URL", text: $model.playlistURL)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button("Load playlist") {
                    model.loadPlaylist()
                }
                .disabled(model.isLoadingPlaylist || model.isDownloading)

                if model.isLoadingPlaylist {
                    ProgressView()
                        .scaleEffect(0.7)
                }
            }

            Picker("Format", selection: $model.format) {
                ForEach(AudioFormat.allCases) { f in
                    Text(f.label).tag(f)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(model.destinationPath.isEmpty ? "No folder selected" : model.destinationPath)
                    .font(.callout)
                    .foregroundStyle(model.destinationPath.isEmpty ? .secondary : .primary)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Button("Choose folder…") {
                    model.pickDestinationFolder()
                }
                .disabled(model.isDownloading)
            }

            HStack {
                Button("Download") {
                    model.startDownloads()
                }
                .disabled(model.isDownloading || model.isLoadingPlaylist || model.tracks.isEmpty)

                if model.isDownloading || model.totalCount > 0 {
                    Text("\(model.completedCount) / \(model.totalCount)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            if !model.statusMessage.isEmpty {
                Text(model.statusMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Text("Log")
                .font(.headline)
            ScrollView {
                Text(model.logText.isEmpty ? "—" : model.logText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(20)
        .frame(minWidth: 480, minHeight: 520)
    }
}
