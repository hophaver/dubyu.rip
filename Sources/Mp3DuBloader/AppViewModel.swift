import AppKit
import Foundation
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    @Published var source: PlaylistSource = .spotify
    @Published var playlistURL: String = ""
    @Published var format: AudioFormat = .best
    @Published var destinationPath: String = ""
    @Published var tracks: [Track] = []
    @Published var statusMessage: String = ""
    @Published var logText: String = ""
    @Published var isLoadingPlaylist = false
    @Published var isDownloading = false
    /// Counts finished steps: skipped, downloaded, or failed (each track once).
    @Published var completedCount = 0
    @Published var totalCount = 0

    private let spotifyService = SpotifyPlaylistService()
    private let appleService = AppleMusicPlaylistService()

    private static let destinationDefaultsKey = "destinationFolderPath"

    init() {
        destinationPath = UserDefaults.standard.string(forKey: Self.destinationDefaultsKey) ?? ""
    }

    func appendLog(_ line: String) {
        logText += line + "\n"
    }

    func pickDestinationFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.title = "Download folder"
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

        isLoadingPlaylist = true
        statusMessage = "Loading playlist…"
        logText = ""
        tracks = []

        Task {
            do {
                let loaded: [Track]
                switch source {
                case .spotify:
                    let parsed = try PlaylistURLParser.parseSpotify(raw)
                    let creds = try AppSecretsLoader.spotify()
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
                }
                tracks = loaded
                totalCount = 0
                completedCount = 0
                statusMessage = "Loaded \(loaded.count) tracks."
            } catch {
                statusMessage = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                appendLog(statusMessage)
            }
            isLoadingPlaylist = false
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

        Task {
            do {
                var index = try await DestinationTrackIndex.build(folder: destURL)
                let downloader = try YtDlpDownloader()
                for track in trackList {
                    if Task.isCancelled { break }
                    if index.contains(track: track) {
                        appendLog("Skip (already in folder): \(track.artistName) — \(track.title)")
                        completedCount += 1
                        continue
                    }

                    appendLog("Fetching: \(track.searchQuery)")
                    do {
                        try await downloader.download(track: track, format: chosenFormat, destinationDir: destURL) { [weak self] line in
                            Task { @MainActor in
                                self?.appendLog(line)
                            }
                        }
                        index.insert(artist: track.artistName, title: track.title)
                        appendLog("Done: \(track.artistName) — \(track.title)")
                    } catch {
                        let msg = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                        appendLog("Error: \(msg)")
                    }
                    completedCount += 1
                }
                statusMessage = "Finished \(completedCount) / \(totalCount)."
            } catch {
                statusMessage = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                appendLog(statusMessage)
            }
            isDownloading = false
        }
    }
}
