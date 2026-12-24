import Foundation
import SwiftUI

enum PlaylistSource: String, CaseIterable, Identifiable, Sendable {
    case spotify
    case appleMusic
    case soundCloud
    /// Direct links to YouTube / YouTube Music / Bandcamp videos, tracks and playlists.
    case web

    var id: String { rawValue }

    var title: String {
        switch self {
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        case .soundCloud: return "SoundCloud"
        case .web: return "Web Link"
        }
    }

    var systemImage: String {
        switch self {
        case .spotify: return "music.note"
        case .appleMusic: return "apple.logo"
        case .soundCloud: return "waveform"
        case .web: return "link"
        }
    }

    var accentColor: Color {
        switch self {
        case .spotify: return Color.green
        case .appleMusic: return Color.pink
        case .soundCloud: return Color.orange
        case .web: return Color.blue
        }
    }
}
