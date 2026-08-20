import XCTest
@testable import Mp3DuBloader

final class ToolLocatorTests: XCTestCase {
    func testFindSystemExecutable() {
        // "sh" and "ls" are standard binaries on macOS that should always exist
        let shURL = ToolLocator.findExecutable(names: ["sh"])
        XCTAssertNotNil(shURL)
    }

    func testFindYtDlpAndFFmpeg() {
        let ytDlp = ToolLocator.ytDlpExecutableURL()
        XCTAssertNotNil(ytDlp, "yt-dlp should be discoverable via bundle or PATH")
        let ffmpeg = ToolLocator.ffmpegExecutableURL()
        XCTAssertNotNil(ffmpeg, "ffmpeg should be discoverable via bundle or PATH")
    }

    func testFindNonExistentExecutable() {
        let fake = ToolLocator.findExecutable(names: ["this_binary_does_not_exist_xyz_12345"])
        XCTAssertNil(fake)
    }
}
