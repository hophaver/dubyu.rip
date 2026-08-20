import XCTest
@testable import Mp3DuBloader

final class TrackKeyTests: XCTestCase {
    func testNormalizeStripsPunctuationAndExtraWhitespace() {
        let input = "  AC/DC - Highway to Hell (Live & Remastered)  "
        let normalized = TrackKey.normalize(input)
        XCTAssertEqual(normalized, "ac dc highway to hell live remastered")
    }

    func testNormalizeDiacritics() {
        let input = "Beyoncé - Déjà Vu"
        let normalized = TrackKey.normalize(input)
        XCTAssertEqual(normalized, "beyonce deja vu")
    }

    func testCanonicalKey() {
        let key = TrackKey.canonicalKey(artist: "Daft Punk", title: "Get Lucky (feat. Pharrell Williams)")
        XCTAssertEqual(key, "daft punk|get lucky feat pharrell williams")
    }
}
