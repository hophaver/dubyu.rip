import XCTest
@testable import dubyu_rip

final class PlaylistURLParserTests: XCTestCase {
    func testParseSpotifyStandardURL() throws {
        let url = "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"
        let parsed = try PlaylistURLParser.parseSpotify(url)
        XCTAssertEqual(parsed.playlistId, "37i9dQZF1DXcBWIGoYBM5M")
    }

    func testParseSpotifyURLWithQueryParams() throws {
        let url = "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abcd1234efgh"
        let parsed = try PlaylistURLParser.parseSpotify(url)
        XCTAssertEqual(parsed.playlistId, "37i9dQZF1DXcBWIGoYBM5M")
    }

    func testParseSpotifyInternationalURL() throws {
        let url = "https://open.spotify.com/intl-de/playlist/37i9dQZF1DXcBWIGoYBM5M?si=123"
        let parsed = try PlaylistURLParser.parseSpotify(url)
        XCTAssertEqual(parsed.playlistId, "37i9dQZF1DXcBWIGoYBM5M")
    }

    func testParseSpotifyURI() throws {
        let uri = "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"
        let parsed = try PlaylistURLParser.parseSpotify(uri)
        XCTAssertEqual(parsed.playlistId, "37i9dQZF1DXcBWIGoYBM5M")
    }

    func testParseSpotifyUserURI() throws {
        let uri = "spotify:user:spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"
        let parsed = try PlaylistURLParser.parseSpotify(uri)
        XCTAssertEqual(parsed.playlistId, "37i9dQZF1DXcBWIGoYBM5M")
    }

    func testParseAppleMusicStandardURLWithSlug() throws {
        let url = "https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb"
        let parsed = try PlaylistURLParser.parseAppleMusic(url)
        XCTAssertEqual(parsed.storefront, "us")
        XCTAssertEqual(parsed.playlistId, "pl.f4d106fed2bd41149aaacabb233eb5eb")
    }

    func testParseAppleMusicUserSharedPlaylist() throws {
        let url = "https://music.apple.com/gb/playlist/heavy-metal/pl.u-76oNkVvsW4rVv?l=en"
        let parsed = try PlaylistURLParser.parseAppleMusic(url)
        XCTAssertEqual(parsed.storefront, "gb")
        XCTAssertEqual(parsed.playlistId, "pl.u-76oNkVvsW4rVv")
    }

    func testParseAppleMusicWithoutSlug() throws {
        let url = "https://music.apple.com/de/playlist/pl.2b0e6e332fdf4b7a91164da3162127b5"
        let parsed = try PlaylistURLParser.parseAppleMusic(url)
        XCTAssertEqual(parsed.storefront, "de")
        XCTAssertEqual(parsed.playlistId, "pl.2b0e6e332fdf4b7a91164da3162127b5")
    }

    func testParseSoundCloudStandardSetURL() throws {
        let url = "https://soundcloud.com/marshmellomusic/sets/joytime-iii"
        let parsed = try PlaylistURLParser.parseSoundCloud(url)
        XCTAssertEqual(parsed.user, "marshmellomusic")
        XCTAssertEqual(parsed.setSlug, "joytime-iii")
    }

    func testParseSoundCloudMobileSetURL() throws {
        let url = "https://m.soundcloud.com/artist-name/sets/summer-vibes?si=12345"
        let parsed = try PlaylistURLParser.parseSoundCloud(url)
        XCTAssertEqual(parsed.user, "artist-name")
        XCTAssertEqual(parsed.setSlug, "summer-vibes")
    }

    func testParseSoundCloudSingleTrackURL() throws {
        let url = "https://soundcloud.com/marshmellomusic/down"
        let parsed = try PlaylistURLParser.parseSoundCloud(url)
        XCTAssertEqual(parsed.user, "marshmellomusic")
        XCTAssertEqual(parsed.setSlug, "down")
    }

    func testParseSoundCloudShortURL() throws {
        let url = "https://on.soundcloud.com/xyz123"
        let parsed = try PlaylistURLParser.parseSoundCloud(url)
        XCTAssertEqual(parsed.url, "https://on.soundcloud.com/xyz123")
    }

    func testDetectSource() {
        XCTAssertEqual(PlaylistURLParser.detectSource("https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"), .spotify)
        XCTAssertEqual(PlaylistURLParser.detectSource("https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb"), .appleMusic)
        XCTAssertEqual(PlaylistURLParser.detectSource("https://soundcloud.com/marshmellomusic/sets/joytime-iii"), .soundCloud)
        XCTAssertNil(PlaylistURLParser.detectSource(""))
        XCTAssertEqual(PlaylistURLParser.detectSource("https://youtube.com/watch?v=123"), .web)
        XCTAssertEqual(PlaylistURLParser.detectSource("https://music.youtube.com/playlist?list=PL123"), .web)
        XCTAssertEqual(PlaylistURLParser.detectSource("https://youtu.be/dQw4w9WgXcQ"), .web)
        XCTAssertNil(PlaylistURLParser.detectSource("https://youtube.com/"))
        XCTAssertNil(PlaylistURLParser.detectSource("https://example.com/watch?v=123"))
    }

    func testParseInvalidURLThrows() {
        XCTAssertThrowsError(try PlaylistURLParser.parseSpotify("https://youtube.com/playlist?list=123"))
        XCTAssertThrowsError(try PlaylistURLParser.parseAppleMusic("https://open.spotify.com/playlist/123"))
        XCTAssertThrowsError(try PlaylistURLParser.parseSoundCloud("https://open.spotify.com/playlist/123"))
    }
}
