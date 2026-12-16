import Foundation

struct DJSetInfo: Equatable, Sendable {
    enum TracklistOrigin: String, Sendable {
        case chapters = "Chapters"
        case description = "Description"
        case manual = "Manual"
    }

    let url: String
    let title: String
    let uploader: String
    let duration: Double?
    let description: String
    var origin: TracklistOrigin
}

enum LinkLoadResult: Sendable {
    /// A mix with a tracklist (possibly empty → manual entry).
    case set(DJSetInfo, [TracklistEntry])
    /// A playlist or a single track; rows already point at their source URLs.
    case tracks(title: String, [Track])
}

/// Reads a link's metadata with `yt-dlp -J` and derives a tracklist:
/// chapters → timestamped description lines → manual (prefilled with the description).
enum DJSetService {
    /// Uploads shorter than this with no tracklist are treated as a single track.
    static let singleTrackMaxDuration: Double = 15 * 60

    static func load(url: String, downloader: YtDlpDownloader) async throws -> LinkLoadResult {
        var json = try await downloader.fetchMetadata(url: url)
        // Some URLs (e.g. YouTube watch?v=…&list=…) are handled by --no-playlist; real playlists return entries.
        if let entries = json["entries"] as? [[String: Any]] {
            if entries.count == 1, let only = entries.first {
                json = only
            } else {
                return .tracks(title: (json["title"] as? String) ?? "Playlist", tracks(fromEntries: entries))
            }
        }
        return interpret(json: json, url: url)
    }

    /// Pure: turns `-J` JSON into a result (unit-tested).
    static func interpret(json: [String: Any], url: String) -> LinkLoadResult {
        let title = ((json["title"] as? String) ?? "Untitled set").trimmingCharacters(in: .whitespacesAndNewlines)
        let uploader = ((json["artist"] as? String) ?? (json["uploader"] as? String) ?? (json["channel"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let duration = (json["duration"] as? Double) ?? (json["duration"] as? Int).map(Double.init)
        let description = (json["description"] as? String) ?? ""
        let pageURL = (json["webpage_url"] as? String) ?? url

        let chapters: [(start: Double, title: String)] = ((json["chapters"] as? [[String: Any]]) ?? []).compactMap { ch in
            guard let t = ch["title"] as? String else { return nil }
            let start = (ch["start_time"] as? Double) ?? (ch["start_time"] as? Int).map(Double.init) ?? 0
            return (start, t)
        }

        var info = DJSetInfo(url: pageURL, title: title, uploader: uploader, duration: duration, description: description, origin: .manual)

        // Short uploads only count as sets when their entries look like "Artist - Title".
        let isShort = duration.map { $0 < singleTrackMaxDuration } ?? false
        func accept(_ entries: [TracklistEntry]) -> Bool {
            guard entries.count >= 2 else { return false }
            return !isShort || entries.filter { !$0.artist.isEmpty }.count * 2 >= entries.count
        }

        let fromChapters = TracklistParser.entries(fromChapters: chapters)
        if accept(fromChapters) {
            info.origin = .chapters
            return .set(info, fromChapters)
        }
        let fromDescription = TracklistParser.entries(fromDescription: description)
        if accept(fromDescription) {
            info.origin = .description
            return .set(info, fromDescription)
        }
        if let d = duration, d < singleTrackMaxDuration {
            var parts = TracklistParser.split(title)
            if parts.artist.isEmpty { parts.artist = uploader }
            let id = (json["id"] as? String) ?? pageURL
            return .tracks(title: title, [Track(id: "link-\(id)", title: parts.title, artistName: parts.artist, albumName: nil, sourceURL: pageURL)])
        }
        return .set(info, [])
    }

    static func tracks(fromEntries entries: [[String: Any]]) -> [Track] {
        entries.enumerated().compactMap { idx, e in
            guard let rawTitle = (e["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !rawTitle.isEmpty else { return nil }
            var parts = TracklistParser.split(rawTitle)
            if parts.artist.isEmpty {
                parts.artist = ((e["artist"] as? String) ?? (e["uploader"] as? String) ?? (e["channel"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let url = (e["webpage_url"] as? String) ?? (e["url"] as? String)
            let rawId = (e["id"] as? String) ?? "\(idx)"
            return Track(id: "pl-\(idx)-\(rawId)", title: parts.title, artistName: parts.artist, albumName: nil, sourceURL: url)
        }
    }

    static func tracks(from entries: [TracklistEntry], idPrefix: String) -> [Track] {
        entries.enumerated().map { idx, e in
            Track(
                id: "\(idPrefix)-\(idx)-\(TrackKey.canonicalKey(artist: e.artist, title: e.title))",
                title: e.title,
                artistName: e.artist,
                albumName: nil,
                sourceURL: nil,
                timestamp: e.timestamp
            )
        }
    }
}
