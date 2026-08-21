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
}
