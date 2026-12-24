import Foundation

enum AppleMusicPlaylistError: LocalizedError {
    case http(Int, String?)
    case decoding
    case notAvailable

    var errorDescription: String? {
        switch self {
        case .http(let code, let body):
            return "Apple Music HTTP \(code): \(body ?? "")"
        case .decoding:
            return "Could not decode Apple Music response."
        case .notAvailable:
            return "This Apple Music playlist is not available in the catalog (check the link or storefront)."
        }
    }
}

private struct AppleMusicTracksPage: Decodable {
    let data: [AppleMusicTrackResource]
    let next: String?
}

private struct AppleMusicTrackResource: Decodable {
    let id: String
    let type: String
    let attributes: AppleMusicTrackAttributes?
}

private struct AppleMusicArtwork: Decodable {
    let url: String?

    func resolvedURL(size: Int) -> String? {
        guard let url else { return nil }
        return url
            .replacingOccurrences(of: "{w}", with: "\(size)")
            .replacingOccurrences(of: "{h}", with: "\(size)")
    }
}

private struct AppleMusicTrackAttributes: Decodable {
    let name: String
    let artistName: String
    let albumName: String?
    let durationInMillis: Int?
    let artwork: AppleMusicArtwork?
}

private struct AppleMusicPlaylistResponse: Decodable {
    struct Resource: Decodable {
        struct Attributes: Decodable {
            let name: String?
            let curatorName: String?
            let artwork: AppleMusicArtwork?
        }
        let attributes: Attributes?
    }
    let data: [Resource]
}

actor AppleMusicPlaylistService {
    func fetchTracks(storefront: String, playlistId: String, developerToken: String) async throws -> [Track] {
        try await fetchPlaylist(storefront: storefront, playlistId: playlistId, developerToken: developerToken).tracks
    }

    /// Cheap check used by Settings: Apple's `/v1/test` endpoint accepts any valid developer token.
    func testToken(_ developerToken: String) async throws {
        guard let url = URL(string: "https://api.music.apple.com/v1/test") else { throw AppleMusicPlaylistError.decoding }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(developerToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AppleMusicPlaylistError.decoding }
        guard (200 ... 299).contains(http.statusCode) else {
            throw AppleMusicPlaylistError.http(http.statusCode, String(data: data, encoding: .utf8))
        }
    }

    private func fetchInfo(storefront: String, playlistId: String, developerToken: String) async -> PlaylistInfo {
        var info = PlaylistInfo(name: "", artworkURL: nil, owner: nil)
        guard let url = URL(string: "https://api.music.apple.com/v1/catalog/\(storefront)/playlists/\(playlistId)") else { return info }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(developerToken)", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(AppleMusicPlaylistResponse.self, from: data),
              let attrs = decoded.data.first?.attributes else { return info }
        info.name = attrs.name ?? ""
        info.owner = attrs.curatorName
        info.artworkURL = attrs.artwork?.resolvedURL(size: 400)
        return info
    }

    func fetchPlaylist(storefront: String, playlistId: String, developerToken: String) async throws -> LoadedPlaylist {
        var info = await fetchInfo(storefront: storefront, playlistId: playlistId, developerToken: developerToken)
        if info.name.isEmpty { info.name = "Apple Music Playlist" }
        let base = "https://api.music.apple.com/v1/catalog/\(storefront)/playlists/\(playlistId)/tracks"
        guard var components = URLComponents(string: base) else {
            throw AppleMusicPlaylistError.decoding
        }
        components.queryItems = [URLQueryItem(name: "limit", value: "100")]
        guard let firstURL = components.url else {
            throw AppleMusicPlaylistError.decoding
        }

        var url: URL? = firstURL
        var all: [Track] = []

        while let u = url {
            var request = URLRequest(url: u)
            request.setValue("Bearer \(developerToken)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw AppleMusicPlaylistError.decoding
            }
            if http.statusCode == 403 || http.statusCode == 404 {
                throw AppleMusicPlaylistError.notAvailable
            }
            guard (200 ... 299).contains(http.statusCode) else {
                let body = String(data: data, encoding: .utf8)
                throw AppleMusicPlaylistError.http(http.statusCode, body)
            }

            let page: AppleMusicTracksPage
            do {
                page = try JSONDecoder().decode(AppleMusicTracksPage.self, from: data)
            } catch {
                throw AppleMusicPlaylistError.decoding
            }

            for item in page.data {
                guard item.type == "songs", let a = item.attributes else { continue }
                let title = a.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let artist = a.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
                if title.isEmpty || artist.isEmpty { continue }
                let id = "\(playlistId)-\(item.id)"
                all.append(Track(
                    id: id,
                    title: title,
                    artistName: artist,
                    albumName: a.albumName,
                    durationSeconds: a.durationInMillis.map { Double($0) / 1000.0 },
                    artworkURL: a.artwork?.resolvedURL(size: 120)
                ))
            }

            if let next = page.next {
                if next.hasPrefix("http") {
                    url = URL(string: next)
                } else {
                    url = URL(string: "https://api.music.apple.com\(next)")
                }
            } else {
                url = nil
            }
        }

        return LoadedPlaylist(info: info, tracks: all)
    }
}
