import Foundation

/// Maps a search query to a YouTube video, cached on disk so repeat runs skip the search.
actor TrackResolver {
    static let shared = TrackResolver()

    private let fileURL: URL
    private var cache: [String: String]?

    init(fileURL: URL = AnalysisCache.defaultFileURL().deletingLastPathComponent().appendingPathComponent("resolution-cache.json")) {
        self.fileURL = fileURL
    }

    private func load() -> [String: String] {
        if let cache { return cache }
        let loaded = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        cache = loaded
        return loaded
    }

    private func store(_ id: String, for query: String) {
        var c = load()
        c[query.lowercased()] = id
        cache = c
    }

    func flush() {
        guard let cache else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(cache) { try? data.write(to: fileURL, options: .atomic) }
    }

    func cachedID(for query: String) -> String? { load()[query.lowercased()] }

    /// Returns (videoID, watch URL). `excluding` holds IDs the user rejected as wrong matches.
    func resolve(query: String, excluding: Set<String>, using downloader: YtDlpDownloader) async throws -> (id: String, url: String) {
        if excluding.isEmpty, let id = load()[query.lowercased()] {
            return (id, Self.watchURL(id))
        }
        var ids = try await downloader.searchCandidateVideoIDs(query: query, maxCount: excluding.isEmpty ? 1 : 8)
            .filter { !excluding.contains($0) }
        if ids.isEmpty {
            ids = try await downloader.searchCandidateVideoIDs(query: query + " audio", maxCount: 8)
                .filter { !excluding.contains($0) }
        }
        guard let id = ids.first else { throw YtDlpError.noMatch(query) }
        store(id, for: query)
        return (id, Self.watchURL(id))
    }

    static func watchURL(_ id: String) -> String { "https://www.youtube.com/watch?v=\(id)" }
}
