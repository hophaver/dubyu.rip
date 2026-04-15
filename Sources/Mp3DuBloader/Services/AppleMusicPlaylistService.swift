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

private struct AppleMusicTrackAttributes: Decodable {
    let name: String
    let artistName: String
    let albumName: String?
    let durationInMillis: Int?
}

actor AppleMusicPlaylistService {
    func fetchTracks(storefront: String, playlistId: String, developerToken: String) async throws -> [Track] {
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
                all.append(Track(id: id, title: title, artistName: artist, albumName: a.albumName))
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

        return all
    }
}
