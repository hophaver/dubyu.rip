import Foundation

/// What the single input box currently holds.
enum InputKind: Equatable, Sendable {
    case empty
    /// Spotify / Apple Music / SoundCloud playlist handled by the dedicated services.
    case playlist(PlaylistSource)
    /// Any other link: DJ set / mix / single track / generic playlist, resolved via yt-dlp.
    case link(String)
    /// Pasted tracklist text.
    case tracklist
    case invalid

    var label: String {
        switch self {
        case .empty: return ""
        case .playlist(let s): return s.title
        case .link: return "DJ set / link"
        case .tracklist: return "Tracklist"
        case .invalid: return "Unsupported"
        }
    }

    var systemImage: String {
        switch self {
        case .empty: return "link"
        case .playlist(let s): return s.systemImage
        case .link: return "dot.radiowaves.left.and.right"
        case .tracklist: return "list.bullet"
        case .invalid: return "exclamationmark.circle"
        }
    }
}

enum InputClassifier {
    static func classify(_ raw: String) -> InputKind {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        let lines = trimmed.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if lines.count >= 2 { return .tracklist }

        if let url = normalizedURL(trimmed) {
            if let source = PlaylistURLParser.detectSource(url) {
                if source == .soundCloud, isSoundCloudSingleTrack(url) { return .link(url) }
                return .playlist(source)
            }
            return .link(url)
        }
        if trimmed.hasPrefix("spotify:"), PlaylistURLParser.detectSource(trimmed) == .spotify {
            return .playlist(.spotify)
        }
        // A single "Artist - Title" line is a one-track tracklist.
        if !TracklistParser.split(TracklistParser.clean(trimmed)).artist.isEmpty { return .tracklist }
        return .invalid
    }

    /// Accepts "https://…" and bare "youtube.com/…" style links.
    static func normalizedURL(_ s: String) -> String? {
        guard !s.contains(" ") else { return nil }
        var candidate = s
        if !candidate.contains("://") {
            guard candidate.range(of: #"^[A-Za-z0-9.-]+\.[A-Za-z]{2,}(/|$)"#, options: .regularExpression) != nil else { return nil }
            candidate = "https://" + candidate
        }
        guard let url = URL(string: candidate), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, host.contains(".") else { return nil }
        return candidate
    }

    /// soundcloud.com/<user>/<track>: a single upload (often a DJ mix), not a set.
    static func isSoundCloudSingleTrack(_ url: String) -> Bool {
        guard let u = URL(string: url), let host = u.host?.lowercased(),
              host == "soundcloud.com" || host == "m.soundcloud.com" || host == "www.soundcloud.com" else { return false }
        let parts = u.pathComponents.filter { $0 != "/" }
        let reserved: Set<String> = ["sets", "likes", "tracks", "reposts", "albums", "popular-tracks", "toptracks", "spotlight"]
        return parts.count == 2 && !reserved.contains(parts[1].lowercased())
    }
}
