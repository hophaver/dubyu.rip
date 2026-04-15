import Foundation

struct SpotifyCredentials: Sendable {
    let clientId: String
    let clientSecret: String
}

struct AppleMusicCredentials: Sendable {
    let teamId: String
    let keyId: String
    let privateKeyPEM: String
}

enum AppSecretsError: LocalizedError {
    case missing(String)

    var errorDescription: String? {
        switch self {
        case .missing(let key):
            return "Missing secret: \(key). Set environment variables or add Secrets.plist (see README)."
        }
    }
}

enum AppSecretsLoader {
    private static let plistName = "Secrets"

    private static func plistDictionary() -> [String: Any]? {
        let candidates: [URL] = [
            Bundle.main.url(forResource: plistName, withExtension: "plist"),
            Bundle.module.url(forResource: plistName, withExtension: "plist")
        ].compactMap { $0 }

        guard let url = candidates.first,
              let data = try? Data(contentsOf: url),
              let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = obj as? [String: Any]
        else { return nil }

        return dict
    }

    private static func envStr(_ k: String) -> String? {
        let v = ProcessInfo.processInfo.environment[k]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return v.isEmpty ? nil : v
    }

    private static func plistStr(_ dict: [String: Any], _ k: String) -> String {
        (dict[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func merged(envKey: String, plistKey: String, dict: [String: Any]?) -> String {
        if let e = envStr(envKey) { return e }
        if let d = dict {
            let p = plistStr(d, plistKey)
            if !p.isEmpty { return p }
        }
        return ""
    }

    static func spotify() throws -> SpotifyCredentials {
        let dict = plistDictionary()
        let id = merged(envKey: "SPOTIFY_CLIENT_ID", plistKey: "SPOTIFY_CLIENT_ID", dict: dict)
        let secret = merged(envKey: "SPOTIFY_CLIENT_SECRET", plistKey: "SPOTIFY_CLIENT_SECRET", dict: dict)
        if id.isEmpty { throw AppSecretsError.missing("SPOTIFY_CLIENT_ID") }
        if secret.isEmpty { throw AppSecretsError.missing("SPOTIFY_CLIENT_SECRET") }
        return SpotifyCredentials(clientId: id, clientSecret: secret)
    }

    static func appleMusic() throws -> AppleMusicCredentials {
        let dict = plistDictionary()
        let team = merged(envKey: "APPLE_MUSIC_TEAM_ID", plistKey: "APPLE_MUSIC_TEAM_ID", dict: dict)
        let keyId = merged(envKey: "APPLE_MUSIC_KEY_ID", plistKey: "APPLE_MUSIC_KEY_ID", dict: dict)

        var pem = merged(envKey: "APPLE_MUSIC_PRIVATE_KEY_PEM", plistKey: "APPLE_MUSIC_PRIVATE_KEY_PEM", dict: dict)
        if pem.isEmpty, let path = envStr("APPLE_MUSIC_PRIVATE_KEY_PATH") {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            pem = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        }
        if pem.isEmpty, let d = dict {
            let path = plistStr(d, "APPLE_MUSIC_PRIVATE_KEY_PATH")
            if !path.isEmpty {
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                pem = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            }
        }

        if team.isEmpty { throw AppSecretsError.missing("APPLE_MUSIC_TEAM_ID") }
        if keyId.isEmpty { throw AppSecretsError.missing("APPLE_MUSIC_KEY_ID") }
        if pem.isEmpty { throw AppSecretsError.missing("APPLE_MUSIC_PRIVATE_KEY_PEM or APPLE_MUSIC_PRIVATE_KEY_PATH") }

        return AppleMusicCredentials(teamId: team, keyId: keyId, privateKeyPEM: pem)
    }
}
