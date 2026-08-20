import Foundation

struct ParsedSpotifyPlaylist: Sendable {
    let playlistId: String
}

struct ParsedAppleMusicPlaylist: Sendable {
    let storefront: String
    let playlistId: String
}

enum PlaylistURLParserError: LocalizedError {
    case unsupportedURL
    case couldNotFindSpotifyPlaylistId
    case couldNotFindAppleMusicIds

    var errorDescription: String? {
        switch self {
        case .unsupportedURL:
            return "Unsupported URL. Paste an open.spotify.com or music.apple.com playlist link."
        case .couldNotFindSpotifyPlaylistId:
            return "Could not find a Spotify playlist id in the URL."
        case .couldNotFindAppleMusicIds:
            return "Could not find Apple Music storefront or playlist id in the URL."
        }
    }
}

enum PlaylistURLParser {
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
}
