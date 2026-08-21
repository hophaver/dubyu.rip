import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    @Published var source: PlaylistSource? = nil
    @Published var playlistURL: String = "" {
        didSet {
            updateSourceFromURL()
            if playlistURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                clearTracks()
            }
        }
    }
    @Published var format: AudioFormat = .best
    @Published var destinationPath: String = ""
    @Published var tracks: [Track] = []
    @Published var trackStatuses: [String: TrackDownloadStatus] = [:]
    @Published var statusMessage: String = ""
    @Published var logText: String = ""
    @Published var isLoadingPlaylist = false
    @Published var isDownloading = false
    /// Counts finished steps: skipped, downloaded, or failed (each track once).
    @Published var completedCount = 0
    @Published var totalCount = 0

    @Published var configuredSources: [PlaylistSource] = []
    @Published var showSettings = false
    @Published var showAudioConverter = false
    @Published var showOnboarding = false
    @Published var totalTracksDownloaded: Int = 0
    @Published var detectedRemovableDrive: RemovableDriveInfo?
    @Published var pasteAlertMessage: String?

    // Duplicate detection alert state
    @Published var duplicateWarning: DuplicateWarningInfo?
    @Published var showDuplicateAlert = false

    // Audio Playback
    @Published var audioPlayer = AudioPlayerManager()
    @Published var trackFileURLs: [String: URL] = [:]

    // Video ID tracking and blacklisting for re-search
    @Published var blacklistedVideoIDs: [String: Set<String>] = [:]
    @Published var downloadedVideoIDs: [String: String] = [:]

    private var playerCancellable: AnyCancellable?

    public static let totalTracksDownloadedKey = "totalTracksDownloadedCount"
    private static let destinationDefaultsKey = "destinationFolderPath"

    var sourceDisplayName: String {
        source?.title ?? "None"
    }

    var destinationFolderDisplayName: String {
        let trimmed = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "No folder selected" }
        let last = URL(fileURLWithPath: trimmed).lastPathComponent
        return "/\(last)"
    }

    var linkValidationState: LinkValidationState {
        let trimmed = playlistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .empty }
        if (try? PlaylistURLParser.parseSpotify(trimmed)) != nil {
            return .validSpotify
        }
        if (try? PlaylistURLParser.parseAppleMusic(trimmed)) != nil {
            return .validAppleMusic
        }
        if (try? PlaylistURLParser.parseSoundCloud(trimmed)) != nil {
            return .validSoundCloud
        }
        return .invalid
    }

    func updateSourceFromURL() {
        let trimmed = playlistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            source = nil
            return
        }
        source = PlaylistURLParser.detectSource(trimmed)
    }

    func clearTracks() {
        tracks = []
        trackStatuses = [:]
        completedCount = 0
        totalCount = 0
        if audioPlayer.activeTrackId != nil {
            audioPlayer.stop()
        }
        statusMessage = ""
    }

    private let spotifyService = SpotifyPlaylistService()
    private let appleService = AppleMusicPlaylistService()
    private let soundCloudService = SoundCloudPlaylistService()
    private let driveMonitor = RemovableDriveMonitor()
    private var downloadTask: Task<Void, Never>?

    init() {
        destinationPath = UserDefaults.standard.string(forKey: Self.destinationDefaultsKey) ?? ""
        totalTracksDownloaded = UserDefaults.standard.integer(forKey: Self.totalTracksDownloadedKey)
        refreshConfiguredSources()
        setupDriveMonitor()

        let hasCompleted = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
        let hasExistingConfig = AppSecretsLoader.isSpotifyConfigured() ||
                                AppSecretsLoader.isAppleMusicConfigured() ||
                                !destinationPath.isEmpty ||
                                UserDefaults.standard.object(forKey: Self.totalTracksDownloadedKey) != nil ||
                                UserDefaults.standard.object(forKey: "installedVersion") != nil

        if !hasCompleted && !hasExistingConfig {
            showOnboarding = true
        } else {
            UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        }
        UserDefaults.standard.set("1.3.0", forKey: "installedVersion")

        playerCancellable = audioPlayer.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    func incrementDownloadCount() {
        totalTracksDownloaded += 1
        UserDefaults.standard.set(totalTracksDownloaded, forKey: Self.totalTracksDownloadedKey)
    }

    func replayOnboarding() {
        showOnboarding = true
    }

    func resetApplicationAndRelaunch() {
        AppSecretsLoader.resetAllSecrets()
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        UserDefaults.standard.removeObject(forKey: "hasCompletedOnboarding")
        UserDefaults.standard.removeObject(forKey: Self.destinationDefaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.totalTracksDownloadedKey)
        UserDefaults.standard.removeObject(forKey: "installedVersion")
        UserDefaults.standard.synchronize()

        AppUpdateManager.shared.relaunch()
    }

    func refreshConfiguredSources() {
        var sources: [PlaylistSource] = []
        if AppSecretsLoader.isSpotifyConfigured() {
            sources.append(.spotify)
        }
        if AppSecretsLoader.isAppleMusicConfigured() {
            sources.append(.appleMusic)
        }
        if AppSecretsLoader.isSoundCloudConfigured() {
            sources.append(.soundCloud)
        }
        self.configuredSources = sources
    }

    private func setupDriveMonitor() {
        driveMonitor.onDriveMounted = { [weak self] drive in
            self?.detectedRemovableDrive = drive
        }
        // If no destination is set yet and a removable drive is available, suggest it
        if destinationPath.isEmpty, let first = driveMonitor.availableDrives.first {
            detectedRemovableDrive = first
        }
    }

    func acceptRemovableDrive(_ drive: RemovableDriveInfo) {
        destinationPath = drive.url.path
        UserDefaults.standard.set(drive.url.path, forKey: Self.destinationDefaultsKey)
        detectedRemovableDrive = nil
        appendLog("Selected removable drive as destination: \(drive.name)")
    }

    func dismissRemovableDrive() {
        detectedRemovableDrive = nil
    }

    func pasteFromClipboard() {
        pasteAlertMessage = nil
        guard let raw = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            pasteAlertMessage = "Clipboard is empty. Copy a Spotify, Apple Music, or SoundCloud playlist link first."
            return
        }

        if let detected = PlaylistURLParser.detectSource(raw) {
            source = detected
            playlistURL = raw
            return
        }

        pasteAlertMessage = "The clipboard content does not contain a supported Spotify, Apple Music, or SoundCloud playlist link."
    }

    func appendLog(_ line: String) {
        if logText.isEmpty {
            logText = line
        } else {
            logText += "\n" + line
        }
    }

    func clearLog() {
        logText = ""
    }

    func revealDestinationFolder() {
        let dest = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dest.isEmpty else { return }
        let url = URL(fileURLWithPath: dest, isDirectory: true)
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: url.path)
    }

    func pickDestinationFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select"
        if !destinationPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: destinationPath, isDirectory: true)
        }
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                self?.destinationPath = url.path
                UserDefaults.standard.set(url.path, forKey: Self.destinationDefaultsKey)
            }
        }
    }

    func loadPlaylist() {
        guard !isLoadingPlaylist, !isDownloading else { return }
        let raw = playlistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            statusMessage = "Paste a playlist URL first."
            return
        }

        let effectiveSource = source ?? PlaylistURLParser.detectSource(raw)
        guard let currentSource = effectiveSource else {
            statusMessage = "Unsupported playlist link. Please enter a Spotify, Apple Music, or SoundCloud URL."
            return
        }
        self.source = currentSource

        isLoadingPlaylist = true
        statusMessage = "Loading playlist…"
        logText = ""
        tracks = []
        trackStatuses = [:]

        Task {
            do {
                let loaded: [Track]
                switch currentSource {
                case .spotify:
                    let parsed = try PlaylistURLParser.parseSpotify(raw)
                    let creds = try? AppSecretsLoader.spotify()
                    loaded = try await spotifyService.fetchTracks(playlistId: parsed.playlistId, credentials: creds)
                case .appleMusic:
                    let parsed = try PlaylistURLParser.parseAppleMusic(raw)
                    let apple = try AppSecretsLoader.appleMusic()
                    let token = try AppleMusicDeveloperToken.makeJWT(credentials: apple)
                    loaded = try await appleService.fetchTracks(
                        storefront: parsed.storefront,
                        playlistId: parsed.playlistId,
                        developerToken: token
                    )
                case .soundCloud:
                    let parsed = try PlaylistURLParser.parseSoundCloud(raw)
                    loaded = try await soundCloudService.fetchTracks(url: parsed.url)
                }
                tracks = loaded
                trackStatuses = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, .queued) })
                totalCount = loaded.count
                completedCount = 0
                statusMessage = "Loaded \(loaded.count) tracks."
                updateTrackFileURLs()
            } catch {
                statusMessage = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                appendLog(statusMessage)
            }
            isLoadingPlaylist = false
        }
    }

    func updateTrackFileURLs() {
        let dest = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dest.isEmpty else { return }
        let destURL = URL(fileURLWithPath: dest, isDirectory: true)

        Task {
            var map: [String: URL] = [:]
            for track in tracks {
                if let url = await DestinationTrackIndex.findFileURL(for: track, in: destURL) {
                    map[track.id] = url
                    if trackStatuses[track.id] == .queued || trackStatuses[track.id] == nil {
                        trackStatuses[track.id] = .skipped
                    }
                }
            }
            self.trackFileURLs = map
        }
    }

    func isTrackPlayable(_ track: Track) -> Bool {
        if trackFileURLs[track.id] != nil { return true }
        if let st = trackStatuses[track.id] {
            return st == .completed || st == .skipped
        }
        return false
    }

    func playOrPause(track: Track) {
        if audioPlayer.activeTrackId == track.id {
            if audioPlayer.isPlaying {
                audioPlayer.pause()
            } else {
                audioPlayer.resume()
            }
            return
        }

        let dest = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dest.isEmpty else {
            statusMessage = "Choose a destination folder."
            return
        }
        let destURL = URL(fileURLWithPath: dest, isDirectory: true)

        Task {
            let foundURL: URL?
            if let cached = trackFileURLs[track.id], FileManager.default.fileExists(atPath: cached.path) {
                foundURL = cached
            } else {
                foundURL = await DestinationTrackIndex.findFileURL(for: track, in: destURL)
                if let f = foundURL {
                    self.trackFileURLs[track.id] = f
                }
            }

            guard let targetURL = foundURL else {
                self.appendLog("Audio file not found on disk for \(track.artistName) — \(track.title)")
                self.statusMessage = "Audio file not found on disk."
                return
            }

            self.appendLog("Playing: \(targetURL.lastPathComponent)")
            self.audioPlayer.togglePlay(trackId: track.id, fileURL: targetURL)
        }
    }

    func reDownloadTrack(_ track: Track) {
        guard !isDownloading else { return }
        let dest = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dest.isEmpty else {
            statusMessage = "Choose a destination folder."
            return
        }
        let destURL = URL(fileURLWithPath: dest, isDirectory: true)

        // Stop audio playback if this track is currently active
        if audioPlayer.activeTrackId == track.id {
            audioPlayer.stop()
        }

        trackStatuses[track.id] = .downloading(progress: 0.08)
        let chosenFormat = self.format

        Task {
            do {
                let downloader = try YtDlpDownloader()

                // If we didn't have a recorded video ID, discover the top candidate to blacklist the incorrect track
                if self.downloadedVideoIDs[track.id] == nil {
                    let candidates = (try? await downloader.searchCandidateVideoIDs(query: track.searchQuery, maxCount: 5)) ?? []
                    if let topCandidate = candidates.first {
                        self.blacklistedVideoIDs[track.id, default: []].insert(topCandidate)
                    }
                } else if let prev = self.downloadedVideoIDs[track.id] {
                    self.blacklistedVideoIDs[track.id, default: []].insert(prev)
                }

                let currentBlacklist = self.blacklistedVideoIDs[track.id] ?? []
                self.appendLog("[User Report] Track flagged as incorrect: \(track.artistName) — \(track.title). Blacklisting \(currentBlacklist.count) rejected video ID(s) and searching for alternative…")

                // Delete old audio files from disk
                let deleted = await DestinationTrackIndex.deleteAudioFiles(for: track, in: destURL)
                self.trackFileURLs.removeValue(forKey: track.id)
                for d in deleted {
                    self.appendLog("Removed previous file: \(d.lastPathComponent)")
                }

                let chosenId = try await downloader.download(
                    track: track,
                    format: chosenFormat,
                    destinationDir: destURL,
                    blacklistedVideoIDs: currentBlacklist,
                    onProgress: { [weak self] p in
                        Task { @MainActor in
                            self?.trackStatuses[track.id] = .downloading(progress: p)
                        }
                    },
                    onLogLine: { [weak self] line in
                        Task { @MainActor in
                            self?.appendLog(line)
                        }
                    }
                )

                if let id = chosenId {
                    self.downloadedVideoIDs[track.id] = id
                    self.blacklistedVideoIDs[track.id, default: []].insert(id)
                }

                self.trackStatuses[track.id] = .completed
                self.incrementDownloadCount()
                if let newFile = await DestinationTrackIndex.findFileURL(for: track, in: destURL) {
                    self.trackFileURLs[track.id] = newFile
                    self.appendLog("Re-download complete with alternative match: \(newFile.lastPathComponent)")
                } else {
                    self.appendLog("Re-download complete for \(track.artistName) — \(track.title)")
                }
            } catch {
                let msg = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                self.trackStatuses[track.id] = .failed(msg)
                self.appendLog("Re-download failed: \(msg)")
            }
        }
    }

    func cancelDownloads() {
        guard isDownloading else { return }
        downloadTask?.cancel()
        downloadTask = nil
        isDownloading = false
        statusMessage = "Downloads stopped."
        appendLog("Download stopped by user.")
    }

    func initiateDownloads() {
        guard !isDownloading, !isLoadingPlaylist else { return }
        guard !tracks.isEmpty else {
            statusMessage = "Load a playlist first."
            return
        }
        let dest = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dest.isEmpty else {
            statusMessage = "Choose a download folder."
            return
        }

        let destURL = URL(fileURLWithPath: dest, isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dest, isDirectory: &isDir), isDir.boolValue else {
            statusMessage = "Download folder does not exist."
            return
        }

        Task {
            let index = (try? await DestinationTrackIndex.build(folder: destURL)) ?? DestinationTrackIndex()
            let duplicates = tracks.filter { index.contains(track: $0) }

            if !duplicates.isEmpty {
                duplicateWarning = DuplicateWarningInfo(
                    duplicateCount: duplicates.count,
                    totalCount: tracks.count,
                    sampleTitles: Array(duplicates.prefix(3).map { "\($0.artistName) — \($0.title)" })
                )
                showDuplicateAlert = true
            } else {
                startDownloads()
            }
        }
    }

    func startDownloads() {
        guard !isDownloading, !isLoadingPlaylist else { return }
        guard !tracks.isEmpty else {
            statusMessage = "Load a playlist first."
            return
        }
        let dest = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dest.isEmpty else {
            statusMessage = "Choose a download folder."
            return
        }

        let destURL = URL(fileURLWithPath: dest, isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dest, isDirectory: &isDir), isDir.boolValue else {
            statusMessage = "Download folder does not exist."
            return
        }

        isDownloading = true
        completedCount = 0
        totalCount = tracks.count
        statusMessage = "Downloading…"
        logText = ""

        let chosenFormat = self.format
        let trackList = tracks

        downloadTask = Task {
            do {
                var index = try await DestinationTrackIndex.build(folder: destURL)
                let downloader = try YtDlpDownloader()
                for track in trackList {
                    if Task.isCancelled { break }
                    if index.contains(track: track) {
                        appendLog("Skip (already in folder): \(track.artistName) — \(track.title)")
                        trackStatuses[track.id] = .skipped
                        if let file = await DestinationTrackIndex.findFileURL(for: track, in: destURL) {
                            trackFileURLs[track.id] = file
                        }
                        completedCount += 1
                        continue
                    }

                    trackStatuses[track.id] = .downloading(progress: 0.08)
                    appendLog("Fetching: \(track.searchQuery)")
                    do {
                        let chosenId = try await downloader.download(
                            track: track,
                            format: chosenFormat,
                            destinationDir: destURL,
                            blacklistedVideoIDs: self.blacklistedVideoIDs[track.id] ?? [],
                            onProgress: { [weak self] p in
                                Task { @MainActor in
                                    self?.trackStatuses[track.id] = .downloading(progress: p)
                                }
                            },
                            onLogLine: { [weak self] line in
                                Task { @MainActor in
                                    self?.appendLog(line)
                                }
                            }
                        )
                        if let id = chosenId {
                            self.downloadedVideoIDs[track.id] = id
                        }
                        index.insert(artist: track.artistName, title: track.title)
                        trackStatuses[track.id] = .completed
                        incrementDownloadCount()
                        if let file = await DestinationTrackIndex.findFileURL(for: track, in: destURL) {
                            trackFileURLs[track.id] = file
                        }
                        appendLog("Done: \(track.artistName) — \(track.title)")
                    } catch {
                        if Task.isCancelled { break }
                        let msg = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                        trackStatuses[track.id] = .failed(msg)
                        appendLog("Error: \(msg)")
                    }
                    completedCount += 1
                }
                if !Task.isCancelled {
                    statusMessage = "Finished \(completedCount) / \(totalCount)."
                }
            } catch {
                if !Task.isCancelled {
                    statusMessage = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                    appendLog(statusMessage)
                }
            }
            isDownloading = false
            downloadTask = nil
        }
    }
}

// MARK: - Supporting Enums & Models

enum LinkValidationState {
    case empty
    case validSpotify
    case validAppleMusic
    case validSoundCloud
    case invalid
}

struct DuplicateWarningInfo {
    let duplicateCount: Int
    let totalCount: Int
    let sampleTitles: [String]
}
