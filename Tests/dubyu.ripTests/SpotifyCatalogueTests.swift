import XCTest
@testable import dubyu_rip

final class SpotifyCatalogueTests: XCTestCase {
    private func matches(_ artist: String, _ title: String, _ artists: [String], _ name: String, album: String? = nil) -> Bool {
        SpotifyMatcher.isMatch(
            artist: artist, title: title,
            candidate: SpotifyCatalogueTrack(id: "abc", name: name, artists: artists, album: album)
        )
    }

    func testSameTrackMatches() {
        XCTAssertTrue(matches("deadmau5", "Strobe", ["deadmau5"], "Strobe"))
        XCTAssertTrue(matches("Beyonce", "DÉJÀ VU", ["Beyoncé"], "Deja Vu"))
        XCTAssertTrue(matches("Daft Punk - Topic", "One More Time (Official Video)", ["Daft Punk"], "One More Time"))
        XCTAssertTrue(matches("Artist", "Rock & Roll", ["Artist"], "Rock and Roll"))
    }

    func testOtherTitleOrArtistDoesNotMatch() {
        XCTAssertFalse(matches("Adele", "Hello", ["Lionel Richie"], "Hello"))
        XCTAssertFalse(matches("Adele", "Hello", ["Adele"], "Hello Again"))
        XCTAssertFalse(matches("", "Hello", ["Adele"], "Hello"))
        XCTAssertFalse(matches("Adele", "", ["Adele"], "Hello"))
    }

    func testVersionsDoNotMatchTheOriginalInEitherDirection() {
        for version in ["Remix", "Someone Remix", "Live", "Radio Edit", "Sped Up", "Slowed + Reverb", "Bootleg", "Extended Mix"] {
            XCTAssertFalse(matches("Artist", "Song (\(version))", ["Artist"], "Song"), version)
            XCTAssertFalse(matches("Artist", "Song", ["Artist"], "Song - \(version)"), version)
        }
        XCTAssertFalse(matches("Artist", "Song (A Remix)", ["Artist"], "Song - B Remix"))
        XCTAssertFalse(matches("Artist (Live)", "Song", ["Artist"], "Song"))
    }

    func testSameVersionMatches() {
        XCTAssertTrue(matches("Artist", "Song (Someone Remix)", ["Artist"], "Song - Someone Remix"))
    }

    func testPlainTitleOnLiveAlbumDoesNotMatch() {
        XCTAssertFalse(matches("Artist", "Song", ["Artist"], "Song", album: "Live at Wembley"))
        XCTAssertTrue(matches("Artist", "Live Forever", ["Artist"], "Live Forever", album: "Live Forever"))
    }

    func testFeaturedArtistDifferences() {
        XCTAssertTrue(matches("A1", "Song (feat. Bea)", ["A1", "Bea"], "Song"))
        XCTAssertTrue(matches("A1 ft. Bea", "Song", ["A1", "Bea"], "Song (feat. Bea)"))
        XCTAssertTrue(matches("A1", "Song", ["A1", "Bea"], "Song (feat. Bea)"))
        XCTAssertTrue(matches("A1", "Song feat. Bea (Cee Remix)", ["A1", "Bea"], "Song (feat. Bea) - Cee Remix"))
        XCTAssertFalse(matches("A1", "Song (feat. Bea)", ["A1", "Cee"], "Song (feat. Cee)"))
        XCTAssertFalse(matches("A1", "Song (feat. Bea)", ["A1"], "Song"))
        XCTAssertFalse(matches("A1", "Song", ["A1"], "Song (with Strings)"))
    }

    func testMultipleArtists() {
        XCTAssertTrue(matches("Bea & A1", "Song", ["A1", "Bea"], "Song"))
        XCTAssertTrue(matches("A1 x Bea, Cee", "Song", ["A1", "Bea", "Cee"], "Song"))
        XCTAssertTrue(matches("Simon and Garfunkel", "The Boxer", ["Simon & Garfunkel"], "The Boxer"))
        XCTAssertFalse(matches("A1", "Song", ["A1", "Bea"], "Song"))
        XCTAssertFalse(matches("A1 & Bea", "Song", ["A1"], "Song"))
        XCTAssertFalse(matches("Lil Nas X", "Song", ["Nas"], "Song"))
    }

    func testBestMatchPrefersSameCredits() {
        let featured = SpotifyCatalogueTrack(id: "1", name: "Song (feat. Bea)", artists: ["A1", "Bea"], album: nil)
        let plain = SpotifyCatalogueTrack(id: "2", name: "Song", artists: ["A1"], album: nil)
        XCTAssertEqual(SpotifyMatcher.bestMatch(artist: "A1", title: "Song", in: [featured, plain])?.id, "2")
        XCTAssertEqual(SpotifyMatcher.bestMatch(artist: "A1", title: "Song", in: [featured])?.id, "1")
        XCTAssertNil(SpotifyMatcher.bestMatch(artist: "A1", title: "Other", in: [featured, plain]))
    }

    func testParseSearch() throws {
        let json = """
        {"tracks":{"limit":10,"items":[
          {"id":"4uLU6hMCjMI75M1A2tKUQC","name":"Song","artists":[{"name":"A1"},{"name":"Bea"}],"album":{"name":"Album"},"duration_ms":1},
          null,
          {"id":"unplayable1","name":"Song","artists":[{"name":"A1"}],"is_playable":false},
          {"id":"bad/id","name":"Song","artists":[{"name":"A1"}]},
          {"id":"noartist","name":"Song","artists":[]}
        ]}}
        """
        let tracks = try SpotifyCatalogue.parseSearch(Data(json.utf8))
        XCTAssertEqual(tracks, [SpotifyCatalogueTrack(id: "4uLU6hMCjMI75M1A2tKUQC", name: "Song", artists: ["A1", "Bea"], album: "Album")])
        XCTAssertEqual(tracks[0].appURL?.absoluteString, "spotify:track:4uLU6hMCjMI75M1A2tKUQC")
        XCTAssertThrowsError(try SpotifyCatalogue.parseSearch(Data(#"{"error":{"status":401}}"#.utf8)))
    }

    func testSearchURL() throws {
        let query = SpotifyCatalogue.query(artist: "A1", title: "My \"Song\": Part (feat. Bea)")
        XCTAssertEqual(query, "A1 My Song Part")
        let url = try XCTUnwrap(SpotifyCatalogue.searchURL(query: query, market: "NL"))
        XCTAssertEqual(url.absoluteString, "https://api.spotify.com/v1/search?q=A1%20My%20Song%20Part&type=track&limit=10&market=NL")
        XCTAssertEqual(SpotifyCatalogue.query(artist: String(repeating: "a", count: 300), title: "b").count, 250)
        XCTAssertEqual(SpotifyCatalogue.market(for: "nl"), "NL")
        XCTAssertNil(SpotifyCatalogue.market(for: "001"))
    }

    // MARK: Check

    private func item(_ n: Int) -> SpotifyImportItem {
        SpotifyImportItem(id: "\(n)", title: "Song \(n)", artist: "A1", fileURL: URL(fileURLWithPath: "/tmp/\(n).mp3"))
    }

    func testCheckCollectsMatches() async {
        let result = await SpotifyCatalogueCheck.run(
            items: [item(1), item(2)],
            search: { _ in [SpotifyCatalogueTrack(id: "x", name: "Song 2", artists: ["A1"], album: nil)] },
            onProgress: { _ in }
        )
        XCTAssertEqual(result.matches.map(\.id), ["2"])
        XCTAssertEqual(result.unchecked, 0)
        XCTAssertNil(SpotifyCatalogueCheck.note(unchecked: 0, total: 2))
    }

    func testCheckFailureNeverBlocks() async {
        let result = await SpotifyCatalogueCheck.run(
            items: (1...5).map(item),
            search: { _ in throw URLError(.notConnectedToInternet) },
            onProgress: { _ in }
        )
        XCTAssertTrue(result.matches.isEmpty)
        XCTAssertEqual(result.unchecked, 5)
        XCTAssertNotNil(SpotifyCatalogueCheck.note(unchecked: 5, total: 5))
    }
}
