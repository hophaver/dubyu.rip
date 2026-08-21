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

    private func sanitizeForFilename(_ string: String) -> String {
        let invalidCharacters = CharacterSet(charactersIn: "/:\\?*\"<>|")
        let cleaned = string.components(separatedBy: invalidCharacters).joined(separator: "_")
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".")))
        return trimmed.isEmpty ? "Unknown" : trimmed
    }

    /// Finds candidate video IDs for a track search query (up to maxCount results)
    func searchCandidateVideoIDs(query: String, maxCount: Int = 10) async throws -> [String] {
        let args = [
            "--no-playlist",
            "--no-warnings",
            "--print", "%(id)s",
            "ytsearch\(maxCount):\(query)"
        ]

        let process = Process()
        let pipe = Pipe()
        process.executableURL = ytDlp
        process.arguments = args
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        try process.run()
        process.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(decoding: data, as: UTF8.self)
        let ids = output.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.contains(" ") && $0.count >= 5 && $0.count <= 20 }
        return ids
    }

    @discardableResult
    func download(
        track: Track,
        format: AudioFormat,
        destinationDir: URL,
        blacklistedVideoIDs: Set<String> = [],
        onProgress: (@Sendable (Double) -> Void)? = nil,
        onLogLine: @escaping @Sendable (String) -> Void
    ) async throws -> String? {
        var chosenVideoId: String? = nil

        // Find non-blacklisted candidates
        let candidates = (try? await searchCandidateVideoIDs(query: track.searchQuery, maxCount: 10)) ?? []
        let filtered = candidates.filter { !blacklistedVideoIDs.contains($0) }

        let urlArg: String
        if let directURL = track.sourceURL, blacklistedVideoIDs.isEmpty, !directURL.isEmpty {
            urlArg = directURL
        } else if let nextBest = filtered.first {
            chosenVideoId = nextBest
            urlArg = "https://www.youtube.com/watch?v=\(nextBest)"
            if !blacklistedVideoIDs.isEmpty {
                onLogLine("Selected alternative match (ID: \(nextBest)), excluding \(blacklistedVideoIDs.count) rejected candidate(s).")
            }
        } else if !blacklistedVideoIDs.isEmpty {
            // Fallback alternative query
            let altQuery = "\(track.artistName) \(track.title) official audio"
            let altCandidates = (try? await searchCandidateVideoIDs(query: altQuery, maxCount: 10)) ?? []
            let altFiltered = altCandidates.filter { !blacklistedVideoIDs.contains($0) }
            if let altId = altFiltered.first {
                chosenVideoId = altId
                urlArg = "https://www.youtube.com/watch?v=\(altId)"
                onLogLine("Found alternative match via audio search (ID: \(altId)).")
            } else {
                urlArg = "ytsearch1:\(altQuery)"
            }
        } else {
            urlArg = "ytsearch1:\(track.searchQuery)"
        }

        let artist = sanitizeForFilename(track.artistName)
        let title = sanitizeForFilename(track.title)
        let escapedArtist = artist.replacingOccurrences(of: "%", with: "%%")
        let escapedTitle = title.replacingOccurrences(of: "%", with: "%%")
        let outputTemplate = "\(escapedArtist) - \(escapedTitle).%(ext)s"

        var args: [String] = [
            "--no-playlist",
            "--no-warnings",
            "--newline",
            "--embed-metadata",
            "--force-overwrites",
            "--ffmpeg-location", ffmpeg.path,
            "-o", outputTemplate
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

        let log = try await runProcess(
            executable: ytDlp,
            arguments: args,
            workingDirectory: destinationDir,
            onProgress: onProgress,
            onLogLine: onLogLine
        )
        if log.exitCode != 0 {
            throw YtDlpError.exited(log.exitCode, log.output)
        }

        return chosenVideoId
    }

    private struct ProcessLog: Sendable {
        let exitCode: Int32
        let output: String
    }

    private final class LogBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func append(_ chunk: Data) {
            lock.lock()
            defer { lock.unlock() }
            data.append(chunk)
        }

        var string: String {
            lock.lock()
            defer { lock.unlock() }
            return String(data: data, encoding: .utf8) ?? ""
        }
    }

    private func runProcess(
        executable: URL,
        arguments: [String],
        workingDirectory: URL,
        onProgress: (@Sendable (Double) -> Void)?,
        onLogLine: @escaping @Sendable (String) -> Void
    ) async throws -> ProcessLog {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        let buffer = LogBuffer()

        let handleLine: @Sendable (String) -> Void = { s in
            if s.isEmpty { return }
            onLogLine(s)

            if s.contains("[download]") {
                if let match = s.range(of: #"\b([0-9]+(?:\.[0-9]+)?)%"#, options: .regularExpression) {
                    let rawPercent = String(s[match].dropLast())
                    if let val = Double(rawPercent) {
                        let frac = min(max(val / 100.0, 0.05), 1.0)
                        onProgress?(frac)
                    }
                }
            } else if s.contains("[ExtractAudio]") || s.contains("[Merger]") {
                onProgress?(0.95)
            }
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if data.isEmpty { return }
                    buffer.append(data)
                    if let chunk = String(data: data, encoding: .utf8) {
                        for line in chunk.split(whereSeparator: \.isNewline) {
                            let s = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                            handleLine(s)
                        }
                    }
                }

                do {
                    try process.run()
                } catch {
                    pipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                    return
                }

                DispatchQueue.global(qos: .userInitiated).async {
                    process.waitUntilExit()
                    pipe.fileHandleForReading.readabilityHandler = nil
                    let rest = pipe.fileHandleForReading.readDataToEndOfFile()
                    if !rest.isEmpty {
                        buffer.append(rest)
                        if let chunk = String(data: rest, encoding: .utf8) {
                            for line in chunk.split(whereSeparator: \.isNewline) {
                                let s = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                                handleLine(s)
                            }
                        }
                    }
                    continuation.resume(returning: ProcessLog(exitCode: process.terminationStatus, output: buffer.string))
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }
}
