import XCTest
@testable import Mp3DuBloader

final class DestinationTrackIndexTests: XCTestCase {
    func testIndexContainsMatch() {
        var index = DestinationTrackIndex(keys: [])
        index.insert(artist: "Daft Punk", title: "Get Lucky")

        let track1 = Track(id: "1", title: "Get Lucky", artistName: "Daft Punk", albumName: "Random Access Memories")
        XCTAssertTrue(index.contains(track: track1))

        let track2 = Track(id: "2", title: "One More Time", artistName: "Daft Punk", albumName: "Discovery")
        XCTAssertFalse(index.contains(track: track2))
    }

    func testIndexBuildWithTemporaryFolder() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Create dummy audio files with filename pattern
        let file1 = tempDir.appendingPathComponent("The Beatles - Yesterday.mp3")
        let file2 = tempDir.appendingPathComponent("Queen - Bohemian Rhapsody.m4a")
        let nonAudio = tempDir.appendingPathComponent("notes.txt")

        try Data().write(to: file1)
        try Data().write(to: file2)
        try Data("some notes".utf8).write(to: nonAudio)

        let index = try await DestinationTrackIndex.build(folder: tempDir)

        let track1 = Track(id: "1", title: "Yesterday", artistName: "The Beatles")
        let track2 = Track(id: "2", title: "Bohemian Rhapsody", artistName: "Queen")
        let track3 = Track(id: "3", title: "Help!", artistName: "The Beatles")

        XCTAssertTrue(index.contains(track: track1))
        XCTAssertTrue(index.contains(track: track2))
        XCTAssertFalse(index.contains(track: track3))
    }

    func testIndexBuildOnNonExistentFolderThrows() async {
        let fake = URL(fileURLWithPath: "/non/existent/path/xyz_\(UUID().uuidString)")
        do {
            _ = try await DestinationTrackIndex.build(folder: fake)
            XCTFail("Should have thrown notDirectory error")
        } catch {
            XCTAssertTrue(error is DestinationTrackIndexError)
        }
    }
}
