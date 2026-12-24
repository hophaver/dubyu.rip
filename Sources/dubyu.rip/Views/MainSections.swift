import AppKit
import SwiftUI

// MARK: - Header

struct HeaderBar: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 10) {
                if let iconURL = Bundle.module.url(forResource: "HeaderIcon", withExtension: "png") ?? Bundle.main.url(forResource: "HeaderIcon", withExtension: "png"),
                   let nsImg = NSImage(contentsOf: iconURL) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 32, height: 32)
                        .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 1)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.tint)
                }
                Text("dubyu.rip")
                    .font(.title2.weight(.heavy))
            }

            Spacer()

            if model.isLoadingPlaylist {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Loading playlist")
            }

            Button {
                model.showAudioConverter = true
            } label: {
                Label("Convert Files", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Audio Converter (convert audio/video files)")

            Button {
                model.showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Settings & Activity Log (⌘,)")
            .accessibilityLabel("Settings")
        }
    }
}

// MARK: - Banners

struct BannerRow: View {
    let systemImage: String
    let tint: Color
    let title: LocalizedStringKey
    let detail: String
    var primaryTitle: String
    var primaryAction: () -> Void
    var dismissAction: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button(primaryTitle, action: primaryAction)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button("Dismiss", action: dismissAction)
                .buttonStyle(.borderless)
                .controlSize(.small)
        }
        .padding(10)
        .background(tint.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .stroke(tint.opacity(0.3), lineWidth: 1)
        )
    }
}

// MARK: - Setup card (link + options)

struct SetupCard: View {
    @EnvironmentObject private var model: AppViewModel
    @FocusState private var isURLFocused: Bool

    private var isBusy: Bool { model.isLoadingPlaylist || model.isDownloading }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            linkField

            HStack(spacing: 8) {
                sourceChip

                if let warning = model.sourceSetupWarning {
                    Button {
                        model.showSettings = true
                    } label: {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help("Open Settings")
                }

                Spacer(minLength: 4)

                Button {
                    model.pasteFromClipboard()
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
                .controlSize(.small)
                .disabled(isBusy)

                Button("Load") {
                    isURLFocused = false
                    model.loadPlaylist()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)
                .disabled(isBusy || model.playlistURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let alertMsg = model.pasteAlertMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                    Text(alertMsg)
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button {
                        model.pasteAlertMessage = nil
                    } label: {
                        Image(systemName: "xmark").font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss message")
                }
            }

            Divider().opacity(0.6)

            optionsRow
        }
        .padding(12)
        .card()
    }

    // MARK: Link field

    private var linkField: some View {
        HStack(spacing: 8) {
            validationIcon

            TextField("Paste a Spotify, Apple Music, SoundCloud or YouTube link", text: $model.playlistURL)
                .textFieldStyle(.plain)
                .focused($isURLFocused)
                .disabled(isBusy)
                .accessibilityLabel("Playlist link")

            if !model.playlistURL.isEmpty {
                Button {
                    model.playlistURL = ""
                    model.clearTracks()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .disabled(model.isDownloading)
                .help("Clear link and track list")
                .accessibilityLabel("Clear link")
            }

            recentsMenu
        }
        .padding(8)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                .stroke(model.isDropTargeted ? Color.accentColor : borderValidationColor, lineWidth: model.isDropTargeted ? 2 : 1)
        )
    }

    private var recentsMenu: some View {
        Menu {
            if model.recentPlaylists.isEmpty {
                Text("No recent playlists")
            } else {
                ForEach(model.recentPlaylists) { recent in
                    Button {
                        model.openRecent(recent)
                    } label: {
                        Text("\(recent.name) — \(recent.trackCount) tracks")
                    }
                }
                Divider()
                Button("Clear Recents", role: .destructive) { model.clearRecents() }
            }
        } label: {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(isBusy || model.recentPlaylists.isEmpty)
        .help("Recent playlists")
        .accessibilityLabel("Recent playlists")
    }

    @ViewBuilder
    private var sourceChip: some View {
        if let source = model.source {
            HStack(spacing: 6) {
                Image(systemName: source.systemImage)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(source.accentColor)
                Text(source.title)
                    .font(.callout.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(source.accentColor.opacity(0.12))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(source.accentColor.opacity(0.35), lineWidth: 1))
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
            .animation(.easeInOut(duration: 0.2), value: model.source)
        } else {
            Text("No link yet")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.1))
                .clipShape(Capsule())
        }
    }

    // MARK: Options

    private var optionsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Format")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                Picker("Format", selection: $model.format) {
                    ForEach(AudioFormat.allCases) { f in
                        Text(f.label).tag(f)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .disabled(model.isDownloading)

                if model.format.supportsBitrate {
                    Picker("Bitrate", selection: $model.audioBitrate) {
                        ForEach(AudioBitrate.allCases) { b in
                            Text(b.label).tag(b)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(model.isDownloading)
                    .help("Target bitrate for lossy formats")
                }

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    Image(systemName: "folder")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(model.destinationFolderDisplayName)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(model.destinationPath.isEmpty ? .secondary : .primary)
                        .help(model.destinationPath.isEmpty ? "No folder selected" : model.destinationPath)
                }

                Button("Choose…") {
                    model.pickDestinationFolder()
                }
                .controlSize(.small)
                .disabled(model.isDownloading)
            }

            Toggle("Put tracks in a folder named after the playlist", isOn: $model.createPlaylistSubfolder)
                .toggleStyle(.checkbox)
                .font(.caption)
                .foregroundStyle(.secondary)
                .disabled(model.isDownloading)
        }
    }

    // MARK: Validation

    @ViewBuilder
    private var validationIcon: some View {
        switch model.linkValidationState {
        case .empty:
            Image(systemName: "link")
                .foregroundStyle(.secondary)
        case .validSpotify, .validAppleMusic, .validSoundCloud, .validWeb:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .help("Valid link")
        case .invalid:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
                .help("Invalid or unsupported link")
        }
    }

    private var borderValidationColor: Color {
        switch model.linkValidationState {
        case .empty:
            return Color(nsColor: .separatorColor)
        case .validSpotify, .validAppleMusic, .validSoundCloud, .validWeb:
            return Color.green.opacity(0.45)
        case .invalid:
            return Color.orange.opacity(0.55)
        }
    }
}

// MARK: - Playlist header card

struct PlaylistHeaderCard: View {
    @EnvironmentObject private var model: AppViewModel
    let info: PlaylistInfo

    private var inFolderCount: Int {
        model.tracks.filter { model.trackFileURLs[$0.id] != nil }.count
    }

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(urlString: info.artworkURL, size: 60, cornerRadius: 8)

            VStack(alignment: .leading, spacing: 3) {
                Text(info.name)
                    .font(.headline)
                    .lineLimit(2)
                if let owner = info.owner, !owner.isEmpty {
                    Text("by \(owner)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text("\(model.tracks.count) tracks")
                    if model.totalPlaylistDuration > 0 {
                        Text("·")
                        Text(Formatting.humanDuration(model.totalPlaylistDuration))
                    }
                    if inFolderCount > 0 {
                        Text("·")
                        Text("\(inFolderCount) already in folder")
                            .foregroundStyle(.green)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .card()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Download bar

struct DownloadBar: View {
    @EnvironmentObject private var model: AppViewModel

    private var primaryTitle: String {
        let n = model.selectedTrackIDs.count
        if n > 0 { return "Download \(n) Selected" }
        return "Download All"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if model.isDownloading {
                    Button(role: .destructive) {
                        model.cancelDownloads()
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)

                    Button {
                        model.togglePause()
                    } label: {
                        Label(model.isPaused ? "Resume" : "Pause", systemImage: model.isPaused ? "play.fill" : "pause.fill")
                    }
                } else {
                    Button {
                        model.primaryDownloadAction()
                    } label: {
                        Label(primaryTitle, systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.tracks.isEmpty || model.isLoadingPlaylist)

                    if model.failedCount > 0 {
                        Button {
                            model.retryFailed()
                        } label: {
                            Label("Retry Failed (\(model.failedCount))", systemImage: "arrow.clockwise")
                        }
                    }
                }

                if model.totalCount > 0 && (model.isDownloading || model.completedCount > 0) {
                    ProgressView(
                        value: Double(model.completedCount),
                        total: Double(max(1, model.totalCount))
                    )
                    .progressViewStyle(.linear)
                    .tint(model.isPaused ? Color.orange : Color.accentColor)
                    .accessibilityLabel("Download progress")

                    Text("\(model.completedCount) / \(model.totalCount)")
                        .font(.callout.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                } else {
                    Spacer(minLength: 0)
                }
            }

            if !model.tracks.isEmpty {
                queueSummary
            }
        }
    }

    private var queueSummary: some View {
        HStack(spacing: 10) {
            summaryItem("\(model.doneCount)", "done", .green)
            summaryItem("\(model.skippedCount)", "in folder", .secondary)
            if model.failedCount > 0 { summaryItem("\(model.failedCount)", "failed", .red) }
            summaryItem("\(model.queuedCount + model.activeCount)", "to go", .secondary)

            Spacer(minLength: 0)

            if model.isPaused {
                Text("Paused")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            } else if let eta = model.estimatedSecondsRemaining {
                Text("~\(Formatting.humanDuration(eta)) left")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func summaryItem(_ value: String, _ label: String, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Text(value).font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Footer

struct FooterBar: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        HStack(alignment: .center) {
            if !model.statusMessage.isEmpty {
                Text(model.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer()

            if model.baseDestinationURL != nil {
                Button {
                    model.revealDestinationFolder()
                } label: {
                    Label("Open Folder", systemImage: "folder")
                }
                .controlSize(.small)
                .help("Reveal destination folder in Finder")
            }
        }
    }
}
