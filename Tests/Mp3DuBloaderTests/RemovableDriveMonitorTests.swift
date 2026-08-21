import XCTest
@testable import Mp3DuBloader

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
        NSPasteboard.general.setString("https://google.com", forType: .string)

        model.pasteFromClipboard()
        XCTAssertNotNil(model.pasteAlertMessage)
        XCTAssertTrue(model.pasteAlertMessage!.contains("not contain a supported"))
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
        let track = Track(id: "1", title: "Song", artistName: "Artist")
        model.tracks = [track]
        model.trackStatuses = ["1": .completed]
        model.playlistURL = "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"

        model.clearTracks()
        XCTAssertTrue(model.tracks.isEmpty)
        XCTAssertTrue(model.trackStatuses.isEmpty)
    }

    @MainActor
    func testLinkValidationState() {
        let model = AppViewModel()
        model.playlistURL = ""
        XCTAssertEqual(model.linkValidationState, .empty)

        model.playlistURL = "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"
        XCTAssertEqual(model.linkValidationState, .validSpotify)

        model.playlistURL = "https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb"
        XCTAssertEqual(model.linkValidationState, .validAppleMusic)

        model.playlistURL = "https://soundcloud.com/marshmellomusic/sets/joytime-iii"
        XCTAssertEqual(model.linkValidationState, .validSoundCloud)

        model.playlistURL = "https://randomsite.com/notaplaylist"
        XCTAssertEqual(model.linkValidationState, .invalid)
    }
}
