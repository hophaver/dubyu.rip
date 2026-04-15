import Foundation

enum SpotifyPlaylistError: LocalizedError {
    case http(Int, String?)
    case decoding
    case notPublicOrInvalid

    var errorDescription: String? {
        switch self {
        case .http(let code, let body):
            return "Spotify HTTP \(code): \(body ?? "")"
        case .decoding:
            return "Could not decode Spotify response."
        case .notPublicOrInvalid:
            return "This Spotify playlist is not available. It may be private or the link is invalid."
        }
    }
}

private struct SpotifyTokenResponse: Decodable {
    let access_token: String
    let expires_in: Int
}

private struct SpotifyPlaylistTracksPage: Decodable {
    let items: [SpotifyPlaylistItem]
    let next: String?
}

private struct SpotifyPlaylistItem: Decodable {
    let track: SpotifyTrackWrapper?
}

private struct SpotifyTrackWrapper: Decodable {
    let name: String?
    let artists: [SpotifyArtist]?
}

private struct SpotifyArtist: Decodable {
    let name: String
}

actor SpotifyPlaylistService {
    private var accessToken: String?
    private var tokenExpiry: Date?

    func fetchTracks(playlistId: String, credentials: SpotifyCredentials) async throws -> [Track] {
        let token = try await ensureToken(credentials: credentials)
        var url: URL? = URL(string: "https://api.spotify.com/v1/playlists/\(playlistId)/tracks?limit=100")
        var all: [Track] = []
        var index = 0

        while let u = url {
            var request = URLRequest(url: u)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw SpotifyPlaylistError.decoding
            }
            if http.statusCode == 403 || http.statusCode == 404 {
                throw SpotifyPlaylistError.notPublicOrInvalid
            }
            guard (200 ... 299).contains(http.statusCode) else {
                let body = String(data: data, encoding: .utf8)
                throw SpotifyPlaylistError.http(http.statusCode, body)
            }

            let page: SpotifyPlaylistTracksPage
            do {
                page = try JSONDecoder().decode(SpotifyPlaylistTracksPage.self, from: data)
            } catch {
                throw SpotifyPlaylistError.decoding
            }

            for item in page.items {
                guard let t = item.track, let name = t.name, !name.isEmpty else { continue }
                let artists = t.artists?.map(\.name).filter { !$0.isEmpty } ?? []
                let artistLine = artists.joined(separator: ", ")
                if artistLine.isEmpty { continue }
                index += 1
                let id = "\(playlistId)-\(index)-\(TrackKey.canonicalKey(artist: artistLine, title: name))"
                all.append(Track(id: id, title: name, artistName: artistLine, albumName: nil))
            }

            if let next = page.next, let nextURL = URL(string: next) {
                url = nextURL
            } else {
                url = nil
            }
        }

        return all
    }

    private func ensureToken(credentials: SpotifyCredentials) async throws -> String {
        if let t = accessToken, let exp = tokenExpiry, exp > Date().addingTimeInterval(60) {
            return t
        }

        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        let body = "grant_type=client_credentials"
        request.httpBody = body.data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let auth = "\(credentials.clientId):\(credentials.clientSecret)"
        let b64 = Data(auth.utf8).base64EncodedString()
        request.setValue("Basic \(b64)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8)
            throw SpotifyPlaylistError.http((response as? HTTPURLResponse)?.statusCode ?? -1, body)
        }

        let decoded: SpotifyTokenResponse
        do {
            decoded = try JSONDecoder().decode(SpotifyTokenResponse.self, from: data)
        } catch {
            throw SpotifyPlaylistError.decoding
        }

        accessToken = decoded.access_token
        tokenExpiry = Date().addingTimeInterval(TimeInterval(decoded.expires_in))
        return decoded.access_token
    }
}
