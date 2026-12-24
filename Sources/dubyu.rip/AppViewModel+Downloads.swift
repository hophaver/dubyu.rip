import AppKit
import Foundation

// MARK: - Download engine

extension AppViewModel {
    private var downloadOptions: DownloadOptions {
        DownloadOptions(format: format, bitrate: audioBitrate, strictness: matchStrictness)
    }

    // MARK: Entry points

    /// Main button: downloads the selection if there is one, otherwise everything.
    func primaryDownloadAction() {
        if selectedTrackIDs.isEmpty {
            initiateDownloads()
        } else {
            initiateDownloads(only: selectedTrackIDs)
        }
    }

    func toggleDownload() {
        if isDownloading { cancelDownloads() } else { primaryDownloadAction() }
    }

    func retryFailed() {
        let ids = Set(tracks.filter { if case .failed = status(of: $0) { return true } else { return false } }.map(\.id))
        guard !ids.isEmpty else { return }
        downloadSummary = nil
        startDownloads(only: ids)
    }

    func downloadSingle(_ track: Track) {
        initiateDownloads(only: [track.id])
    }

    func cancelDownloads() {
        guard isDownloading else { return }
        downloadTask?.cancel()
        downloadTask = nil
        currentRunID = UUID()
        isDownloading = false
        isPaused = false
        statusMessage = "Downloads stopped."
        appendLog("Download stopped by user.")
        for track in tracks {
            if case .downloading = status(of: track) {
                trackStatuses[track.id] = .queued
            }
        }
        clearDockProgress()
    }

    func togglePause() {
        guard isDownloading else { return }
        isPaused.toggle()
        if isPaused {
            statusMessage = "Paused — finishing current downloads…"
            appendLog("Paused. Tracks already downloading will finish first.")
        } else {
            statusMessage = "Downloading…"
            appendLog("Resumed.")
        }
    }

    // MARK: Preflight

    func initiateDownloads(only ids: Set<String>? = nil) {
        guard !isDownloading, !isLoadingPlaylist else { return }
        guard !tracks.isEmpty else {
            statusMessage = "Load a playlist first."
            return
        }
        guard let base = baseDestinationURL else {
            statusMessage = "Choose a download folder."
            return
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: base.path, isDirectory: &isDir), isDir.boolValue else {
            statusMessage = "Download folder does not exist."
            return
        }
        guard let destURL = effectiveDestinationURL else { return }
        let scope = tracks.filter { ids == nil || ids!.contains($0.id) }
        guard !scope.isEmpty else { return }

        Task {
            let index = (try? await DestinationTrackIndex.build(folder: destURL)) ?? DestinationTrackIndex()
            let duplicates = scope.filter { index.contains(track: $0) }

            if !duplicates.isEmpty && ids == nil {
                pendingDownloadScope = ids
                duplicateWarning = DuplicateWarningInfo(
                    duplicateCount: duplicates.count,
                    totalCount: scope.count,
                    sampleTitles: Array(duplicates.prefix(3).map { "\($0.artistName) — \($0.title)" })
                )
                showDuplicateAlert = true
            } else {
                startDownloads(only: ids)
            }
        }
    }

    /// Called by the duplicate alert's "Download New Only" button.
    func confirmDuplicateDownload() {
        startDownloads(only: pendingDownloadScope)
        pendingDownloadScope = nil
    }

    // MARK: Run

    func startDownloads(only ids: Set<String>? = nil) {
        guard !isDownloading, !isLoadingPlaylist else { return }
        guard !tracks.isEmpty else {
            statusMessage = "Load a playlist first."
            return
        }
        guard let base = baseDestinationURL else {
            statusMessage = "Choose a download folder."
            return
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: base.path, isDirectory: &isDir), isDir.boolValue else {
            statusMessage = "Download folder does not exist."
            return
        }
        guard let destURL = effectiveDestinationURL else { return }
        do {
            try FileManager.default.createDirectory(at: destURL, withIntermediateDirectories: true)
        } catch {
            statusMessage = "Couldn't create the folder “\(destURL.lastPathComponent)”."
            return
        }

        let scope = tracks.filter { ids == nil || ids!.contains($0.id) }
        guard !scope.isEmpty else { return }

        let runID = UUID()
        currentRunID = runID
        isDownloading = true
        isPaused = false
        completedCount = 0
        downloadedThisRun = 0
        downloadStartedAt = Date()
        totalCount = scope.count
        downloadSummary = nil
        statusMessage = "Downloading…"
        if notificationsEnabled { NotificationService.shared.requestAuthorizationIfNeeded() }
        clearLog()

        for t in scope {
            if case .failed = status(of: t) { trackStatuses[t.id] = .queued }
        }

        let options = downloadOptions
        let limit = min(4, max(1, concurrentDownloads))
        updateDockProgress()

        downloadTask = Task {
            var skipped = 0
            var downloaded = 0
            var failed: [FailedTrackInfo] = []
            let started = Date()

            do {
                let downloader = try YtDlpDownloader()
                let index = (try? await DestinationTrackIndex.build(folder: destURL)) ?? DestinationTrackIndex()

                // Pass 1: skip anything already in the folder (and duplicates inside the playlist).
                var pending: [Track] = []
                var seenKeys = Set<String>()
                for track in scope {
                    if Task.isCancelled { break }
                    let key = TrackKey.canonicalKey(artist: track.artistName, title: track.title)
                    if index.contains(track: track) || seenKeys.contains(key) {
                        appendLog("Skip (already in folder): \(track.artistName) — \(track.title)")
                        trackStatuses[track.id] = .skipped
                        skipped += 1
                        completedCount += 1
                        updateDockProgress()
                        continue
                    }
                    seenKeys.insert(key)
                    pending.append(track)
                }

                // Pass 2: download with up to `limit` tracks in flight.
                await withTaskGroup(of: DownloadResult.self) { group in
                    var running = 0
                    func consume(_ r: DownloadResult) {
                        switch r {
                        case .downloaded: downloaded += 1
                        case .failed(let info): failed.append(info)
                        case .cancelled: break
                        }
                    }
                    for track in pending {
                        if Task.isCancelled { break }
                        await self.waitWhilePaused()
                        if Task.isCancelled { break }
                        if running >= limit {
                            if let r = await group.next() { consume(r) }
                            running -= 1
                        }
                        group.addTask {
                            await self.downloadOne(track, downloader: downloader, options: options, destURL: destURL)
                        }
                        running += 1
                    }
                    for await r in group { consume(r) }
                }
            } catch {
                if !Task.isCancelled {
                    statusMessage = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                    appendLog(statusMessage)
                }
            }

            // Ignore stale runs (the user cancelled and started another one).
            guard currentRunID == runID else { return }
            let cancelled = Task.isCancelled
            isDownloading = false
            isPaused = false
            downloadTask = nil
            clearDockProgress()
            updateTrackFileURLs()

            if !cancelled {
                let elapsed = Date().timeIntervalSince(started)
                statusMessage = "Finished \(completedCount) / \(totalCount)."
                downloadSummary = DownloadSummary(
                    downloaded: downloaded,
                    skipped: skipped,
                    failed: failed,
                    elapsed: elapsed,
                    wasCancelled: false
                )
                finishNotifications(downloaded: downloaded, skipped: skipped, failed: failed.count)
            }
        }
    }

    private func waitWhilePaused() async {
        while isPaused && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
    }

    enum DownloadResult: Sendable {
        case downloaded
        case failed(FailedTrackInfo)
        case cancelled
    }

    private func downloadOne(
        _ track: Track,
        downloader: YtDlpDownloader,
        options: DownloadOptions,
        destURL: URL
    ) async -> DownloadResult {
        if Task.isCancelled { return .cancelled }
        trackStatuses[track.id] = .downloading(progress: 0.05)
        appendLog("Fetching: \(track.searchQuery)")

        defer {
            completedCount += 1
            updateDockProgress()
        }

        do {
            let outcome = try await downloader.download(
                track: track,
                options: options,
                destinationDir: destURL,
                blacklistedVideoIDs: blacklistedVideoIDs[track.id] ?? [],
                onProgress: { [weak self] p in
                    Task { @MainActor in self?.updateProgress(for: track.id, to: p) }
                },
                onLogLine: { [weak self] line in
                    Task { @MainActor in self?.appendDownloaderLog(line) }
                }
            )
            recordSuccess(track: track, outcome: outcome)
            downloadedThisRun += 1
            appendLog("Done: \(track.artistName) — \(track.title)")
            if let file = await DestinationTrackIndex.findFileURL(for: track, in: destURL) {
                trackFileURLs[track.id] = file
            }
            return .downloaded
        } catch {
            if Task.isCancelled {
                trackStatuses[track.id] = .queued
                return .cancelled
            }
            let msg = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            trackStatuses[track.id] = .failed(msg)
            appendLog("Error (\(track.artistName) — \(track.title)): \(msg)")
            return .failed(FailedTrackInfo(id: track.id, title: track.title, artist: track.artistName, message: msg))
        }
    }

    func updateProgress(for id: String, to value: Double) {
        // Late progress callbacks must not resurrect a finished row.
        if case .downloading = trackStatuses[id] ?? .queued {
            trackStatuses[id] = .downloading(progress: value)
        }
    }

    func appendDownloaderLog(_ line: String) {
        // Skip the high-frequency progress lines; they'd flood the log and aren't useful there.
        if line.hasPrefix("[download]") && (line.contains(" ETA ") || line.contains("% of")) && !line.contains("100%") {
            return
        }
        appendLog(line)
    }

    private func recordSuccess(track: Track, outcome: DownloadOutcome) {
        if let id = outcome.videoID {
            downloadedVideoIDs[track.id] = id
        }
        if let match = outcome.match {
            trackMatches[track.id] = match
        } else {
            trackMatches.removeValue(forKey: track.id)
        }
        trackStatuses[track.id] = .completed
        incrementDownloadCount()
    }

    // MARK: Single-track re-download and manual match

    /// "Wrong version" button: blacklists the previous pick and searches again.
    func reDownloadTrack(_ track: Track) {
        guard !isDownloading else { return }
        guard let destURL = effectiveDestinationURL else {
            statusMessage = "Choose a destination folder."
            return
        }
        if audioPlayer.activeTrackId == track.id { audioPlayer.stop() }
        trackStatuses[track.id] = .downloading(progress: 0.05)
        let options = downloadOptions

        Task {
            do {
                try FileManager.default.createDirectory(at: destURL, withIntermediateDirectories: true)
                let downloader = try YtDlpDownloader()

                if let prev = downloadedVideoIDs[track.id] {
                    blacklistedVideoIDs[track.id, default: []].insert(prev)
                } else {
                    // Unknown previous pick: assume it was whatever the matcher would choose first.
                    let found = await downloader.findBestMatch(
                        for: track,
                        strictness: options.strictness,
                        blacklist: blacklistedVideoIDs[track.id] ?? [],
                        onLogLine: { _ in }
                    )
                    if let top = found.best { blacklistedVideoIDs[track.id, default: []].insert(top.raw.id) }
                }

                let currentBlacklist = blacklistedVideoIDs[track.id] ?? []
                appendLog("[User Report] Flagged as wrong version: \(track.artistName) — \(track.title). Excluding \(currentBlacklist.count) rejected video(s) and searching again…")
                await removeExistingFiles(for: track, in: destURL)

                let outcome = try await downloader.download(
                    track: track,
                    options: options,
                    destinationDir: destURL,
                    blacklistedVideoIDs: currentBlacklist,
                    onProgress: { [weak self] p in Task { @MainActor in self?.updateProgress(for: track.id, to: p) } },
                    onLogLine: { [weak self] line in Task { @MainActor in self?.appendDownloaderLog(line) } }
                )
                if let id = outcome.videoID { blacklistedVideoIDs[track.id, default: []].insert(id) }
                recordSuccess(track: track, outcome: outcome)
                await refreshFileURL(for: track, in: destURL)
                appendLog("Re-download complete: \(track.artistName) — \(track.title)")
            } catch {
                let msg = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                trackStatuses[track.id] = .failed(msg)
                appendLog("Re-download failed: \(msg)")
            }
        }
    }

    /// Downloads a specific search result chosen in the match picker.
    func downloadWithCandidate(_ track: Track, candidate: MatchCandidate) {
        guard !isDownloading else { return }
        guard let destURL = effectiveDestinationURL else {
            statusMessage = "Choose a destination folder."
            return
        }
        if audioPlayer.activeTrackId == track.id { audioPlayer.stop() }
        trackStatuses[track.id] = .downloading(progress: 0.05)
        let options = downloadOptions

        Task {
            do {
                try FileManager.default.createDirectory(at: destURL, withIntermediateDirectories: true)
                let downloader = try YtDlpDownloader()
                await removeExistingFiles(for: track, in: destURL)
                var outcome = try await downloader.download(
                    track: track,
                    options: options,
                    destinationDir: destURL,
                    forcedCandidate: candidate.raw,
                    onProgress: { [weak self] p in Task { @MainActor in self?.updateProgress(for: track.id, to: p) } },
                    onLogLine: { [weak self] line in Task { @MainActor in self?.appendDownloaderLog(line) } }
                )
                outcome.match = candidate
                recordSuccess(track: track, outcome: outcome)
                await refreshFileURL(for: track, in: destURL)
                appendLog("Downloaded manual pick for \(track.artistName) — \(track.title)")
            } catch {
                let msg = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                trackStatuses[track.id] = .failed(msg)
                appendLog("Manual download failed: \(msg)")
            }
        }
    }

    private func removeExistingFiles(for track: Track, in destURL: URL) async {
        let deleted = await DestinationTrackIndex.deleteAudioFiles(for: track, in: destURL)
        trackFileURLs.removeValue(forKey: track.id)
        for d in deleted { appendLog("Removed previous file: \(d.lastPathComponent)") }
    }

    private func refreshFileURL(for track: Track, in destURL: URL) async {
        if let newFile = await DestinationTrackIndex.findFileURL(for: track, in: destURL) {
            trackFileURLs[track.id] = newFile
        }
    }

    // MARK: Dock badge, notifications

    func updateDockProgress() {
        guard isDownloading else { return }
        NSApp.dockTile.badgeLabel = "\(completedCount)/\(totalCount)"
    }

    func clearDockProgress() {
        NSApp.dockTile.badgeLabel = nil
    }

    private func finishNotifications(downloaded: Int, skipped: Int, failed: Int) {
        var parts: [String] = []
        parts.append("\(downloaded) downloaded")
        if skipped > 0 { parts.append("\(skipped) skipped") }
        if failed > 0 { parts.append("\(failed) failed") }
        let body = parts.joined(separator: " · ")

        if notificationsEnabled {
            NotificationService.shared.notify(title: failed > 0 ? "Finished with errors" : "Download complete", body: body)
        }
        if playSoundOnFinish {
            NotificationService.shared.playFinishSound()
        }
    }
}
