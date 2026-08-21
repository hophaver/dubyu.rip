import Foundation

enum TrackDownloadStatus: Hashable, Sendable {
    case queued
    case downloading(progress: Double)
    case completed
    case skipped
    case failed(String)
}

struct Track: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artistName: String
    var albumName: String?
    var sourceURL: String? = nil

    var searchQuery: String {
        let a = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty { return t }
        if t.isEmpty { return a }
        return "\(a) \(t)"
    }
}
