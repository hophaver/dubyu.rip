import SwiftUI

enum QueueLayout {
    static let index: CGFloat = 46
    static let play: CGFloat = 20
    static let key: CGFloat = 52
    static let bpm: CGFloat = 44
    static let status: CGFloat = 78
    static let actions: CGFloat = 46
}

struct QueueHeader: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.mode == .none ? "Queue" : model.mode.title)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 6) {
                    Text(countText)
                    if case .set(let info) = model.mode {
                        Text("·")
                        Text(info.origin.rawValue)
                        if let d = info.duration {
                            Text("·")
                            Text(TracklistParser.formatTimestamp(d))
                        }
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if model.mode != .none {
                Button { model.openTracklistEditor() } label: { Image(systemName: "pencil") }
                    .help("Edit tracklist")
                    .disabled(model.isDownloading)
            }

            if case .set = model.mode {
                SetDownloadButton()
            }

            if model.hasFilesOnDisk {
                Button { model.addAllToSpotify() } label: {
                    Label("Add all to Spotify", systemImage: "square.and.arrow.up")
                }
                .help("Prepare every track on disk for Spotify's import")
            }

            if model.isDownloading {
                Button(role: .destructive) { model.cancelDownloads() } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .tint(.red)
            } else {
                Button { model.startDownloads() } label: {
                    Label("Download", systemImage: "arrow.down")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.items.isEmpty || model.isLoadingPlaylist)
            }
        }
        .controlSize(.regular)
        .overlay(alignment: .bottom) {
            if model.isDownloading, model.totalCount > 0 {
                ProgressView(value: Double(model.completedCount), total: Double(max(1, model.totalCount)))
                    .progressViewStyle(.linear)
                    .controlSize(.mini)
                    .offset(y: 9)
            }
        }
    }

    private var countText: String {
        let n = model.items.count
        if model.isDownloading || model.completedCount > 0 {
            return "\(model.completedCount)/\(n) done"
        }
        return n == 1 ? "1 track" : "\(n) tracks"
    }
}

struct SetDownloadButton: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        switch model.setDownload {
        case .idle, .failed:
            Button { model.downloadFullSet() } label: {
                Label("Full set", systemImage: "square.and.arrow.down")
            }
            .help(failureHelp ?? "Download the whole mix as one file")
            .foregroundStyle(failureHelp == nil ? Color.primary : Color.red)
        case .downloading(let p):
            Button { model.cancelFullSet() } label: {
                HStack(spacing: 5) {
                    DonutProgressView(progress: p)
                    Text("\(Int(p * 100))%").monospacedDigit()
                }
            }
            .help("Cancel set download")
        case .done(let url):
            // A click still shows the file; the arrow opens the menu.
            Menu {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                Button("Add to Spotify") { model.addFullSetToSpotify() }
            } label: {
                Label("Set saved", systemImage: "checkmark")
            } primaryAction: {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            .fixedSize()
            .help(url.lastPathComponent)
        }
    }

    private var failureHelp: String? {
        if case .failed(let msg) = model.setDownload { return msg }
        return nil
    }
}

struct QueueView: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        if model.items.isEmpty {
            EmptyQueueView()
        } else {
            VStack(spacing: 0) {
                ColumnHeader()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                List {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        TrackRowView(item: item, index: index, player: model.audioPlayer, showsTimestamp: hasTimestamps)
                            .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                            .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.plain)
                .alternatingRowBackgrounds()
                .scrollContentBackground(.hidden)
                .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var hasTimestamps: Bool { model.items.contains { $0.track.timestamp != nil } }
}

private struct ColumnHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("#").frame(width: QueueLayout.index, alignment: .trailing)
            Color.clear.frame(width: QueueLayout.play, height: 1)
            Text("Track").frame(maxWidth: .infinity, alignment: .leading)
            Text("Key").frame(width: QueueLayout.key, alignment: .leading)
            Text("BPM").frame(width: QueueLayout.bpm, alignment: .trailing)
            Text("Status").frame(width: QueueLayout.status, alignment: .leading)
            Color.clear.frame(width: QueueLayout.actions, height: 1)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.tertiary)
    }
}

private struct EmptyQueueView: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: emptyIcon)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.tertiary)
            Text(emptyText)
                .font(.callout)
                .foregroundStyle(.secondary)
            if case .set = model.mode {
                Button("Edit tracklist") { model.openTracklistEditor() }
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyIcon: String {
        if case .set = model.mode { return "list.bullet.rectangle" }
        return "music.note.list"
    }

    private var emptyText: String {
        if model.isLoadingPlaylist { return "Loading…" }
        if case .set = model.mode { return "No tracklist found" }
        return "Paste a playlist, DJ set or tracklist"
    }
}
