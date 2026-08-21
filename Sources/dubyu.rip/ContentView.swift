import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppViewModel
    @FocusState private var isURLFocused: Bool

    var body: some View {
        ZStack {
            // Seamless background matching entire window behind titlebar
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                // Top Header: App Title with icon + converter & settings buttons at top right
                HStack(alignment: .center) {
                    HStack(spacing: 11) {
                        if let iconURL = Bundle.module.url(forResource: "HeaderIcon", withExtension: "png") ?? Bundle.main.url(forResource: "HeaderIcon", withExtension: "png"),
                           let nsImg = NSImage(contentsOf: iconURL) {
                            Image(nsImage: nsImg)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 36, height: 36)
                                .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 1)
                        } else {
                            Image(systemName: "waveform.circle.fill")
                                .font(.system(size: 32, weight: .bold))
                                .foregroundStyle(.tint)
                        }
                        Text("dubyu.rip")
                            .font(.title2.weight(.heavy))
                    }

                    Spacer()

                    if model.isLoadingPlaylist {
                        ProgressView()
                            .scaleEffect(0.7)
                            .padding(.trailing, 6)
                    }

                    // Audio Converter Button
                    Button {
                        model.showAudioConverter = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Convert Files")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help("Audio Converter (Convert audio/video files)")

                    // Settings Button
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
                }

                // Removable Drive Notification Banner
                if let drive = model.detectedRemovableDrive {
                    HStack(spacing: 12) {
                        Image(systemName: "externaldrive.badge.plus")
                            .font(.title2)
                            .foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Removable drive detected: **\(drive.name)**")
                                .font(.callout.weight(.medium))
                            Text("Would you like to set this drive as your download destination?")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Use Drive") {
                            model.acceptRemovableDrive(drive)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button("Dismiss") {
                            model.dismissRemovableDrive()
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.blue.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.blue.opacity(0.3), lineWidth: 1)
                    )
                }

                // Configured Sources & Dynamic Link Detection Element
                HStack(alignment: .center, spacing: 8) {
                    Text("Source:")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)

                    if let source = model.source {
                        HStack(spacing: 6) {
                            Image(systemName: source.systemImage)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(source.accentColor)
                            Text(source.title)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(source.accentColor.opacity(0.12))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(source.accentColor.opacity(0.35), lineWidth: 1)
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    } else {
                        HStack(spacing: 5) {
                            Text("None")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }

                    Spacer()

                    // Configured sources indicator badges
                    if !model.configuredSources.isEmpty {
                        HStack(spacing: 6) {
                            Text("Configured:")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)

                            ForEach(model.configuredSources) { s in
                                HStack(spacing: 3) {
                                    Circle()
                                        .fill(s.accentColor)
                                        .frame(width: 6, height: 6)
                                    Text(s.title)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.08))
                                .clipShape(Capsule())
                                .help("\(s.title) is configured and ready")
                            }
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: model.source)

                // Playlist URL Input Field with Validity Indicator
                VStack(alignment: .leading, spacing: 8) {
                    // Link Text Field with Validity Icon
                    HStack(spacing: 8) {
                        validationIcon
                            .padding(.leading, 8)

                        TextField("Playlist URL", text: $model.playlistURL)
                            .textFieldStyle(.plain)
                            .focused($isURLFocused)
                            .disabled(model.isLoadingPlaylist || model.isDownloading)
                    }
                    .padding(8)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(borderValidationColor, lineWidth: 1)
                    )

                    // Action buttons under link text box
                    HStack(spacing: 8) {
                        if !model.playlistURL.isEmpty {
                            Button("Clear") {
                                model.playlistURL = ""
                                model.clearTracks()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Clear URL and tracklist")
                        }

                        Spacer()

                        Button {
                            model.pasteFromClipboard()
                        } label: {
                            Label("Paste", systemImage: "doc.on.clipboard")
                        }
                        .controlSize(.small)
                        .disabled(model.isLoadingPlaylist || model.isDownloading)

                        Button("Load") {
                            isURLFocused = false
                            model.loadPlaylist()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.isLoadingPlaylist || model.isDownloading || model.playlistURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    // Paste Alert Banner
                    if let alertMsg = model.pasteAlertMessage {
                        HStack {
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
                                Image(systemName: "xmark")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                    }
                }

                // Options: Format & Destination Folder (Folder name next to Choose... button)
                HStack(spacing: 16) {
                    // Format Picker
                    HStack(spacing: 6) {
                        Text("Format:")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                        Picker("Format", selection: $model.format) {
                            ForEach(AudioFormat.allCases) { f in
                                Text(f.label).tag(f)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .disabled(model.isDownloading)
                    }

                    Spacer()

                    // Destination Folder & Choose Button Together
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Text("Folder:")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 4) {
                                Image(systemName: "folder")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(model.destinationFolderDisplayName)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(model.destinationPath.isEmpty ? .secondary : .primary)
                            }
                        }
                        .help(model.destinationPath.isEmpty ? "No folder selected" : model.destinationPath)

                        Button("Choose…") {
                            model.pickDestinationFolder()
                        }
                        .controlSize(.small)
                        .disabled(model.isDownloading)
                    }
                }

                Divider()

                // Action & Progress bar
                HStack(spacing: 12) {
                    if model.isDownloading {
                        Button(role: .destructive) {
                            model.cancelDownloads()
                        } label: {
                            Label("Stop Download", systemImage: "stop.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.regular)
                    } else {
                        Button {
                            model.initiateDownloads()
                        } label: {
                            Label("Download All", systemImage: "arrow.down.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                        .disabled(model.tracks.isEmpty || model.isDownloading || model.isLoadingPlaylist)
                    }

                    if model.totalCount > 0 {
                        ProgressView(
                            value: Double(model.completedCount),
                            total: Double(max(1, model.totalCount))
                        )
                        .progressViewStyle(.linear)

                        Text("\(model.completedCount) / \(model.totalCount)")
                            .font(.callout.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                // Tracks Header with Pill Badge
                HStack(spacing: 8) {
                    Text("Tracks")
                        .font(.headline)
                    Text("\(model.tracks.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                    Spacer()
                }
                .padding(.top, 2)

                // Main Content: Track List
                trackListView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
                    )

                // Footer with Status message & Open Folder Button in Bottom Right Corner
                HStack(alignment: .center) {
                    if !model.statusMessage.isEmpty {
                        Text(model.statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()

                    if !model.destinationPath.isEmpty {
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
            .padding(18)
        }
        .frame(width: 540, height: 640)
        .background(WindowTitleHider())
        .onAppear {
            model.refreshConfiguredSources()
            model.updateTrackFileURLs()
        }
        .alert("Duplicate Tracks Found", isPresented: $model.showDuplicateAlert) {
            Button("Download New Only") {
                model.startDownloads()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            if let info = model.duplicateWarning {
                Text("Found \(info.duplicateCount) existing track(s) in \(model.destinationFolderDisplayName) out of \(info.totalCount) tracks.\n\nExisting files will be skipped automatically to avoid duplicates. Would you like to proceed?")
            }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView()
                .environmentObject(model)
        }
        .sheet(isPresented: $model.showAudioConverter) {
            AudioConverterView()
                .environmentObject(model)
        }
        .sheet(isPresented: $model.showOnboarding) {
            OnboardingView()
                .environmentObject(model)
        }
    }

    // MARK: - Validation Indicators

    @ViewBuilder
    private var validationIcon: some View {
        switch model.linkValidationState {
        case .empty:
            Image(systemName: "link")
                .foregroundStyle(.secondary)
        case .validSpotify, .validAppleMusic, .validSoundCloud:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .help("Valid Playlist Link")
        case .invalid:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
                .help("Invalid or unsupported playlist URL")
        }
    }

    private var borderValidationColor: Color {
        switch model.linkValidationState {
        case .empty:
            return Color(nsColor: .separatorColor)
        case .validSpotify, .validAppleMusic, .validSoundCloud:
            return Color.green.opacity(0.4)
        case .invalid:
            return Color.orange.opacity(0.5)
        }
    }

    // MARK: - Window Title Hider & Non-Resizable Window Setup

    private struct WindowTitleHider: NSViewRepresentable {
        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            DispatchQueue.main.async {
                if let window = view.window {
                    window.title = ""
                    window.titleVisibility = .hidden
                    window.titlebarAppearsTransparent = true
                    window.styleMask.insert(.fullSizeContentView)
                    window.styleMask.remove(.resizable)
                    window.minSize = NSSize(width: 540, height: 640)
                    window.maxSize = NSSize(width: 540, height: 640)
                    window.isOpaque = false
                    window.backgroundColor = NSColor.windowBackgroundColor
                }
            }
            return view
        }

        func updateNSView(_ nsView: NSView, context: Context) {
            DispatchQueue.main.async {
                if let window = nsView.window {
                    window.title = ""
                    window.titleVisibility = .hidden
                    window.titlebarAppearsTransparent = true
                    window.styleMask.insert(.fullSizeContentView)
                    window.styleMask.remove(.resizable)
                    window.minSize = NSSize(width: 540, height: 640)
                    window.maxSize = NSSize(width: 540, height: 640)
                    window.isOpaque = false
                    window.backgroundColor = NSColor.windowBackgroundColor
                }
            }
        }
    }

    // MARK: - Track List & Donut Progress & In-App Playback

    private var trackListView: some View {
        Group {
            if model.tracks.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 32))
                        .foregroundStyle(.tertiary)
                    Text("No tracks loaded")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("Enter a playlist URL or click Paste.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(Array(model.tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRowView(
                            model: model,
                            player: model.audioPlayer,
                            index: index,
                            track: track
                        )
                    }
                }
                .listStyle(.plain)
            }
        }
    }
}

// MARK: - Track Row View

struct TrackRowView: View {
    @ObservedObject var model: AppViewModel
    @ObservedObject var player: AudioPlayerManager
    let index: Int
    let track: Track

    var isPlayable: Bool {
        model.isTrackPlayable(track)
    }

    var isActive: Bool {
        player.activeTrackId == track.id
    }

    var isPlaying: Bool {
        isActive && player.isPlaying
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                // Track Number
                Text("\(index + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .frame(width: 20, alignment: .trailing)

                // Play / Pause Button
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        model.playOrPause(track: track)
                    }
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(isPlayable ? Color.white : Color.secondary.opacity(0.35))
                }
                .buttonStyle(.plain)
                .disabled(!isPlayable)
                .help(isPlayable ? (isPlaying ? "Pause track" : "Play track") : "Track not yet downloaded")

                // Track Details
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Text(track.artistName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                // Status Badge / Donut Progress
                statusBadge(for: model.trackStatuses[track.id] ?? .queued)

                // Re-search & re-download button (to the right of status badge)
                if isPlayable || model.trackStatuses[track.id] != nil {
                    Button {
                        model.reDownloadTrack(track)
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(4)
                    }
                    .buttonStyle(.plain)
                    .help("Re-search & re-download (if track was incorrect)")
                }
            }

            // Collapsible Scrubber when Active Track is Playing
            if isActive {
                ScrubberView(player: player)
                    .padding(.leading, 34)
                    .padding(.top, 2)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func statusBadge(for status: TrackDownloadStatus) -> some View {
        switch status {
        case .queued:
            Text("Queued")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.15))
                .clipShape(Capsule())
        case .downloading(let progress):
            HStack(spacing: 5) {
                DonutProgressView(progress: progress)
                Text("\(Int(progress * 100))%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.blue)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.blue.opacity(0.12))
            .clipShape(Capsule())
        case .completed:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(.green)
                    .transition(.scale.combined(with: .opacity))
                Text("Done")
                    .font(.caption2)
                    .foregroundStyle(.green)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.green.opacity(0.15))
            .clipShape(Capsule())
            .animation(.easeInOut(duration: 0.3), value: status)
        case .skipped:
            HStack(spacing: 4) {
                Image(systemName: "arrow.uturn.right.circle")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("Skipped")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.secondary.opacity(0.15))
            .clipShape(Capsule())
        case .failed(let msg):
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(.red)
                Text("Failed")
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
            .help(msg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.red.opacity(0.15))
            .clipShape(Capsule())
        }
    }
}

// MARK: - Scrubber View

struct ScrubberView: View {
    @ObservedObject var player: AudioPlayerManager
    @State private var isDragging: Bool = false
    @State private var dragPosition: Double = 0.0

    var currentProgress: Double {
        if isDragging {
            return dragPosition
        }
        guard player.duration > 0 else { return 0 }
        return min(max(player.currentTime / player.duration, 0), 1)
    }

    var displayTime: Double {
        if isDragging {
            return dragPosition * player.duration
        }
        return player.currentTime
    }

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .leading) {
                    // Background track
                    Capsule()
                        .fill(Color.secondary.opacity(0.2))
                        .frame(height: 4)

                    // Active progress fill
                    Capsule()
                        .fill(Color.blue)
                        .frame(width: max(4, width * currentProgress), height: 4)

                    // Thumb knob
                    Circle()
                        .fill(Color.white)
                        .frame(width: isDragging ? 10 : 8, height: isDragging ? 10 : 8)
                        .shadow(color: .black.opacity(0.35), radius: 1, x: 0, y: 1)
                        .offset(x: min(max(0, width * currentProgress - (isDragging ? 5 : 4)), max(0, width - (isDragging ? 10 : 8))))
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isDragging = true
                            player.isScrubbing = true
                            let progress = max(0, min(1, value.location.x / width))
                            dragPosition = progress
                        }
                        .onEnded { value in
                            let progress = max(0, min(1, value.location.x / width))
                            let targetTime = progress * player.duration
                            player.seek(to: targetTime)
                            isDragging = false
                            player.isScrubbing = false
                        }
                )
            }
            .frame(height: 14)

            Text("\(formatTime(displayTime)) / \(formatTime(player.duration))")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

// MARK: - Donut Progress View

struct DonutProgressView: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.blue.opacity(0.25), lineWidth: 2.5)

            Circle()
                .trim(from: 0, to: max(0.08, min(progress, 1.0)))
                .stroke(
                    Color.blue,
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.15), value: progress)
        }
        .frame(width: 14, height: 14)
    }
}

