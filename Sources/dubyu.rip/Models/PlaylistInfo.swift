import Foundation

/// Display metadata for a loaded playlist.
struct PlaylistInfo: Hashable, Sendable {
    var name: String
    var artworkURL: String?
    var owner: String?
}

/// A playlist plus its tracks, as returned by the playlist services.
struct LoadedPlaylist: Sendable {
    var info: PlaylistInfo
    var tracks: [Track]
}

/// Entry in the "Recent playlists" menu (persisted in UserDefaults).
struct RecentPlaylist: Codable, Identifiable, Hashable, Sendable {
    var url: String
    var name: String
    var artworkURL: String?
    var sourceRaw: String?
    var trackCount: Int
    var loadedAt: Date

    var id: String { url }
}
