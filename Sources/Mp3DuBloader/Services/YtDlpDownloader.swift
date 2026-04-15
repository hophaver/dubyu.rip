import Foundation

enum YtDlpError: LocalizedError {
    case ytDlpNotFound
    case ffmpegNotFound
    case exited(Int32, String)

    var errorDescription: String? {
        switch self {
        case .ytDlpNotFound:
            return "yt-dlp not found. Place it in Resources/Binaries or install via Homebrew (see README)."
        case .ffmpegNotFound:
            return "ffmpeg not found. Place it in Resources/Binaries or install via Homebrew (see README)."
        case .exited(let code, let log):
            return "yt-dlp exited with code \(code): \(log)"
        }
    }
}

struct YtDlpDownloader: Sendable {
    private let ytDlp: URL
    private let ffmpeg: URL

    init() throws {
        guard let y = ToolLocator.ytDlpExecutableURL() else { throw YtDlpError.ytDlpNotFound }
        guard let f = ToolLocator.ffmpegExecutableURL() else { throw YtDlpError.ffmpegNotFound }
        ytDlp = y
        ffmpeg = f
    }

    func download(
        track: Track,
        format: AudioFormat,
        destinationDir: URL,
        onLogLine: @escaping @Sendable (String) -> Void
    ) async throws {
        let query = track.searchQuery
        let urlArg = "ytsearch1:\(query)"

        var args: [String] = [
            "--no-playlist",
            "--no-warnings",
            "--newline",
            "--ffmpeg-location", ffmpeg.deletingLastPathComponent().path,
            "-o", "%(artist)s - %(title)s.%(ext)s"
        ]

        switch format {
        case .best:
            args += ["-f", "bestaudio/best", "-x", "--audio-format", "best", "--audio-quality", "0"]
        case .mp3:
            args += ["-f", "bestaudio/best", "-x", "--audio-format", "mp3", "--audio-quality", "0"]
        case .m4a:
            args += ["-f", "bestaudio/best", "-x", "--audio-format", "m4a", "--audio-quality", "0"]
        case .opus:
            args += ["-f", "bestaudio/best", "-x", "--audio-format", "opus", "--audio-quality", "0"]
        case .flac:
            args += ["-f", "bestaudio/best", "-x", "--audio-format", "flac"]
        }

        args.append(urlArg)

        let log = try await runProcess(executable: ytDlp, arguments: args, workingDirectory: destinationDir, onLogLine: onLogLine)
        if log.exitCode != 0 {
            throw YtDlpError.exited(log.exitCode, log.output)
        }
    }

    private struct ProcessLog: Sendable {
        let exitCode: Int32
        let output: String
    }

    private func runProcess(
        executable: URL,
        arguments: [String],
        workingDirectory: URL,
        onLogLine: @escaping @Sendable (String) -> Void
    ) async throws -> ProcessLog {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                process.currentDirectoryURL = workingDirectory

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                process.standardInput = FileHandle.nullDevice

                var collected = Data()
                pipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if data.isEmpty { return }
                    collected.append(data)
                    if let chunk = String(data: data, encoding: .utf8) {
                        for line in chunk.split(whereSeparator: \.isNewline) {
                            let s = String(line)
                            if !s.isEmpty { onLogLine(s) }
                        }
                    }
                }

                do {
                    try process.run()
                    process.waitUntilExit()
                    pipe.fileHandleForReading.readabilityHandler = nil
                    let rest = pipe.fileHandleForReading.readDataToEndOfFile()
                    if !rest.isEmpty {
                        collected.append(rest)
                        if let chunk = String(data: rest, encoding: .utf8) {
                            for line in chunk.split(whereSeparator: \.isNewline) {
                                let s = String(line)
                                if !s.isEmpty { onLogLine(s) }
                            }
                        }
                    }
                    let text = String(data: collected, encoding: .utf8) ?? ""
                    continuation.resume(returning: ProcessLog(exitCode: process.terminationStatus, output: text))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
