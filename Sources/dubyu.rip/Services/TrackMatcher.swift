import Foundation

// MARK: - Strictness

/// How aggressively the matcher rejects results that don't look like the studio version of the song.
enum MatchStrictness: String, CaseIterable, Identifiable, Sendable {
    case strict
    case balanced
    case loose

    var id: String { rawValue }

    var label: String {
        switch self {
        case .strict: return "Strict"
        case .balanced: return "Balanced"
        case .loose: return "Loose"
        }
    }

    var detail: String {
        switch self {
        case .strict: return "Only near-exact length matches. Skips anything that looks like a live, remix or extended cut. May fail more often."
        case .balanced: return "Recommended. Rejects live, concert, remix and long-intro versions; allows a few seconds of difference."
        case .loose: return "Prefers the best-looking result but only warns about mismatches. Use if tracks keep failing to match."
        }
    }

    /// Seconds a candidate may be LONGER than the expected duration (long intros, outros, talking).
    var maxLonger: Double {
        switch self {
        case .strict: return 5
        case .balanced: return 8
        case .loose: return 20
        }
    }

    /// Seconds a candidate may be SHORTER than the expected duration (previews, edits).
    var maxShorter: Double {
        switch self {
        case .strict: return 8
        case .balanced: return 12
        case .loose: return 30
        }
    }

    /// Minimum score for a candidate to be picked automatically.
    var minimumScore: Double {
        switch self {
        case .strict: return 75
        case .balanced: return 55
        case .loose: return 35
        }
    }
}

// MARK: - Candidate types

/// A raw search result as returned by yt-dlp's flat search.
struct RawCandidate: Hashable, Sendable {
    var id: String
    var title: String
    var channel: String
    var durationSeconds: Double?
    var viewCount: Int?
    /// 0-based position in the search results.
    var rank: Int
    var url: String
}

enum MatchConfidence: String, Sendable {
    case high, medium, low
}

enum MatchVerdict: Hashable, Sendable {
    case accepted
    case rejected(String)

    var isRejected: Bool {
        if case .rejected = self { return true }
        return false
    }

    var rejectionReason: String? {
        if case .rejected(let r) = self { return r }
        return nil
    }
}

/// A scored candidate, ready to display or download.
struct MatchCandidate: Identifiable, Hashable, Sendable {
    var raw: RawCandidate
    var score: Double
    var verdict: MatchVerdict
    var reasons: [String]
    /// candidate duration - expected duration, when both are known.
    var durationDelta: Double?

    var id: String { raw.id }

    var confidence: MatchConfidence {
        if verdict.isRejected { return .low }
        if score >= 95 { return .high }
        if score >= 65 { return .medium }
        return .low
    }
}

// MARK: - Matcher

enum TrackMatcher {
    private struct KeywordRule {
        let phrases: [String]
        let label: String
        /// Hard rules reject the candidate (unless strictness is loose). Soft rules just subtract score.
        let hard: Bool
    }

    private static let keywordRules: [KeywordRule] = [
        KeywordRule(phrases: ["live", "live at", "live from", "live on", "live in", "in concert", "concert", "world tour", "tour", "live session", "live performance", "unplugged", "mtv unplugged"],
                    label: "live / concert version", hard: true),
        KeywordRule(phrases: ["cover", "covered by", "cover by"], label: "cover", hard: true),
        KeywordRule(phrases: ["karaoke", "backing track", "minus one"], label: "karaoke / backing track", hard: true),
        KeywordRule(phrases: ["instrumental"], label: "instrumental", hard: true),
        KeywordRule(phrases: ["sped up", "speed up", "speedup", "slowed", "slowed down", "reverb", "nightcore", "8d", "8d audio", "bass boosted", "bass boost", "pitched", "chopped and screwed"],
                    label: "altered speed / effects", hard: true),
        KeywordRule(phrases: ["reaction", "reacts", "tutorial", "lesson", "how to play", "review", "explained", "behind the scenes", "making of", "interview"],
                    label: "not the song itself", hard: true),
        KeywordRule(phrases: ["full album", "full ep", "playlist", "dj mix", "megamix", "non stop", "nonstop", "1 hour", "2 hours", "3 hours", "10 hours", "hour loop", "1 hour loop", "loop"],
                    label: "album / mix / loop", hard: true),
        KeywordRule(phrases: ["mashup", "mash up", "bootleg", "tribute"], label: "mashup / bootleg / tribute", hard: true),
        KeywordRule(phrases: ["remix", "rmx", "vip mix", "club mix", "rework", "flip", "re edit", "reedit"], label: "remix", hard: false),
        KeywordRule(phrases: ["acoustic", "piano version", "orchestral", "orchestra", "stripped", "session", "sessions", "rehearsal", "demo", "snippet", "preview", "teaser", "trailer"],
                    label: "alternate version", hard: false),
        KeywordRule(phrases: ["extended", "extended mix", "extended version", "long intro", "with intro", "intro", "outro", "full version", "uncut", "directors cut"],
                    label: "extended / intro", hard: false)
    ]

    /// Scores and ranks candidates for a track. Accepted candidates sort first (by score), then rejected ones.
    static func rank(
        candidates: [RawCandidate],
        for track: Track,
        strictness: MatchStrictness
    ) -> [MatchCandidate] {
        let scored = candidates.map { score($0, for: track, strictness: strictness) }
        return scored.sorted { lhs, rhs in
            if lhs.verdict.isRejected != rhs.verdict.isRejected {
                return !lhs.verdict.isRejected
            }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.raw.rank < rhs.raw.rank
        }
    }

    /// The best candidate that is accepted AND clears the strictness' minimum score.
    static func bestMatch(in ranked: [MatchCandidate], strictness: MatchStrictness, excluding: Set<String> = []) -> MatchCandidate? {
        ranked.first { c in
            !excluding.contains(c.raw.id) && !c.verdict.isRejected && c.score >= strictness.minimumScore
        }
    }

    static func score(_ c: RawCandidate, for track: Track, strictness: MatchStrictness) -> MatchCandidate {
        var score: Double = 0
        var reasons: [String] = []
        var rejection: String?

        func reject(_ reason: String) {
            if rejection == nil { rejection = reason }
        }

        let titleNorm = TrackKey.normalize(c.title)
        let titleTokens = Set(titleNorm.split(separator: " ").map(String.init))
        let channelNorm = TrackKey.normalize(c.channel)
        let channelTokens = Set(channelNorm.split(separator: " ").map(String.init))
        let isTopic = channelNorm.hasSuffix(" topic") || channelNorm == "topic"

        // 1. Title coverage -------------------------------------------------
        let core = TrackTitleCleaner.coreTokens(track.title)
        var titleCoverage = 1.0
        if !core.isEmpty {
            let found = core.filter { titleTokens.contains($0) }.count
            titleCoverage = Double(found) / Double(core.count)
        }
        score += 40 * titleCoverage
        if titleCoverage < 0.6 {
            if strictness == .loose {
                score -= 30
                reasons.append("Title only partly matches")
            } else {
                reject("Title doesn't match the song")
            }
        } else if titleCoverage < 1.0 {
            reasons.append("Title mostly matches")
        } else {
            reasons.append("Title matches")
        }

        // 2. Artist ---------------------------------------------------------
        let artistTokens = TrackKey.normalize(track.primaryArtist).split(separator: " ").map(String.init)
        var artistCoverage = 1.0
        if !artistTokens.isEmpty {
            let haystack = titleTokens.union(channelTokens)
            artistCoverage = Double(artistTokens.filter { haystack.contains($0) }.count) / Double(artistTokens.count)
        }
        score += 20 * artistCoverage
        if artistCoverage == 0 && !isTopic {
            score -= 20
            reasons.append("Artist not mentioned")
        }
        let channelHasArtist = !artistTokens.isEmpty && artistTokens.allSatisfy { channelTokens.contains($0) }
        if channelHasArtist {
            score += 10
            reasons.append("Uploaded by the artist")
        }

        // 3. Duration -------------------------------------------------------
        var delta: Double?
        if let expected = track.durationSeconds, expected > 0 {
            if let actual = c.durationSeconds, actual > 0 {
                let d = actual - expected
                delta = d
                let absD = abs(d)
                if absD <= 2 {
                    score += 40
                    reasons.append("Length matches (\(signed(d)))")
                } else if absD <= 4 {
                    score += 28
                    reasons.append("Length very close (\(signed(d)))")
                } else if d > 0 && d <= strictness.maxLonger {
                    score += max(0, 12 - (d - 4))
                    reasons.append("Slightly longer (\(signed(d)))")
                } else if d < 0 && -d <= strictness.maxShorter {
                    score += max(0, 12 - (absD - 4))
                    reasons.append("Slightly shorter (\(signed(d)))")
                } else if d > 0 {
                    if strictness == .loose {
                        score -= 40
                        reasons.append("Longer than expected (\(signed(d)))")
                    } else {
                        reject("Too long (\(signed(d))) — likely a longer intro, outro or extended cut")
                    }
                } else {
                    if strictness == .loose {
                        score -= 40
                        reasons.append("Shorter than expected (\(signed(d)))")
                    } else {
                        reject("Too short (\(signed(d))) — likely a preview or edit")
                    }
                }
            } else {
                score -= 5
                reasons.append("Length unknown")
            }
        } else if let actual = c.durationSeconds {
            // No expected duration: use sanity limits only.
            if actual > 20 * 60 {
                if strictness == .loose { score -= 40 } else { reject("Over 20 minutes — probably a mix or full album") }
            } else if actual > 9 * 60 {
                score -= 25
                reasons.append("Unusually long")
            }
        }

        // 4. Unwanted version keywords -------------------------------------
        let candPadded = " " + titleNorm + " "
        let contextNorm = TrackKey.normalize(track.title + " " + (track.albumName ?? "") + " " + track.artistName)
        let contextPadded = " " + contextNorm + " "

        for rule in keywordRules {
            var hit: String?
            for phrase in rule.phrases {
                let needle = " " + phrase + " "
                let inCandidate = occurrences(of: needle, in: candPadded)
                if inCandidate == 0 { continue }
                let inContext = occurrences(of: needle, in: contextPadded)
                if inCandidate > inContext {
                    hit = phrase
                    break
                }
            }
            guard let word = hit else { continue }
            if rule.hard {
                score -= 45
                if strictness == .loose {
                    reasons.append("Looks like: \(rule.label) (\"\(word)\")")
                } else {
                    reject("Looks like a \(rule.label) (\"\(word)\")")
                }
            } else {
                score -= strictness == .strict ? 45 : 30
                reasons.append("Possibly \(rule.label) (\"\(word)\")")
                if strictness == .strict { reject("Possibly a \(rule.label) (\"\(word)\")") }
            }
        }

        // 5. Positive signals ----------------------------------------------
        if isTopic {
            score += 25
            reasons.append("Auto-generated “Topic” upload (studio audio)")
        }
        if candPadded.contains(" official audio ") {
            score += 12
            reasons.append("Official audio")
        } else if candPadded.contains(" audio ") && !candPadded.contains(" video ") {
            score += 4
        }
        if candPadded.contains(" visualizer ") || candPadded.contains(" visualiser ") {
            score += 5
        }
        if candPadded.contains(" official video ") || candPadded.contains(" music video ") || candPadded.contains(" official music video ") {
            score -= 6
            reasons.append("Music video (may include an intro)")
        }
        if candPadded.contains(" lyrics ") || candPadded.contains(" lyric video ") {
            score -= 3
        }
        if channelNorm.hasSuffix("vevo") {
            score += 5
        }

        // 6. Popularity (tie-breaker) and search rank -----------------------
        if let views = c.viewCount, views > 0 {
            let bonus = min(6.0, max(0.0, log10(Double(views)) - 3.0))
            score += bonus
        }
        score -= min(8.0, Double(c.rank) * 0.8)

        let verdict: MatchVerdict = rejection.map { MatchVerdict.rejected($0) } ?? .accepted
        return MatchCandidate(raw: c, score: score, verdict: verdict, reasons: reasons, durationDelta: delta)
    }

    // MARK: - Helpers

    private static func occurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var searchRange = haystack.startIndex..<haystack.endIndex
        while let r = haystack.range(of: needle, range: searchRange) {
            count += 1
            // Step back one character so adjacent matches sharing a space ("live live") are both found.
            let next = haystack.index(before: r.upperBound)
            searchRange = next..<haystack.endIndex
        }
        return count
    }

    static func signed(_ seconds: Double) -> String {
        let r = Int(seconds.rounded())
        return r >= 0 ? "+\(r)s" : "\(r)s"
    }
}

// MARK: - yt-dlp search output parsing

enum YtDlpSearchParser {
    /// Parses newline-delimited JSON produced by `yt-dlp --flat-playlist --dump-json ytsearchN:query`.
    static func parse(output: String, startRank: Int = 0) -> [RawCandidate] {
        var results: [RawCandidate] = []
        var rank = startRank
        for line in output.split(whereSeparator: \.isNewline) {
            guard line.first == "{",
                  let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = obj["id"] as? String, !id.isEmpty else { continue }

            let title = (obj["title"] as? String) ?? ""
            let channel = (obj["channel"] as? String)
                ?? (obj["uploader"] as? String)
                ?? ""
            let duration: Double?
            if let d = obj["duration"] as? Double {
                duration = d
            } else if let i = obj["duration"] as? Int {
                duration = Double(i)
            } else {
                duration = nil
            }
            let views: Int?
            if let v = obj["view_count"] as? Int {
                views = v
            } else if let v = obj["view_count"] as? Double {
                views = Int(v)
            } else {
                views = nil
            }
            let url = (obj["webpage_url"] as? String)
                ?? (obj["url"] as? String)
                ?? "https://www.youtube.com/watch?v=\(id)"

            results.append(RawCandidate(
                id: id,
                title: title,
                channel: channel,
                durationSeconds: duration,
                viewCount: views,
                rank: rank,
                url: url
            ))
            rank += 1
        }
        return results
    }

    /// Merges result lists from multiple queries, keeping the first occurrence of each id and its best (lowest) rank.
    static func merge(_ lists: [[RawCandidate]]) -> [RawCandidate] {
        var best: [String: RawCandidate] = [:]
        var order: [String] = []
        for list in lists {
            for c in list {
                if var existing = best[c.id] {
                    if c.rank < existing.rank {
                        existing.rank = c.rank
                        best[c.id] = existing
                    }
                } else {
                    best[c.id] = c
                    order.append(c.id)
                }
            }
        }
        return order.compactMap { best[$0] }
    }
}
