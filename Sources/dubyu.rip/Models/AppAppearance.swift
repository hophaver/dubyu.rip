import SwiftUI

/// Accent colours offered in Settings → Appearance.
enum AccentChoice: String, CaseIterable, Identifiable {
    case blue, purple, pink, red, orange, green, graphite

    var id: String { rawValue }

    var label: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .blue: return Color(red: 0.04, green: 0.52, blue: 1.0)
        case .purple: return Color(red: 0.69, green: 0.32, blue: 0.87)
        case .pink: return Color(red: 1.0, green: 0.27, blue: 0.47)
        case .red: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .orange: return Color(red: 1.0, green: 0.62, blue: 0.04)
        case .green: return Color(red: 0.19, green: 0.78, blue: 0.35)
        case .graphite: return Color(red: 0.56, green: 0.56, blue: 0.58)
        }
    }
}

enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Shared layout constants so spacing and corner radii stay consistent across views.
enum Theme {
    static let cardRadius: CGFloat = 10
    static let controlRadius: CGFloat = 8
    static let chipRadius: CGFloat = 6
    static let pagePadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 12
}
