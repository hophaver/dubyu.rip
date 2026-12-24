import AppKit
import SwiftUI

// MARK: - Track list with filter chips, search and selection

struct TrackListSection: View {
    @EnvironmentObject private var model: AppViewModel
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if model.tracks.isEmpty {
                EmptyStateView()
            } else {
                toolbar
                Divider().opacity(0.6)
                if model.filteredTracks.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text("No tracks match")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button("Reset filters") {
                            model.trackFilter = .all
                            model.trackSearch = ""
                        }
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    trackList
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
        .onChange(of: model.focusSearchToken) {
            isSearchFocused = true
        }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(TrackFilter.allCases) { filter in
                    let count = model.count(for: filter)
                    // Hide empty status chips, but always keep "All" and the active one.
                    if filter == .all || count > 0 || model.trackFilter == filter {
                        filterChip(filter, count: count)
                    }
                }
                Spacer(minLength: 0)
                if !model.selectedTrackIDs.isEmpty {
                    Text("\(model.selectedTrackIDs.count) selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Clear") { model.selectedTrackIDs = [] }
                        .buttonStyle(.link)
                        .font(.caption)
                } else {
                    Button("Select All") {
                        model.selectedTrackIDs = Set(model.filteredTracks.map(\.id))
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                    .disabled(model.isDownloading)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Search tracks", text: $model.trackSearch)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .focused($isSearchFocused)
                    .accessibilityLabel("Search tracks")
                if !model.trackSearch.isEmpty {
                    Button {
                        model.trackSearch = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.secondary.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func filterChip(_ filter: TrackFilter, count: Int) -> some View {
        let isOn = model.trackFilter == filter
        return Button {
            model.trackFilter = filter
        } label: {
            HStack(spacing: 4) {
                Text(filter.label)
                Text("\(count)")
                    .foregroundStyle(isOn ? Color.white.opacity(0.85) : Color.secondary)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .background(isOn ? Color.accentColor : Color.secondary.opacity(0.12))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(filter.label), \(count) tracks")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: List

    private var trackList: some View {
        List(selection: $model.selectedTrackIDs) {
            ForEach(model.filteredTracks) { track in
                TrackRowView(model: model, player: model.audioPlayer, track: track)
                    .tag(track.id)
                    .listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
            }
        }
        .listStyle(.plain)
        .onKeyPress(.space) {
            model.togglePlaybackForSelection()
            return .handled
        }
    }
}

// MARK: - Empty state

struct EmptyStateView: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)

            Text(model.isLoadingPlaylist ? "Loading playlist…" : "Get your playlist in three steps")
                .font(.headline)

            if model.isLoadingPlaylist {
                ProgressView().controlSize(.small)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    step(1, "Paste a link", "Spotify, Apple Music, SoundCloud or YouTube — or drop it on this window.")
                    step(2, "Pick a folder & format", "Tracks already in the folder are skipped automatically.")
                    step(3, "Download", "Each track is matched by title and length, so you get the studio version.")
                }
                .frame(maxWidth: 340, alignment: .leading)

                HStack(spacing: 8) {
                    Button {
                        model.pasteAndLoad()
                    } label: {
                        Label("Paste Link", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)

                    Button("Try a sample playlist") {
                        model.loadSamplePlaylist()
                    }
                    .controlSize(.regular)
                }
                .padding(.top, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.accentColor))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Track Row

struct TrackRowView: View {
    @ObservedObject var model: AppViewModel
    @ObservedObject var player: AudioPlayerManager
    let track: Track

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var showFailureDetail = false

    private var isPlayable: Bool { model.isTrackPlayable(track) }
    private var isActive: Bool { player.activeTrackId == track.id }
    private var isPlaying: Bool { isActive && player.isPlaying }
    private var status: TrackDownloadStatus { model.trackStatuses[track.id] ?? .queued }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                artwork

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Text(track.artistName)
                            .lineLimit(1)
                        if let d = track.formattedDuration {
                            Text("·")
                            Text(d).monospacedDigit()
                        }
                        if let note = matchNote {
                            Text("·")
                            Text(note.text)
                                .foregroundStyle(note.color)
                                .help(note.help)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 6)

                statusBadge

                rowMenu
            }

            if case .failed(let message) = status {
                failureLine(message)
            }

            if isActive {
                ScrubberView(player: player)
                    .padding(.leading, 48)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu { menuItems }
        .accessibilityElement(children: .contain)
    }

    // MARK: Pieces

    private var artwork: some View {
        ZStack {
            ArtworkView(urlString: track.artworkURL, size: 38)
            if isPlayable && (isHovering || isActive) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        model.playOrPause(track: track)
                    }
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 38, height: 38)
                        .background(Color.black.opacity(0.5))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause \(track.title)" : "Play \(track.title)")
            }
        }
        .frame(width: 38, height: 38)
    }

    /// A small hint showing how the chosen match compares to the expected length.
    private var matchNote: (text: String, color: Color, help: String)? {
        guard let match = model.trackMatches[track.id] else { return nil }
        if let delta = match.durationDelta, abs(delta) > 4 {
            return (TrackMatcher.signed(delta), .orange, "The downloaded version differs from the expected length by \(TrackMatcher.signed(delta)). Use “Wrong version…” if it isn't right.")
        }
        if match.confidence == .low {
            return ("low confidence", .orange, "The matcher wasn't sure about this one.")
        }
        return nil
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch status {
        case .queued:
            Pill(text: "Queued")
        case .downloading(let progress):
            HStack(spacing: 5) {
                DonutProgressView(progress: progress)
                Text("\(Int(progress * 100))%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(0.12))
            .clipShape(Capsule())
            .accessibilityLabel("Downloading \(Int(progress * 100)) percent")
        case .completed:
            Pill(text: "Done", color: .green, systemImage: "checkmark.circle.fill")
        case .skipped:
            Pill(text: "In folder", color: .secondary, systemImage: "checkmark.circle")
        case .failed:
            Pill(text: "Failed", color: .red, systemImage: "exclamationmark.circle.fill")
        }
    }

    private var rowMenu: some View {
        Menu {
            menuItems
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .opacity(isHovering || isActive ? 1 : 0.55)
        .accessibilityLabel("Actions for \(track.title)")
    }

    @ViewBuilder
    private var menuItems: some View {
        if isPlayable {
            Button(isPlaying ? "Pause" : "Play") { model.playOrPause(track: track) }
            Button("Reveal in Finder") { model.revealTrackInFinder(track) }
            Divider()
        }
        Button(isPlayable ? "Wrong version — find another…" : "Download this track") {
            if isPlayable { model.reDownloadTrack(track) } else { model.downloadSingle(track) }
        }
        .disabled(model.isDownloading)
        Button("Choose match…") { model.matchPickerTrack = track }
            .disabled(model.isDownloading)
        Divider()
        Button("Copy “Artist – Title”") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("\(track.artistName) – \(track.title)", forType: .string)
        }
        if let match = model.trackMatches[track.id], let url = URL(string: match.raw.url) {
            Button("Open matched video in browser") { NSWorkspace.shared.open(url) }
        }
    }

    private func failureLine(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { showFailureDetail.toggle() }
            } label: {
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: showFailureDetail ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.top, 3)
                    Text(message)
                        .font(.caption)
                        .multilineTextAlignment(.leading)
                        .lineLimit(showFailureDetail ? nil : 2)
                }
                .foregroundStyle(Color.red)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Failure reason: \(message)")

            if showFailureDetail {
                HStack(spacing: 8) {
                    Button("Choose match…") { model.matchPickerTrack = track }
                    Button("Retry") { model.downloadSingle(track) }
                    Button("Copy error") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(message, forType: .string)
                    }
                }
                .controlSize(.small)
                .disabled(model.isDownloading)
            }
        }
        .padding(.leading, 48)
    }
}
