import XCTest
@testable import dubyu_rip

/// Serves canned responses per URL path; records requests.
final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, Data))?
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var req = request
        if req.httpBody == nil, let stream = req.httpBodyStream {
            stream.open()
            var body = Data()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                body.append(buf, count: n)
            }
            stream.close()
            req.httpBody = body
        }
        Self.requests.append(req)
        let (status, data) = Self.handler?(req) ?? (500, Data())
        let resp = HTTPURLResponse(url: req.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class CobaltClientTests: XCTestCase {
    var session: URLSession!

    override func setUp() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        session = URLSession(configuration: config)
        MockURLProtocol.requests = []
    }

    func testSettingsValidation() {
        XCTAssertFalse(CobaltSettings.empty.isConfigured)
        var s = CobaltSettings(instanceURL: "cobalt.example.com", apiKey: "", authScheme: .apiKey)
        XCTAssertEqual(s.baseURL?.absoluteString, "https://cobalt.example.com")
        XCTAssertNil(s.authorizationHeader)
        s.apiKey = " abc "
        XCTAssertEqual(s.authorizationHeader, "Api-Key abc")
        s.authScheme = .bearer
        XCTAssertEqual(s.authorizationHeader, "Bearer abc")
        XCTAssertFalse(CobaltSettings(instanceURL: "ftp://x", apiKey: "", authScheme: .apiKey).isConfigured)
    }

    func testSettingsPersistence() {
        let defaults = UserDefaults(suiteName: "cobalt-test-\(UUID())")!
        let s = CobaltSettings(instanceURL: "https://c.example", apiKey: "k", authScheme: .bearer)
        s.save(defaults)
        XCTAssertEqual(CobaltSettings.load(defaults), s)
    }

    func testRequestShape() throws {
        let client = CobaltClient(settings: .init(instanceURL: "https://c.example/", apiKey: "key", authScheme: .apiKey), session: session)
        let req = try client.makeRequest(url: "https://soundcloud.com/a/b", format: .mp3)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.url?.absoluteString, "https://c.example/")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Api-Key key")
        let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: String]
        XCTAssertEqual(body["url"], "https://soundcloud.com/a/b")
        XCTAssertEqual(body["downloadMode"], "audio")
        XCTAssertEqual(body["audioFormat"], "mp3")
        XCTAssertEqual(body["audioBitrate"], "320")

        XCTAssertThrowsError(try CobaltClient(settings: .empty).makeRequest(url: "x", format: .best))
    }

    func testParseResponses() throws {
        XCTAssertEqual(try CobaltClient.parse(Data(#"{"status":"tunnel","url":"https://c.example/tunnel?id=1","filename":"a.mp3"}"#.utf8)),
                       .file(url: URL(string: "https://c.example/tunnel?id=1")!, filename: "a.mp3"))
        XCTAssertEqual(try CobaltClient.parse(Data(#"{"status":"redirect","url":"https://cdn.example/x.opus","filename":"x.opus"}"#.utf8)),
                       .file(url: URL(string: "https://cdn.example/x.opus")!, filename: "x.opus"))
        XCTAssertEqual(try CobaltClient.parse(Data(#"{"status":"error","error":{"code":"error.api.service.unsupported","context":{"service":"foo"}}}"#.utf8)),
                       .error(code: "error.api.service.unsupported", service: "foo"))
        XCTAssertEqual(try CobaltClient.parse(Data(#"{"status":"picker","picker":[{"type":"photo","url":"https://x/1.jpg"}],"audio":"https://x/a.mp3","audioFilename":"a.mp3"}"#.utf8)),
                       .picker(audio: URL(string: "https://x/a.mp3"), filename: "a.mp3"))
        XCTAssertEqual(try CobaltClient.parse(Data(#"{"status":"local-processing","type":"merge","tunnel":[]}"#.utf8)), .localProcessing)
        XCTAssertThrowsError(try CobaltClient.parse(Data("nope".utf8)))
    }

    func testErrorMessages() {
        XCTAssertTrue(CobaltClient.message(for: "error.api.auth.jwt.missing", service: nil).contains("Turnstile"))
        XCTAssertTrue(CobaltClient.message(for: "error.api.rate_exceeded", service: nil).contains("rate"))
        XCTAssertEqual(CobaltClient.message(for: "error.api.weird", service: nil), "error.api.weird")
    }

    func testResolveThrowsAPIError() async {
        MockURLProtocol.handler = { _ in (400, Data(#"{"status":"error","error":{"code":"error.api.auth.jwt.missing"}}"#.utf8)) }
        let client = CobaltClient(settings: .init(instanceURL: "https://c.example", apiKey: "", authScheme: .apiKey), session: session)
        do {
            _ = try await client.resolve(url: "https://x", format: .best)
            XCTFail("expected error")
        } catch let e as CobaltError {
            XCTAssertEqual(e, .api(code: "error.api.auth.jwt.missing", service: nil))
        } catch {
            XCTFail("\(error)")
        }
    }

    func testDownloadAudioWritesNamedFile() async throws {
        let audio = Data(repeating: 7, count: 1024)
        MockURLProtocol.handler = { req in
            if req.httpMethod == "POST" {
                return (200, Data(#"{"status":"tunnel","url":"https://c.example/tunnel?id=9","filename":"whatever.opus"}"#.utf8))
            }
            return (200, audio)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let client = CobaltClient(settings: .init(instanceURL: "https://c.example", apiKey: "", authScheme: .apiKey), session: session)
        let file = try await client.downloadAudio(url: "https://x", baseName: "Artist - Title", format: .opus, destinationDir: dir)
        XCTAssertEqual(file.lastPathComponent, "Artist - Title.opus")
        XCTAssertEqual(try Data(contentsOf: file), audio)
        XCTAssertEqual(MockURLProtocol.requests.count, 2)
    }

    func testInfo() async throws {
        MockURLProtocol.handler = { _ in (200, Data(#"{"cobalt":{"version":"11.7.1","services":["soundcloud","vimeo"]},"git":{}}"#.utf8)) }
        let client = CobaltClient(settings: .init(instanceURL: "https://c.example", apiKey: "", authScheme: .apiKey), session: session)
        let info = try await client.info()
        XCTAssertEqual(info, .init(version: "11.7.1", services: ["soundcloud", "vimeo"]))
    }
}

final class DownloadHelpersTests: XCTestCase {
    func testBaseFileName() {
        XCTAssertEqual(YtDlpDownloader.baseFileName(artist: "AC/DC", title: "T.N.T."), "AC_DC - T.N.T")
        XCTAssertEqual(YtDlpDownloader.baseFileName(artist: "", title: "Solo"), "Solo")
    }

    func testConciseError() {
        let log = "[youtube] abc: Downloading webpage\nERROR: [youtube] abc: Video unavailable. This video is private"
        XCTAssertEqual(YtDlpDownloader.conciseError(from: log), "Video unavailable. This video is private")
    }

    func testIndexFileLookup() {
        var index = DestinationTrackIndex()
        let f = URL(fileURLWithPath: "/tmp/Artist - Song.opus")
        index.insert(artist: "Artist", title: "Song", file: f)
        XCTAssertEqual(index.fileURL(for: Track(id: "1", title: "song", artistName: "ARTIST")), f)
        XCTAssertNil(index.fileURL(for: Track(id: "2", title: "Other", artistName: "Artist")))
    }

    func testProcessRunnerLargeOutputDoesNotDeadlock() async throws {
        // > 64 KB on stdout used to deadlock waitUntilExit-before-read code paths.
        let out = try await ProcessRunner.run(URL(fileURLWithPath: "/bin/sh"), ["-c", "yes a | head -c 300000; echo err >&2"])
        XCTAssertEqual(out.status, 0)
        XCTAssertEqual(out.stdout.count, 300000)
        XCTAssertEqual(out.stderrString.trimmingCharacters(in: .whitespacesAndNewlines), "err")
    }

    func testProcessRunnerCancellation() async throws {
        let task = Task { try await ProcessRunner.run(URL(fileURLWithPath: "/bin/sleep"), ["30"]) }
        try await Task.sleep(nanoseconds: 200_000_000)
        task.cancel()
        let start = Date()
        let result = try await task.value
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertNotEqual(result.status, 0)
    }

    func testLimiterBoundsConcurrency() async {
        let limiter = AsyncLimiter(limit: 3)
        let counter = Counter()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<12 {
                group.addTask {
                    await limiter.run {
                        await counter.enter()
                        try? await Task.sleep(nanoseconds: 20_000_000)
                        await counter.leave()
                    }
                }
            }
        }
        let peak = await counter.peak
        XCTAssertEqual(peak, 3)
    }
}

actor Counter {
    var current = 0
    var peak = 0
    func enter() { current += 1; peak = max(peak, current) }
    func leave() { current -= 1 }
}
