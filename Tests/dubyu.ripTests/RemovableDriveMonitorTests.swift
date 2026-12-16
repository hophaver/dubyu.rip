import XCTest
@testable import dubyu_rip

final class RemovableDriveMonitorTests: XCTestCase {
    @MainActor
    func testRemovableDriveMonitorInstantiation() {
        let monitor = RemovableDriveMonitor()
        // Ensure scanning runs without crashing
        monitor.scanMountedVolumes()
        XCTAssertNotNil(monitor.availableDrives)
    }

    @MainActor
    func testViewModelRemovableDriveHandling() {
        let model = AppViewModel()
        let testDrive = RemovableDriveInfo(name: "MyUSBDisk", url: URL(fileURLWithPath: "/Volumes/MyUSBDisk"))

        model.detectedRemovableDrive = testDrive
        XCTAssertEqual(model.detectedRemovableDrive?.name, "MyUSBDisk")

        model.acceptRemovableDrive(testDrive)
        XCTAssertEqual(model.destinationPath, "/Volumes/MyUSBDisk")
        XCTAssertNil(model.detectedRemovableDrive)

        model.detectedRemovableDrive = testDrive
        model.dismissRemovableDrive()
        XCTAssertNil(model.detectedRemovableDrive)
    }

    @MainActor
    func testPasteFromClipboardInvalidText() {
        let model = AppViewModel()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("just some words", forType: .string)

        model.pasteFromClipboard()
        XCTAssertNotNil(model.pasteAlertMessage)
        XCTAssertTrue(model.pasteAlertMessage!.contains("does not contain a supported"))
    }

    @MainActor
    func testPasteFromClipboardValidSpotifyLink() {
        let model = AppViewModel()
        NSPasteboard.general.clearContents()
        let spotifyLink = "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=123"
        NSPasteboard.general.setString(spotifyLink, forType: .string)

        model.pasteFromClipboard()
        XCTAssertEqual(model.source, .spotify)
        XCTAssertEqual(model.playlistURL, spotifyLink)
        XCTAssertNil(model.pasteAlertMessage)
    }

    @MainActor
    func testPasteFromClipboardValidAppleMusicLink() {
        let model = AppViewModel()
        NSPasteboard.general.clearContents()
        let appleLink = "https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb"
        NSPasteboard.general.setString(appleLink, forType: .string)

        model.pasteFromClipboard()
        XCTAssertEqual(model.source, .appleMusic)
        XCTAssertEqual(model.playlistURL, appleLink)
        XCTAssertNil(model.pasteAlertMessage)
    }

    @MainActor
    func testPasteFromClipboardValidSoundCloudLink() {
        let model = AppViewModel()
        NSPasteboard.general.clearContents()
        let scLink = "https://soundcloud.com/marshmellomusic/sets/joytime-iii"
        NSPasteboard.general.setString(scLink, forType: .string)

        model.pasteFromClipboard()
        XCTAssertEqual(model.source, .soundCloud)
        XCTAssertEqual(model.playlistURL, scLink)
        XCTAssertNil(model.pasteAlertMessage)
    }

    @MainActor
    func testInitialSourceIsNoneAndAutoDetectsFromURL() {
        let model = AppViewModel()
        XCTAssertNil(model.source)
        XCTAssertEqual(model.sourceDisplayName, "None")

        model.playlistURL = "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"
        XCTAssertEqual(model.source, .spotify)
        XCTAssertEqual(model.sourceDisplayName, "Spotify")

        model.playlistURL = "https://soundcloud.com/marshmellomusic/sets/joytime-iii"
        XCTAssertEqual(model.source, .soundCloud)
        XCTAssertEqual(model.sourceDisplayName, "SoundCloud")

        model.playlistURL = "https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb"
        XCTAssertEqual(model.source, .appleMusic)
        XCTAssertEqual(model.sourceDisplayName, "Apple Music")

        model.playlistURL = ""
        XCTAssertNil(model.source)
        XCTAssertEqual(model.sourceDisplayName, "None")
    }

    @MainActor
    func testClearPlaylistURLClearsTracklist() {
        let model = AppViewModel()
        model.applyTracklist("Artist - Song\nOther - Tune")
        XCTAssertEqual(model.tracks.count, 2)
        XCTAssertEqual(model.mode, .tracklist)

        model.clearTracks()
        XCTAssertTrue(model.tracks.isEmpty)
        XCTAssertEqual(model.mode, .none)
    }

    @MainActor
    func testInputKindDetection() {
        let model = AppViewModel()
        model.input = ""
        XCTAssertEqual(model.inputKind, .empty)

        model.input = "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"
        XCTAssertEqual(model.inputKind, .playlist(.spotify))

        model.input = "https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb"
        XCTAssertEqual(model.inputKind, .playlist(.appleMusic))

        model.input = "https://soundcloud.com/marshmellomusic/sets/joytime-iii"
        XCTAssertEqual(model.inputKind, .playlist(.soundCloud))

        model.input = "https://www.youtube.com/watch?v=abcdefghijk"
        XCTAssertEqual(model.inputKind, .link("https://www.youtube.com/watch?v=abcdefghijk"))

        model.input = "00:00 A - B\n03:00 C - D"
        XCTAssertEqual(model.inputKind, .tracklist)

        model.input = "not a link"
        XCTAssertEqual(model.inputKind, .invalid)
    }
}
