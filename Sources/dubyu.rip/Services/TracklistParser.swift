import Foundation

struct TracklistEntry: Equatable, Sendable {
    var timestamp: Double?
    var artist: String
    var title: String
}

/// Turns chapters, video descriptions and pasted text into tracklist entries.
enum TracklistParser {
    // MARK: Timestamps

    private static let ts = #"(?:\d{1,2}:)?\d{1,3}:\d{2}"#
    private static let leadingRegex = try! NSRegularExpression(
        pattern: #"^(?:[#*•·>\-–—]+\s*)?(?:\d{1,3}\s*[.)]\s*|\d{1,3}\s+[-–—]\s+)?[\[(]?("# + ts + #")[\])]?(?:\s*[-–—|:.)]\s*|\s+)(.*\S.*)$"#
    )
    private static let trailingRegex = try! NSRegularExpression(
        pattern: #"^(.*\S)\s+[\[(]?("# + ts + #")[\])]?$"#
    )

    /// "4:05" → 245, "1:02:03" → 3723. Returns nil for malformed values.
    static func parseTimestamp(_ s: String) -> Double? {
        let parts = s.split(separator: ":").map(String.init)
        guard (2...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let nums = parts.compactMap { Int($0) }
        guard nums.count == parts.count, nums.last! < 60 else { return nil }
        if nums.count == 3 {
            guard nums[1] < 60 else { return nil }
            return Double(nums[0] * 3600 + nums[1] * 60 + nums[2])
        }
        return Double(nums[0] * 60 + nums[1])
    }

    static func formatTimestamp(_ t: Double) -> String {
        let total = Int(t.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// A line counts as a track only when it is timestamp + non-empty text.
    static func timestampedLine(_ line: String) -> (Double, String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let ns = trimmed as NSString
        let range = NSRange(location: 0, length: ns.length)
        if let m = leadingRegex.firstMatch(in: trimmed, range: range),
           let t = parseTimestamp(ns.substring(with: m.range(at: 1))) {
            let text = clean(ns.substring(with: m.range(at: 2)))
            return text.isEmpty ? nil : (t, text)
        }
        if let m = trailingRegex.firstMatch(in: trimmed, range: range),
           let t = parseTimestamp(ns.substring(with: m.range(at: 2))) {
            let text = clean(ns.substring(with: m.range(at: 1)))
            return text.isEmpty ? nil : (t, text)
        }
        return nil
    }

    // MARK: Cleaning

    private static let cleanupPatterns: [(NSRegularExpression, String)] = [
        // leading numbering: "01.", "1)", "#3", "12 - "
        (#"^\s*(?:#?\d{1,3}\s*[.):]\s+|\d{1,3}\s+[-–—]\s+|#\d{1,3}\s+)"#, ""),
        // leading markers: "w/", "+", "-", "•", ">"
        (#"^\s*(?:(?:w/|[+>*•·\-–—|])\s*)+"#, ""),
        // promo noise in brackets anywhere
        (#"\s*[\[(](?:free\s*(?:dl|download)|out\s*now|premiere|forthcoming|unreleased|clip|buy|preorder|pre-order)[^\])]*[\])]"#, ""),
        // trailing [Label] groups
        (#"(?:\s*\[[^\]]*\])+\s*$"#, ""),
        // trailing separators
        (#"[\s\-–—|:,;]+$"#, ""),
        (#"\s{2,}"#, " "),
    ].map { (try! NSRegularExpression(pattern: $0.0, options: [.caseInsensitive]), $0.1) }

    static func clean(_ text: String) -> String {
        var s = String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            !(scalar.properties.isEmojiPresentation || scalar.value == 0xFE0F || scalar.value == 0x200D)
        }))
        for (regex, template) in cleanupPatterns {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: template)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let separators = [" - ", " – ", " — ", " -- "]

    /// Splits "Artist - Title". Returns empty artist when there is no separator.
    static func split(_ text: String) -> (artist: String, title: String) {
        var best: Range<String.Index>?
        for sep in separators {
            if let r = text.range(of: sep), best == nil || r.lowerBound < best!.lowerBound { best = r }
        }
        guard let r = best else { return ("", text) }
        let artist = String(text[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        let title = String(text[r.upperBound...]).trimmingCharacters(in: .whitespaces)
        if artist.isEmpty || title.isEmpty { return ("", text) }
        return (artist, title)
    }

    private static func entry(timestamp: Double?, text: String) -> TracklistEntry {
        let parts = split(text)
        return TracklistEntry(timestamp: timestamp, artist: parts.artist, title: parts.title)
    }

    // MARK: Sources

    static func entries(fromChapters chapters: [(start: Double, title: String)]) -> [TracklistEntry] {
        chapters.compactMap { ch in
            let text = clean(ch.title)
            return text.isEmpty ? nil : entry(timestamp: ch.start, text: text)
        }
    }

    /// Strict: only timestamped lines; needs at least two to count as a tracklist.
    static func entries(fromDescription description: String) -> [TracklistEntry] {
        let found = description.components(separatedBy: .newlines).compactMap(timestampedLine)
        guard found.count >= 2 else { return [] }
        return found.map { entry(timestamp: $0.0, text: $0.1) }
    }

    /// Lenient: timestamped lines, else "Artist - Title" lines; if no line has a separator, every non-empty line.
    static func entries(fromPastedText text: String) -> [TracklistEntry] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.contains("://") && !$0.hasSuffix(":") }
        enum Parsed { case stamped(Double, String), plain(String) }
        let parsed: [Parsed] = lines.compactMap { line in
            if let (t, s) = timestampedLine(line) { return .stamped(t, s) }
            let c = clean(line)
            return c.isEmpty ? nil : .plain(c)
        }
        let strict = parsed.contains { item in
            switch item {
            case .stamped: return true
            case .plain(let s): return !split(s).artist.isEmpty
            }
        }
        return parsed.compactMap { item in
            switch item {
            case .stamped(let t, let s): return entry(timestamp: t, text: s)
            case .plain(let s): return (!strict || !split(s).artist.isEmpty) ? entry(timestamp: nil, text: s) : nil
            }
        }
    }

    /// Text form used by the tracklist editor (round-trips through `entries(fromPastedText:)`).
    static func text(for entries: [TracklistEntry]) -> String {
        entries.map { e in
            let body = e.artist.isEmpty ? e.title : "\(e.artist) - \(e.title)"
            if let t = e.timestamp { return "\(formatTimestamp(t)) \(body)" }
            return body
        }.joined(separator: "\n")
    }
}
