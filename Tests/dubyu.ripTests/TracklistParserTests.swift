import XCTest
@testable import dubyu_rip

final class TracklistParserTests: XCTestCase {
    func testParseTimestamp() {
        XCTAssertEqual(TracklistParser.parseTimestamp("00:00"), 0)
        XCTAssertEqual(TracklistParser.parseTimestamp("4:05"), 245)
        XCTAssertEqual(TracklistParser.parseTimestamp("62:10"), 3730)
        XCTAssertEqual(TracklistParser.parseTimestamp("1:02:03"), 3723)
        XCTAssertNil(TracklistParser.parseTimestamp("1:75"))
        XCTAssertNil(TracklistParser.parseTimestamp("abc"))
        XCTAssertNil(TracklistParser.parseTimestamp("12"))
    }

    func testFormatTimestamp() {
        XCTAssertEqual(TracklistParser.formatTimestamp(245), "4:05")
        XCTAssertEqual(TracklistParser.formatTimestamp(3723), "1:02:03")
    }

    func testTimestampedLineVariants() {
        let cases: [(String, Double, String)] = [
            ("00:00 Artist - Title", 0, "Artist - Title"),
            ("1:02:03 Bicep - Glue", 3723, "Bicep - Glue"),
            ("[12:34] Four Tet - Baby", 754, "Four Tet - Baby"),
            ("(5:00) Fred again.. - Delilah", 300, "Fred again.. - Delilah"),
            ("03:15 - Ben UFO - Thing", 195, "Ben UFO - Thing"),
            ("07. 21:30 Overmono - So U Kno", 1290, "Overmono - So U Kno"),
            ("21:30 | Overmono - So U Kno", 1290, "Overmono - So U Kno"),
            ("Joy Orbison - Flight FM [44:10]", 2650, "Joy Orbison - Flight FM"),
            ("10:00 w/ Skee Mask - Pool", 600, "Skee Mask - Pool"),
            ("15:00 Ricardo Villalobos - Dexter [Playhouse]", 900, "Ricardo Villalobos - Dexter"),
            ("16:00 Artist - Track (Original Mix) [FREE DL]", 960, "Artist - Track (Original Mix)"),
        ]
        for (line, t, text) in cases {
            let parsed = TracklistParser.timestampedLine(line)
            XCTAssertEqual(parsed?.0, t, line)
            XCTAssertEqual(parsed?.1, text, line)
        }
    }

    func testRejectsNonTrackLines() {
        XCTAssertNil(TracklistParser.timestampedLine("Recorded live at Fabric"))
        XCTAssertNil(TracklistParser.timestampedLine("00:00"))
        XCTAssertNil(TracklistParser.timestampedLine("00:00 [ ]"))
        XCTAssertNil(TracklistParser.timestampedLine("Follow me on instagram"))
    }

    func testSplitArtistTitle() {
        XCTAssertEqual(TracklistParser.split("Artist - Title").artist, "Artist")
        XCTAssertEqual(TracklistParser.split("Artist - Title - Remix").title, "Title - Remix")
        XCTAssertEqual(TracklistParser.split("Artist – Title").artist, "Artist")
        let raw = TracklistParser.split("Untitled Track")
        XCTAssertEqual(raw.artist, "")
        XCTAssertEqual(raw.title, "Untitled Track")
    }

    func testDescriptionNeedsTwoTimestampedLines() {
        let description = """
        Recorded at Dekmantel 2024.
        Tracklist:
        00:00 Intro - Ambient
        03:12 Floating Points - LesAlpx
        1:01:44 Aphex Twin - Xtal
        Follow @someone
        """
        let entries = TracklistParser.entries(fromDescription: description)
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries[1], TracklistEntry(timestamp: 192, artist: "Floating Points", title: "LesAlpx"))
        XCTAssertEqual(entries[2].timestamp, 3704)

        XCTAssertTrue(TracklistParser.entries(fromDescription: "0:00 just one line\nnothing else").isEmpty)
    }

    func testChapters() {
        let entries = TracklistParser.entries(fromChapters: [(0, "01. Artist A - Song A"), (240, "Artist B - Song B [Label]"), (300, "  ")])
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0], TracklistEntry(timestamp: 0, artist: "Artist A", title: "Song A"))
        XCTAssertEqual(entries[1], TracklistEntry(timestamp: 240, artist: "Artist B", title: "Song B"))
    }

    func testPastedTracklistWithoutTimestamps() {
        let text = """
        Tracklist:
        1. Burial - Archangel
        2) DJ Rush - Motherfucking Bass
        https://example.com/buy
        some chatter line
        #3 Underworld - Rez
        """
        let entries = TracklistParser.entries(fromPastedText: text)
        XCTAssertEqual(entries.map(\.artist), ["Burial", "DJ Rush", "Underworld"])
        XCTAssertEqual(entries.map(\.title), ["Archangel", "Motherfucking Bass", "Rez"])
        XCTAssertTrue(entries.allSatisfy { $0.timestamp == nil })
    }

    func testPastedLinesWithoutSeparatorsAreKept() {
        let entries = TracklistParser.entries(fromPastedText: "Windowlicker\nAgain Again")
        XCTAssertEqual(entries.map(\.title), ["Windowlicker", "Again Again"])
    }

    func testTextRoundTrip() {
        let entries = [
            TracklistEntry(timestamp: 0, artist: "A", title: "One"),
            TracklistEntry(timestamp: 3723, artist: "B", title: "Two"),
            TracklistEntry(timestamp: nil, artist: "", title: "Three"),
        ]
        let text = TracklistParser.text(for: entries)
        XCTAssertEqual(text, "0:00 A - One\n1:02:03 B - Two\nThree")
        let back = TracklistParser.entries(fromPastedText: text)
        XCTAssertEqual(back.count, 2) // "Three" has no separator; dropped in strict mode
        XCTAssertEqual(back[1], entries[1])
    }

    func testUnidentifiedTracks() {
        XCTAssertTrue(Track(id: "1", title: "ID", artistName: "ID").isUnidentified)
        XCTAssertTrue(Track(id: "2", title: "ID", artistName: "Someone").isUnidentified)
        XCTAssertFalse(Track(id: "3", title: "Idol", artistName: "ID").isUnidentified)
    }
}

final class InputClassifierTests: XCTestCase {
    func testClassify() {
        XCTAssertEqual(InputClassifier.classify(""), .empty)
        XCTAssertEqual(InputClassifier.classify("https://open.spotify.com/playlist/abc"), .playlist(.spotify))
        XCTAssertEqual(InputClassifier.classify("https://soundcloud.com/user/sets/my-set"), .playlist(.soundCloud))
        XCTAssertEqual(InputClassifier.classify("https://soundcloud.com/user/boiler-room-mix"), .link("https://soundcloud.com/user/boiler-room-mix"))
        XCTAssertEqual(InputClassifier.classify("youtube.com/watch?v=abc123"), .link("https://youtube.com/watch?v=abc123"))
        XCTAssertEqual(InputClassifier.classify("https://www.mixcloud.com/someone/mix/"), .link("https://www.mixcloud.com/someone/mix/"))
        XCTAssertEqual(InputClassifier.classify("Artist - Title"), .tracklist)
        XCTAssertEqual(InputClassifier.classify("A - B\nC - D"), .tracklist)
        XCTAssertEqual(InputClassifier.classify("hello"), .invalid)
        XCTAssertEqual(InputClassifier.classify("ftp://x.com/a"), .invalid)
    }
}

final class DJSetServiceTests: XCTestCase {
    func testChaptersWin() {
        let json: [String: Any] = [
            "title": "Boiler Room: Someone",
            "uploader": "Boiler Room",
            "duration": 3600,
            "description": "00:00 X - Y\n10:00 Z - W",
            "webpage_url": "https://youtube.com/watch?v=1",
            "chapters": [
                ["start_time": 0, "title": "Artist A - Track A"],
                ["start_time": 300.5, "title": "Artist B - Track B"],
            ],
        ]
        guard case .set(let info, let entries) = DJSetService.interpret(json: json, url: "u") else { return XCTFail() }
        XCTAssertEqual(info.origin, .chapters)
        XCTAssertEqual(info.title, "Boiler Room: Someone")
        XCTAssertEqual(entries.map(\.artist), ["Artist A", "Artist B"])
        XCTAssertEqual(entries[1].timestamp, 300.5)
    }

    func testDescriptionFallback() {
        let json: [String: Any] = ["title": "Mix", "duration": 5400.0, "description": "tracklist\n00:00 X - Y\n10:00 Z - W"]
        guard case .set(let info, let entries) = DJSetService.interpret(json: json, url: "u") else { return XCTFail() }
        XCTAssertEqual(info.origin, .description)
        XCTAssertEqual(entries.count, 2)
    }

    func testLongUploadWithoutTracklistIsManual() {
        let json: [String: Any] = ["title": "Mix", "duration": 5400, "description": "no list here"]
        guard case .set(let info, let entries) = DJSetService.interpret(json: json, url: "u") else { return XCTFail() }
        XCTAssertEqual(info.origin, .manual)
        XCTAssertTrue(entries.isEmpty)
        XCTAssertEqual(info.description, "no list here")
    }

    func testShortUploadIsSingleTrack() {
        let json: [String: Any] = ["title": "Artist - Song", "uploader": "Label", "duration": 240, "id": "abc", "webpage_url": "https://x.com/v"]
        guard case .tracks(_, let tracks) = DJSetService.interpret(json: json, url: "u") else { return XCTFail() }
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks[0].artistName, "Artist")
        XCTAssertEqual(tracks[0].title, "Song")
        XCTAssertEqual(tracks[0].sourceURL, "https://x.com/v")
    }

    func testTracksFromEntriesHaveUniqueIDs() {
        let entries = [TracklistEntry(timestamp: 0, artist: "A", title: "B"), TracklistEntry(timestamp: 60, artist: "A", title: "B")]
        let tracks = DJSetService.tracks(from: entries, idPrefix: "set")
        XCTAssertEqual(Set(tracks.map(\.id)).count, 2)
        XCTAssertEqual(tracks[1].timestamp, 60)
    }
}

final class DJSetShortVideoTests: XCTestCase {
    func testShortVideoWithSectionChaptersIsSingleTrack() {
        let json: [String: Any] = [
            "title": "Artist - Song (Official Video)", "duration": 230, "webpage_url": "https://x/v",
            "chapters": [["start_time": 0, "title": "Intro"], ["start_time": 20, "title": "Verse"], ["start_time": 200, "title": "Outro"]],
        ]
        guard case .tracks(_, let tracks) = DJSetService.interpret(json: json, url: "u") else { return XCTFail() }
        XCTAssertEqual(tracks.first?.artistName, "Artist")
    }

    func testShortMiniMixWithTrackChaptersIsSet() {
        let json: [String: Any] = [
            "title": "Mini mix", "duration": 600,
            "chapters": [["start_time": 0, "title": "A - One"], ["start_time": 200, "title": "B - Two"]],
        ]
        guard case .set(_, let entries) = DJSetService.interpret(json: json, url: "u") else { return XCTFail() }
        XCTAssertEqual(entries.count, 2)
    }
}
