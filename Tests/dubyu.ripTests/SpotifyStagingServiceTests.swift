import XCTest
@testable import dubyu_rip

final class SpotifyStagingServiceTests: XCTestCase {
    private struct ConversionFailed: Error {}

    private var temp: URL!
    private var output: URL!
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        output = temp.appendingPathComponent("output", isDirectory: true)
        root = temp.appendingPathComponent("staging", isDirectory: true)
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try fm.removeItem(at: temp)
    }

    /// Writers prefix the content, so tests can tell which one ran.
    private func service(tags: AudioTags = AudioTags(title: "T", artist: "A")) -> SpotifyStagingService {
        SpotifyStagingService(
            root: root,
            probe: { _ in AudioProbe(duration: 60, tags: tags) },
            convert: { source, target, _ in
                let text = try String(contentsOf: source, encoding: .utf8)
                try ("converted " + text).write(to: target, atomically: false, encoding: .utf8)
                if text == "broken" { throw ConversionFailed() }
            },
            retag: { source, target, tags in
                let text = try String(contentsOf: source, encoding: .utf8)
                try "\(tags.artist ?? "-")/\(tags.title ?? "-") \(text)".write(to: target, atomically: false, encoding: .utf8)
            }
        )
    }

    private func makeItem(_ name: String, content: String = "audio", in folder: URL? = nil) throws -> SpotifyImportItem {
        let dir = folder ?? output!
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return SpotifyImportItem(id: url.path, title: "Title", artist: "Artist", fileURL: url)
    }

    private func prepare(_ items: [SpotifyImportItem], with service: SpotifyStagingService? = nil) async throws -> SpotifyBatch {
        try await (service ?? self.service()).prepare(items, protecting: [output], onProgress: { _, _, _ in })
    }

    private func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    // MARK: Plan

    func testCopyOrConvertPerFormat() {
        for ext in ["mp3", "m4a", "aac", "MP3"] {
            XCTAssertEqual(SpotifyStagingPlan.action(forExtension: ext), .copy, ext)
        }
        for ext in ["opus", "webm", "ogg", "flac", "wav", "mp4", ""] {
            XCTAssertEqual(SpotifyStagingPlan.action(forExtension: ext), .convert, ext)
        }
    }

    func testPlanNamesAreUniqueAndSourcesDistinct() {
        func item(_ path: String) -> SpotifyImportItem {
            SpotifyImportItem(id: UUID().uuidString, title: "", artist: "", fileURL: URL(fileURLWithPath: path))
        }
        let plan = SpotifyStagingPlan.make([
            item("/a/Song.mp3"), item("/b/song.opus"), item("/c/Song (2).mp3"), item("/a/Song.mp3"), item("/d/Song.wav"),
        ])
        XCTAssertEqual(plan.map(\.baseName), ["Song", "song (2)", "Song (2) (2)", "Song (3)"])
    }

    // MARK: Prepare

    func testCopiesConvertsAndLeavesOriginalsUntouched() async throws {
        let items = [try makeItem("a.mp3", content: "one"), try makeItem("b.opus", content: "two")]
        let before = try items.map { try fm.attributesOfItem(atPath: $0.fileURL.path)[.modificationDate] as? Date }

        let batch = try await prepare(items)

        XCTAssertEqual(batch.files.map(\.url.lastPathComponent), ["a.mp3", "b.mp3"])
        XCTAssertEqual(try batch.files.map { try text($0.url) }, ["one", "converted two"])
        XCTAssertTrue(batch.failures.isEmpty)
        XCTAssertEqual(try items.map { try text($0.fileURL) }, ["one", "two"])
        XCTAssertEqual(try items.map { try fm.attributesOfItem(atPath: $0.fileURL.path)[.modificationDate] as? Date }, before)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: output.path).sorted(), ["a.mp3", "b.opus"])
    }

    func testNameClashKeepsBothFiles() async throws {
        let first = try makeItem("Song.mp3", content: "one", in: output.appendingPathComponent("x"))
        let second = try makeItem("Song.flac", content: "two", in: output.appendingPathComponent("y"))
        let batch = try await prepare([first, second])
        XCTAssertEqual(try batch.files.map { try text($0.url) }, ["one", "converted two"])
        XCTAssertEqual(Set(batch.files.map(\.url)).count, 2)
    }

    func testMissingTagsAreFilledFromTheTrack() async throws {
        let mp3 = try makeItem("a.mp3")
        let aac = try makeItem("b.aac")
        let batch = try await prepare([mp3, aac], with: service(tags: AudioTags(title: "Own", artist: nil)))
        XCTAssertEqual(batch.files.map(\.url.lastPathComponent), ["a.mp3", "b.m4a"])
        XCTAssertEqual(try text(batch.files[0].url), "Artist/Own audio")
    }

    func testOneFailureDoesNotStopTheOthers() async throws {
        let batch = try await prepare([try makeItem("bad.wav", content: "broken"), try makeItem("good.mp3")])
        XCTAssertEqual(batch.files.map(\.url.lastPathComponent), ["good.mp3"])
        XCTAssertEqual(batch.failures.map(\.name), ["Artist - Title"])
        XCTAssertFalse(fm.fileExists(atPath: batch.folder.appendingPathComponent("bad.mp3").path))
    }

    func testCancelledBatchIsRemoved() async throws {
        let item = try makeItem("a.mp3")
        let service = self.service()
        let folder = output!
        let task = Task {
            // Cancelled before it starts, so the first check inside prepare throws.
            while !Task.isCancelled { await Task.yield() }
            return try await service.prepare([item], protecting: [folder], onProgress: { _, _, _ in })
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), [])
        XCTAssertTrue(fm.fileExists(atPath: item.fileURL.path))
    }

    // MARK: Cleanup

    func testNextBatchRemovesOnlyOwnFiles() async throws {
        let first = try await prepare([try makeItem("a.mp3"), try makeItem("edited.mp3")])
        let userFile = first.folder.appendingPathComponent("mine.mp3")
        try "mine".write(to: userFile, atomically: true, encoding: .utf8)
        let edited = first.folder.appendingPathComponent("edited.mp3")
        try "changed by the user".write(to: edited, atomically: true, encoding: .utf8)
        // A lookalike folder the app did not create has no manifest.
        let lookalike = root.appendingPathComponent("Batch-mine", isDirectory: true)
        try fm.createDirectory(at: lookalike, withIntermediateDirectories: true)
        try "x".write(to: lookalike.appendingPathComponent("a.mp3"), atomically: true, encoding: .utf8)

        let second = try await prepare([try makeItem("b.mp3")])

        XCTAssertFalse(fm.fileExists(atPath: first.folder.appendingPathComponent("a.mp3").path))
        XCTAssertTrue(fm.fileExists(atPath: userFile.path))
        XCTAssertTrue(fm.fileExists(atPath: edited.path))
        XCTAssertTrue(fm.fileExists(atPath: lookalike.appendingPathComponent("a.mp3").path))
        XCTAssertTrue(fm.fileExists(atPath: second.files[0].url.path))
        XCTAssertTrue(fm.fileExists(atPath: output.appendingPathComponent("a.mp3").path))
    }

    func testUntouchedBatchFolderDisappears() async throws {
        let first = try await prepare([try makeItem("a.mp3")])
        _ = try await prepare([try makeItem("b.mp3")])
        XCTAssertFalse(fm.fileExists(atPath: first.folder.path))
    }

    func testManifestCannotPointOutsideItsFolder() async throws {
        let victim = try makeItem("victim.mp3").fileURL
        let print = try XCTUnwrap(AnalysisCache.fingerprint(victim))
        let folder = root.appendingPathComponent("Batch-forged", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let json = #"{"files":[{"name":"../../output/victim.mp3","mtime":\#(print.mtime),"size":\#(print.size)}]}"#
        try json.write(to: folder.appendingPathComponent(SpotifyStagingService.manifestName), atomically: true, encoding: .utf8)
        service().clearBatches(except: nil, protecting: [])
        XCTAssertTrue(fm.fileExists(atPath: victim.path))
    }

    func testNothingIsClearedWhenStagingIsTheOutputFolder() async throws {
        let first = try await prepare([try makeItem("a.mp3")])
        service().clearBatches(except: nil, protecting: [first.folder])
        XCTAssertTrue(fm.fileExists(atPath: first.files[0].url.path))
    }

    func testStagedCopiesAreNotIndexedAsTracks() throws {
        _ = try makeItem("a.mp3")
        _ = try makeItem("a.mp3", in: output.appendingPathComponent(SpotifyStagingService.folderName))
        XCTAssertEqual(DestinationTrackIndex.collectAudioFiles(in: output).count, 1)
    }

    // MARK: Probe and texts

    func testProbeReadsStreamTagsButNotChapters() {
        let probe = AudioProbe.parse("""
        Input #0, ogg, from '/x/a.opus':
          Duration: 01:02:03.50, start: 0.007500, bitrate: 128 kb/s
          Chapters:
            Chapter #0:0: start 0.000000, end 10.000000
              Metadata:
                title           : Intro
          Stream #0:0(eng): Audio: opus, 48000 Hz, stereo, fltp
              Metadata:
                TITLE           : Real: Title
                ARTIST          : Someone
        At least one output file must be specified
        """)
        XCTAssertEqual(probe, AudioProbe(duration: 3723.5, tags: AudioTags(title: "Real: Title", artist: "Someone")))
        XCTAssertNil(AudioProbe.parse("/x/a.mp3: No such file or directory"))
    }

    func testTotalLength() {
        let url = URL(fileURLWithPath: "/x")
        func files(_ durations: Double?...) -> [SpotifyStagedFile] { durations.map { SpotifyStagedFile(url: url, duration: $0) } }
        XCTAssertEqual(SpotifyImportGuide.totalLength(files(200, 100)), "5 min")
        XCTAssertEqual(SpotifyImportGuide.totalLength(files(3600, 300)), "1 h 5 min")
        XCTAssertEqual(SpotifyImportGuide.totalLength(files(120, nil)), "at least 2 min (1 of unknown length)")
        XCTAssertEqual(SpotifyImportGuide.totalLength(files(nil)), "unknown")
        XCTAssertFalse(SpotifyImportGuide.capNote(files(3600)).contains("over"))
        XCTAssertTrue(SpotifyImportGuide.capNote(files(11 * 3600)).contains("over the Free cap"))
        XCTAssertTrue(SpotifyImportGuide.capNote(files(101 * 3600)).contains("over both"))
    }
}
