import Foundation

enum AudioFormat: String, CaseIterable, Identifiable {
    case best
    case mp3
    case m4a
    case opus
    case flac

    var id: String { rawValue }

    var label: String {
        switch self {
        case .best: return "Best (recommended)"
        case .mp3: return "MP3"
        case .m4a: return "AAC (M4A)"
        case .opus: return "Opus"
        case .flac: return "FLAC"
        }
    }

    /// Whether the bitrate setting applies to this format.
    var supportsBitrate: Bool {
        switch self {
        case .mp3, .m4a, .opus: return true
        case .best, .flac: return false
        }
    }
}

/// Target bitrate for lossy formats. `.best` keeps yt-dlp's highest-quality VBR setting.
enum AudioBitrate: String, CaseIterable, Identifiable, Sendable {
    case best
    case k320
    case k256
    case k192
    case k128

    var id: String { rawValue }

    var label: String {
        switch self {
        case .best: return "Highest (VBR)"
        case .k320: return "320 kbps"
        case .k256: return "256 kbps"
        case .k192: return "192 kbps"
        case .k128: return "128 kbps"
        }
    }

    /// Value for yt-dlp's `--audio-quality` flag.
    var ytDlpQuality: String {
        switch self {
        case .best: return "0"
        case .k320: return "320K"
        case .k256: return "256K"
        case .k192: return "192K"
        case .k128: return "128K"
        }
    }
}
