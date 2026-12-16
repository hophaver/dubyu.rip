import XCTest
@testable import dubyu_rip

final class AppSecretsTests: XCTestCase {
    func testMissingSecretsThrowInformativeError() {
        // Clear environment variables temporarily for test if needed
        let originalSpotifyID = ProcessInfo.processInfo.environment["SPOTIFY_CLIENT_ID"]
        if originalSpotifyID == nil {
            XCTAssertThrowsError(try AppSecretsLoader.spotify()) { error in
                guard let secretsError = error as? AppSecretsError else {
                    XCTFail("Expected AppSecretsError but got \(error)")
                    return
                }
                XCTAssertNotNil(secretsError.errorDescription)
                XCTAssertTrue(secretsError.errorDescription!.contains("SPOTIFY_CLIENT_ID"))
            }
        }
    }

    func testSaveAndClearSpotify() throws {
        AppSecretsLoader.saveSpotify(clientId: "test_client_id_123", clientSecret: "test_secret_456")
        XCTAssertTrue(AppSecretsLoader.isSpotifyConfigured())
        let creds = try AppSecretsLoader.spotify()
        XCTAssertEqual(creds.clientId, "test_client_id_123")
        XCTAssertEqual(creds.clientSecret, "test_secret_456")

        AppSecretsLoader.clearSpotify()
        XCTAssertFalse(AppSecretsLoader.isSpotifyConfigured())
    }

    func testCleanPEM() {
        let raw = "  -----BEGIN PRIVATE KEY-----\\nTEST_DUMMY_MOCK_PRIVATE_KEY_DATA\\n-----END PRIVATE KEY-----  "
        let cleaned = AppSecretsLoader.cleanPEM(raw)
        XCTAssertFalse(cleaned.contains("\\n"))
        XCTAssertTrue(cleaned.contains("\n"))
        XCTAssertTrue(cleaned.hasPrefix("-----BEGIN PRIVATE KEY-----"))
        XCTAssertTrue(cleaned.contains("TEST_DUMMY_MOCK_PRIVATE_KEY_DATA"))
    }

    func testAudioFormatCases() {
        XCTAssertEqual(AudioFormat.allCases.count, 5)
        for format in AudioFormat.allCases {
            XCTAssertFalse(format.label.isEmpty)
            XCTAssertFalse(format.id.isEmpty)
        }
    }
}
