import XCTest
@testable import Mp3DuBloader

final class AppUpdateManagerTests: XCTestCase {
    @MainActor
    func testSemverComparison() {
        let updater = AppUpdateManager.shared
        XCTAssertTrue(updater.isRemoteVersionNewer(remote: "v1.0.1", local: "1.0.0"))
        XCTAssertTrue(updater.isRemoteVersionNewer(remote: "1.1.0", local: "1.0.9"))
        XCTAssertTrue(updater.isRemoteVersionNewer(remote: "v2.0.0", local: "1.9.9"))
        XCTAssertFalse(updater.isRemoteVersionNewer(remote: "v1.0.0", local: "1.0.0"))
        XCTAssertFalse(updater.isRemoteVersionNewer(remote: "1.0.0", local: "1.0.1"))
    }

    func testDecodeGitHubRelease() throws {
        let json = """
        {
            "tag_name": "v1.0.0",
            "name": "dubyu.rip v1.0.0 Initial Release",
            "body": "Initial release of dubyu.rip with Spotify and Apple Music support.",
            "html_url": "https://github.com/hophaver/mp3dubloader/releases/tag/v1.0.0",
            "published_at": "2026-08-21T00:00:00Z",
            "assets": [
                {
                    "name": "dubyu.rip.zip",
                    "browser_download_url": "https://github.com/hophaver/mp3dubloader/releases/download/v1.0.0/dubyu.rip.zip"
                }
            ]
        }
        """.data(using: .utf8)!

        let release = try JSONDecoder().decode(GitHubRelease.self, from: json)
        XCTAssertEqual(release.tagName, "v1.0.0")
        XCTAssertEqual(release.name, "dubyu.rip v1.0.0 Initial Release")
        XCTAssertEqual(release.zipDownloadURL?.absoluteString, "https://github.com/hophaver/mp3dubloader/releases/download/v1.0.0/dubyu.rip.zip")
    }
}
