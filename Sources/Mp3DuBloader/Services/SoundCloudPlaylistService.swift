import Foundation

enum SoundCloudPlaylistError: LocalizedError {
    case processError(String)
    case decoding
    case notPublicOrInvalid

    var errorDescription: String? {
        switch self {
        case .processError(let msg):
            return "SoundCloud extraction error: \(msg)"
        case .decoding:
            return "Could not decode SoundCloud response."
        case .notPublicOrInvalid:
            return "This SoundCloud playlist or track is not available. It may be private or the link is invalid."
        }
    }
}

actor SoundCloudPlaylistService {
    func fetchTracks(url: String) async throws -> [Track] {
        // 1. Try yt-dlp JSON extraction first (most comprehensive, resolves all playlist entries)
        if let ytDlpTracks = try? await fetchTracksViaYtDlp(url: url), !ytDlpTracks.isEmpty {
            return ytDlpTracks
        }

        // 2. Fallback to HTML hydration data
        if let hydrationTracks = try? await fetchTracksViaHydration(url: url), !hydrationTracks.isEmpty {
            return hydrationTracks
        }

        throw SoundCloudPlaylistError.notPublicOrInvalid
    }

    // MARK: - Strategy 1: yt-dlp Metadata Extraction

    private func fetchTracksViaYtDlp(url: String) async throws -> [Track] {
        guard let ytDlp = ToolLocator.ytDlpExecutableURL() else {
            throw SoundCloudPlaylistError.processError("yt-dlp binary not found.")
        }

        let process = Process()
        let pipe = Pipe()
        let errPipe = Pipe()
        process.executableURL = ytDlp
        process.arguments = [
            "--dump-single-json",
            "--no-warnings",
            url
        ]
        process.standardOutput = pipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        try process.run()
        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errMsg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !errMsg.isEmpty {
                throw SoundCloudPlaylistError.processError(errMsg)
            }
            throw SoundCloudPlaylistError.decoding
        }

        let playlistTitle = json["title"] as? String ?? "soundcloud"
        var tracks: [Track] = []

        // If it's a playlist or album with entries
        if let entries = json["entries"] as? [[String: Any]], !entries.isEmpty {
            for (idx, entry) in entries.enumerated() {
                guard var title = entry["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }
                title = title.trimmingCharacters(in: .whitespacesAndNewlines)

                var artist = (entry["artist"] as? String)
                    ?? (entry["uploader"] as? String)
                    ?? (entry["creator"] as? String)
                    ?? (entry["channel"] as? String)
                    ?? ""
                artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)

                // If artist is missing or generic, try splitting "Artist - Title"
                if artist.isEmpty && title.contains(" - ") {
                    let parts = title.components(separatedBy: " - ")
                    if parts.count >= 2 {
                        artist = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                        title = parts[1...].joined(separator: " - ").trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }

                let album = (entry["album"] as? String) ?? (entry["release_title"] as? String)
                let trackURL = (entry["webpage_url"] as? String) ?? (entry["url"] as? String)

                let rawId = (entry["id"] as? String) ?? (entry["id"] as? Int).map(String.init) ?? "\(idx + 1)"
                let id = "sc-\(rawId)-\(idx + 1)-\(TrackKey.canonicalKey(artist: artist, title: title))"

                tracks.append(Track(
                    id: id,
                    title: title,
                    artistName: artist.isEmpty ? playlistTitle : artist,
                    albumName: album,
                    sourceURL: trackURL
                ))
            }
        } else {
            // Single track item
            guard var title = json["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw SoundCloudPlaylistError.notPublicOrInvalid
            }
            title = title.trimmingCharacters(in: .whitespacesAndNewlines)

            var artist = (json["artist"] as? String)
                ?? (json["uploader"] as? String)
                ?? (json["creator"] as? String)
                ?? (json["channel"] as? String)
                ?? ""
            artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)

            if artist.isEmpty && title.contains(" - ") {
                let parts = title.components(separatedBy: " - ")
                if parts.count >= 2 {
                    artist = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    title = parts[1...].joined(separator: " - ").trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }

            let album = (json["album"] as? String) ?? (json["release_title"] as? String)
            let trackURL = (json["webpage_url"] as? String) ?? url
            let rawId = (json["id"] as? String) ?? (json["id"] as? Int).map(String.init) ?? "1"
            let id = "sc-\(rawId)-1-\(TrackKey.canonicalKey(artist: artist, title: title))"

            tracks.append(Track(
                id: id,
                title: title,
                artistName: artist.isEmpty ? "SoundCloud Artist" : artist,
                albumName: album,
                sourceURL: trackURL
            ))
        }

        return tracks
    }

    // MARK: - Strategy 2: Web Page Hydration Parser

    private func fetchTracksViaHydration(url: String) async throws -> [Track] {
        guard let requestURL = URL(string: url) else {
            throw SoundCloudPlaylistError.notPublicOrInvalid
        }

        var request = URLRequest(url: requestURL)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw SoundCloudPlaylistError.notPublicOrInvalid
        }

        let pattern = #"window\.__sc_hydration\s*=\s*(\[.*?\]);\s*</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            throw SoundCloudPlaylistError.decoding
        }

        let nsString = html as NSString
        guard let match = regex.firstMatch(in: html, options: [], range: NSRange(location: 0, length: nsString.length)),
              match.numberOfRanges > 1 else {
            throw SoundCloudPlaylistError.decoding
        }

        let jsonString = nsString.substring(with: match.range(at: 1))
        guard let jsonData = jsonString.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: jsonData) as? [[String: Any]] else {
            throw SoundCloudPlaylistError.decoding
        }

        for item in array {
            let hydratable = item["hydratable"] as? String
            guard hydratable == "playlist" || hydratable == "sound",
                  let entityData = item["data"] as? [String: Any] else {
                continue
            }

            if hydratable == "playlist", let rawTracks = entityData["tracks"] as? [[String: Any]] {
                var tracks: [Track] = []
                for (idx, t) in rawTracks.enumerated() {
                    guard let title = t["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        continue
                    }
                    let userDict = t["user"] as? [String: Any]
                    let username = userDict?["username"] as? String ?? ""
                    let permalinkURL = t["permalink_url"] as? String
                    let rawId = (t["id"] as? Int).map(String.init) ?? "\(idx + 1)"
                    let id = "sc-\(rawId)-\(idx + 1)-\(TrackKey.canonicalKey(artist: username, title: title))"

                    tracks.append(Track(
                        id: id,
                        title: title,
                        artistName: username,
                        albumName: entityData["title"] as? String,
                        sourceURL: permalinkURL
                    ))
                }
                if !tracks.isEmpty { return tracks }
            } else if hydratable == "sound" {
                guard let title = entityData["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }
                let userDict = entityData["user"] as? [String: Any]
                let username = userDict?["username"] as? String ?? "SoundCloud Artist"
                let permalinkURL = entityData["permalink_url"] as? String ?? url
                let rawId = (entityData["id"] as? Int).map(String.init) ?? "1"
                let id = "sc-\(rawId)-1-\(TrackKey.canonicalKey(artist: username, title: title))"

                return [Track(
                    id: id,
                    title: title,
                    artistName: username,
                    albumName: nil,
                    sourceURL: permalinkURL
                )]
            }
        }

        throw SoundCloudPlaylistError.notPublicOrInvalid
    }
}
