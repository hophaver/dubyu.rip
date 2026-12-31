import SwiftUI

/// One queue row. Observes only its own `QueueItem` and the (rarely changing) player state.
struct TrackRowView: View {
    @EnvironmentObject private var model: AppViewModel
    @ObservedObject var item: QueueItem
    let index: Int
    @ObservedObject var player: AudioPlayerManager
    let showsTimestamp: Bool

    private var isActive: Bool { player.activeTrackId == item.id }
    private var isPlaying: Bool { isActive && player.isPlaying }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(indexText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .frame(width: QueueLayout.index, alignment: .trailing)

                Button { model.playOrPause(item) } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 10))
                        .frame(width: QueueLayout.play, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(item.fileURL == nil ? Color.secondary.opacity(0.3) : (isActive ? Color.accentColor : Color.primary))
                .disabled(item.fileURL == nil)

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.track.title.isEmpty ? "Untitled" : item.track.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    if !item.track.artistName.isEmpty {
                        Text(item.track.artistName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                AnalysisCells(analysis: item.analysis)

                StatusCell(status: item.status)
                    .frame(width: QueueLayout.status, alignment: .leading)

                RowActions(item: item)
                    .frame(width: QueueLayout.actions, alignment: .trailing)
            }
            .frame(minHeight: 34)

            if isActive {
                ScrubberView(player: player, clock: player.clock)
                    .padding(.leading, QueueLayout.index + QueueLayout.play + 16)
                    .padding(.trailing, QueueLayout.actions)
                    .padding(.bottom, 4)
            }
        }
        .contextMenu { RowMenu(item: item) }
    }

    private var indexText: String {
        if showsTimestamp, let t = item.track.timestamp { return TracklistParser.formatTimestamp(t) }
        return "\(index + 1)"
    }
}

private struct AnalysisCells: View {
    let analysis: AnalysisState

    var body: some View {
        Group {
            switch analysis {
            case .done(let a):
                HStack(spacing: 3) {
                    Text(a.key).foregroundStyle(.primary)
                    Text(a.camelot).font(.caption2).foregroundStyle(.tertiary)
                }
                .frame(width: QueueLayout.key, alignment: .leading)
                .help("\(a.key) · Camelot \(a.camelot)")
                Text(a.bpmText)
                    .frame(width: QueueLayout.bpm, alignment: .trailing)
            case .analyzing:
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: QueueLayout.key, alignment: .leading)
                    .help("Analyzing key and BPM")
                Text("…").foregroundStyle(.tertiary)
                    .frame(width: QueueLayout.bpm, alignment: .trailing)
            case .none, .unavailable:
                Text("–").foregroundStyle(.quaternary)
                    .frame(width: QueueLayout.key, alignment: .leading)
                Text("–").foregroundStyle(.quaternary)
                    .frame(width: QueueLayout.bpm, alignment: .trailing)
            }
        }
        .font(.callout.monospacedDigit())
    }
}

struct StatusCell: View {
    let status: TrackDownloadStatus

    var body: some View {
        switch status {
        case .queued:
            Text("Queued").font(.caption).foregroundStyle(.tertiary)
        case .resolving:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text("Searching").font(.caption).foregroundStyle(.secondary)
            }
        case .downloading(let p):
            HStack(spacing: 5) {
                DonutProgressView(progress: p)
                Text("\(Int(p * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        case .completed:
            Label("Done", systemImage: "checkmark").font(.caption).foregroundStyle(.green)
        case .skipped:
            Label("On disk", systemImage: "checkmark").font(.caption).foregroundStyle(.secondary)
        case .cancelled:
            Text("Cancelled").font(.caption).foregroundStyle(.tertiary)
        case .failed(let msg):
            Label("Failed", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .help(msg)
        }
    }
}

private struct RowActions: View {
    @EnvironmentObject private var model: AppViewModel
    @ObservedObject var item: QueueItem

    var body: some View {
        HStack(spacing: 2) {
            if item.status.isActive || (item.task != nil && item.status == .queued) {
                small("xmark", help: "Cancel") { model.cancel(item) }
            } else {
                if item.fileURL != nil {
                    small("square.and.arrow.up", help: "Add to Spotify") { model.addToSpotify(item) }
                }
                switch item.status {
                case .failed, .cancelled:
                    small("arrow.clockwise", help: "Retry") { model.retry(item) }
                case .completed, .skipped:
                    small("arrow.triangle.2.circlepath", help: "Wrong match: find another") { model.reDownloadTrack(item) }
                default:
                    EmptyView()
                }
            }
        }
    }

    private func small(_ name: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct RowMenu: View {
    @EnvironmentObject private var model: AppViewModel
    let item: QueueItem

    var body: some View {
        if item.fileURL != nil {
            Button("Show in Finder") { model.reveal(item) }
            Button("Add to Spotify") { model.addToSpotify(item) }
            Button("Re-analyze Key & BPM") { model.analyze(item, force: true) }
            Button("Wrong Match: Find Another") { model.reDownloadTrack(item) }
            Divider()
        }
        if case .failed(let msg) = item.status {
            Text(msg)
            Button("Retry") { model.retry(item) }
            Divider()
        }
        Button("Copy “\(item.track.searchQuery)”") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.track.searchQuery, forType: .string)
        }
        Button("Remove from Queue", role: .destructive) { model.remove(item) }
    }
}

// MARK: - Scrubber

struct ScrubberView: View {
    let player: AudioPlayerManager
    @ObservedObject var clock: PlaybackClock
    @State private var isDragging = false
    @State private var dragPosition: Double = 0

    private var progress: Double {
        if isDragging { return dragPosition }
        guard clock.duration > 0 else { return 0 }
        return min(max(clock.currentTime / clock.duration, 0), 1)
    }

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.2)).frame(height: 3)
                    Capsule().fill(Color.accentColor).frame(width: max(3, width * progress), height: 3)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            isDragging = true
                            player.isScrubbing = true
                            dragPosition = max(0, min(1, v.location.x / max(width, 1)))
                        }
                        .onEnded { v in
                            let p = max(0, min(1, v.location.x / max(width, 1)))
                            player.seek(to: p * clock.duration)
                            isDragging = false
                            player.isScrubbing = false
                        }
                )
            }
            .frame(height: 12)

            Text("\(format(isDragging ? dragPosition * clock.duration : clock.currentTime)) / \(format(clock.duration))")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private func format(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        return String(format: "%d:%02d", Int(s) / 60, Int(s) % 60)
    }
}

struct DonutProgressView: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.accentColor.opacity(0.25), lineWidth: 2)
            Circle()
                .trim(from: 0, to: max(0.05, min(progress, 1)))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 12, height: 12)
    }
}
