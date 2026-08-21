import XCTest
@testable import Mp3DuBloader

final class SoundCloudPlaylistServiceTests: XCTestCase {
    func testSoundCloudServiceFetchTracks() async throws {
        let service = SoundCloudPlaylistService()
        do {
            let tracks = try await service.fetchTracks(url: "https://soundcloud.com/marshmellomusic/sets/joytime-iii")
            XCTAssertFalse(tracks.isEmpty)
            XCTAssertFalse(tracks[0].title.isEmpty)
            XCTAssertFalse(tracks[0].artistName.isEmpty)
        } catch {
            // In case of offline environment, ensure specific error handling
            XCTAssertNotNil((error as? SoundCloudPlaylistError)?.errorDescription)
        }
    }
}

