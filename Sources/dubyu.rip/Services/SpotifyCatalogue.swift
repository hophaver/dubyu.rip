import Foundation

/// A track in Spotify's normal catalogue.
struct SpotifyCatalogueTrack: Equatable, Sendable {
    let id: String
    let name: String
    let artists: [String]
    let album: String?

    var displayName: String { "\(artists.joined(separator: ", ")) - \(name)" }
    var appURL: URL? { URL(string: "spotify:track:\(id)") }
    var webURL: URL? { URL(string: "https://open.spotify.com/track/\(id)") }
}

/// A file the user asked to add to Spotify.
struct SpotifyImportItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let artist: String
    let fileURL: URL

    var displayName: String {
        let parts = [artist, title].filter { !$0.isEmpty }
        return parts.isEmpty ? fileURL.lastPathComponent : parts.joined(separator: " - ")
    }
}

struct SpotifyMatch: Identifiable, Equatable, Sendable {
    let item: SpotifyImportItem
    let track: SpotifyCatalogueTrack
    var id: String { item.id }
}

// MARK: - Search request and response

enum SpotifyCatalogue {
    /// Spotify lowered the maximum from 50 to 10 in February 2026.
    static let searchLimit = 10
    static let maxQueryLength = 250

    static func query(artist: String, title: String) -> String {
        // ":" and quotes are search syntax ("track:…"), so keep them out of the free text.
        let text = "\(SpotifyMatcher.cleanArtist(artist)) \(SpotifyMatcher.parseTitle(title).title)"
        let words = text
            .components(separatedBy: CharacterSet(charactersIn: ":\"").union(.whitespacesAndNewlines))
            .filter { !$0.isEmpty }
        return String(words.joined(separator: " ").prefix(maxQueryLength))
    }

    static func searchURL(query: String, market: String?) -> URL? {
        var components = URLComponents(string: "https://api.spotify.com/v1/search")
        var items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "type", value: "track"),
            URLQueryItem(name: "limit", value: String(searchLimit)),
        ]
        if let market { items.append(URLQueryItem(name: "market", value: market)) }
        components?.queryItems = items
        return components?.url
    }

    /// Two-letter country code, or nil for regions Spotify would reject (such as "001").
    static func market(for region: String?) -> String? {
        guard let region, region.count == 2, region.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        return region.uppercased()
    }

    private struct Response: Decodable {
        struct Page: Decodable { let items: [Item?] }
        struct Item: Decodable {
            struct Artist: Decodable { let name: String? }
            struct Album: Decodable { let name: String? }
            let id: String?
            let name: String?
            let artists: [Artist]?
            let album: Album?
            let is_playable: Bool?
        }
        let tracks: Page
    }

    static func parseSearch(_ data: Data) throws -> [SpotifyCatalogueTrack] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        return response.tracks.items.compactMap { item -> SpotifyCatalogueTrack? in
            guard let item, item.is_playable != false,
                  let id = item.id, !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
                  let name = item.name, !name.isEmpty else { return nil }
            let artists = (item.artists ?? []).compactMap(\.name).filter { !$0.isEmpty }
            guard !artists.isEmpty else { return nil }
            return SpotifyCatalogueTrack(id: id, name: name, artists: artists, album: item.album?.name)
        }
    }
}

// MARK: - Matching

/// Strict artist + title comparison. Whatever is left in a title after removing featured artists and
/// video labels must be identical, so any version marker (remix, live, edit, sped up…) on one side
/// only is a mismatch without needing a list of markers.
enum SpotifyMatcher {
    struct ParsedTitle: Equatable {
        let title: String
        let features: [String]
    }

    private static let bracketedFeature = #"[\(\[]\s*(?:feat\.?|ft\.?|featuring|with)\s+([^\)\]]+)[\)\]]"#
    private static let plainFeature = #"\s+(?:feat\.?|ft\.?|featuring)\s+(.+?)(?=\s+-\s|\s*[\(\[\)\]]|$)"#
    private static let videoLabel =
        #"[\(\[]\s*(?:official(?:\s+(?:music|lyrics?|hd|4k))?(?:\s+(?:video|audio|visuali[sz]er))?|lyrics?(?:\s+video)?|audio|visuali[sz]er|hd|hq|4k)\s*[\)\]]"#

    private static let connectors: Set<String> = ["|", "x", "vs", "versus", "with", "feat", "ft", "featuring"]

    /// A plainly titled track on such an album is probably not the original recording.
    private static let versionWords: Set<String> = [
        "live", "unplugged", "acoustic", "remix", "remixes", "remixed", "edit", "edits", "mixed", "bootleg",
        "sped", "slowed", "reverb", "nightcore", "karaoke", "instrumental", "instrumentals", "tribute", "cover", "covers",
    ]

    static func parseTitle(_ raw: String) -> ParsedTitle {
        var features: [String] = []
        var rest = extract(bracketedFeature, from: raw, into: &features)
        rest = extract(plainFeature, from: rest, into: &features)
        rest = rest.replacingOccurrences(of: videoLabel, with: " ", options: [.regularExpression, .caseInsensitive])
        return ParsedTitle(title: rest.trimmingCharacters(in: .whitespacesAndNewlines), features: features)
    }

    /// Drops the " - Topic" suffix of YouTube's auto-generated artist channels.
    static func cleanArtist(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"\s+-\s+topic\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
    }

    static func isMatch(artist: String, title: String, candidate: SpotifyCatalogueTrack) -> Bool {
        matchQuality(artist: artist, title: title, candidate: candidate) != nil
    }

    /// The best match, preferring one whose artists are all credited locally too.
    static func bestMatch(artist: String, title: String, in candidates: [SpotifyCatalogueTrack]) -> SpotifyCatalogueTrack? {
        let matches = candidates.compactMap { candidate in
            matchQuality(artist: artist, title: title, candidate: candidate).map { (track: candidate, exact: $0) }
        }
        return (matches.first(where: { $0.exact }) ?? matches.first)?.track
    }

    /// nil: no match. true: same artists on both sides. false: Spotify's title names extra featured artists.
    private static func matchQuality(artist: String, title: String, candidate: SpotifyCatalogueTrack) -> Bool? {
        let local = parseTitle(title)
        let remote = parseTitle(candidate.name)
        let localTitle = tokens(local.title)
        guard !localTitle.isEmpty, localTitle == tokens(remote.title) else { return nil }

        let names = candidate.artists.map(tokens)
        guard let mainArtist = names.first, names.allSatisfy({ !$0.isEmpty }) else { return nil }
        let localCredits = credits(in: [cleanArtist(artist)] + local.features, names: names)
        let remoteFeatures = credits(in: remote.features, names: names)
        guard localCredits.complete, remoteFeatures.complete, localCredits.found.contains(mainArtist),
              names.allSatisfy({ localCredits.found.contains($0) || remoteFeatures.found.contains($0) }) else { return nil }

        let albumVersion = Set(tokens(candidate.album ?? "")).intersection(versionWords)
        guard albumVersion.isSubset(of: localTitle) else { return nil }
        return names.allSatisfy { localCredits.found.contains($0) }
    }

    /// Finds whole artist names in the credit texts. Avoids splitting on "&" or ",", which would break
    /// names such as "Simon & Garfunkel". `complete` is false when an unknown name is left over.
    private static func credits(in texts: [String], names: [[String]]) -> (found: Set<[String]>, complete: Bool) {
        var remaining: [String] = []
        for text in texts { remaining += tokens(text) + ["|"] }
        var found = Set<[String]>()
        for name in names.sorted(by: { $0.count > $1.count }) {
            while let start = firstIndex(of: name, in: remaining) {
                remaining.replaceSubrange(start..<(start + name.count), with: ["|"])
                found.insert(name)
            }
        }
        return (found, remaining.allSatisfy { connectors.contains($0) })
    }

    private static func firstIndex(of name: [String], in words: [String]) -> Int? {
        guard !name.isEmpty, words.count >= name.count else { return nil }
        return (0...(words.count - name.count)).first { Array(words[$0..<($0 + name.count)]) == name }
    }

    /// Normalized words. "and" is dropped because "&" already normalizes to a space.
    private static func tokens(_ s: String) -> [String] {
        TrackKey.normalize(s).components(separatedBy: " ").filter { !$0.isEmpty && $0 != "and" }
    }

    private static func extract(_ pattern: String, from text: String, into features: inout [String]) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        for match in regex.matches(in: text, options: [], range: range) {
            features.append(ns.substring(with: match.range(at: 1)))
        }
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
    }
}

// MARK: - Checking a batch

struct SpotifyCheckResult: Equatable, Sendable {
    var matches: [SpotifyMatch] = []
    var unchecked = 0
}

enum SpotifyCatalogueCheck {
    /// Looks up every item. Never throws: items that could not be checked are only counted.
    /// Stops after two failures in a row (offline, bad credentials, rate limit).
    static func run(
        items: [SpotifyImportItem],
        search: @Sendable (_ query: String) async throws -> [SpotifyCatalogueTrack],
        onProgress: @Sendable (Int) -> Void
    ) async -> SpotifyCheckResult {
        var result = SpotifyCheckResult()
        var failuresInARow = 0
        for (index, item) in items.enumerated() {
            if Task.isCancelled || failuresInARow == 2 {
                result.unchecked += items.count - index
                break
            }
            onProgress(index)
            // Without both an artist and a title nothing can match strictly.
            guard !item.artist.isEmpty, !item.title.isEmpty else { continue }
            do {
                let found = try await search(SpotifyCatalogue.query(artist: item.artist, title: item.title))
                failuresInARow = 0
                if let track = SpotifyMatcher.bestMatch(artist: item.artist, title: item.title, in: found) {
                    result.matches.append(SpotifyMatch(item: item, track: track))
                }
            } catch {
                failuresInARow += 1
                result.unchecked += 1
            }
        }
        return result
    }

    static func note(unchecked: Int, total: Int) -> String? {
        guard unchecked > 0 else { return nil }
        if unchecked >= total { return "Spotify catalogue check skipped: the lookup did not finish." }
        return "Spotify catalogue check skipped for \(unchecked) of \(total) tracks: the lookup did not finish."
    }
}
