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

// MARK: - Official API Models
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

// MARK: - Embed Next Data Models
private struct SpotifyEmbedNextData: Decodable {
    struct Props: Decodable {
        struct PageProps: Decodable {
            struct State: Decodable {
                struct Data: Decodable {
                    struct Entity: Decodable {
                        let trackList: [EmbedTrack]?
                    }
                    let entity: Entity?
                }
                let data: Data?
            }
            let state: State?
        }
        let pageProps: PageProps?
    }
    let props: Props?
}

private struct EmbedTrack: Decodable {
    let title: String?
    let subtitle: String?
}

actor SpotifyPlaylistService {
    private var accessToken: String?
    private var tokenExpiry: Date?

    func fetchTracks(playlistId: String, credentials: SpotifyCredentials?) async throws -> [Track] {
        // 1. If credentials provided, try official Spotify Web API first
        if let creds = credentials, !creds.clientId.isEmpty, !creds.clientSecret.isEmpty {
            if let apiTracks = try? await fetchTracksViaAPI(playlistId: playlistId, credentials: creds), !apiTracks.isEmpty {
                return apiTracks
            }
        }

        // 2. Fallback to Spotify Public Embed JSON
        if let embedTracks = try? await fetchTracksViaEmbed(playlistId: playlistId), !embedTracks.isEmpty {
            return embedTracks
        }

        // 3. Fallback to Spotify Web Page Base64 JSON
        if let webTracks = try? await fetchTracksViaWebPage(playlistId: playlistId), !webTracks.isEmpty {
            return webTracks
        }

        throw SpotifyPlaylistError.notPublicOrInvalid
    }

    // MARK: - Strategy 1: Web API

    private func fetchTracksViaAPI(playlistId: String, credentials: SpotifyCredentials) async throws -> [Track] {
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

    // MARK: - Strategy 2: Embed Page Parser

    private func fetchTracksViaEmbed(playlistId: String) async throws -> [Track] {
        guard let url = URL(string: "https://open.spotify.com/embed/playlist/\(playlistId)") else {
            throw SpotifyPlaylistError.notPublicOrInvalid
        }

        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw SpotifyPlaylistError.notPublicOrInvalid
        }

        guard let jsonRange = html.range(of: "id=\"__NEXT_DATA__\" type=\"application/json\">") else {
            throw SpotifyPlaylistError.decoding
        }

        let afterTag = html[jsonRange.upperBound...]
        guard let closingRange = afterTag.range(of: "</script>") else {
            throw SpotifyPlaylistError.decoding
        }

        let jsonString = String(afterTag[..<closingRange.lowerBound])
        guard let jsonData = jsonString.data(using: .utf8) else {
            throw SpotifyPlaylistError.decoding
        }

        let decoded = try JSONDecoder().decode(SpotifyEmbedNextData.self, from: jsonData)
        guard let rawTracks = decoded.props?.pageProps?.state?.data?.entity?.trackList, !rawTracks.isEmpty else {
            throw SpotifyPlaylistError.notPublicOrInvalid
        }

        var all: [Track] = []
        var index = 0
        for item in rawTracks {
            guard let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
                  let artist = item.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines), !artist.isEmpty else {
                continue
            }
            index += 1
            let id = "\(playlistId)-\(index)-\(TrackKey.canonicalKey(artist: artist, title: title))"
            all.append(Track(id: id, title: title, artistName: artist, albumName: nil))
        }

        return all
    }

    // MARK: - Strategy 3: Web Page Base64 Parser

    private func fetchTracksViaWebPage(playlistId: String) async throws -> [Track] {
        guard let url = URL(string: "https://open.spotify.com/playlist/\(playlistId)") else {
            throw SpotifyPlaylistError.notPublicOrInvalid
        }

        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw SpotifyPlaylistError.notPublicOrInvalid
        }

        let pattern = #"<script[^>]*>([^<]+)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            throw SpotifyPlaylistError.decoding
        }

        let nsString = html as NSString
        let matches = regex.matches(in: html, options: [], range: NSRange(location: 0, length: nsString.length))

        for match in matches {
            guard match.numberOfRanges > 1 else { continue }
            let scriptContent = nsString.substring(with: match.range(at: 1))
            guard let decodedData = Data(base64Encoded: scriptContent) else { continue }

            guard let jsonObject = try? JSONSerialization.jsonObject(with: decodedData) as? [String: Any],
                  let entities = jsonObject["entities"] as? [String: Any],
                  let items = entities["items"] as? [String: Any] else {
                continue
            }

            for (_, playlistVal) in items {
                guard let playlistDict = playlistVal as? [String: Any],
                      let content = playlistDict["content"] as? [String: Any],
                      let contentItems = content["items"] as? [[String: Any]] else {
                    continue
                }

                var all: [Track] = []
                var index = 0
                for itemWrapper in contentItems {
                    guard let itemV2 = itemWrapper["itemV2"] as? [String: Any],
                          let trackData = itemV2["data"] as? [String: Any],
                          let title = trackData["name"] as? String, !title.isEmpty,
                          let artistsDict = trackData["artists"] as? [String: Any],
                          let artistItems = artistsDict["items"] as? [[String: Any]] else {
                        continue
                    }

                    let artists = artistItems.compactMap { artistItem -> String? in
                        let profile = artistItem["profile"] as? [String: Any]
                        return profile?["name"] as? String
                    }.filter { !$0.isEmpty }

                    let artistLine = artists.joined(separator: ", ")
                    guard !artistLine.isEmpty else { continue }

                    index += 1
                    let id = "\(playlistId)-\(index)-\(TrackKey.canonicalKey(artist: artistLine, title: title))"
                    all.append(Track(id: id, title: title, artistName: artistLine, albumName: nil))
                }

                if !all.isEmpty {
                    return all
                }
            }
        }

        throw SpotifyPlaylistError.notPublicOrInvalid
    }

    // MARK: - Catalogue search

    func searchTracks(query: String, market: String?, credentials: SpotifyCredentials) async throws -> [SpotifyCatalogueTrack] {
        let token = try await ensureToken(credentials: credentials)
        guard let url = SpotifyCatalogue.searchURL(query: query, market: market) else { throw SpotifyPlaylistError.decoding }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        var (data, response) = try await URLSession.shared.data(for: request)
        // Large queues can hit the rate limit: wait once if Spotify asks for a short pause.
        if let http = response as? HTTPURLResponse, http.statusCode == 429,
           let wait = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init), wait <= 10 {
            try await Task.sleep(nanoseconds: UInt64(max(wait, 1) * 1_000_000_000))
            (data, response) = try await URLSession.shared.data(for: request)
        }
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            throw SpotifyPlaylistError.http((response as? HTTPURLResponse)?.statusCode ?? -1, String(data: data, encoding: .utf8))
        }
        return try SpotifyCatalogue.parseSearch(data)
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
