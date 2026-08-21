import Foundation

public enum ConverterAudioFormat: String, CaseIterable, Identifiable, Sendable {
    case mp3 = "mp3"
    case m4a = "m4a"
    case flac = "flac"
    case opus = "opus"
    case wav = "wav"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mp3: return "MP3 (320 kbps)"
        case .m4a: return "M4A / AAC (256 kbps)"
        case .flac: return "FLAC (Lossless)"
        case .opus: return "Opus (160 kbps)"
        case .wav: return "WAV (Uncompressed)"
        }
    }

    public var fileExtension: String { rawValue }

    public var ffmpegArgs: [String] {
        switch self {
        case .mp3:
            return ["-c:a", "libmp3lame", "-b:a", "320k", "-map_metadata", "0"]
        case .m4a:
            return ["-c:a", "aac", "-b:a", "256k", "-map_metadata", "0"]
        case .flac:
            return ["-c:a", "flac", "-map_metadata", "0"]
        case .opus:
            return ["-c:a", "libopus", "-b:a", "160k", "-map_metadata", "0"]
        case .wav:
            return ["-c:a", "pcm_s16le"]
        }
    }
}

public enum ConversionStatus: Hashable, Sendable {
    case pending
    case converting(progress: Double)
    case completed(outputURL: URL)
    case failed(error: String)
}

public struct ConverterFileItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public let filename: String
    public let fileSizeString: String
    public let inputExtension: String

    public init(url: URL) {
        self.id = UUID()
        self.url = url
        self.filename = url.lastPathComponent
        let attr = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
        let bytes = (attr[.size] as? Int64) ?? 0
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useAll]
        formatter.countStyle = .file
        self.fileSizeString = formatter.string(fromByteCount: bytes)
        self.inputExtension = url.pathExtension.uppercased()
    }
}

public actor AudioConverterService {
    public static let shared = AudioConverterService()

    public static let supportedInputExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "flac", "opus", "ogg", "aiff", "aif", "wma", "alac",
        "mp4", "mkv", "mov", "avi", "webm", "m4v"
    ]

    public func convert(
        file: ConverterFileItem,
        to format: ConverterAudioFormat,
        outputDirectory: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        guard let ffmpeg = ToolLocator.ffmpegExecutableURL() else {
            throw NSError(
                domain: "AudioConverter",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "ffmpeg binary not found. Check Settings or Bundled Resources."]
            )
        }

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let baseName = file.url.deletingPathExtension().lastPathComponent
        let outputFileName = "\(baseName).\(format.fileExtension)"
        let outputURL = outputDirectory.appendingPathComponent(outputFileName)

        var args = ["-y", "-i", file.url.path]
        args.append(contentsOf: format.ffmpegArgs)
        args.append(outputURL.path)

        let process = Process()
        let pipe = Pipe()
        let errPipe = Pipe()
        process.executableURL = ffmpeg
        process.arguments = args
        process.standardOutput = pipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        try process.run()
        onProgress?(0.2)
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errMsg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw NSError(
                domain: "AudioConverter",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: errMsg.isEmpty ? "ffmpeg exited with code \(process.terminationStatus)" : errMsg]
            )
        }

        onProgress?(1.0)
        return outputURL
    }

    public static func collectSupportedFiles(from urls: [URL]) -> [ConverterFileItem] {
        var items: [ConverterFileItem] = []
        var seenPaths: Set<String> = []

        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                if isDir.boolValue {
                    let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
                    while let fileURL = enumerator?.nextObject() as? URL {
                        let ext = fileURL.pathExtension.lowercased()
                        if supportedInputExtensions.contains(ext) && !seenPaths.contains(fileURL.path) {
                            seenPaths.insert(fileURL.path)
                            items.append(ConverterFileItem(url: fileURL))
                        }
                    }
                } else {
                    let ext = url.pathExtension.lowercased()
                    if supportedInputExtensions.contains(ext) && !seenPaths.contains(url.path) {
                        seenPaths.insert(url.path)
                        items.append(ConverterFileItem(url: url))
                    }
                }
            }
        }
        return items
    }
}
