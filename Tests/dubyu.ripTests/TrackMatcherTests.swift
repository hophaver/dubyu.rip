import XCTest
@testable import dubyu_rip

final class TrackMatcherTests: XCTestCase {
    private func cand(_ id: String, _ title: String, channel: String = "Some Channel", dur: Double?, views: Int? = 1_000_000, rank: Int = 0) -> RawCandidate {
        RawCandidate(id: id, title: title, channel: channel, durationSeconds: dur, viewCount: views, rank: rank, url: "https://www.youtube.com/watch?v=\(id)")
    }

    private let track = Track(id: "1", title: "Get Lucky", artistName: "Daft Punk, Pharrell Williams", albumName: "Random Access Memories", durationSeconds: 369)

    func testPrefersStudioTopicUploadOverLiveAndLongIntro() {
        let list = [
            cand("live", "Daft Punk - Get Lucky (Live at Coachella 2014)", channel: "Daft Punk", dur: 412, rank: 0),
            cand("intro", "Daft Punk - Get Lucky (Official Video) long intro", channel: "Daft Punk", dur: 395, rank: 1),
            cand("topic", "Get Lucky (feat. Pharrell Williams)", channel: "Daft Punk - Topic", dur: 369, rank: 2)
        ]
        let ranked = TrackMatcher.rank(candidates: list, for: track, strictness: .balanced)
        XCTAssertEqual(ranked.first?.raw.id, "topic")
        XCTAssertEqual(TrackMatcher.bestMatch(in: ranked, strictness: .balanced)?.raw.id, "topic")
        XCTAssertTrue(ranked.first(where: { $0.raw.id == "live" })!.verdict.isRejected)
        XCTAssertTrue(ranked.first(where: { $0.raw.id == "intro" })!.verdict.isRejected)
    }

    func testRejectsLongerVersionByDuration() {
        let list = [cand("long", "Daft Punk - Get Lucky", channel: "Daft Punk", dur: 369 + 35)]
        let ranked = TrackMatcher.rank(candidates: list, for: track, strictness: .balanced)
        XCTAssertTrue(ranked[0].verdict.isRejected)
        XCTAssertNil(TrackMatcher.bestMatch(in: ranked, strictness: .balanced))
        // Loose mode only penalises, so the result is still selectable if its score is high enough.
        let loose = TrackMatcher.rank(candidates: list, for: track, strictness: .loose)
        XCTAssertFalse(loose[0].verdict.isRejected)
    }

    func testKeywordIsAllowedWhenInTheTrackTitle() {
        let liveTrack = Track(id: "2", title: "Hotel California - Live", artistName: "Eagles", albumName: "Hell Freezes Over", durationSeconds: 400)
        let list = [cand("a", "Eagles - Hotel California (Live)", channel: "Eagles", dur: 401)]
        let ranked = TrackMatcher.rank(candidates: list, for: liveTrack, strictness: .balanced)
        XCTAssertFalse(ranked[0].verdict.isRejected)
    }

    func testTitleThatContainsKeywordWordIsNotPenalised() {
        let t = Track(id: "3", title: "Live Forever", artistName: "Oasis", durationSeconds: 276)
        let list = [cand("a", "Oasis - Live Forever (Remastered)", channel: "Oasis", dur: 277)]
        let ranked = TrackMatcher.rank(candidates: list, for: t, strictness: .balanced)
        XCTAssertFalse(ranked[0].verdict.isRejected)
    }

    func testRemasterSuffixDoesNotBreakTitleMatch() {
        let t = Track(id: "4", title: "Come Together - Remastered 2009", artistName: "The Beatles", durationSeconds: 259)
        let list = [cand("a", "The Beatles - Come Together", channel: "The Beatles", dur: 259)]
        let ranked = TrackMatcher.rank(candidates: list, for: t, strictness: .balanced)
        XCTAssertFalse(ranked[0].verdict.isRejected)
        XCTAssertNotNil(TrackMatcher.bestMatch(in: ranked, strictness: .balanced))
    }

    func testWrongSongIsRejected() {
        let list = [cand("a", "Random Other Song - Daft Punk", channel: "Daft Punk", dur: 369)]
        let ranked = TrackMatcher.rank(candidates: list, for: track, strictness: .balanced)
        XCTAssertTrue(ranked[0].verdict.isRejected)
    }

    func testNoExpectedDurationStillWorks() {
        let t = Track(id: "5", title: "Get Lucky", artistName: "Daft Punk")
        let list = [
            cand("live", "Daft Punk - Get Lucky (Live)", channel: "Daft Punk", dur: 400, rank: 0),
            cand("studio", "Daft Punk - Get Lucky (Official Audio)", channel: "Daft Punk", dur: 369, rank: 1)
        ]
        let ranked = TrackMatcher.rank(candidates: list, for: t, strictness: .balanced)
        XCTAssertEqual(ranked.first?.raw.id, "studio")
    }

    func testStrictRejectsSoftKeywords() {
        let list = [cand("a", "Daft Punk - Get Lucky (Acoustic)", channel: "Daft Punk", dur: 369)]
        let balanced = TrackMatcher.rank(candidates: list, for: track, strictness: .balanced)
        XCTAssertFalse(balanced[0].verdict.isRejected)
        let strict = TrackMatcher.rank(candidates: list, for: track, strictness: .strict)
        XCTAssertTrue(strict[0].verdict.isRejected)
    }

    func testSearchOutputParsing() {
        let out = """
        {"id": "abc123", "title": "Song", "channel": "Artist - Topic", "duration": 200.0, "view_count": 12345, "url": "https://www.youtube.com/watch?v=abc123"}
        {"id": "def456", "title": "Other", "uploader": "Someone", "duration": null, "view_count": null}
        not json
        """
        let parsed = YtDlpSearchParser.parse(output: out)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].durationSeconds, 200)
        XCTAssertEqual(parsed[0].channel, "Artist - Topic")
        XCTAssertNil(parsed[1].durationSeconds)
        XCTAssertEqual(parsed[1].channel, "Someone")
        XCTAssertEqual(parsed[1].rank, 1)
    }

    func testMergeKeepsBestRank() {
        let a = [cand("x", "X", dur: 1, rank: 5), cand("y", "Y", dur: 1, rank: 6)]
        let b = [cand("y", "Y", dur: 1, rank: 0)]
        let merged = YtDlpSearchParser.merge([a, b])
        XCTAssertEqual(merged.map(\.id), ["x", "y"])
        XCTAssertEqual(merged.first(where: { $0.id == "y" })?.rank, 0)
    }

    func testTitleCleaner() {
        XCTAssertEqual(TrackTitleCleaner.searchTitle("Get Lucky (feat. Pharrell Williams)"), "Get Lucky")
        XCTAssertEqual(TrackTitleCleaner.searchTitle("Come Together - Remastered 2009"), "Come Together")
        XCTAssertEqual(TrackTitleCleaner.searchTitle("Song - 2011 Remaster"), "Song")
        XCTAssertEqual(TrackTitleCleaner.searchTitle("Song (Radio Edit)"), "Song")
    }

    func testPrimaryArtist() {
        XCTAssertEqual(Track(id: "1", title: "t", artistName: "A, B & C").primaryArtist, "A")
        XCTAssertEqual(Track(id: "1", title: "t", artistName: "Solo").primaryArtist, "Solo")
    }
}
