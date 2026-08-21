import XCTest
@testable import dubyu_rip

final class AudioConverterServiceTests: XCTestCase {
    func testConverterAudioFormats() {
        let formats = ConverterAudioFormat.allCases
        XCTAssertEqual(formats.count, 5)
        XCTAssertTrue(formats.contains(.mp3))
        XCTAssertTrue(formats.contains(.m4a))
        XCTAssertTrue(formats.contains(.flac))
        XCTAssertTrue(formats.contains(.opus))
        XCTAssertTrue(formats.contains(.wav))

        XCTAssertTrue(ConverterAudioFormat.mp3.ffmpegArgs.contains("libmp3lame"))
        XCTAssertTrue(ConverterAudioFormat.flac.ffmpegArgs.contains("flac"))
        XCTAssertTrue(ConverterAudioFormat.opus.ffmpegArgs.contains("libopus"))
        XCTAssertTrue(ConverterAudioFormat.wav.ffmpegArgs.contains("pcm_s16le"))
    }

    func testConverterFileItemInitialization() {
        let tempDir = FileManager.default.temporaryDirectory
        let sampleFile = tempDir.appendingPathComponent("test_track.mp3")
        try? "test audio content".write(to: sampleFile, atomically: true, encoding: .utf8)

        let item = ConverterFileItem(url: sampleFile)
        XCTAssertEqual(item.filename, "test_track.mp3")
        XCTAssertEqual(item.inputExtension, "MP3")
        XCTAssertFalse(item.fileSizeString.isEmpty)

        try? FileManager.default.removeItem(at: sampleFile)
    }

    func testCollectSupportedFiles() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let file1 = tempDir.appendingPathComponent("song1.mp3")
        let file2 = tempDir.appendingPathComponent("song2.wav")
        let file3 = tempDir.appendingPathComponent("doc.pdf")
        try? "mp3".write(to: file1, atomically: true, encoding: .utf8)
        try? "wav".write(to: file2, atomically: true, encoding: .utf8)
        try? "pdf".write(to: file3, atomically: true, encoding: .utf8)

        let collected = AudioConverterService.collectSupportedFiles(from: [tempDir])
        XCTAssertEqual(collected.count, 2)
        XCTAssertTrue(collected.contains(where: { $0.filename == "song1.mp3" }))
        XCTAssertTrue(collected.contains(where: { $0.filename == "song2.wav" }))
        XCTAssertFalse(collected.contains(where: { $0.filename == "doc.pdf" }))

        try? FileManager.default.removeItem(at: tempDir)
    }
}
