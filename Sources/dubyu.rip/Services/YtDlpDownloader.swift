import Foundation

enum YtDlpError: LocalizedError {
    case ytDlpNotFound
    case ffmpegNotFound
    case exited(Int32, String)
    case noMatch(String)
    case metadata(String)

    var errorDescription: String? {
        switch self {
        case .ytDlpNotFound:
            return "yt-dlp not found. Place it in Resources/Binaries or install via Homebrew."
        case .ffmpegNotFound:
            return "ffmpeg not found. Place it in Resources/Binaries or install via Homebrew."
        case .exited(let code, let log):
            return YtDlpDownloader.conciseError(from: log) ?? "yt-dlp exited with code \(code)"
        case .noMatch(let query):
            return "No match found for “\(query)”."
        case .metadata(let msg):
            return msg
        }
    }
}

struct YtDlpDownloader: Sendable {
    let ytDlp: URL
    let ffmpeg: URL

    init() throws {
        guard let y = ToolLocator.ytDlpExecutableURL() else { throw YtDlpError.ytDlpNotFound }
        guard let f = ToolLocator.ffmpegExecutableURL() else { throw YtDlpError.ffmpegNotFound }
        ytDlp = y
        ffmpeg = f
    }

    // MARK: - Naming

    static func sanitizeForFilename(_ string: String) -> String {
        let invalidCharacters = CharacterSet(charactersIn: "/:\\?*\"<>|")
        let cleaned = string.components(separatedBy: invalidCharacters).joined(separator: "_")
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".")))
        return trimmed.isEmpty ? "Unknown" : String(trimmed.prefix(180))
    }

    /// `Artist - Title`, or just `Title` when there is no artist.
    static func baseFileName(artist: String, title: String) -> String {
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = sanitizeForFilename(title)
        return a.isEmpty ? t : "\(sanitizeForFilename(a)) - \(t)"
    }

    /// Pulls the last `ERROR:` line out of yt-dlp output.
    static func conciseError(from log: String) -> String? {
        let lines = log.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        if let err = lines.last(where: { $0.hasPrefix("ERROR:") }) {
            var msg = String(err.dropFirst("ERROR:".count)).trimmingCharacters(in: .whitespaces)
            if let r = msg.range(of: #"^\[[^\]]+\] [^:]+: "#, options: .regularExpression) {
                msg.removeSubrange(r)
            }
            return String(msg.prefix(200))
        }
        return lines.last(where: { !$0.isEmpty }).map { String($0.prefix(200)) }
    }

    // MARK: - Search / metadata

    /// Candidate YouTube video IDs for a query (flat search: fast, no per-result extraction).
    func searchCandidateVideoIDs(query: String, maxCount: Int = 5) async throws -> [String] {
        let result = try await ProcessRunner.run(
            ytDlp,
            ["--flat-playlist", "--no-warnings", "--print", "%(id)s", "ytsearch\(maxCount):\(query)"],
            timeout: 60
        )
        return result.stdoutString.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.contains(" ") && (5...20).contains($0.count) }
    }

    /// `yt-dlp -J` for a single URL. Returns the decoded JSON object.
    func fetchMetadata(url: String) async throws -> [String: Any] {
        let result = try await ProcessRunner.run(
            ytDlp,
            ["-J", "--no-playlist", "--flat-playlist", "--no-warnings", url],
            timeout: 120
        )
        guard result.status == 0,
              let json = try? JSONSerialization.jsonObject(with: result.stdout) as? [String: Any] else {
            throw YtDlpError.metadata(Self.conciseError(from: result.stderrString) ?? "Could not read metadata for this link.")
        }
        return json
    }

    // MARK: - Download

    /// Downloads `url` as audio to `destinationDir/<baseName>.<ext>` and returns the final file.
    func downloadAudio(
        url: String,
        baseName: String,
        format: AudioFormat,
        destinationDir: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil,
        onLogLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> URL {
        try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        let template = baseName.replacingOccurrences(of: "%", with: "%%") + ".%(ext)s"

        var args: [String] = [
            "--no-playlist",
            "--no-warnings",
            "--newline",
            "--progress",
            "--embed-metadata",
            "--force-overwrites",
            "--ffmpeg-location", ffmpeg.path,
            "--print", "after_move:filepath",
            "-o", template,
            "-f", "bestaudio/best",
            "-x",
        ]
        switch format {
        case .best: args += ["--audio-format", "best", "--audio-quality", "0"]
        case .mp3: args += ["--audio-format", "mp3", "--audio-quality", "0"]
        case .m4a: args += ["--audio-format", "m4a", "--audio-quality", "0"]
        case .opus: args += ["--audio-format", "opus", "--audio-quality", "0"]
        case .flac: args += ["--audio-format", "flac"]
        }
        args.append(url)

        let progress = ProgressThrottle(onProgress)
        let handle: @Sendable (String) -> Void = { line in
            if line.hasPrefix("[download]") {
                if let r = line.range(of: #"([0-9]+(?:\.[0-9]+)?)%"#, options: .regularExpression),
                   let v = Double(line[r].dropLast()) {
                    progress.report(min(max(v / 100 * 0.9, 0.03), 0.9))
                }
                return
            }
            if line.contains("[ExtractAudio]") || line.contains("[Metadata]") {
                progress.report(0.95)
            }
            onLogLine?(line)
        }

        let result = try await ProcessRunner.run(
            ytDlp, args,
            workingDirectory: destinationDir,
            onStdoutLine: handle,
            onStderrLine: handle
        )
        try Task.checkCancellation()
        guard result.status == 0 else {
            throw YtDlpError.exited(result.status, result.stderrString + "\n" + result.stdoutString)
        }

        let printed = result.stdoutString.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last(where: { $0.hasPrefix("/") && FileManager.default.fileExists(atPath: $0) })
        if let printed { return URL(fileURLWithPath: printed) }
        if let found = Self.existingFile(baseName: baseName, in: destinationDir) { return found }
        throw YtDlpError.exited(result.status, "Download finished but the file was not found.")
    }

    /// Finds `<baseName>.<audio ext>` in a folder.
    static func existingFile(baseName: String, in dir: URL) -> URL? {
        let exts = ["mp3", "m4a", "opus", "flac", "ogg", "webm", "wav", "aac"]
        for ext in exts {
            let u = dir.appendingPathComponent("\(baseName).\(ext)")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }
}

/// Drops progress callbacks that change by less than 1% to keep UI updates cheap.
final class ProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var last: Double = -1
    private let sink: (@Sendable (Double) -> Void)?

    init(_ sink: (@Sendable (Double) -> Void)?) { self.sink = sink }

    func report(_ value: Double) {
        lock.lock()
        let send = abs(value - last) >= 0.01
        if send { last = value }
        lock.unlock()
        if send { sink?(value) }
    }
}
