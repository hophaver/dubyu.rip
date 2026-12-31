import AppKit
import Foundation
import SwiftUI

/// Capped, append-only log kept out of `AppViewModel` so log lines don't re-render the main window.
@MainActor
final class ActivityLog: ObservableObject {
    @Published private(set) var lines: [String] = []
    private let cap = 3000

    var text: String { lines.joined(separator: "\n") }

    func append(_ line: String) {
        lines.append(line)
        if lines.count > cap { lines.removeFirst(lines.count - cap) }
    }

    func clear() { lines.removeAll() }
}

enum QueueMode: Equatable {
    case none
    case playlist(PlaylistSource)
    case link(title: String)
    case set(DJSetInfo)
    case tracklist

    var title: String {
        switch self {
        case .none: return ""
        case .playlist(let s): return s.title
        case .link(let t): return t
        case .set(let info): return info.title
        case .tracklist: return "Tracklist"
        }
    }
}

enum SetDownloadState: Equatable {
    case idle
    case downloading(Double)
    case done(URL)
    case failed(String)
}

@MainActor
final class AppViewModel: ObservableObject {
    // MARK: Input

    @Published var input: String = "" {
        didSet {
            guard input != oldValue else { return }
            inputKind = InputClassifier.classify(input)
            if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { clearTracks() }
        }
    }
    @Published private(set) var inputKind: InputKind = .empty

    /// Back-compat alias used by onboarding/tests.
    var playlistURL: String {
        get { input }
        set { input = newValue }
    }

    var source: PlaylistSource? {
        if case .playlist(let s) = inputKind { return s }
        return nil
    }

    var sourceDisplayName: String { source?.title ?? "None" }

    // MARK: Output settings

    @Published var format: AudioFormat = .best {
        didSet { UserDefaults.standard.set(format.rawValue, forKey: Self.formatDefaultsKey) }
    }
    @Published var destinationPath: String = "" {
        didSet {
            guard destinationPath != oldValue else { return }
            UserDefaults.standard.set(destinationPath, forKey: Self.destinationDefaultsKey)
            if !items.isEmpty { refreshExisting() }
        }
    }

    // MARK: Queue

    @Published private(set) var items: [QueueItem] = []
    @Published private(set) var mode: QueueMode = .none
    @Published private(set) var isLoadingPlaylist = false
    @Published private(set) var isDownloading = false
    @Published private(set) var completedCount = 0
    @Published private(set) var totalCount = 0
    @Published var statusMessage: String = ""
    @Published private(set) var setDownload: SetDownloadState = .idle

    // MARK: Sheets / misc

    @Published var showSettings = false
    @Published var showAudioConverter = false
    @Published var showOnboarding = false
    @Published var showTracklistEditor = false
    @Published var showSpotifyImport = false
    @Published var tracklistDraft: String = ""
    @Published var configuredSources: [PlaylistSource] = []
    @Published var totalTracksDownloaded: Int = 0
    @Published var detectedRemovableDrive: RemovableDriveInfo?
    @Published var pasteAlertMessage: String?
    @Published var cobalt: CobaltSettings = .load() {
        didSet { cobalt.save() }
    }

    let log = ActivityLog()
    let audioPlayer = AudioPlayerManager()
    let spotifyImport = SpotifyImportController()

    var tracks: [Track] { items.map(\.track) }

    public static let totalTracksDownloadedKey = "totalTracksDownloadedCount"
    private static let destinationDefaultsKey = "destinationFolderPath"
    private static let formatDefaultsKey = "audioFormat"
    static let maxConcurrentDownloads = 3

    private let spotifyService = SpotifyPlaylistService()
    private let appleService = AppleMusicPlaylistService()
    private let soundCloudService = SoundCloudPlaylistService()
    private let driveMonitor = RemovableDriveMonitor()
    private let limiter = AsyncLimiter(limit: maxConcurrentDownloads)
    private var activeTasks = 0
    private var runIndex: DestinationTrackIndex?
    private var loadTask: Task<Void, Never>?
    private var indexTask: Task<Void, Never>?
    private var setDownloadTask: Task<Void, Never>?
    private var analysisTasks: [String: Task<Void, Never>] = [:]

    init() {
        destinationPath = UserDefaults.standard.string(forKey: Self.destinationDefaultsKey) ?? ""
        format = AudioFormat(rawValue: UserDefaults.standard.string(forKey: Self.formatDefaultsKey) ?? "") ?? .best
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
        UserDefaults.standard.set(AppUpdateManager.shared.currentVersion, forKey: "installedVersion")
    }

    // MARK: - Derived

    var destinationFolderDisplayName: String {
        let trimmed = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Choose folder" }
        return URL(fileURLWithPath: trimmed).lastPathComponent
    }

    var destinationURL: URL? {
        let dest = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dest.isEmpty else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dest, isDirectory: &isDir), isDir.boolValue else { return nil }
        return URL(fileURLWithPath: dest, isDirectory: true)
    }

    /// Sets go into a subfolder named after the set; everything else into the root.
    var outputDirectory: URL? {
        guard let root = destinationURL else { return nil }
        if case .set(let info) = mode {
            return root.appendingPathComponent(YtDlpDownloader.sanitizeForFilename(info.title), isDirectory: true)
        }
        return root
    }

    var canLoad: Bool {
        switch inputKind {
        case .empty, .invalid: return false
        default: return !isLoadingPlaylist
        }
    }

    // MARK: - Settings / onboarding

    func incrementDownloadCount() {
        totalTracksDownloaded += 1
        UserDefaults.standard.set(totalTracksDownloaded, forKey: Self.totalTracksDownloadedKey)
    }

    func replayOnboarding() { showOnboarding = true }

    func resetApplicationAndRelaunch() {
        AppSecretsLoader.resetAllSecrets()
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        for key in ["hasCompletedOnboarding", Self.destinationDefaultsKey, Self.totalTracksDownloadedKey, "installedVersion", Self.formatDefaultsKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        CobaltSettings.empty.save()
        AppUpdateManager.shared.relaunch()
    }

    func refreshConfiguredSources() {
        var sources: [PlaylistSource] = []
        if AppSecretsLoader.isSpotifyConfigured() { sources.append(.spotify) }
        if AppSecretsLoader.isAppleMusicConfigured() { sources.append(.appleMusic) }
        if AppSecretsLoader.isSoundCloudConfigured() { sources.append(.soundCloud) }
        configuredSources = sources
    }

    private func setupDriveMonitor() {
        driveMonitor.onDriveMounted = { [weak self] drive in
            self?.detectedRemovableDrive = drive
        }
        if destinationPath.isEmpty, let first = driveMonitor.availableDrives.first {
            detectedRemovableDrive = first
        }
    }

    func acceptRemovableDrive(_ drive: RemovableDriveInfo) {
        destinationPath = drive.url.path
        detectedRemovableDrive = nil
        appendLog("Destination: \(drive.name)")
    }

    func dismissRemovableDrive() { detectedRemovableDrive = nil }

    func appendLog(_ line: String) { log.append(line) }
    func clearLog() { log.clear() }
    var logText: String { log.text }

    func revealDestinationFolder() {
        guard let url = outputDirectory ?? destinationURL else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: url.path)
        } else if let root = destinationURL {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: root.path)
        }
    }

    func reveal(_ item: QueueItem) {
        guard let url = item.fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func pickDestinationFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select"
        if !destinationPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: destinationPath, isDirectory: true)
        }
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in self?.destinationPath = url.path }
        }
    }

    // MARK: - Input

    func pasteFromClipboard() {
        pasteAlertMessage = nil
        guard let raw = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            pasteAlertMessage = "Clipboard is empty."
            return
        }
        switch InputClassifier.classify(raw) {
        case .empty, .invalid:
            pasteAlertMessage = "Clipboard does not contain a supported link or tracklist."
        default:
            input = raw
            loadPlaylist()
        }
    }

    func clearTracks() {
        loadTask?.cancel()
        cancelDownloads(silent: true)
        indexTask?.cancel()
        analysisTasks.values.forEach { $0.cancel() }
        analysisTasks.removeAll()
        setDownloadTask?.cancel()
        setDownload = .idle
        if audioPlayer.activeTrackId != nil { audioPlayer.stop() }
        items = []
        mode = .none
        completedCount = 0
        totalCount = 0
        statusMessage = ""
    }

    func clearInput() {
        input = ""
        clearTracks()
    }

    // MARK: - Loading

    func loadPlaylist() {
        guard canLoad, !isDownloading else { return }
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = inputKind
        clearTracks()
        isLoadingPlaylist = true
        statusMessage = "Loading…"

        loadTask = Task {
            defer { isLoadingPlaylist = false }
            do {
                switch kind {
                case .playlist(let src):
                    let loaded = try await fetchPlaylist(source: src, raw: raw)
                    try Task.checkCancellation()
                    setQueue(loaded, mode: .playlist(src))
                case .link(let url):
                    try await loadLink(url)
                case .tracklist:
                    let entries = TracklistParser.entries(fromPastedText: raw)
                    setQueue(DJSetService.tracks(from: entries, idPrefix: "tl"), mode: .tracklist)
                case .empty, .invalid:
                    break
                }
            } catch is CancellationError {
                statusMessage = ""
            } catch {
                guard !Task.isCancelled else { return }
                statusMessage = Self.describe(error)
                appendLog(statusMessage)
            }
        }
    }

    private func fetchPlaylist(source: PlaylistSource, raw: String) async throws -> [Track] {
        switch source {
        case .spotify:
            let parsed = try PlaylistURLParser.parseSpotify(raw)
            let creds = try? AppSecretsLoader.spotify()
            return try await spotifyService.fetchTracks(playlistId: parsed.playlistId, credentials: creds)
        case .appleMusic:
            let parsed = try PlaylistURLParser.parseAppleMusic(raw)
            let apple = try AppSecretsLoader.appleMusic()
            let token = try AppleMusicDeveloperToken.makeJWT(credentials: apple)
            return try await appleService.fetchTracks(storefront: parsed.storefront, playlistId: parsed.playlistId, developerToken: token)
        case .soundCloud:
            let parsed = try PlaylistURLParser.parseSoundCloud(raw)
            return try await soundCloudService.fetchTracks(url: parsed.url)
        }
    }

    private func loadLink(_ url: String) async throws {
        let downloader = try YtDlpDownloader()
        let result: LinkLoadResult
        do {
            result = try await DJSetService.load(url: url, downloader: downloader)
        } catch where cobalt.isConfigured && !(error is CancellationError) {
            // yt-dlp can't read it; cobalt may still download it as a single item.
            appendLog("yt-dlp metadata failed (\(Self.describe(error))); using cobalt.")
            let name = URL(string: url)?.lastPathComponent ?? "Download"
            setQueue([Track(id: "direct-\(url)", title: name, artistName: "", albumName: nil, sourceURL: url)], mode: .link(title: name))
            return
        }
        try Task.checkCancellation()
        switch result {
        case .tracks(let title, let tracks):
            setQueue(tracks, mode: .link(title: title))
        case .set(var info, let entries):
            if entries.isEmpty {
                info.origin = .manual
                mode = .set(info)
                tracklistDraft = info.description
                showTracklistEditor = true
                statusMessage = "No tracklist found. Edit it below."
            } else {
                setQueue(DJSetService.tracks(from: entries, idPrefix: "set"), mode: .set(info))
            }
        }
    }

    private func setQueue(_ tracks: [Track], mode: QueueMode) {
        // Duplicate rows (same id) would break the list identity.
        var seen = Set<String>()
        let unique = tracks.filter { seen.insert($0.id).inserted }
        items = unique.map(QueueItem.init(track:))
        self.mode = mode
        totalCount = items.count
        completedCount = 0
        statusMessage = items.isEmpty ? "No tracks found." : ""
        refreshExisting()
    }

    // MARK: - Tracklist editing

    func openTracklistEditor() {
        if items.isEmpty, case .set(let info) = mode {
            tracklistDraft = info.description
        } else {
            tracklistDraft = TracklistParser.text(for: items.map {
                TracklistEntry(timestamp: $0.track.timestamp, artist: $0.track.artistName, title: $0.track.title)
            })
        }
        showTracklistEditor = true
    }

    func applyTracklist(_ text: String) {
        let entries = TracklistParser.entries(fromPastedText: text)
        cancelDownloads(silent: true)
        var newMode = mode
        if case .set(var info) = mode {
            info.origin = .manual
            newMode = .set(info)
        } else if mode == .none {
            newMode = .tracklist
        }
        setQueue(DJSetService.tracks(from: entries, idPrefix: "ed\(Int(Date().timeIntervalSince1970))"), mode: newMode)
        showTracklistEditor = false
    }

    func remove(_ item: QueueItem) {
        item.task?.cancel()
        analysisTasks[item.id]?.cancel()
        if audioPlayer.activeTrackId == item.id { audioPlayer.stop() }
        items.removeAll { $0.id == item.id }
        updateCounts()
    }

    // MARK: - Existing files + analysis

    /// Indexes the destination once (off the main actor), marks existing tracks and analyzes them.
    func refreshExisting() {
        guard let root = destinationURL, !items.isEmpty else { return }
        indexTask?.cancel()
        indexTask = Task {
            let index = (try? await DestinationTrackIndex.build(folder: root)) ?? DestinationTrackIndex()
            guard !Task.isCancelled else { return }
            runIndex = index
            for item in items {
                if let f = item.fileURL, FileManager.default.fileExists(atPath: f.path) {
                    analyze(item)
                    continue
                }
                if let f = index.fileURL(for: item.track) {
                    item.fileURL = f
                    if item.status == .queued { item.status = .skipped }
                    analyze(item)
                }
            }
            updateCounts()
        }
    }

    func analyze(_ item: QueueItem, force: Bool = false) {
        guard let url = item.fileURL else { return }
        if !force {
            switch item.analysis {
            case .done, .analyzing: return
            default: break
            }
        }
        analysisTasks[item.id]?.cancel()
        analysisTasks[item.id] = Task {
            let service = AnalysisService.shared
            if !force, let hit = await service.cached(url) {
                item.analysis = hit.map(AnalysisState.done) ?? .unavailable
                return
            }
            item.analysis = .analyzing
            let result = await service.analyze(url)
            guard !Task.isCancelled else {
                if item.analysis == .analyzing { item.analysis = .none }
                return
            }
            item.analysis = result.map(AnalysisState.done) ?? .unavailable
            analysisTasks[item.id] = nil
        }
    }

    // MARK: - Playback

    func isTrackPlayable(_ item: QueueItem) -> Bool { item.fileURL != nil }

    func playOrPause(_ item: QueueItem) {
        if audioPlayer.activeTrackId == item.id {
            audioPlayer.isPlaying ? audioPlayer.pause() : audioPlayer.resume()
            return
        }
        guard let url = item.fileURL, FileManager.default.fileExists(atPath: url.path) else {
            statusMessage = "File not found on disk."
            return
        }
        audioPlayer.togglePlay(trackId: item.id, fileURL: url)
    }

    // MARK: - Downloads

    /// Downloads every pending row, three at a time. Rows already on disk are skipped.
    func startDownloads() {
        guard !isLoadingPlaylist, !items.isEmpty else {
            statusMessage = "Nothing to download."
            return
        }
        guard destinationURL != nil else {
            statusMessage = destinationPath.isEmpty ? "Choose a folder first." : "Folder does not exist."
            return
        }
        Task {
            if runIndex == nil, let root = destinationURL {
                runIndex = (try? await DestinationTrackIndex.build(folder: root)) ?? DestinationTrackIndex()
            }
            let index = runIndex ?? DestinationTrackIndex()
            for item in items where item.task == nil {
                switch item.status {
                case .completed, .skipped: continue
                default: break
                }
                if index.contains(track: item.track), let f = index.fileURL(for: item.track) {
                    item.fileURL = f
                    item.status = .skipped
                    appendLog("Skip (exists): \(item.track.searchQuery)")
                    analyze(item)
                    continue
                }
                enqueue(item)
            }
            updateCounts()
        }
    }

    /// Back-compat name.
    func initiateDownloads() { startDownloads() }

    func retry(_ item: QueueItem) {
        guard item.task == nil else { return }
        enqueue(item)
    }

    /// Rejects the current match, deletes the file and searches for an alternative.
    func reDownloadTrack(_ item: QueueItem) {
        guard item.task == nil else { return }
        if audioPlayer.activeTrackId == item.id { audioPlayer.stop() }
        Task {
            if let id = item.downloadedVideoID {
                item.rejectedVideoIDs.insert(id)
            } else if let cached = await TrackResolver.shared.cachedID(for: item.track.searchQuery) {
                item.rejectedVideoIDs.insert(cached)
            } else {
                item.rejectedVideoIDs.insert("source")
            }
            if let f = item.fileURL {
                try? FileManager.default.removeItem(at: f)
                appendLog("Removed: \(f.lastPathComponent)")
            }
            item.fileURL = nil
            item.analysis = .none
            runIndex = nil
            enqueue(item)
        }
    }

    func cancel(_ item: QueueItem) {
        item.task?.cancel()
    }

    func cancelDownloads(silent: Bool = false) {
        for item in items { item.task?.cancel() }
        if !silent, isDownloading {
            statusMessage = "Stopped."
            appendLog("Stopped by user.")
        }
    }

    private func enqueue(_ item: QueueItem) {
        item.status = .queued
        activeTasks += 1
        isDownloading = true
        let limiter = self.limiter
        item.task = Task { [weak self] in
            await limiter.acquire()
            if Task.isCancelled {
                item.status = .cancelled
            } else {
                await self?.performDownload(item)
            }
            await limiter.release()
            self?.taskFinished(item)
        }
    }

    private func taskFinished(_ item: QueueItem) {
        item.task = nil
        activeTasks = max(0, activeTasks - 1)
        updateCounts()
        if activeTasks == 0 {
            isDownloading = false
            let failed = items.filter { if case .failed = $0.status { return true } else { return false } }.count
            let done = items.filter { $0.status == .completed }.count
            let skipped = items.filter { $0.status == .skipped }.count
            statusMessage = [done > 0 ? "\(done) downloaded" : nil,
                             skipped > 0 ? "\(skipped) on disk" : nil,
                             failed > 0 ? "\(failed) failed" : nil].compactMap { $0 }.joined(separator: " · ")
            Task {
                await TrackResolver.shared.flush()
                await AnalysisCache.shared.flush()
            }
        }
    }

    private func updateCounts() {
        totalCount = items.count
        completedCount = items.filter { $0.status.isFinished }.count
    }

    private func performDownload(_ item: QueueItem) async {
        let track = item.track
        guard !track.isUnidentified else {
            item.status = .failed("Unidentified (ID). Edit the tracklist.")
            return
        }
        guard let dir = outputDirectory else {
            item.status = .failed("Folder not available.")
            return
        }
        let baseName = YtDlpDownloader.baseFileName(artist: track.artistName, title: track.title)
        let chosenFormat = format
        let cobaltSettings = cobalt
        item.status = .resolving

        let progress: @Sendable (Double) -> Void = { p in
            Task { @MainActor in
                if item.status.isActive { item.status = .downloading(progress: p) }
            }
        }
        let logLine: @Sendable (String) -> Void = { [weak self] line in
            Task { @MainActor in self?.appendLog(line) }
        }

        var resolvedURL: String?
        do {
            let downloader = try YtDlpDownloader()
            if let src = track.sourceURL, !src.isEmpty, item.rejectedVideoIDs.isEmpty {
                resolvedURL = src
            } else {
                let r = try await TrackResolver.shared.resolve(query: track.searchQuery, excluding: item.rejectedVideoIDs, using: downloader)
                item.downloadedVideoID = r.id
                resolvedURL = r.url
            }
            try Task.checkCancellation()
            item.status = .downloading(progress: 0.03)
            appendLog("Downloading: \(track.searchQuery)")
            let file: URL
            do {
                file = try await downloader.downloadAudio(
                    url: resolvedURL!, baseName: baseName, format: chosenFormat, destinationDir: dir,
                    onProgress: progress, onLogLine: logLine
                )
            } catch where !Task.isCancelled && cobaltSettings.isConfigured {
                appendLog("yt-dlp failed (\(Self.describe(error))). Trying cobalt…")
                file = try await CobaltClient(settings: cobaltSettings).downloadAudio(
                    url: resolvedURL!, baseName: baseName, format: chosenFormat, destinationDir: dir, onProgress: progress
                )
            }
            try Task.checkCancellation()
            item.fileURL = file
            item.status = .completed
            item.analysis = .none
            runIndex?.insert(artist: track.artistName, title: track.title, file: file)
            incrementDownloadCount()
            appendLog("Done: \(file.lastPathComponent)")
            analyze(item, force: true)
        } catch {
            if Task.isCancelled || error is CancellationError {
                item.status = .cancelled
            } else {
                let msg = Self.describe(error)
                item.status = .failed(msg)
                appendLog("Failed: \(track.searchQuery) — \(msg)")
            }
        }
    }

    // MARK: - Whole set as one file

    func downloadFullSet() {
        guard case .set(let info) = mode, setDownloadTask == nil else { return }
        guard let dir = outputDirectory else {
            statusMessage = destinationPath.isEmpty ? "Choose a folder first." : "Folder does not exist."
            return
        }
        let chosenFormat = format
        let cobaltSettings = cobalt
        setDownload = .downloading(0.02)
        let progress: @Sendable (Double) -> Void = { [weak self] p in
            Task { @MainActor in
                if case .downloading = self?.setDownload { self?.setDownload = .downloading(p) }
            }
        }
        setDownloadTask = Task {
            defer { setDownloadTask = nil }
            let baseName = YtDlpDownloader.baseFileName(artist: info.uploader, title: info.title)
            do {
                let downloader = try YtDlpDownloader()
                let file: URL
                do {
                    file = try await downloader.downloadAudio(url: info.url, baseName: baseName, format: chosenFormat, destinationDir: dir, onProgress: progress)
                } catch where !Task.isCancelled && cobaltSettings.isConfigured {
                    file = try await CobaltClient(settings: cobaltSettings).downloadAudio(url: info.url, baseName: baseName, format: chosenFormat, destinationDir: dir, onProgress: progress)
                }
                setDownload = .done(file)
                incrementDownloadCount()
                appendLog("Set saved: \(file.lastPathComponent)")
            } catch {
                setDownload = Task.isCancelled ? .idle : .failed(Self.describe(error))
            }
        }
    }

    func cancelFullSet() {
        setDownloadTask?.cancel()
        setDownload = .idle
    }

    // MARK: - Add to Spotify

    var hasFilesOnDisk: Bool { items.contains { $0.fileURL != nil } }

    func addToSpotify(_ item: QueueItem) { startSpotifyImport([item].compactMap { Self.spotifyItem($0) }) }

    func addAllToSpotify() { startSpotifyImport(items.compactMap { Self.spotifyItem($0) }) }

    func addFullSetToSpotify() {
        guard case .set(let info) = mode, case .done(let file) = setDownload else { return }
        let item = SpotifyImportItem(id: "full-set", title: info.title, artist: info.uploader, fileURL: file)
        startSpotifyImport([item], checkCatalogue: false)
    }

    private static func spotifyItem(_ item: QueueItem) -> SpotifyImportItem? {
        item.fileURL.map {
            SpotifyImportItem(id: item.id, title: item.track.title, artist: item.track.artistName, fileURL: $0)
        }
    }

    private func startSpotifyImport(_ candidates: [SpotifyImportItem], checkCatalogue: Bool = true) {
        let onDisk = candidates.filter { FileManager.default.fileExists(atPath: $0.fileURL.path) }
        guard !onDisk.isEmpty else {
            statusMessage = "File not found on disk."
            return
        }
        spotifyImport.start(
            onDisk,
            checkCatalogue: checkCatalogue,
            catalogue: spotifyService,
            credentials: try? AppSecretsLoader.spotify(),
            outputFolder: destinationURL
        )
        showSpotifyImport = true
    }

    // MARK: - Helpers

    static func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
