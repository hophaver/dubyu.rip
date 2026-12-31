import AppKit
import Foundation

enum SpotifyChoice: Equatable, Sendable {
    case saveSpotifyVersion
    case uploadMine
}

/// Drives the "Add to Spotify" sheet: check the catalogue, ask, prepare files, hand over.
@MainActor
final class SpotifyImportController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case checking(done: Int, total: Int)
        case choosing
        case preparing(done: Int, total: Int, name: String)
        case ready
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var matches: [SpotifyMatch] = []
    @Published private(set) var choices: [String: SpotifyChoice] = [:]
    @Published private(set) var batch: SpotifyBatch?
    /// Tracks the user wants to save from Spotify's own catalogue.
    @Published private(set) var tracksToSave: [SpotifyCatalogueTrack] = []
    @Published private(set) var checkNote: String?
    @Published private(set) var problem: String?
    @Published private(set) var isSpotifyInstalled = true

    var allChosen: Bool { matches.allSatisfy { choices[$0.id] != nil } }

    private static let spotifyBundleID = "com.spotify.client"

    private let staging: SpotifyStagingService
    private var items: [SpotifyImportItem] = []
    private var protectedURLs: [URL] = []
    private var task: Task<Void, Never>?
    private var checkTask: Task<SpotifyCheckResult, Never>?
    /// Ignores progress that arrives late from an earlier run.
    private var runID = UUID()

    init(staging: SpotifyStagingService = .live()) {
        self.staging = staging
    }

    // MARK: Flow

    /// - Parameter credentials: nil when Spotify is not configured; the check is then skipped.
    func start(
        _ items: [SpotifyImportItem],
        checkCatalogue: Bool,
        catalogue: SpotifyPlaylistService,
        credentials: SpotifyCredentials?,
        outputFolder: URL?
    ) {
        cancel()
        self.items = items
        protectedURLs = [outputFolder].compactMap { $0 }
        guard checkCatalogue else {
            prepare(items)
            return
        }
        guard let credentials else {
            checkNote = "Spotify catalogue check skipped: no Spotify credentials in Settings."
            prepare(items)
            return
        }

        phase = .checking(done: 0, total: items.count)
        let run = runID
        let total = items.count
        let market = SpotifyCatalogue.market(for: Locale.current.region?.identifier)
        let progress: @Sendable (Int) -> Void = { [weak self] done in
            Task { @MainActor in self?.showCheckProgress(done, total: total, run: run) }
        }
        let check = Task {
            await SpotifyCatalogueCheck.run(
                items: items,
                search: { try await catalogue.searchTracks(query: $0, market: market, credentials: credentials) },
                onProgress: progress
            )
        }
        checkTask = check
        Task { [weak self] in
            let result = await check.value
            self?.finishCheck(result, run: run)
        }
    }

    /// Ends the check early and carries on with what was found.
    func skipCheck() { checkTask?.cancel() }

    private func finishCheck(_ result: SpotifyCheckResult, run: UUID) {
        guard run == runID else { return }
        checkTask = nil
        checkNote = SpotifyCatalogueCheck.note(unchecked: result.unchecked, total: items.count)
        matches = result.matches
        if matches.isEmpty {
            prepare(items)
        } else {
            phase = .choosing
        }
    }

    func choose(_ choice: SpotifyChoice, for match: SpotifyMatch) { choices[match.id] = choice }

    func chooseForAll(_ choice: SpotifyChoice) {
        for match in matches { choices[match.id] = choice }
    }

    func confirmChoices() {
        guard phase == .choosing, allChosen else { return }
        tracksToSave = matches.filter { choices[$0.id] == .saveSpotifyVersion }.map(\.track)
        prepare(items.filter { choices[$0.id] != .saveSpotifyVersion })
    }

    private func prepare(_ uploads: [SpotifyImportItem]) {
        guard !uploads.isEmpty else {
            finish(nil)
            return
        }
        phase = .preparing(done: 0, total: uploads.count, name: uploads[0].displayName)
        let run = runID
        let staging = self.staging
        let protected = protectedURLs
        let previous = task
        let progress: @Sendable (Int, Int, String) -> Void = { [weak self] done, total, name in
            Task { @MainActor in self?.showPrepareProgress(done, total: total, name: name, run: run) }
        }
        task = Task { [weak self] in
            // A cancelled run may still be stopping ffmpeg; two runs must not clean up at once.
            await previous?.value
            do {
                let batch = try await staging.prepare(uploads, protecting: protected, onProgress: progress)
                guard let self, self.runID == run else { return }
                self.finish(batch)
            } catch {
                guard let self, self.runID == run else { return }
                self.problem = "Could not prepare the files: \(error.localizedDescription)"
                self.finish(nil)
            }
        }
    }

    private func finish(_ batch: SpotifyBatch?) {
        self.batch = batch
        phase = .ready
        isSpotifyInstalled = Self.spotifyAppURL != nil
        // Several tracks get an Open button each instead.
        if tracksToSave.count == 1 { open(tracksToSave[0]) }
        guard let batch, !batch.files.isEmpty else { return }
        copyFolderPath()
        openSpotify()
        revealFiles()
    }

    /// Stops any work and resets. Files of a finished batch stay until the next one.
    func cancel() {
        runID = UUID()
        checkTask?.cancel()
        checkTask = nil
        task?.cancel()
        phase = .idle
        items = []
        matches = []
        choices = [:]
        batch = nil
        tracksToSave = []
        checkNote = nil
        problem = nil
    }

    private func showCheckProgress(_ done: Int, total: Int, run: UUID) {
        guard run == runID, case .checking = phase else { return }
        phase = .checking(done: done, total: total)
    }

    private func showPrepareProgress(_ done: Int, total: Int, name: String, run: UUID) {
        guard run == runID, case .preparing = phase else { return }
        phase = .preparing(done: done, total: total, name: name)
    }

    // MARK: Hand over

    private static var spotifyAppURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: spotifyBundleID)
    }

    func openSpotify() {
        guard let app = Self.spotifyAppURL else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    func open(_ track: SpotifyCatalogueTrack) {
        if let url = track.appURL, NSWorkspace.shared.urlForApplication(toOpen: url) != nil, NSWorkspace.shared.open(url) { return }
        if let url = track.webURL { NSWorkspace.shared.open(url) }
    }

    func revealFiles() {
        guard let batch, !batch.files.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(batch.files.map(\.url))
    }

    func copyFolderPath() {
        guard let batch else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(batch.folder.path, forType: .string)
    }
}
