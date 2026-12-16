import Foundation

enum AnalysisState: Equatable, Sendable {
    case none
    case analyzing
    case done(TrackAnalysis)
    case unavailable
}

/// One row in the queue. Each row observes only its own item, so a progress tick
/// re-renders one row instead of the whole list.
@MainActor
final class QueueItem: ObservableObject, Identifiable {
    let id: String
    @Published var track: Track
    @Published var status: TrackDownloadStatus = .queued
    @Published var fileURL: URL?
    @Published var analysis: AnalysisState = .none

    var downloadedVideoID: String?
    var rejectedVideoIDs: Set<String> = []
    var task: Task<Void, Never>?

    init(track: Track) {
        self.id = track.id
        self.track = track
    }
}
