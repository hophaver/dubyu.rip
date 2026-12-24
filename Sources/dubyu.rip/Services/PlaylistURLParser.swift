import Foundation

struct ParsedSpotifyPlaylist: Sendable {
    let playlistId: String
}

struct ParsedAppleMusicPlaylist: Sendable {
    let storefront: String
    let playlistId: String
}

struct ParsedWebLink: Sendable {
    let url: String
}

struct ParsedSoundCloudPlaylist: Sendable {
    let url: String
    let user: String?
    let setSlug: String?
}

enum PlaylistURLParserError: LocalizedError {
    case unsupportedURL
    case couldNotFindSpotifyPlaylistId
    case couldNotFindAppleMusicIds
    case couldNotFindSoundCloudId

    var errorDescription: String? {
        switch self {
        case .unsupportedURL:
            return "Unsupported URL. Paste an open.spotify.com, music.apple.com, soundcloud.com or YouTube link."
        case .couldNotFindSpotifyPlaylistId:
            return "Could not find a Spotify playlist id in the URL."
        case .couldNotFindAppleMusicIds:
            return "Could not find Apple Music storefront or playlist id in the URL."
        case .couldNotFindSoundCloudId:
            return "Could not find a valid SoundCloud playlist or track in the URL."
        }
    }
}

enum PlaylistURLParser {
    static func detectSource(_ raw: String) -> PlaylistSource? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if (try? parseSpotify(trimmed)) != nil {
            return .spotify
        }
        if (try? parseAppleMusic(trimmed)) != nil {
            return .appleMusic
        }
        if (try? parseSoundCloud(trimmed)) != nil {
            return .soundCloud
        }
        if (try? parseWebLink(trimmed)) != nil {
            return .web
        }
        return nil
    }

    /// Direct media links yt-dlp can resolve to tracks: YouTube, YouTube Music and Bandcamp.
    static func parseWebLink(_ raw: String) throws -> ParsedWebLink {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains("://") &&
            (trimmed.hasPrefix("youtube.com") || trimmed.hasPrefix("www.youtube.com") || trimmed.hasPrefix("music.youtube.com") || trimmed.hasPrefix("youtu.be")) {
            trimmed = "https://" + trimmed
        }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased() else {
            throw PlaylistURLParserError.unsupportedURL
        }
        let isYouTube = host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be"
        let isBandcamp = host == "bandcamp.com" || host.hasSuffix(".bandcamp.com")
        guard isYouTube || isBandcamp else {
            throw PlaylistURLParserError.unsupportedURL
        }
        // Require something resolvable: a watch/playlist query, a short id, or a bandcamp path.
        let path = url.path
        let query = url.query ?? ""
        if host == "youtu.be" {
            guard path.count > 1 else { throw PlaylistURLParserError.unsupportedURL }
        } else if isYouTube {
            guard query.contains("v=") || query.contains("list=") || path.hasPrefix("/playlist") || path.hasPrefix("/shorts/") else {
                throw PlaylistURLParserError.unsupportedURL
            }
        } else {
            guard path.count > 1 else { throw PlaylistURLParserError.unsupportedURL }
        }
        return ParsedWebLink(url: trimmed)
    }

    static func parseSpotify(_ raw: String) throws -> ParsedSpotifyPlaylist {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("spotify:") {
            if let range = trimmed.range(of: "playlist:") {
                let after = trimmed[range.upperBound...]
                let id = after.split(separator: "?").first?.split(separator: ":").first.map(String.init) ?? ""
                if !id.isEmpty { return ParsedSpotifyPlaylist(playlistId: id) }
            }
        }
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            throw PlaylistURLParserError.unsupportedURL
        }
        if host == "open.spotify.com" || host.hasSuffix(".spotify.com") {
            let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            if let idx = parts.firstIndex(of: "playlist"), idx + 1 < parts.count {
                let rawId = parts[idx + 1]
                let id = rawId.split(separator: "?").first.map(String.init) ?? rawId
                if !id.isEmpty { return ParsedSpotifyPlaylist(playlistId: id) }
            }
        }
        throw PlaylistURLParserError.couldNotFindSpotifyPlaylistId
    }

    static func parseAppleMusic(_ raw: String) throws -> ParsedAppleMusicPlaylist {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            throw PlaylistURLParserError.unsupportedURL
        }
        guard host == "music.apple.com" || (host.hasSuffix(".apple.com") && host.contains("music")) else {
            throw PlaylistURLParserError.unsupportedURL
        }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let playlistIdx = parts.firstIndex(of: "playlist"), playlistIdx + 1 < parts.count else {
            throw PlaylistURLParserError.couldNotFindAppleMusicIds
        }
        
        let storefront: String
        if playlistIdx > 0 {
            storefront = parts[playlistIdx - 1]
        } else {
            storefront = "us"
        }
        
        let remaining = Array(parts[(playlistIdx + 1)...])
        // Apple Music playlist IDs usually start with "pl." (or "pl.u-"), but if not, take the last path component
        let rawId: String
        if let plItem = remaining.first(where: { $0.hasPrefix("pl.") || $0.hasPrefix("pl.u-") }) {
            rawId = plItem
        } else if let last = remaining.last {
            rawId = last
        } else {
            throw PlaylistURLParserError.couldNotFindAppleMusicIds
        }
        
        let id = rawId.split(separator: "?").first.map(String.init) ?? rawId
        if id.isEmpty || storefront.isEmpty { throw PlaylistURLParserError.couldNotFindAppleMusicIds }
        return ParsedAppleMusicPlaylist(storefront: storefront.lowercased(), playlistId: id)
    }

    static func parseSoundCloud(_ raw: String) throws -> ParsedSoundCloudPlaylist {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains("://") && (trimmed.hasPrefix("soundcloud.com") || trimmed.hasPrefix("m.soundcloud.com") || trimmed.hasPrefix("on.soundcloud.com")) {
            trimmed = "https://" + trimmed
        }
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            throw PlaylistURLParserError.unsupportedURL
        }
        guard host == "soundcloud.com" || host == "m.soundcloud.com" || host == "on.soundcloud.com" || host == "soundcloud.app.goo.gl" || host.hasSuffix(".soundcloud.com") else {
            throw PlaylistURLParserError.unsupportedURL
        }

        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        if parts.isEmpty && host != "on.soundcloud.com" && host != "soundcloud.app.goo.gl" {
            throw PlaylistURLParserError.couldNotFindSoundCloudId
        }

        var user: String? = nil
        var setSlug: String? = nil

        if let setIdx = parts.firstIndex(of: "sets"), setIdx + 1 < parts.count {
            if setIdx > 0 {
                user = parts[setIdx - 1]
            }
            setSlug = parts[setIdx + 1].split(separator: "?").first.map(String.init)
        } else if parts.count >= 2 {
            user = parts[0]
            setSlug = parts[1].split(separator: "?").first.map(String.init)
        } else if parts.count == 1 {
            user = parts[0]
        }

        return ParsedSoundCloudPlaylist(url: trimmed, user: user, setSlug: setSlug)
    }
}

