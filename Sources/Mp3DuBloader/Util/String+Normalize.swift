import Foundation

enum TrackKey {
    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let lowered = folded.lowercased()
        var out = ""
        out.reserveCapacity(lowered.count)
        for scalar in lowered.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.append(Character(scalar))
            } else if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                out.append(" ")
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
