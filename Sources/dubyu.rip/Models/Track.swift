import Foundation

enum TrackDownloadStatus: Hashable, Sendable {
    case queued
    case resolving
    case downloading(progress: Double)
    case completed
    case skipped
    case cancelled
    case failed(String)

    var isActive: Bool {
        switch self {
        case .resolving, .downloading: return true
        default: return false
        }
    }

    var isFinished: Bool {
        switch self {
        case .completed, .skipped, .failed, .cancelled: return true
        default: return false
        }
    }
}

struct Track: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var artistName: String
    var albumName: String?
    var sourceURL: String? = nil
    /// Position in a DJ set, in seconds.
    var timestamp: Double? = nil

    var searchQuery: String {
        let a = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty { return t }
        if t.isEmpty { return a }
        return "\(a) \(t)"
    }

    /// "ID - ID" style unreleased tracks cannot be searched.
    var isUnidentified: Bool {
        let a = TrackKey.normalize(artistName)
        let t = TrackKey.normalize(title)
        return (t == "id" || t.isEmpty) && (a == "id" || a.isEmpty || t == "id")
    }
}
