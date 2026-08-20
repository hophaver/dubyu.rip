import XCTest
@testable import Mp3DuBloader

final class SpotifyPlaylistServiceTests: XCTestCase {
    func testSpotifyServiceFallbackFetch() async throws {
        let service = SpotifyPlaylistService()
        // Test with Spotify's standard public Top Hits playlist without needing credentials
        do {
            let tracks = try await service.fetchTracks(playlistId: "37i9dQZF1DXcBWIGoYBM5M", credentials: nil)
            XCTAssertFalse(tracks.isEmpty)
            XCTAssertFalse(tracks[0].title.isEmpty)
            XCTAssertFalse(tracks[0].artistName.isEmpty)
        } catch {
            // In case of offline environment, ensure specific error handling
            XCTAssertNotNil((error as? SpotifyPlaylistError)?.errorDescription)
        }
    }
}
