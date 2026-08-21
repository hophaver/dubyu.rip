import Foundation
import SwiftUI

enum PlaylistSource: String, CaseIterable, Identifiable, Sendable {
    case spotify
    case appleMusic
    case soundCloud

    var id: String { rawValue }

    var title: String {
        switch self {
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        case .soundCloud: return "SoundCloud"
        }
    }

    var systemImage: String {
        switch self {
        case .spotify: return "music.note"
        case .appleMusic: return "apple.logo"
        case .soundCloud: return "waveform"
        }
    }

    var accentColor: Color {
        switch self {
        case .spotify: return Color.green
        case .appleMusic: return Color.pink
        case .soundCloud: return Color.orange
        }
    }
}

