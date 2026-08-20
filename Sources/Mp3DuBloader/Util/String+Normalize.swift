import Foundation

enum TrackKey {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: posixLocale)
        let lowered = folded.lowercased(with: posixLocale)
        var out = ""
        out.reserveCapacity(lowered.count)
        for scalar in lowered.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.append(Character(scalar))
            } else {
                out.append(" ")
            }
        }
        let parts = out.split(whereSeparator: { $0.isWhitespace })
        return parts.joined(separator: " ")
    }

    static func canonicalKey(artist: String, title: String) -> String {
        "\(normalize(artist))|\(normalize(title))"
    }
}
